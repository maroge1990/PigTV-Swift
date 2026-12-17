import XCTest
@testable import PigTV

// maroge1990/PigTV#203 (D-42 point 5, Mark 1 Nov): while a game's coverage is on air and play starts within about 30
// minutes, it reads "On air · starts 3:10 pm" with the live dot and Watch, for every sport. The server marks it
// `onAir: true` (C-O/C-R cards and C-P sessions since 0423; `status` stays `scheduled`). Before the fix the Apple client
// never decoded `onAir`: such a game read "Upcoming"/"Next" with its start time and no live dot (these tests fail to
// compile on the old code: `isOnAir`, `onAirLine` and `showsLive` did not exist).
@MainActor
final class SportOnAirTests: XCTestCase {
    static let chiefs = "espn:football/nfl:406" // scheduled, two-sided, on ESPN HD
    static let race = "espn:racing/f1:1" // scheduled F1 session "Race"; the follow Oscar Piastri's game

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// The 0381 front answer with `onAir` set (or a raw value) on the games named.
    private func front(onAir value: Any? = true, games ids: [String] = [chiefs, race],
                       change: (inout [String: Any]) -> Void = { _ in }) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        var games = json["games"] as? [[String: Any]] ?? []
        for index in games.indices where ids.contains(games[index]["id"] as? String ?? "") {
            if let value { games[index]["onAir"] = value }
        }
        json["games"] = games
        change(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func time(_ ms: Double) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        return SportFrontText.when(date, now: date, calendar: Self.utc)
    }

    // MARK: Decode

    func testOnAirDecodesAndIsFalseWhenAbsentOrMalformed() throws {
        XCTAssertTrue(try XCTUnwrap(front().game(Self.chiefs)).isOnAir)
        XCTAssertFalse(try XCTUnwrap(front(onAir: nil).game(Self.chiefs)).isOnAir, "an older server: absent")
        XCTAssertFalse(try XCTUnwrap(front(onAir: false).game(Self.chiefs)).isOnAir)
        let malformed = try front(onAir: "yes")
        XCTAssertEqual(malformed.games.count, 6, "a malformed onAir never drops the card")
        XCTAssertFalse(try XCTUnwrap(malformed.game(Self.chiefs)).isOnAir)
        // Only a scheduled game is on air: once play starts it is live (and worded as live).
        XCTAssertFalse(try XCTUnwrap(front(games: [SportFrontTests.packers]).game(SportFrontTests.packers)).isOnAir)
    }

    // MARK: The words

    func testACardReadsOnAirStartsWithTheLiveDot() throws {
        let f = try front()
        let game = try XCTUnwrap(f.game(Self.chiefs))
        let words = "On air · starts \(time(game.start))"
        XCTAssertEqual(SportFrontText.onAirLine(game, calendar: Self.utc), words)
        XCTAssertFalse(words.contains("Upcoming"))
        XCTAssertTrue(SportFrontText.showsLive(game), "the live dot")
        XCTAssertEqual(SportFrontText.cardClock(game, in: f, hidden: false), SportFrontText.onAirLine(game))
        XCTAssertEqual(SportFrontText.cardClock(game, in: f, hidden: false, startShown: true), "On air",
                       "a session card shows its start on the time line, so its bottom line is just On air (never cut short)")
        XCTAssertEqual(game.statusLabel, "On air", "never UPCOMING, never a result")
        XCTAssertEqual(SportFrontText.drawn(game, in: f, hidden: false).kicker, "On air")
        // Without onAir the same game is upcoming, no dot.
        let plain = try XCTUnwrap(front(onAir: nil).game(Self.chiefs))
        XCTAssertFalse(SportFrontText.showsLive(plain))
        XCTAssertEqual(plain.statusLabel, "Upcoming")
        XCTAssertEqual(SportFrontText.drawn(plain, in: f, hidden: false).kicker, "Next")
    }

    func testTheHeroBannerAndStripSayOnAir() throws {
        let f = try front()
        let game = try XCTUnwrap(f.game(Self.chiefs))
        let now = Date(timeIntervalSince1970: (game.start - 20 * 60_000) / 1000)
        let hero = SportFrontLayout.hero(game, in: f, hidden: false, now: now, calendar: Self.utc)
        XCTAssertTrue(hero.live, "the kicker's live dot")
        XCTAssertTrue(hero.kicker.hasPrefix("On air · "), hero.kicker)
        XCTAssertEqual(hero.liveWord, "On air")
        XCTAssertTrue(hero.line.contains("On air · starts \(time(game.start))"), hero.line)
        let strip = SportHeroStrip(hero: hero, items: [], selected: nil)
        XCTAssertTrue(strip.live)
        XCTAssertEqual(strip.liveWord, "On air")
        // A live game keeps "Live".
        let live = try XCTUnwrap(f.game(SportFrontTests.packers))
        XCTAssertEqual(SportFrontLayout.hero(live, in: f, hidden: false, now: now).liveWord, "Live")
    }

    func testAFollowWhoseSessionIsOnAirReadsOnAirInTheBannersList() throws {
        // The server marks the follow live (C-R since 0423); the row words it as on air, with the session.
        let f = try front { json in
            var follows = json["follows"] as? [[String: Any]] ?? []
            follows[0]["state"] = "live"
            json["follows"] = follows
        }
        let game = try XCTUnwrap(f.game(Self.race))
        let now = Date(timeIntervalSince1970: (game.start - 20 * 60_000) / 1000)
        let item = try XCTUnwrap(SportFrontLayout.followItems(f, now: now, calendar: Self.utc).first)
        XCTAssertEqual(item.trailing, "Race · On air · starts \(time(game.start))")
        XCTAssertTrue(item.live)
    }

    func testThePhoneCardAndRowSayOnAir() throws {
        let f = try front()
        let game = try XCTUnwrap(f.game(Self.chiefs))
        let now = Date(timeIntervalSince1970: (game.start - 20 * 60_000) / 1000)
        let row = SportPhoneLayout.row(game, in: f, hidden: false, now: now, follows: [], calendar: Self.utc)
        XCTAssertEqual(row.live, SportFrontText.onAirLine(game, calendar: Self.utc), "the row's live dot and words, in its calendar")
        let card = SportPhoneLayout.card(game, in: f, hidden: false, now: now, index: -1, id: game.id, league: "NFL",
                                         follow: nil, follows: [], calendar: Self.utc)
        XCTAssertTrue(card.live)
        XCTAssertEqual(card.kicker, "On air · NFL")
        XCTAssertTrue(card.line.hasPrefix("On air · starts \(time(game.start))"), card.line)
    }

    // MARK: #313 item 2: an on-air game counts as under way for the hero and the poll

    /// The hero shows an on-air game; the next answer's server hero is another game. Before, only a game under way was
    /// kept, so the on-air hero was replaced on the next answer.
    func testAnOnAirHeroIsKeptOnTheNextAnswer() throws {
        let f = try front()
        XCTAssertNotEqual(f.hero.gameId, Self.chiefs, "the server proposes another game")
        XCTAssertEqual(SportFrontHero.resolve(current: Self.chiefs, front: f, wentLive: [], selectedFollow: nil, pinned: nil),
                       Self.chiefs, "the on-air hero stays")
        let plain = try front(onAir: nil)
        XCTAssertEqual(SportFrontHero.resolve(current: Self.chiefs, front: plain, wentLive: [], selectedFollow: nil, pinned: nil),
                       plain.hero.gameId, "a game merely upcoming is not kept")
    }

    /// Server 1085 (Codex 1.12.1 R1): a Test at stumps the hero showed gave way to the server's pick only on a fresh load;
    /// an open Sport home kept it (a break counted as under way). Stumps no longer holds the hero; Tea still does.
    func testATestAtStumpsDoesNotHoldTheHero() throws {
        let breakAt: (String) throws -> SportFront = { label in
            try self.front(onAir: nil) { json in
                var games = json["games"] as? [[String: Any]] ?? []
                for index in games.indices where (games[index]["id"] as? String) == Self.chiefs {
                    games[index]["status"] = "break"; games[index]["breakLabel"] = label; games[index]["format"] = "test"
                }
                json["games"] = games
            }
        }
        let stumps = try breakAt("Stumps")
        XCTAssertNotEqual(stumps.hero.gameId, Self.chiefs)
        XCTAssertEqual(SportFrontHero.resolve(current: Self.chiefs, front: stumps, wentLive: [], selectedFollow: nil, pinned: nil),
                       stumps.hero.gameId, "the server's pick at stumps")
        XCTAssertEqual(SportFrontHero.resolve(current: Self.chiefs, front: stumps, wentLive: [], selectedFollow: nil, pinned: Self.chiefs),
                       Self.chiefs, "a pin still wins")
        let tea = try breakAt("Tea")
        XCTAssertEqual(SportFrontHero.resolve(current: Self.chiefs, front: tea, wentLive: [], selectedFollow: nil, pinned: nil),
                       Self.chiefs, "a break inside the day still holds")
    }

    /// A page whose only game is on air polls as a live one does.
    func testAnOnAirGameCountsAsALiveGame() throws {
        let only = try front(games: [Self.chiefs]) { json in
            json["games"] = (json["games"] as? [[String: Any]] ?? []).filter { ($0["id"] as? String) == Self.chiefs }
        }
        XCTAssertTrue(only.hasLiveGame, "on air")
        let plain = try front(onAir: nil) { json in
            json["games"] = (json["games"] as? [[String: Any]] ?? []).filter { ($0["id"] as? String) == Self.chiefs }
        }
        XCTAssertFalse(plain.hasLiveGame, "upcoming only")
    }

    /// The card's on-air words use the caller's calendar (its time zone), as the hero and the rows do; before, the
    /// device's own (`.current`).
    func testTheCardClockUsesTheCallersCalendar() throws {
        let f = try front()
        let game = try XCTUnwrap(f.game(Self.chiefs))
        var far = Calendar(identifier: .gregorian)
        far.timeZone = try XCTUnwrap(TimeZone(identifier: TimeZone.current.secondsFromGMT() == 14 * 3600 ? "Pacific/Pago_Pago" : "Pacific/Kiritimati"))
        XCTAssertNotEqual(SportFrontText.onAirLine(game, calendar: far), SportFrontText.onAirLine(game), "the zones differ")
        XCTAssertEqual(SportFrontText.cardClock(game, in: f, hidden: false, calendar: far), SportFrontText.onAirLine(game, calendar: far))
        let now = Date(timeIntervalSince1970: (game.start - 20 * 60_000) / 1000)
        XCTAssertEqual(SportPhoneLayout.row(game, in: f, hidden: false, now: now, follows: [], calendar: far).live,
                       SportFrontText.onAirLine(game, calendar: far), "the phone row passes its calendar on")
    }

    // MARK: F1 sessions (C-P)

    func testAnF1SessionOnAirIsATileWithTheLiveDotWordedOnAir() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: F1PageTextTests.fixture()) as? [String: Any])
        var weekend = try XCTUnwrap(json["weekend"] as? [String: Any])
        var sessions = try XCTUnwrap(weekend["sessions"] as? [[String: Any]])
        sessions[0]["onAir"] = true // practice 1
        sessions[1]["onAir"] = "yes" // malformed: not on air, the session still decodes
        weekend["sessions"] = sessions
        json["weekend"] = weekend
        let page = try JSONDecoder().decode(F1Page.self, from: JSONSerialization.data(withJSONObject: json))
        let w = try XCTUnwrap(page.weekend)
        XCTAssertEqual(w.sessions.map(\.onAir), [true, false, false, false, false])
        let p1 = w.sessions[0]
        let before = Date(timeIntervalSince1970: p1.startTime / 1000 - 20 * 60)
        let tile = try XCTUnwrap(SportMotorText.tiles(w, now: before, spoilerFree: false).first)
        XCTAssertEqual(tile.state, .live, "the live pill and outline")
        XCTAssertEqual(tile.liveWord, "On air")
        XCTAssertEqual(tile.line, F1PageText.onAirLine(p1))
        XCTAssertTrue(tile.line?.hasPrefix("On air · starts ") == true)
        XCTAssertEqual(F1PageText.headline(w, now: before), "Practice 1 · \(F1PageText.onAirLine(p1))")
        // Once it starts it is live as before.
        let during = Date(timeIntervalSince1970: p1.startTime / 1000 + 60)
        XCTAssertEqual(SportMotorText.tiles(w, now: during, spoilerFree: false).first?.line, "On now")
        XCTAssertEqual(SportMotorText.tiles(w, now: during, spoilerFree: false).first?.liveWord, "Live")
    }
}
