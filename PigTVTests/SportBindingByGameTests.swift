import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigState
@testable import SportCore

// Codex review of #347 (high): game A's schedule in a channel slot the guide has since given to game B. B's sport
// request bound A's schedule by channel and start (before it set its game), so B's Change recording or Cancel changed
// A's recording; the save and cancel recheck repeated the same lookup. Rows naming another game are never bound now.
@MainActor
final class SportBindingByGameTests: XCTestCase {
    func testARowNamingAnotherGameIsNeverBound() throws {
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", accountID: 1),
                                 accountID: 1)
        let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000), end = start + 7_200_000
        func row(_ id: Int, game: String?) throws -> ScheduledRecording {
            let named = game.map { #","gameId":"\#($0)""# } ?? ""
            return try JSONDecoder().decode(ScheduledRecording.self, from: Data(
                #"{"id":\#(id),"title":"x","channel_name":"Fox Footy","source_id":1,"channel_item_id":"fox","program_start":\#(start),"program_end":\#(end),"status":"scheduled"\#(named)}"#.utf8))
        }
        let channel = SportEventChannel(sourceId: 1, rawID: "fox", name: "Fox Footy", startTime: Double(start), endTime: Double(end))
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(end), channels: [channel])
        browse.schedules = [try row(1, game: "espn:afl:A")]
        let request = try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B"))
        XCTAssertNil(request.schedule, "game A's schedule is not game B's Change recording")
        XCTAssertFalse(browse.stillBinds(try row(1, game: "espn:afl:A"), request), "nor at save or cancel")
        // A row naming this game binds; one naming none binds by the guarded slot rule, as before.
        browse.schedules = [try row(2, game: "espn:afl:B")]
        XCTAssertEqual(browse.recordRequest(event: event, card: "espn:afl:B")?.schedule?.id, 2)
        browse.schedules = [try row(3, game: nil)]
        XCTAssertEqual(browse.recordRequest(event: event, card: "espn:afl:B")?.schedule?.id, 3)
        browse.schedules = [try row(1, game: "espn:afl:A"), try row(2, game: "espn:afl:B")]
        XCTAssertEqual(browse.recordRequest(event: event, card: "espn:afl:B")?.schedule?.id, 2, "this game's, not the first")
    }

    /// Mark, 24 Dec 2026: a booking made by hand follows its programme when the guide moves it. With Change recording open
    /// on it, Save changes and Cancel recording still reach it, by its id. Fails before: matched by its start, both were refused.
    func testABookingThatMovedWithTheGuideIsStillThePagesOwn() throws {
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", accountID: 1),
                                 accountID: 1)
        let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000), end = start + 7_200_000
        func row(_ id: Int, at minutes: Int64, item: String? = "fox", status: String = "scheduled") throws -> ScheduledRecording {
            let identity = item.map { #","source_id":1,"channel_item_id":"\#($0)""# } ?? ""
            return try JSONDecoder().decode(ScheduledRecording.self, from: Data(
                #"{"id":\#(id),"title":"News","channel_name":"Fox"\#(identity),"program_start":\#(start + minutes * 60_000),"program_end":\#(end + minutes * 60_000),"status":"\#(status)"}"#.utf8))
        }
        let fox = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [])
        let news = GuideProgramme(title: "News", description: nil, startTime: Double(start), endTime: Double(end))
        browse.guide = [fox]
        browse.schedules = [try row(4, at: 0)]
        let request = browse.recordRequest(channel: fox, programme: news)
        XCTAssertEqual(request.schedule?.id, 4)
        for minutes: Int64 in [15, -30] {
            let moved = try row(4, at: minutes)
            browse.schedules = [moved]
            XCTAssertTrue(browse.stillBinds(moved, request), "moved by \(minutes) minutes")
        }
        let elsewhere = try row(4, at: 15, item: "kayo")
        browse.schedules = [elsewhere]
        XCTAssertFalse(browse.stillBinds(elsewhere, request), "another channel's now")
        let other = try row(5, at: 15)
        browse.schedules = [other]
        XCTAssertFalse(browse.stillBinds(other, request), "another booking")
        let ended = try row(4, at: 15, status: "cancelled")
        browse.schedules = [ended]
        XCTAssertFalse(browse.stillBinds(ended, request), "no longer active")
        // A row an older server gave no identity is matched by its start only, as before.
        browse.schedules = [try row(6, at: 0, item: nil)]
        let named = browse.recordRequest(channel: fox, programme: news)
        XCTAssertEqual(named.schedule?.id, 6)
        let namedMoved = try row(6, at: 15, item: nil)
        browse.schedules = [namedMoved]
        XCTAssertFalse(browse.stillBinds(namedMoved, named))
    }

    /// Codex round 1 (high, 24 Dec 2026): the scheduled list is read before the guide that moved a booking: the slot it moved
    /// to still shows another programme. That programme's page bound the booking, so its Cancel recording cancelled the
    /// other programme's.
    func testABookingAheadOfTheGuideIsNotTheOtherProgrammes() throws {
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:9"), token: "fixture", accountID: 1),
                                 accountID: 1)
        let start = ((Date().timeIntervalSince1970 + 3600) * 1000).rounded(), half = 1_800_000.0
        let film = GuideProgramme(title: "Film", description: nil, startTime: start, endTime: start + half)
        let news = GuideProgramme(title: "News", description: nil, startTime: start + half, endTime: start + 2 * half)
        func booked(at time: Double) throws -> ScheduledRecording {
            try JSONDecoder().decode(ScheduledRecording.self, from: Data(
                #"{"id":4,"title":"Film","channel_name":"Fox","source_id":1,"channel_item_id":"fox","program_start":\#(Int64(time)),"program_end":\#(Int64(time + half)),"status":"scheduled"}"#.utf8))
        }
        let stale = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [film, news])
        browse.guide = [stale]
        let moved = try booked(at: start + half)
        browse.schedules = [moved]
        let request = browse.recordRequest(channel: stale, programme: news)
        XCTAssertNil(request.schedule, "the film's booking is not the news's")
        XCTAssertFalse(browse.stillBinds(moved, request))
        let bare = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [])
        XCTAssertNil(browse.activeSchedule(channel: bare, programme: news), "a channel without its programmes: the loaded guide's")
        // The guide has caught up, or only renamed what is in the slot: the booking there is this one's, as before.
        let later = GuideProgramme(title: "Film", description: nil, startTime: start + half, endTime: start + 2 * half)
        let fresh = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [later])
        browse.guide = [fresh]
        XCTAssertEqual(browse.recordRequest(channel: fresh, programme: later).schedule?.id, 4)
        let renamed = GuideProgramme(title: "Film: extended", description: nil, startTime: start + half, endTime: start + 2 * half)
        let other = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [renamed])
        browse.guide = [other]
        XCTAssertEqual(browse.recordRequest(channel: other, programme: renamed).schedule?.id, 4)
    }

    /// Codex round 2 (high): the same, where the slot it moved to shows another episode of the same show. The title says
    /// nothing then: it is not bound while the guide on show can be older than the move.
    func testABookingMovedOntoAnotherEpisodeWaitsForANewerGuide() async throws {
        let start = ((Date().timeIntervalSince1970 + 3600) * 1000).rounded(), half = 1_800_000.0
        let at = Locked(start)
        let http = try LocalHTTPServer { request in
            guard request.path == "/api/recordings/scheduled" else { return .notFound }
            return .json(#"[{"id":4,"title":"Show","channel_name":"Fox","source_id":1,"channel_item_id":"fox","program_start":\#(Int64(at.value)),"program_end":\#(Int64(at.value + half)),"status":"scheduled"}]"#)
        }
        defer { http.stop() }
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        let first = GuideProgramme(title: "Show", description: nil, startTime: start, endTime: start + half, episode: "S1 E1")
        let second = GuideProgramme(title: "Show", description: nil, startTime: start + half, endTime: start + 2 * half, episode: "S1 E2")
        let fox = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [first, second])
        browse.guide = [fox]
        await browse.readSchedulesNow()
        XCTAssertEqual(browse.recordRequest(channel: fox, programme: first).schedule?.id, 4, "a show on twice binds as before")
        at.value = start + half
        await browse.readSchedulesNow()
        XCTAssertNil(browse.recordRequest(channel: fox, programme: second).schedule, "the first episode's booking, moved")
        browse.recordingStore.movedStarts[4] = .distantPast // the guide has been read since
        browse.guideStore.guideLoadedAt = Date()
        XCTAssertEqual(browse.recordRequest(channel: fox, programme: second).schedule?.id, 4)

        // Codex, round 2's check (high): the second episode's card stays open while the guide is read again.
        let third = GuideProgramme(title: "Show", description: nil, startTime: start + 2 * half, endTime: start + 3 * half, episode: "S1 E2")
        let moved = GuideProgramme(title: "Show", description: nil, startTime: start + half, endTime: start + 2 * half, episode: "S1 E1")
        let fresh = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [moved, third])
        browse.guide = [fresh]
        XCTAssertNil(browse.recordRequest(channel: fox, programme: second).schedule, "the open card is the other episode's")
        XCTAssertEqual(browse.recordRequest(channel: fresh, programme: moved).schedule?.id, 4)

        // The playlist was put in another order meanwhile, so the channel has another id: found by its own identity.
        let card = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [first, second], stableId: "fx")
        browse.guide = [GuideChannel(rawID: "9", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [moved, third], stableId: "fx")]
        XCTAssertNil(browse.recordRequest(channel: card, programme: second).schedule)
        browse.guide = [fresh]

        // Independent review (high): a Search row has no description, which says nothing against the guide's own.
        func told(_ text: String?) -> GuideProgramme {
            GuideProgramme(title: "Show", description: text, startTime: start + half, endTime: start + 2 * half)
        }
        let plain = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox", logo: nil, category: nil, programmes: [told("The first.")])
        browse.guide = [plain]
        XCTAssertEqual(browse.activeSchedule(channel: plain, programme: told(nil))?.id, 4)
        XCTAssertEqual(browse.activeSchedule(channel: plain, programme: told("The first."))?.id, 4)
        XCTAssertNil(browse.activeSchedule(channel: plain, programme: told("The second.")))
        browse.guide = [fresh]

        // The same check: moved before the first list was read, long after the guide was.
        browse.recordingStore.movedStarts = [:]
        browse.recordingStore.firstListed = [4: Date()]
        browse.guideStore.guideLoadedAt = Date().addingTimeInterval(-600)
        XCTAssertNil(browse.recordRequest(channel: fresh, programme: moved).schedule)
        browse.guideStore.guideLoadedAt = Date().addingTimeInterval(-5) // read together, at a launch
        XCTAssertEqual(browse.recordRequest(channel: fresh, programme: moved).schedule?.id, 4)
    }
}
