import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SettingsUI
@testable import SportCore

/// 1.6.2 (item 29, Mark 09:35Z; #329): on the Apple TV record pop-up, a game already set to record (not started) that is
/// recorded on another channel or quality moves there with `POST recordings/scheduled/:id/move` ("Record on B instead",
/// as the web), instead of "Already set to record on X"; choosing the channel it is set on changes nothing; once it is
/// recording it cannot move, and the pop-up says so. The pop-up opens on the channel it is set to record on (ticked).
@MainActor
final class RecordingMoveTests: XCTestCase {
    private let start = Int64((Date().timeIntervalSince1970 + 3600) * 1000)
    private func row(status: String) -> String {
        #"{"id":7,"title":"B v C","channel_name":"Fox Footy","source_id":1,"channel_item_id":"fox","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"\#(status)","gameId":"espn:afl:B"}"#
    }
    private var movedRow: String {
        #"{"id":7,"title":"B v C","channel_name":"Kayo 2","source_id":1,"channel_item_id":"kayo2","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"scheduled","gameId":"espn:afl:B"}"#
    }

    /// The game on two channels at the same time, set to record on Fox Footy (listed second).
    private func page(moves: Bool = true, stable: Bool = true, _ handler: @escaping LocalHTTPServer.Handler) async throws -> (BrowseModel, RecordRequest, LocalHTTPServer) {
        let http = try LocalHTTPServer(handler: handler)
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"1","apiVersion":1,"features":{"library":true,"recordingMoveStableId":\#(moves)}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1),
                                 accountID: 1)
        await browse.readSchedulesNow()
        let channels = [
            SportEventChannel(sourceId: 1, rawID: "kayo2", stableId: stable ? "k2" : nil, name: "Kayo 2", startTime: Double(start), endTime: Double(start + 7_200_000)),
            SportEventChannel(sourceId: 1, rawID: "fox", stableId: stable ? "fx" : nil, name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000)),
        ]
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(start + 7_200_000),
                               channels: channels)
        return (browse, try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B")), http)
    }

    private func airing(_ request: RecordRequest, _ rawID: String) throws -> RecordRequest.Airing {
        try XCTUnwrap(request.airings.first { $0.channel.rawID == rawID })
    }

    func testADifferentChannelMovesTheScheduleThatHasNotStarted() async throws {
        let scheduled = row(status: "scheduled"), moved = movedRow
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(scheduled)]")
            case ("GET", "/api/recordings"): return .json("[]")
            case ("POST", "/api/recordings/scheduled/7/move"): return .json(moved)
            case ("POST", "/api/recordings/schedule"): return .json(#"{"id":7,"title":"B v C","channel_name":"Fox Footy","program_start":1,"program_end":2,"status":"scheduled","alreadyScheduled":true}"#)
            default: return .notFound
            }
        }
        defer { http.stop() }
        // The pop-up opens on the channel it is set to record on (ticked), though another is listed first.
        let fox = try airing(request, "fox"), kayo = try airing(request, "kayo2")
        XCTAssertEqual(request.airings[RecordPlan.openingAiring(request)].id, fox.id)

        let made = await browse.record(RecordPlan.forAiring(request, try XCTUnwrap(request.airings.firstIndex { $0.id == kayo.id })),
                                       airing: kayo, before: nil, after: nil)
        XCTAssertTrue(made)
        XCTAssertNil(browse.actionError)
        XCTAssertEqual(browse.actionMessage, "Now recording on Kayo 2 instead of Fox Footy.")
        XCTAssertNil(browse.scheduleAlready, "never \"Already set to record on Fox Footy\"")
        XCTAssertTrue(http.requests(path: "/api/recordings/schedule", method: "POST").isEmpty, "nothing new is made")
        let move = try XCTUnwrap(http.requests(path: "/api/recordings/scheduled/7/move", method: "POST").first)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: move.body) as? [String: Any])
        XCTAssertEqual(body["sourceId"] as? Int, 1)
        XCTAssertEqual(body["channelItemId"] as? String, "kayo2")
        XCTAssertEqual(body["channelName"] as? String, "Kayo 2")
        XCTAssertEqual(body["stableId"] as? String, "k2", "the feed by its identity (server 1080)")
        XCTAssertEqual((body["programStart"] as? NSNumber)?.int64Value, start)
        XCTAssertEqual((body["programEnd"] as? NSNumber)?.int64Value, start + 7_200_000)
    }

    /// Codex round 1 (high, 24 Dec 2026): the guide moved the booking after the pop-up opened, so its airings have the old
    /// times. Choosing another channel sent those times, and the booking went back to the slot the game had left. Nothing is
    /// sent now, whether or not the server can move it, also when the old and new times no longer overlap.
    func testABookingTheGuideMovedSinceThePopUpOpenedIsLeftAlone() async throws {
        for (moves, minutes) in [(true, 30), (false, 30), (true, 180)] as [(Bool, Int64)] {
            let before = row(status: "scheduled")
            let from = start + minutes * 60_000
            let after = before.replacingOccurrences(of: "\(start)", with: "\(from)").replacingOccurrences(of: "\(start + 7_200_000)", with: "\(from + 7_200_000)")
            let listed = Locked(before)
            let (browse, request, http) = try await page(moves: moves) { request in
                switch (request.method, request.path) {
                case ("GET", "/api/recordings/scheduled"): return .json("[\(listed.value)]")
                case ("GET", "/api/recordings"): return .json("[]")
                default: return .json(#"{"error":"unexpected"}"#, status: 500)
                }
            }
            defer { http.stop() }
            listed.value = after
            await browse.readSchedulesNow()
            let kayo = try airing(request, "kayo2")
            let made = await browse.record(RecordPlan.forAiring(request, try XCTUnwrap(request.airings.firstIndex { $0.id == kayo.id })),
                                           airing: kayo, before: nil, after: nil)
            XCTAssertFalse(made)
            XCTAssertEqual(browse.actionError, PageWords.bookingMovedText, "\(moves) \(minutes)")
            XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made: \(moves) \(minutes)")
        }
    }

    /// Codex round 2 (high): the page can also open on the old times with the booking already moved, so it is not bound to it.
    /// The channel it is booked on is offered here, but at another time: nothing is sent.
    func testAPageOpenedOnOldTimesNeverMovesTheBookingBack() async throws {
        let from = start + 30 * 60_000
        let moved = row(status: "scheduled").replacingOccurrences(of: "\(start)", with: "\(from)")
            .replacingOccurrences(of: "\(start + 7_200_000)", with: "\(from + 7_200_000)")
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(moved)]")
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .json(#"{"error":"unexpected"}"#, status: 500)
            }
        }
        defer { http.stop() }
        XCTAssertTrue((request.airingSchedules ?? [:]).isEmpty, "opened with nothing bound")
        let made = await browse.record(request, airing: try airing(request, "kayo2"), before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.bookingMovedText)
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" })
    }

    /// Codex, round 2's check (high): the same page, where the booking's own channel is not offered: its airing is over by the
    /// old times. Its card still says where the game was, so nothing is sent; one still at that start moves as before.
    func testAPageWhoseOwnChannelIsOverByOldTimesNeverMovesTheBooking() async throws {
        let old = Double(start) - 3 * 3_600_000, moved = row(status: "scheduled")
        let (browse, _, http) = try await page { request in
            request.path == "/api/recordings/scheduled" ? .json("[\(moved)]") : .json("[]")
        }
        defer { http.stop() }
        func opened(foxFrom: Double, to foxEnd: Double) throws -> RecordRequest {
            let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: old, endTime: Double(start) + 3_600_000, channels: [
                SportEventChannel(sourceId: 1, rawID: "kayo2", stableId: "k2", name: "Kayo 2", startTime: old, endTime: Double(start) + 3_600_000),
                SportEventChannel(sourceId: 1, rawID: "fox", stableId: "fx", name: "Fox Footy", startTime: foxFrom, endTime: foxEnd),
            ])
            return try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B"))
        }
        let request = try opened(foxFrom: old, to: old + 3_600_000)
        XCTAssertEqual(request.airings.map(\.channel.rawID), ["kayo2"], "Fox Footy is over, by the page")
        guard case .changed? = RecordPlan.move(request, to: request.airings[0], schedules: browse.schedules) else {
            return XCTFail("the booking would go back to the old times")
        }
        let made = await browse.record(request, airing: request.airings[0], before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.bookingMovedText)
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" })

        let current = try opened(foxFrom: Double(start), to: Double(start) + 7_200_000)
        guard case .move? = RecordPlan.move(current, to: try airing(current, "kayo2"), schedules: browse.schedules) else {
            return XCTFail("a booking where the page says it is moves")
        }

        // Codex's next check (high): the card may not have the booked channel at all. Nothing to go by, so it is kept.
        let without = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: old, endTime: Double(start) + 3_600_000, channels: [
            SportEventChannel(sourceId: 1, rawID: "kayo2", stableId: "k2", name: "Kayo 2", startTime: old, endTime: Double(start) + 3_600_000)])
        let unlisted = try XCTUnwrap(browse.recordRequest(event: without, card: "espn:afl:B"))
        let kept = await browse.record(unlisted, airing: unlisted.airings[0], before: nil, after: nil)
        XCTAssertFalse(kept)
        XCTAssertEqual(browse.actionError, "Already set to record on Fox Footy. Cancel that recording first to record it here.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" })

        // Its cancel still inside its Undo (Codex, high): not sent early to book the page's times instead.
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        browse.presenter = presenter
        browse.cancelWithUndo(try XCTUnwrap(browse.schedules.first), presenter: presenter)
        let early = await browse.record(unlisted, airing: unlisted.airings[0], before: nil, after: nil)
        XCTAssertFalse(early)
        XCTAssertEqual(browse.actionError, PageWords.cancellingEarlierText)
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" })
        presenter.undoPending()
    }

    /// Codex round 1 (medium): Change recording's date line follows its booking when the guide moves it.
    func testChangeRecordingShowsTheTimeItsBookingHasNow() throws {
        let opened = try JSONDecoder().decode(ScheduledRecording.self, from: Data(row(status: "scheduled").utf8))
        let moved = try JSONDecoder().decode(ScheduledRecording.self, from: Data(
            row(status: "scheduled").replacingOccurrences(of: #""program_start":\#(start)"#, with: #""program_start":\#(start + 900_000)"#).utf8))
        let programme = GuideProgramme(title: "B v C", description: nil, startTime: Double(start), endTime: Double(start + 7_200_000))
        let fox = GuideChannel(rawID: "fox", sourceId: 1, name: "Fox Footy", logo: nil, category: nil, programmes: [programme])
        let request = RecordRequest(title: "B v C", airings: [.init(channel: fox, programme: programme)], schedule: opened)
        let shown = RecordPlan.when(request, airing: request.airings[0], now: Date())
        XCTAssertEqual(RecordPlan.when(request, airing: request.airings[0], live: opened, now: Date()), shown)
        let now = try XCTUnwrap(RecordPlan.when(request, airing: request.airings[0], live: moved, now: Date()))
        XCTAssertNotEqual(now, shown)
        XCTAssertTrue(now.contains(moved.start.formatted(date: .omitted, time: .shortened)), now)
    }

    func testTheChannelItIsSetOnChangesNothing() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page { request in
            request.method == "GET" && request.path == "/api/recordings/scheduled" ? .json("[\(scheduled)]") : .notFound
        }
        defer { http.stop() }
        let fox = try airing(request, "fox")
        XCTAssertNil(RecordPlan.move(request, to: fox, schedules: browse.schedules), "the same choice moves nothing")
        let shown = RecordPlan.forAiring(request, try XCTUnwrap(request.airings.firstIndex { $0.id == fox.id }))
        XCTAssertEqual(shown.schedule?.id, 7, "it is that schedule's own page (Done), so nothing is sent")
        XCTAssertNotNil(RecordPlan.move(request, to: try airing(request, "kayo2"), schedules: browse.schedules))
        XCTAssertNil(RecordPlan.move(request, to: try airing(request, "kayo2"), schedules: []), "a schedule gone: records as usual")
    }

    func testRecordingNowSaysItCannotMove() async throws {
        let recording = row(status: "recording")
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(recording)]")
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .json(#"{"error":"unexpected"}"#, status: 500)
            }
        }
        defer { http.stop() }
        let kayo = try airing(request, "kayo2")
        let made = await browse.record(request, airing: kayo, before: nil, after: nil)
        XCTAssertFalse(made, "the pop-up stays open and says why")
        XCTAssertEqual(browse.actionError, "It’s recording now on Fox Footy, so it can’t be moved.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made")
    }

    /// Codex 1.6.2 round 1 (medium): the move is decided on the press-time list. A schedule another device made on Fox
    /// Footy after the pop-up opened (so the page has no binding for it) is still moved, never answered "Already set".
    func testAScheduleMadeElsewhereSinceThePopUpOpenedIsMoved() async throws {
        let scheduled = row(status: "scheduled")
        nonisolated(unsafe) var listed = "[]"
        let (browse, request, http) = try await page { request in
            request.method == "GET" && request.path == "/api/recordings/scheduled" ? .json(listed) : .notFound
        }
        defer { http.stop() }
        XCTAssertTrue((request.airingSchedules ?? [:]).isEmpty, "opened with nothing set to record")
        listed = "[\(scheduled)]"
        await browse.readSchedulesNow()
        guard case .move(let live)? = RecordPlan.move(request, to: try airing(request, "kayo2"), schedules: browse.schedules) else {
            return XCTFail("the schedule made elsewhere is moved")
        }
        XCTAssertEqual(live.id, 7)
        XCTAssertNil(RecordPlan.move(request, to: try airing(request, "fox"), schedules: browse.schedules),
                     "the airing it was made on elsewhere changes nothing")
    }

    /// Codex 1.6.2 round 1 (high): an airing that has ended never replaces a schedule still waiting on a longer one.
    func testAnEndedAiringNeverReplacesTheSchedule() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page { request in
            request.method == "GET" && request.path == "/api/recordings/scheduled" ? .json("[\(scheduled)]") : .notFound
        }
        defer { http.stop() }
        let kayo = try airing(request, "kayo2")
        let past = Double(Int64((Date().timeIntervalSince1970 - 7200) * 1000))
        let ended = RecordRequest.Airing(channel: kayo.channel,
                                         programme: GuideProgramme(title: "B v C", description: nil, startTime: past, endTime: past + 3_600_000))
        let made = await browse.record(request, airing: ended, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/7/move", method: "POST").isEmpty, "nothing is moved")
        XCTAssertNotNil(browse.actionError)
    }

    /// Codex 1.6.2 round 2 (high): a server before 1083 moves by position alone (a lineup refresh could send it to another
    /// feed), so without `recordingMoveStableId` nothing is moved: Record says it is already set, as before.
    func testAServerWithoutStableMovesIsNeverAskedToMove() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page(moves: false) { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(scheduled)]")
            case ("GET", "/api/recordings"): return .json("[]")
            case ("POST", "/api/recordings/schedule"): return .json(#"{"id":7,"title":"B v C","channel_name":"Fox Footy","program_start":1,"program_end":2,"status":"scheduled","alreadyScheduled":true}"#)
            default: return .notFound
            }
        }
        defer { http.stop() }
        let kayo = try airing(request, "kayo2")
        _ = await browse.record(RecordPlan.forAiring(request, try XCTUnwrap(request.airings.firstIndex { $0.id == kayo.id })),
                                airing: kayo, before: nil, after: nil)
        XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/7/move", method: "POST").isEmpty, "never moved")
    }

    /// Codex fix check of 1.6.2: a feed known only by its position (no stable id) is never the target of a move.
    func testAFeedWithoutAStableIdIsNeverMovedTo() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page(stable: false) { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(scheduled)]")
            case ("GET", "/api/recordings"): return .json("[]")
            case ("POST", "/api/recordings/schedule"): return .json(#"{"id":7,"title":"B v C","channel_name":"Fox Footy","program_start":1,"program_end":2,"status":"scheduled","alreadyScheduled":true}"#)
            default: return .notFound
            }
        }
        defer { http.stop() }
        let kayo = try airing(request, "kayo2")
        _ = await browse.record(RecordPlan.forAiring(request, try XCTUnwrap(request.airings.firstIndex { $0.id == kayo.id })),
                                airing: kayo, before: nil, after: nil)
        XCTAssertTrue(http.requests(path: "/api/recordings/scheduled/7/move", method: "POST").isEmpty, "never moved")
    }

    /// Codex fix check of 1.6.2: two qualities of a channel share a name; the row's feed identity tells them apart, so the
    /// other quality is a move, not "already there".
    func testTheOtherQualityOfTheSameNameIsAMove() throws {
        let hd = SportEventChannel(sourceId: 1, rawID: "fox", stableId: "fx", name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000))
        let uhd = SportEventChannel(sourceId: 1, rawID: "fox4k", stableId: "fx4k", name: "Fox Footy", startTime: Double(start), endTime: Double(start + 7_200_000))
        let event = SportEvent(id: "e", title: "B v C", league: "AFL", startTime: Double(start), endTime: Double(start + 7_200_000), channels: [hd, uhd])
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture", accountID: 1), accountID: 1)
        let request = try XCTUnwrap(browse.recordRequest(event: event, card: "espn:afl:B"))
        let live = try JSONDecoder().decode(ScheduledRecording.self, from: Data(
            #"{"id":7,"title":"B v C","channel_name":"Fox Footy","source_id":1,"channel_stable_id":"fx","program_start":\#(start),"program_end":\#(start + 7_200_000),"status":"scheduled","gameId":"espn:afl:B"}"#.utf8))
        let other = try XCTUnwrap(request.airings.first { $0.channel.rawID == "fox4k" })
        let same = try XCTUnwrap(request.airings.first { $0.channel.rawID == "fox" })
        XCTAssertEqual(RecordPlan.move(request, to: other, schedules: [live]), .move(live))
        XCTAssertNil(RecordPlan.move(request, to: same, schedules: [live]))
    }

    /// 1.15.0 (Codex R2 high): a session pressed in the Upcoming sessions panel records that session alone: a booking of
    /// the game found at the press on another feed (made on another device since the page was read) is kept, never moved.
    func testASessionPressKeepsABookingOnAnotherFeed() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(scheduled)]")
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let made = await browse.record(request, airing: try airing(request, "kayo2"), before: nil, after: nil, keepsBooking: true)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, "Already set to record on Fox Footy.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made")
    }

    /// maroge1990/PigTV#407: the booking appears only in the press-time read (made on another device after the page was
    /// read): still kept, never moved nor doubled.
    func testASessionPressKeepsABookingFirstSeenAtThePress() async throws {
        let scheduled = row(status: "scheduled")
        nonisolated(unsafe) var listed = "[]"
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json(listed)
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        XCTAssertTrue((request.airingSchedules ?? [:]).isEmpty, "the page was read with nothing booked")
        listed = "[\(scheduled)]"
        let made = await browse.record(request, airing: try airing(request, "kayo2"), before: nil, after: nil, keepsBooking: true)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, "Already set to record on Fox Footy.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made")
    }

    /// #407: with the server's move feature off, a session press still keeps the booking (it never falls through to
    /// making a second recording of the game).
    func testASessionPressKeepsABookingWithoutTheMoveFeature() async throws {
        let scheduled = row(status: "scheduled")
        let (browse, request, http) = try await page(moves: false) { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(scheduled)]")
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let made = await browse.record(request, airing: try airing(request, "kayo2"), before: nil, after: nil, keepsBooking: true)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, "Already set to record on Fox Footy.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made")
    }

    /// #407: the booking is already recording on the other feed: the press says so and sends nothing.
    func testASessionPressOnAGameRecordingElsewhereSaysAlreadyRecording() async throws {
        let recording = row(status: "recording")
        let (browse, request, http) = try await page { request in
            switch (request.method, request.path) {
            case ("GET", "/api/recordings/scheduled"): return .json("[\(recording)]")
            case ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let made = await browse.record(request, airing: try airing(request, "kayo2"), before: nil, after: nil, keepsBooking: true)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, "Already recording on Fox Footy.")
        XCTAssertTrue(http.requests.allSatisfy { $0.method == "GET" }, "nothing is moved or made")
    }
}
