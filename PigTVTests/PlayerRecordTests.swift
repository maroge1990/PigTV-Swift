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
    private static let channel = Channel(rawID: "11", sourceId: 1, name: "Fox Sports 506", logo: nil, category: nil, now: nil, next: nil)

    /// A game of the Sport front on the playing channel, its guide slot from an hour ago to an hour from now.
    private static func game(_ id: String, status: String = "live", onAir: Bool? = nil, on rawID: String = "11", start: Double = -1,
                             end: Double = 1, guideEnd: Double? = nil, event: String? = nil) -> [String: Any] {
        var feed: [String: Any] = ["sourceId": 1, "id": rawID, "name": "Fox Sports 506", "start": now + start * hour, "end": now + end * hour]
        if let guideEnd { feed["guideEnd"] = now + guideEnd * hour }
        var game: [String: Any] = ["id": id, "league": "F1", "title": "Mexico City GP", "start": now - hour, "status": status,
                                   "freshness": "fresh", "availability": "matched", "broadcastStatus": "on-tv", "channels": [feed],
                                   "events": event.map { [["id": $0, "start": now + start * hour, "end": now + end * hour] as [String: Any]] } ?? [],
                                   "canWatch": true, "competitors": [] as [Any]]
        if let onAir { game["onAir"] = onAir }
        return game
    }

    private static func front(_ games: [[String: Any]]) throws -> SportFront {
        let json: [String: Any] = ["now": now, "spoilerFree": false, "scores": "fresh", "sports": [], "follows": [], "rails": [], "games": games]
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// What pressing Record in the player sends to the server.
    private func sent(front: SportFront?, eventID: String? = nil) async throws -> [String: Any] {
        let made = #"{"id":9,"title":"Formula 1","channel_name":"Fox Sports 506","program_start":1,"program_end":2,"status":"scheduled"}"#
        let http = try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("POST", "/api/recordings/schedule"): return .json(made, status: 201)
            case ("GET", "/api/recordings/scheduled"), ("GET", "/api/recordings"): return .json("[]")
            default: return .notFound
            }
        }
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let browse = BrowseModel(client: client, accountID: 1)
        let programme = GuideProgramme(title: "Formula 1", description: nil, startTime: Self.now - Self.hour, endTime: Self.now + Self.hour)
        let row = GuideChannel(rawID: "11", sourceId: 1, name: "Fox Sports 506", logo: nil, category: nil, programmes: [programme])
        browse.guide = [row]
        if let front { browse.sportFront.setFixture(front) }
        let playback = PlaybackModel(channel: browse.asChannel(row), client: client, programmes: [programme])
        let notice = await PlayerCommands.recordNow(playback: playback, browse: browse, eventID: eventID)
        XCTAssertEqual(notice, "Recording Formula 1")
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
        let body = try await sent(front: try Self.front([Self.game("espn:f1:1", event: "ev1")]), eventID: "ev1")
        XCTAssertEqual(body["gameId"] as? String, "espn:f1:1", "the game's id, as its card sends, not the event's")
        XCTAssertNil(body["postBufferMin"])
    }

    func testAGameWatchedFromTheGuideIsNamedToo() async throws {
        let body = try await sent(front: try Self.front([Self.game("espn:f1:1")]))
        XCTAssertEqual(body["gameId"] as? String, "espn:f1:1")
    }

    func testOnlyAGameOnAirOnThisChannelIsNamed() throws {
        func named(_ games: [[String: Any]], eventID: String? = nil) throws -> String? {
            PlayerCommands.recordedGame(try Self.front(games), eventID: eventID, channel: Self.channel, now: Date(timeIntervalSince1970: Self.now / 1000))
        }
        XCTAssertEqual(try named([Self.game("a", status: "scheduled", onAir: true)]), "a", "coverage on air before play")
        XCTAssertEqual(try named([Self.game("a", status: "scheduled")]), "a", "an answer read before the start, its slot on now")
        XCTAssertNil(try named([Self.game("a", status: "finished")], eventID: "a"), "over")
        XCTAssertNil(try named([Self.game("a", on: "12")], eventID: "a"), "the play has moved to a channel without it")
        XCTAssertNil(try named([Self.game("a", start: 0.5)]), "not on air here yet")
        XCTAssertNil(try named([Self.game("a", end: 0.5, guideEnd: -0.1)], eventID: "a"), "past its guide slot: the programme on now is another")
        XCTAssertNil(try named([Self.game("a"), Self.game("b")]), "two on one channel, neither named: no guess")
        XCTAssertEqual(try named([Self.game("a"), Self.game("b")], eventID: "b"), "b")
        XCTAssertNil(PlayerCommands.recordedGame(nil, eventID: "a", channel: Self.channel), "no answer yet")
    }
}
