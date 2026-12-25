import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore

/// maroge1990/PigTV#621: from a game's listed start until ESPN says play has begun (its status still `scheduled`, or
/// `unknown` while ESPN goes unread), the game was in neither Live now nor Coming up, nor in the player's Live games:
/// it left the Sport home at its start. It is now always in exactly one: Live now while a channel airs it, worded "On
/// air" with no score, else Coming up.
@MainActor
final class SportStartGapTests: XCTestCase {
    private static let id = "espn:football/nfl:401"
    private static let minute: Double = 60_000

    /// The 0381 answer with one game, `started` minutes ago (negative: to come), on a channel airing it unless `channel`
    /// is false.
    private func front(_ status: String, started minutes: Double, channel: Bool = true,
                       change: (inout [String: Any]) -> Void = { _ in },
                       answer: (inout [String: Any]) -> Void = { _ in }) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        let now = try XCTUnwrap(json["now"] as? Double)
        var game = try XCTUnwrap((json["games"] as? [[String: Any]])?.first { $0["id"] as? String == Self.id })
        let start = now - minutes * Self.minute
        game["status"] = status
        game["start"] = start
        game["freshness"] = status == "unknown" ? "stale" : "fresh"
        game["channels"] = channel
            ? [["sourceId": 1, "id": "pos_1", "name": "ESPN HD", "start": start - 30 * Self.minute, "end": start + 200 * Self.minute]]
            : []
        change(&game)
        json["games"] = [game]
        answer(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Where the home has the game: (Live now, Coming up).
    private func home(_ front: SportFront) -> [Int] {
        [SportHomeRules.live(front).count, SportHomeRules.comingUp(front).count]
    }

    func testAStartedGameOnAChannelIsInLiveNow() throws {
        for status in ["scheduled", "unknown"] {
            for minutes in [0.0, 1, 9, 60] {
                XCTAssertEqual(home(try front(status, started: minutes)), [1, 0], "\(status), \(minutes) min after the start")
            }
        }
        XCTAssertEqual(home(try front("scheduled", started: -1)), [0, 1], "control: a minute before")
        XCTAssertEqual(home(try front("live", started: 9)), [1, 0], "control: under way")
        XCTAssertEqual(home(try front("finished", started: 180)), [0, 0], "control: over")
    }

    func testAStartedGameWithNoChannelAiringItStaysInComingUp() throws {
        for status in ["scheduled", "unknown"] {
            XCTAssertEqual(home(try front(status, started: 9, channel: false)), [0, 1], "\(status), no channel")
            let over = try front(status, started: 9, change: {
                guard var channels = $0["channels"] as? [[String: Any]], let start = $0["start"] as? Double else { return }
                channels[0]["end"] = start + Self.minute
                $0["channels"] = channels
            })
            XCTAssertEqual(home(over), [0, 1], "\(status), its broadcast has ended")
        }
        // The flag that it was on air before play says nothing of a channel after the start.
        XCTAssertEqual(home(try front("scheduled", started: 9, channel: false, change: { $0["onAir"] = true })), [0, 1], "flagged")
    }

    /// PigTV#652: pressed, a started game no channel lists says so; one to come, on a channel or over does not.
    func testAStartedGameWithNoChannelHasWordsForItsPress() throws {
        func says(_ front: SportFront) throws -> Bool {
            SportCardRules.startedUnlisted(try XCTUnwrap(front.games.first), now: SportFrontText.date(front.now))
        }
        XCTAssertTrue(try says(front("scheduled", started: 9, channel: false)))
        XCTAssertTrue(try says(front("scheduled", started: 9, change: {
            $0["channels"] = [["sourceId": 1, "id": "pos_1", "name": "ESPN HD", "start": 1_000, "end": 2_000]]
        })), "its broadcast has ended")
        XCTAssertFalse(try says(front("scheduled", started: -9, channel: false)), "Record when it's listed")
        XCTAssertFalse(try says(front("scheduled", started: 9)), "Watch")
        XCTAssertFalse(try says(front("finished", started: 200, channel: false)), "its recording")
    }

    /// PigTV#623: a game to come that has a recording already is never offered Record when it's listed, though the guide no
    /// longer lists a channel for it.
    func testABookedGameWithNoChannelIsNotOfferedAgain() throws {
        let front = try front("scheduled", started: -9, channel: false), now = SportFrontText.date(front.now)
        var game = try XCTUnwrap(front.games.first)
        game.recording = nil
        XCTAssertEqual(SportFutureRecord.offer(game, now: now), .record)
        game.recording = SportsGame.RecordingMark(scheduleId: 9, status: "scheduled")
        XCTAssertNil(SportFutureRecord.offer(game, now: now))
    }

    /// PigTV#652: with ESPN out, a game from hours ago does not lead Coming up; one just started still does.
    func testAnOverdueGameGoesAfterThoseToCome() throws {
        func order(_ minutes: Double) throws -> [String] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
            let now = try XCTUnwrap(json["now"] as? Double)
            var old = try XCTUnwrap((json["games"] as? [[String: Any]])?.first { $0["id"] as? String == Self.id })
            old["status"] = "unknown"; old["channels"] = [[String: Any]](); old["start"] = now - minutes * Self.minute
            var next = old
            next["id"] = "next"; next["status"] = "scheduled"; next["start"] = now + 60 * Self.minute
            json["games"] = [old, next]
            let front = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
            var topUp = SportHomeTopUp()
            var later = try XCTUnwrap(front.games.last)
            later = SportsGame(id: "later", league: later.league, title: later.title, start: now + 24 * 60 * Self.minute, end: nil,
                               session: nil, circuit: nil, format: nil, competitors: later.competitors, status: "scheduled",
                               freshness: "unavailable", progress: later.progress, scores: nil, situation: nil, breakLabel: nil,
                               availability: "unmatched", broadcastStatus: "unavailable", channels: [], events: [], canWatch: false,
                               dataSource: nil)
            topUp.hear(.page(SportUpcomingPage(items: [SportUpcomingItem(game: later, source: .schedule)])), follows: front.follows, now: Date())
            return topUp.comingUp(near: SportHomeRules.comingUp(front), front: front).map(\.id)
        }
        XCTAssertEqual(try order(9), [Self.id, "next", "later"])
        XCTAssertEqual(try order(300), ["next", "later", Self.id])
    }

    /// A card the server made from the guide alone is a programme's title, not a fixture: in neither, as before.
    func testAStartedGuideCardIsNotAFixture() throws {
        let f = try front("unknown", started: 9, change: { $0["dataSource"] = "guide" })
        XCTAssertEqual(home(f), [0, 0])
        XCTAssertEqual(PlayerGames.list(f, hidden: false, now: SportFrontText.date(f.now)).count, 0)
    }

    /// "On air", never "Live", no start time that has gone, and no score.
    func testItsCardClaimsNoPlay() throws {
        for scores in ["fresh", "unavailable"] {
            for status in ["scheduled", "unknown"] {
                let f = try front(status, started: 9, answer: { $0["scores"] = scores })
                let game = try XCTUnwrap(f.games.first)
                let now = SportFrontText.date(f.now)
                XCTAssertEqual(SportHomeRules.liveStatus(game, in: f, hidden: false, now: now), "On air", "\(status), \(scores)")
                XCTAssertNil(SportHomeRules.scores(game, in: f, hidden: false), "\(status), \(scores)")
            }
        }
        // Coverage flagged on air before play, its start now past: no "starts 3:10 pm".
        let flagged = try front("scheduled", started: 2, change: { $0["onAir"] = true })
        XCTAssertEqual(SportFrontText.cardClock(try XCTUnwrap(flagged.games.first), in: flagged, hidden: false), "On air")
        let noScores = try front("scheduled", started: 2, change: { $0["onAir"] = true }, answer: { $0["scores"] = "unavailable" })
        XCTAssertEqual(SportHomeRules.liveStatus(try XCTUnwrap(noScores.games.first), in: noScores, hidden: false,
                                                 now: SportFrontText.date(noScores.now)), "On air", "never Live")
        let before = try front("scheduled", started: -20, change: { $0["onAir"] = true }, answer: { $0["scores"] = "unavailable" })
        XCTAssertTrue(SportHomeRules.liveStatus(try XCTUnwrap(before.games.first), in: before, hidden: false,
                                                now: SportFrontText.date(before.now)).hasPrefix("On air · starts"), "nor before play")
    }

    func testThePlayersLiveGamesListItWithoutCountingItLive() throws {
        for status in ["scheduled", "unknown"] {
            let f = try front(status, started: 9)
            let rows = PlayerGames.list(f, hidden: false, now: SportFrontText.date(f.now))
            XCTAssertEqual(rows.map(\.id), [Self.id], status)
            XCTAssertEqual(rows.first?.clock, "On air", status)
            XCTAssertEqual(PlayerGames.liveCount(rows), 0, "\(status): on air, not known to be under way")
            XCTAssertEqual(rows.first?.sides?.compactMap(\.score) ?? [], [], status)
        }
        let off = try front("scheduled", started: 9, channel: false)
        XCTAssertEqual(PlayerGames.list(off, hidden: false, now: SportFrontText.date(off.now)).count, 0, "nothing to play it on")
    }

    /// A game to come in the answer is never spoken as live because the clock has since passed its start.
    func testARowOfComingUpIsNotLiveWhenOnlyTheClockHasMoved() throws {
        let f = try front("scheduled", started: -1)
        let rows = SportScheduleRules.rows(.all, cards: SportHomeRules.comingUp(f),
                                           context: .init(now: SportFrontText.date(f.now + 2 * Self.minute)), mark: { _ in nil })
        XCTAssertEqual(rows.map(\.live), [false])
    }

    /// All coming up (the server's pages) divides the games as the home does.
    func testAllComingUpHasTheSameGames() throws {
        func rows(_ front: SportFront, paged: Bool = true) -> Int {
            SportScheduleRules.rows(.all, upcoming: paged ? front.games.map { SportUpcomingItem(game: $0, source: .scoreboard) } : [],
                                    frontGames: front.games, asOf: front.now,
                                    context: .init(now: SportFrontText.date(front.now)), mark: { _ in nil }).count
        }
        for status in ["scheduled", "unknown"] {
            XCTAssertEqual(rows(try front(status, started: 9)), 0, "\(status): in Live now")
            XCTAssertEqual(rows(try front(status, started: 9, channel: false)), 1, "\(status): not on a channel")
            // The server's pages begin at now, so they do not have it.
            XCTAssertEqual(rows(try front(status, started: 9, channel: false), paged: false), 1, "\(status): only on the front page")
            XCTAssertEqual(rows(try front(status, started: 9), paged: false), 0, "\(status): only on the front page, in Live now")
        }
        XCTAssertEqual(rows(try front("scheduled", started: -9)), 1, "control: to come")
    }
}
