import XCTest
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import SettingsUI
@testable import SportCore

/// #617: Record in the player sent "no minutes after" and no game, so the recording stopped at the listed end while the
/// race or the match went on. It is sent as every other Record is: no minutes of its own (the server's start-early and
/// finish-late apply) and the id of the game on air on the channel, so the recording ends with the game.
@MainActor
final class PlayerRecordTests: XCTestCase {
    private static let hour = 3_600_000.0
    private static let now = Date().timeIntervalSince1970 * 1000
    private static let programme = GuideProgramme(title: "Formula 1", description: nil, startTime: now - hour, endTime: now + hour)

    private static func row(stableId: String? = nil) -> GuideChannel {
        GuideChannel(rawID: "11", sourceId: 1, name: "Fox Sports 506", logo: nil, category: nil, programmes: [programme], stableId: stableId)
    }

    /// A game of the Sport front on the playing channel, its guide slot from an hour ago to an hour from now.
    private static func game(_ id: String, status: String = "live", onAir: Bool? = nil, on rawID: String = "11", start: Double = -1,
                             end: Double = 1, guideEnd: Double? = nil, event: String? = nil, stableId: String? = nil) -> [String: Any] {
        var feed: [String: Any] = ["sourceId": 1, "id": rawID, "name": "Fox Sports 506", "start": now + start * hour, "end": now + end * hour]
        if let guideEnd { feed["guideEnd"] = now + guideEnd * hour }
        if let stableId { feed["stableId"] = stableId }
        var game: [String: Any] = ["id": id, "league": "F1", "title": "Mexico City GP", "start": now - hour, "status": status,
                                   "freshness": "fresh", "progress": [:] as [String: Any], "availability": "matched", "broadcastStatus": "on-tv", "channels": [feed],
                                   "events": event.map { [["id": $0, "start": now + start * hour, "end": now + end * hour] as [String: Any]] } ?? [],
                                   "canWatch": true, "competitors": [] as [Any]]
        if let onAir { game["onAir"] = onAir }
        return game
    }

    private static func answer(_ games: [[String: Any]]) throws -> Data {
        let json: [String: Any] = ["now": now, "spoilerFree": false, "scores": "fresh", "sports": [], "follows": [], "rails": [], "games": games]
        return try JSONSerialization.data(withJSONObject: json)
    }

    private static func front(_ games: [[String: Any]]) throws -> SportFront {
        let front = try JSONDecoder().decode(SportFront.self, from: answer(games))
        XCTAssertEqual(front.games.count, games.count, "a sample game the app cannot read would prove nothing")
        return front
    }

    /// What pressing Record in the player sends to the server. `front`: the Sport front the server has at the press (nil: it
    /// fails), `slow` seconds late; `before`: the one the app read earlier, or (`crossing`) is still reading at the press.
    private func sent(front: [[String: Any]]?, before: [[String: Any]]? = nil, crossing: Bool = false, slow: TimeInterval = 0,
                      eventID: String? = nil, guide: [GuideChannel]? = nil, playing: GuideChannel? = nil) async throws -> [String: Any] {
        let made = #"{"id":9,"title":"Formula 1","channel_name":"Fox Sports 506","program_start":1,"program_end":2,"status":"scheduled"}"#
        let now = Locked<String?>(nil), delay = Locked<TimeInterval>(0)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/schedule"): return .json(made, status: 201)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"): return .json("[]")
            case ("GET", "/api/sports/front"):
                var answer = now.value.map { LocalHTTPServer.Response.json($0) } ?? .json(#"{"error":"down"}"#, status: 500)
                answer.delay = delay.value
                return answer
            default: return .notFound
            }
        }
        defer { http.stop() }
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"sportFront":true}}"#.utf8))
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", info: info, accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        browse.guide = guide ?? [Self.row()]
        if let before {
            now.value = String(decoding: try Self.answer(before), as: UTF8.self)
            delay.value = crossing ? 1 : 0
            let load = Task { await browse.sportFront.load() }
            if crossing {
                for _ in 0..<200 where http.requests(path: "/api/sports/front").isEmpty { try await Task.sleep(for: .milliseconds(10)) }
                XCTAssertEqual(http.requests(path: "/api/sports/front").count, 1, "asked for before the press")
            } else {
                await load.value
                XCTAssertNotNil(browse.sportFront.front)
            }
        }
        delay.value = slow
        _ = try Self.front((front ?? []) + (before ?? []))
        now.value = try front.map { String(decoding: try Self.answer($0), as: UTF8.self) }
        let row = playing ?? Self.row()
        let playback = PlaybackModel(channel: browse.asChannel(row), client: client, programmes: row.programmes)
        let notice = await PlayerCommands.recordNow(playback: playback, browse: browse, eventID: eventID)
        XCTAssertNil(notice, "#682: a plain success says nothing")
        let request = try XCTUnwrap(http.requests(path: "/api/recordings/schedule").first)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    func testAProgrammeTakesTheServersMinutes() async throws {
        let body = try await sent(front: nil)
        XCTAssertNil(body["preBufferMin"], "the server's start-early minutes, not none")
        XCTAssertNil(body["postBufferMin"], "the server's finish-late minutes, not none")
        XCTAssertNil(body["gameId"])
    }

    func testTheGamePlayedFromSportIsNamed() async throws {
        let body = try await sent(front: [Self.game("espn:f1:1", event: "ev1")], eventID: "ev1")
        XCTAssertEqual(body["gameId"] as? String, "espn:f1:1", "the game's id, as its card sends, not the event's")
        XCTAssertNil(body["postBufferMin"])
    }

    func testAGameWatchedFromTheGuideIsNamedToo() async throws {
        let body = try await sent(front: [Self.game("espn:f1:1")])
        XCTAssertEqual(body["gameId"] as? String, "espn:f1:1")
    }

    /// Codex rounds 1 and 2 (high): a Sport answer from before a guide change must not name the game another programme has
    /// replaced, in the same slot too: the server would answer with that game's booking and record nothing.
    func testAGameReadBeforeAGuideChangeIsNotNamed() async throws {
        let replaced = try await sent(front: [], before: [Self.game("old")], eventID: "old")
        XCTAssertNil(replaced["gameId"], "the server no longer lists it there")
        let crossed = try await sent(front: [], before: [Self.game("old")], crossing: true, eventID: "old")
        XCTAssertNil(crossed["gameId"], "asked for before the press, answered after it")
        let failed = try await sent(front: nil, before: [Self.game("old")], eventID: "old")
        XCTAssertNil(failed["gameId"], "no answer at the press: recorded as the Guide does")
        XCTAssertNil(failed["postBufferMin"])
    }

    func testASlowSportAnswerDoesNotHoldUpTheRecording() async throws {
        let pressed = Date()
        let body = try await sent(front: [Self.game("race")], slow: 8)
        XCTAssertNil(body["gameId"])
        XCTAssertLessThan(Date().timeIntervalSince(pressed), 7, "sent without waiting for it")
    }

    /// Codex round 2 (high): the playing channel moved in the playlist and another took its position.
    func testThePlayingChannelIsRecordedNotTheOneInItsOldPosition() async throws {
        let other = GuideChannel(rawID: "11", sourceId: 1, name: "Other", logo: nil, category: nil, programmes: [Self.programme], stableId: "s2")
        let moved = GuideChannel(rawID: "40", sourceId: 1, name: "Fox Sports 506", logo: nil, category: nil, programmes: [Self.programme], stableId: "s1")
        let body = try await sent(front: [Self.game("other", stableId: "s2"), Self.game("race", on: "40", stableId: "s1")],
                                  guide: [other, moved], playing: Self.row(stableId: "s1"))
        XCTAssertEqual(body["channelItemId"] as? String, "40")
        XCTAssertEqual(body["gameId"] as? String, "race")
    }

    /// Codex's fix check (high): nothing is recorded from a position or a programme that is not the playing channel's now.
    func testNothingIsRecordedWithoutThePlayingChannelsOwnRow() async throws {
        let http = try LocalHTTPServer { _ in .notFound }
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        let playing = Self.row(stableId: "s1")
        let playback = PlaybackModel(channel: browse.asChannel(playing), client: client, programmes: playing.programmes)
        let empty = GuideChannel(rawID: "40", sourceId: 1, name: "Fox Sports 506", logo: nil, category: nil, programmes: [], stableId: "s1")
        for guide in [[Self.row()], [empty]] { // its old position, now a channel without a stable id; its row, with nothing on
            browse.guide = guide
            let notice = await PlayerCommands.recordNow(playback: playback, browse: browse, eventID: nil)
            XCTAssertEqual(notice, "No programme information to record")
        }
        XCTAssertTrue(http.requests(path: "/api/recordings/schedule").isEmpty)
    }

    /// The Guide opened on today, then moved to a later day, then the channel at its first place played and Record pressed.
    /// `changed`: the guide changed before the move (its programmes' titles begin with its version), and Record waits until
    /// today has been read again. `playing`: the stable id the player's channel has, the guide's unless given ("": none).
    private func recordAfterAJump(stableId: String?, playing: String? = nil, changed: Bool = false) async throws -> (notice: String?, sent: [String: Any]?) {
        let made = #"{"id":9,"title":"P","channel_name":"Fox Sports 506","program_start":1,"program_end":2,"status":"scheduled"}"#
        let moved = Locked(false)
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/library/guide"):
                let query = URLComponents(string: "?" + (request.query ?? ""))?.queryItems ?? []
                let start = query.first { $0.name == "start" }?.value.flatMap(Double.init) ?? 0
                let programmes = (0..<24).map { hour in
                    let from = start + Double(hour) * 3_600_000
                    return #"{"title":"v\#(moved.value ? 2 : 1) \#(Int64(from))","startTime":\#(Int64(from)),"endTime":\#(Int64(from) + 3_600_000)}"#
                }
                return .json(#"{"total":1,"channels":[{"id":"11","sourceId":1,"name":"Fox Sports 506"\#(stableId.map { #","stableId":"\#($0)""# } ?? ""),"programmes":[\#(programmes.joined(separator: ","))]}]}"#)
            case ("GET", "/api/library/guide/version"): return .json(#"{"version":"\#(moved.value ? 2 : 1)"}"#)
            case ("POST", "/api/recordings/schedule"): return .json(made, status: 201)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let browse = BrowseModel(client: client, accountID: 1, guideCacheDirectory: cache)
        browse.publishesTopShelf = false
        browse.window = GuideNavigation.rounded(Date()).addingTimeInterval(-GuideNavigation.leadIn)
        await browse.loadGuide()
        moved.value = changed
        await browse.loadGuide(keepVisible: true, day: browse.window.addingTimeInterval(27 * 3600))
        XCTAssertGreaterThan(browse.window, Date())
        let row = try XCTUnwrap(browse.guide.first)
        let own = playing ?? stableId
        let channel = Channel(rawID: row.rawID, sourceId: row.sourceId, name: row.name, logo: nil, category: nil, now: nil, next: nil,
                              stableId: own == "" ? nil : own, number: nil)
        func onNow() -> GuideProgramme? { GuideNavigation.programme(in: browse.programmes(for: channel), at: Date()) }
        if changed {
            for _ in 0..<500 where onNow()?.title.hasPrefix("v2") != true { try await Task.sleep(for: .milliseconds(20)) }
        }
        let playback = PlaybackModel(channel: channel, client: client, programmes: browse.programmes(for: channel))
        let notice = await PlayerCommands.recordNow(playback: playback, browse: browse, eventID: nil)
        let request = http.requests(path: "/api/recordings/schedule").first
        return (notice, try request.map { try XCTUnwrap(JSONSerialization.jsonObject(with: $0.body) as? [String: Any]) })
    }

    /// #639: Record books what is on now, not nothing; after a change of the guide, what the new one has.
    func testRecordAfterTheGuideMovedToALaterDay() async throws {
        for changed in [false, true] {
            let pressed = try await recordAfterAJump(stableId: "s1", changed: changed)
            XCTAssertNil(pressed.notice, "#682: a plain success says nothing")
            let start = try XCTUnwrap(pressed.sent?["programStart"] as? Double)
            XCTAssertLessThanOrEqual(start, Date().timeIntervalSince1970 * 1000, "the programme on now, not the later day's")
            XCTAssertEqual((pressed.sent?["title"] as? String)?.hasPrefix(changed ? "v2" : "v1"), true)
        }
    }

    /// Codex (#639, high): without a stable id a channel is only its place in the playlist, which may be another channel's in
    /// the later day's guide: what was on at that place is never booked.
    func testNothingIsRecordedByPlaceAlone() async throws {
        // Neither has one; the player's has none and its place now belongs to a channel with one; the two differ.
        for (listed, playing) in [(nil, nil), ("s2", ""), ("s2", "s1")] as [(String?, String?)] {
            let pressed = try await recordAfterAJump(stableId: listed, playing: playing)
            XCTAssertEqual(pressed.notice, "No programme information to record")
            XCTAssertNil(pressed.sent)
        }
    }

    /// Codex (#639): the recording of the channel that took the playing one's place is not offered as its Start over.
    func testStartOverIsThePlayingChannelsOwn() throws {
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture", accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        let other = Self.row(stableId: "s2")
        browse.guide = [other]
        XCTAssertNotNil(PlayerButtonsFixture.recordNow(browse.asChannel(other), in: browse))
        XCTAssertNotNil(browse.startOverRecording(channel: browse.asChannel(other), at: Date()))
        XCTAssertNil(browse.startOverRecording(channel: browse.asChannel(Self.row(stableId: "s1")), at: Date()))
    }

    func testOnlyTheGameOfThisProgrammeIsNamed() throws {
        func named(_ games: [[String: Any]], eventID: String? = nil, stableId: String? = nil) throws -> String? {
            PlayerCommands.recordedGame(try Self.front(games), eventID: eventID, channel: Self.row(stableId: stableId), programme: Self.programme)
        }
        XCTAssertEqual(try named([Self.game("a", status: "scheduled", onAir: true)]), "a", "coverage on air before play")
        XCTAssertEqual(try named([Self.game("a", status: "scheduled")]), "a", "an answer read before the start")
        XCTAssertEqual(try named([Self.game("a", end: 2, guideEnd: 1)]), "a", "running over: by its guide end, not the rolled-on one")
        XCTAssertNil(try named([Self.game("a", start: -3, end: 1, guideEnd: -1)], eventID: "a"), "the game before it, still running over")
        var test = Self.game("a", on: "12")
        test["slots"] = Self.game("a")["channels"]
        XCTAssertEqual(try named([test]), "a", "a Test's second day, listed in the card's later airings")
        XCTAssertNil(try named([Self.game("a", status: "finished")], eventID: "a"), "over")
        XCTAssertNil(try named([Self.game("a", on: "12")], eventID: "a"), "the play has moved to a channel without it")
        XCTAssertNil(try named([Self.game("a"), Self.game("b")]), "two on one channel, neither chosen: no guess")
        XCTAssertEqual(try named([Self.game("a"), Self.game("b")], eventID: "b"), "b")
        XCTAssertNil(try named([Self.game("a", stableId: "s1")], stableId: "s2"), "a playlist position used again by another channel")
        XCTAssertEqual(try named([Self.game("a", on: "99", stableId: "s1")], stableId: "s1"), "a", "the same channel, moved in the list")
        XCTAssertNil(PlayerCommands.recordedGame(nil, eventID: "a", channel: Self.row(), programme: Self.programme), "no answer yet")
    }
}
