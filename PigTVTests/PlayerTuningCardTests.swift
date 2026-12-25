import XCTest
@testable import PigBase
@testable import PigKit
@testable import PlayerCore
@testable import SportCore

// #349: one tuning card from the resolve until the first picture, whether or not the item is installed underneath yet.
// Before, PlayerScreen drew "Tuning…" in two places (the resolving state, and an overlay over the installed player) and
// the card was rebuilt when `ready` flipped (PlayerSlowStartUITests sees it; PlayerScreenLayers does not exist on 319).
//
// 1.12.0 (item 4, T17; SPEC-1.12.0 tuning-screen TC1-TC4): the card shows the game, not the channel. A play from Sport
// whose game is in the cached Sport answer draws the game (competition, teams, the live state, the channel as the grey
// line); every other play, and a sport play whose game is not cached, draws the programme. Neither says "Next". Apple TV
// has no Close player under the card. Before, the card always drew the channel's logo, the programme and "Next: … at …"
// (`TuningCardContent` does not exist on 1.11). The source checks (no "Next" row, the call sites, TV sizes) are in
// BrandRulesTests (`testTheTuningCardShowsTheGameAndNoNextOrCloseOnTheTelevision`).
final class PlayerTuningCardTests: XCTestCase {
    func testOneTuningCardFromTheResolveToTheFirstPicture() {
        XCTAssertTrue(PlayerScreenLayers.showsTuningCard(ready: false, hasPlayed: false, reconnecting: false), "resolving")
        XCTAssertTrue(PlayerScreenLayers.showsTuningCard(ready: true, hasPlayed: false, reconnecting: false), "installed, no picture yet")
        XCTAssertFalse(PlayerScreenLayers.showsTuningCard(ready: true, hasPlayed: true, reconnecting: false), "the picture shows")
    }

    /// PigTV #616: the player's view, which owns Picture in Picture, went with every reconnect.
    func testOnTouchThePlayerStaysUnderTheReconnectingCard() {
        for ready in [false, true] {
            XCTAssertTrue(PlayerScreenLayers.showsTuningCard(ready: ready, hasPlayed: true, reconnecting: true))
            XCTAssertTrue(PlayerScreenLayers.showsPlayer(ready: ready, reconnecting: true, touch: true))
            XCTAssertFalse(PlayerScreenLayers.showsPlayer(ready: ready, reconnecting: true, touch: false), "the Apple TV's")
            for touch in [false, true] {
                XCTAssertEqual(PlayerScreenLayers.showsPlayer(ready: ready, reconnecting: false, touch: touch), ready)
            }
        }
    }

    // MARK: T17 fixtures

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let nowMS = now.timeIntervalSince1970 * 1000
    private static let gameID = "fixture:epl-ars-che"

    private static func game(_ id: String = gameID, league: String = "EPL", title: String = "Arsenal v Chelsea",
                             status: String = "live", competitors: [[String: Any]]? = nil, scores: [String]? = ["2", "1"],
                             progress: [String: Any] = ["clock": "52'", "period": 2], extra: [String: Any] = [:]) -> [String: Any] {
        var game: [String: Any] = [
            "id": id, "league": league, "title": title, "start": nowMS - 3_600_000, "status": status,
            "freshness": "fresh", "progress": progress, "availability": "matched", "broadcastStatus": "on-tv",
            "channels": [["sourceId": 1, "id": "pos_3", "name": "Optus Sport 1"]], "events": [], "canWatch": true,
            "competitors": competitors ?? [["id": "1", "name": "Arsenal", "logo": "/api/logo/ars"],
                                           ["id": "2", "name": "Chelsea"]],
            "stage": "Round 8",
        ]
        if let scores { game["scores"] = scores }
        for (key, value) in extra { game[key] = value }
        return game
    }

    private static func front(_ games: [[String: Any]], spoilerFree: Bool = false) throws -> SportFront {
        let json: [String: Any] = ["now": nowMS, "spoilerFree": spoilerFree, "scores": "fresh",
                                   "sports": [["league": "EPL", "live": 1, "line": "live"]], "follows": [], "rails": [],
                                   "games": games]
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private static let programme = GuideProgramme(title: "Hard Quiz", description: nil, startTime: nowMS - 600_000,
                                                  endTime: nowMS + 1_200_000, subtitle: "Episode title", episode: "S10 E4",
                                                  image: "/api/logo/hardquiz")

    private func sport(_ content: TuningCardContent, file: StaticString = #filePath, line: UInt = #line) throws -> TuningSport {
        guard case .sport(let sport) = content else {
            XCTFail("expected the sport content, got \(content)", file: file, line: line)
            throw XCTSkip("not the sport content")
        }
        return sport
    }

    // MARK: TC2/TC3: which content

    func testAPlayFromSportWithItsGameCachedShowsTheGame() throws {
        let front = try Self.front([Self.game()])
        let content = TuningCardContent.make(sportEventID: Self.gameID, front: front, hidesScores: false,
                                             labels: ["EPL": "Premier League"], channel: "Optus Sport 1",
                                             programme: Self.programme)
        let sport = try sport(content)
        XCTAssertEqual(sport.competition, "Premier League \u{00B7} Round 8")
        XCTAssertEqual(sport.badge, "EPL", "the Sport home's competition badge")
        XCTAssertEqual(sport.sides?.map(\.name), ["Arsenal", "Chelsea"])
        XCTAssertEqual(sport.sides?.first?.logo, "/api/logo/ars")
        XCTAssertEqual(sport.timing, "2nd half 52'")
        XCTAssertTrue(sport.live, "red, with the dot")
        XCTAssertEqual(sport.channel, "Optus Sport 1", "the channel is the grey line")
        XCTAssertFalse(content.lines.contains("Hard Quiz"), "no programme title on the sport content")
    }

    func testAPlayFromSportWhoseGameIsNotCachedShowsTheProgramme() throws {
        for front in [nil, try Self.front([Self.game("another")])] {
            let content = TuningCardContent.make(sportEventID: Self.gameID, front: front, hidesScores: false,
                                                 channel: "ABC TV", programme: Self.programme)
            guard case .programme(let programme) = content else { return XCTFail("never a half-empty sport card: \(content)") }
            XCTAssertEqual(programme.title, "Hard Quiz")
        }
    }

    func testEveryOtherPlayShowsTheProgrammeLinedUpWithTheGame() throws {
        let front = try Self.front([Self.game()])
        let content = TuningCardContent.make(sportEventID: nil, front: front, hidesScores: false, channel: "ABC TV",
                                             programme: Self.programme)
        guard case .programme(let programme) = content else { return XCTFail("a Guide play: \(content)") }
        XCTAssertEqual(programme.channel, "ABC TV")
        XCTAssertEqual(programme.title, "Hard Quiz")
        XCTAssertEqual(programme.image, "/api/logo/hardquiz")
        XCTAssertEqual(programme.start, Self.programme.start)
        XCTAssertEqual(programme.end, Self.programme.end)
        XCTAssertEqual(programme.episode, "S10 E4 \u{00B7} Episode title", "the grey line")
        XCTAssertEqual(content.lines.first, "ABC TV")
    }

    func testNoProgrammeInformationHasNoTimingRow() {
        let content = TuningCardContent.make(sportEventID: nil, front: nil, hidesScores: false, channel: "ABC TV", programme: nil)
        guard case .programme(let programme) = content else { return XCTFail("\(content)") }
        XCTAssertEqual(programme.title, "No programme information")
        XCTAssertNil(programme.start)
        XCTAssertNil(programme.episode)
        XCTAssertEqual(content.lines, ["ABC TV", "No programme information"])
    }

    func testNoRowSaysNextOnEitherContent() throws {
        let front = try Self.front([Self.game()])
        for content in [
            TuningCardContent.make(sportEventID: Self.gameID, front: front, hidesScores: false, channel: "ABC TV",
                                   programme: Self.programme),
            TuningCardContent.make(sportEventID: nil, front: front, hidesScores: false, channel: "ABC TV", programme: Self.programme),
            TuningCardContent.make(sportEventID: nil, front: nil, hidesScores: false, channel: "ABC TV", programme: nil),
        ] {
            XCTAssertFalse(content.lines.isEmpty)
            XCTAssertFalse(content.lines.contains { $0.localizedCaseInsensitiveContains("next") }, "\(content.lines)")
        }
    }

    // MARK: TC2: timing and score

    func testHalfTimeSaysHalf() throws {
        let front = try Self.front([Self.game(status: "break", progress: ["clock": "45'", "period": 1],
                                              extra: ["breakLabel": "Half"])])
        let sport = try sport(TuningCardContent.make(sportEventID: Self.gameID, front: front, hidesScores: false,
                                                     channel: "Optus Sport 1", programme: nil))
        XCTAssertEqual(sport.timing, "Half", "never the clock it stopped on")
        XCTAssertTrue(sport.live)
    }

    /// Codex R1 #12: the red dot follows the game's state. On air before play (#203) has it; a cached game that is only
    /// scheduled, or has finished, has none. (`live: !isOnAir` had it the other way round for both.)
    func testTheDotIsForPlayBreaksAndPreGameCoverageOnly() throws {
        func live(_ status: String, onAir: Bool? = nil) throws -> Bool {
            let game = Self.game(status: status, progress: [:], extra: onAir.map { ["onAir": $0] } ?? [:])
            return try sport(TuningCardContent.make(sportEventID: Self.gameID, front: try Self.front([game]),
                                                    hidesScores: false, channel: "Optus Sport 1", programme: nil)).live
        }
        XCTAssertTrue(try live("live"), "in play")
        XCTAssertTrue(try live("break"), "at a break")
        XCTAssertTrue(try live("scheduled", onAir: true), "on air before play: the dot")
        XCTAssertFalse(try live("scheduled"), "scheduled, not on air yet: no dot")
        XCTAssertFalse(try live("scheduled", onAir: false), "scheduled, not on air yet: no dot")
        XCTAssertFalse(try live("finished"), "finished: no dot")
        XCTAssertFalse(try live("finished", onAir: true), "finished (still on the channel): no dot")
        XCTAssertFalse(try live("postponed"))
    }

    func testTheScoreShowsOnlyWhenTheLiveGamesRowsWouldShowIt() throws {
        let shown = try sport(TuningCardContent.make(sportEventID: Self.gameID, front: try Self.front([Self.game()]),
                                                     hidesScores: false, channel: "Optus Sport 1", programme: nil))
        XCTAssertEqual(shown.score, "2 – 1")
        // Scores off in Settings (the screen's decision, `SportSpoilers.hidden`): "v", never the score.
        let off = TuningCardContent.make(sportEventID: Self.gameID, front: try Self.front([Self.game()]), hidesScores: true,
                                         channel: "Optus Sport 1", programme: nil)
        XCTAssertNil(try sport(off).score)
        XCTAssertEqual(off.lines, ["EPL \u{00B7} Round 8", "Arsenal", TuningCardContent.versus, "Chelsea", "2nd half 52'", "Optus Sport 1"])
        // The answer's own spoiler-free switch, and a game being recorded (D-66), hide it too.
        let answer = try sport(TuningCardContent.make(sportEventID: Self.gameID, front: try Self.front([Self.game()], spoilerFree: true),
                                                      hidesScores: false, channel: "Optus Sport 1", programme: nil))
        XCTAssertNil(answer.score)
        let recording = try sport(TuningCardContent.make(
            sportEventID: Self.gameID,
            front: try Self.front([Self.game(extra: ["recording": ["scheduleId": 4, "status": "recording"]])]),
            hidesScores: false, channel: "Optus Sport 1", programme: nil))
        XCTAssertNil(recording.score)
    }

    func testAnEventWithoutTwoTeamsShowsItsNameAndSession() throws {
        let race = Self.game(league: "F1", title: "Abu Dhabi Grand Prix", competitors: [], scores: nil, progress: [:],
                             extra: ["session": "Race"])
        let sport = try sport(TuningCardContent.make(sportEventID: Self.gameID, front: try Self.front([race]),
                                                     hidesScores: false, channel: "Fox Sports 506", programme: nil))
        XCTAssertNil(sport.sides)
        XCTAssertEqual(sport.event, "Abu Dhabi Grand Prix")
        XCTAssertEqual(sport.session, "Race")
    }

    // MARK: TC4

    func testAppleTVHasNoClosePlayerUnderTheCard() {
        XCTAssertFalse(TuningCardContent.showsClose(tv: true), "Menu/Back closes the player on Apple TV")
        XCTAssertTrue(TuningCardContent.showsClose(tv: false), "touch has no Menu button")
        #if os(tvOS)
        XCTAssertFalse(TuningCardContent.showsClose)
        #else
        XCTAssertTrue(TuningCardContent.showsClose)
        #endif
    }
}
