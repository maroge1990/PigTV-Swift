import XCTest
@testable import PigBase
@testable import SportCore

/// The Sport home's rules for a game (`SportFrontBannerRules`), on `sport-front-0381.json` (C-R): which games are on now and
/// soon, the short scores and times on a card, which recording a press plays, and a game asked for from the Top Shelf.
@MainActor
final class SportFrontBannersTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_793_410_062.253)

    private func front() throws -> SportFront {
        try JSONDecoder().decode(SportFront.self, from: Fixture.data("sport-front-0381.json"))
    }

    /// The fixture, changed as JSON first.
    private func front(_ change: (inout [String: Any]) -> Void) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json")) as? [String: Any])
        change(&json)
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func rowIDs(_ front: SportFront) -> [String] {
        let row = SportFrontBannerRules.tvRow(front)
        return (row.live + row.soon).map(\.id)
    }

    // MARK: A game's recording, pressed

    /// Codex round 1 (medium): Watch resolves to one recording (the one pressed, `recordingId`, when the list has it,
    /// else the game's), and its status picks the player. 1.5.0 (R3, R4): a finished one not started or watched plays
    /// from its start, never asked; one partly watched asks first (the card, at its position).
    func testWatchPlaysTheEventsRecordingInThePlayerItsStatusCallsFor() throws {
        func recording(_ id: Int, game: String?, status: String = "completed", duration: Double = 3600,
                       watchLive: Bool? = nil, position: Double? = nil, watched: Bool? = nil) throws -> Recording {
            var json: [String: Any] = ["id": id, "title": "Game", "status": status, "duration_sec": duration, "is_partial": 0]
            if let game { json["gameId"] = game }
            if let watchLive { json["watch_live"] = watchLive }
            if let position { json["position_sec"] = position }
            if let watched { json["watched"] = watched }
            return try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: json))
        }
        typealias R = SportFrontBannerRules
        let mine = try recording(31, game: "g")
        let longer = try recording(33, game: "g", duration: 7200)
        let other = try recording(32, game: "h")
        let list = [other, longer, mine]
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: 31, in: list), .finished(mine, fromBeginning: true))
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: nil, in: list), .finished(longer, fromBeginning: true),
                       "no id: the game's")
        XCTAssertEqual(R.play(.watch, gameId: "g", recordingId: 32, in: list), .finished(longer, fromBeginning: true),
                       "another game's id: the game's own")
        XCTAssertNil(R.play(.watch, gameId: "g", recordingId: nil, in: []))
        XCTAssertNil(R.play(.toggleWatched, gameId: "g", recordingId: 31, in: list), "Watched plays nothing")
        XCTAssertNil(R.play(.delete, gameId: "g", recordingId: 31, in: list), "Delete plays nothing")

        // R4: partly watched asks (Resume at 41:20 or Start again); watched plays from its start.
        let partly = try recording(36, game: "p", position: 2480)
        XCTAssertEqual(R.play(.watch, gameId: "p", recordingId: 36, in: [partly]), .ask(partly, position: 2480))
        let seen = try recording(37, game: "s", position: 3590, watched: true)
        XCTAssertEqual(R.play(.watch, gameId: "s", recordingId: 37, in: [seen]), .finished(seen, fromBeginning: true))

        // Still recording (finishing late): the recording player from its start.
        let going = try recording(34, game: "k", status: "recording", watchLive: true)
        XCTAssertEqual(R.play(.watch, gameId: "k", recordingId: 34, in: [going]), .recording(going))
        XCTAssertEqual(R.play(.watch, gameId: "k", recordingId: nil, in: [going]), .recording(going))
        // One that cannot play yet: nothing.
        let failed = try recording(35, game: "m", status: "failed")
        XCTAssertNil(R.play(.watch, gameId: "m", recordingId: 35, in: [failed]))
        // The touch apps' Resume / From start, as before 1.5.0.
        XCTAssertEqual(R.play(.resume, gameId: "p", recordingId: 36, in: [partly]), .finished(partly, fromBeginning: false))
        XCTAssertEqual(R.play(.fromStart, gameId: "p", recordingId: 36, in: [partly]), .finished(partly, fromBeginning: true))
    }

    // MARK: Live and starting soon

    /// Build 2 (D6): the Apple TV's one row: every live game of any sport, the most recent start first, then the games
    /// starting soon by start.
    func testTheTVRowPutsEveryLiveGameFirstMostRecentStartFirst() throws {
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            // the NBA game started a minute ago, the NFL game an hour ago: the NBA game first, whatever its sport
            for index in games.indices {
                if games[index]["id"] as? String == "espn:basketball/nba:1" { games[index]["start"] = now - 60_000 }
                if games[index]["id"] as? String == "espn:football/nfl:401" { games[index]["start"] = now - 3_600_000 }
            }
            json["games"] = games
        }
        let row = SportFrontBannerRules.tvRow(front)
        XCTAssertEqual(Array(row.live.map(\.id).prefix(2)), ["espn:basketball/nba:1", "espn:football/nfl:401"])
        XCTAssertEqual(row.live.map(\.start), row.live.map(\.start).sorted(by: >), "most recent start first")
        XCTAssertEqual(row.soon.map(\.start), row.soon.map(\.start).sorted(), "starting soon by start")
        XCTAssertTrue(row.live.allSatisfy(SportFrontText.showsLive))
        XCTAssertFalse(row.soon.contains(where: SportFrontText.showsLive))
        XCTAssertFalse((row.live + row.soon).contains { $0.id == "espn:football/nfl:405" }, "a result is not in the row")
    }

    /// Mark, 9 Dec 2026 (on 423): three days listed too many games; the row lists the next 12 hours.
    func testTheRowListsOnlyTheNextTwelveHours() throws {
        func moved(_ hours: Double) throws -> [String] {
            let front = try self.front { json in
                let now = json["now"] as? Double ?? 0
                var games = json["games"] as? [[String: Any]] ?? []
                for index in games.indices where games[index]["id"] as? String == "espn:racing/f1:1" {
                    games[index]["start"] = now + hours * 3_600_000
                }
                json["games"] = games
            }
            return rowIDs(front)
        }
        XCTAssertTrue(try moved(11.5).contains("espn:racing/f1:1"), "11.5 hours ahead is listed")
        XCTAssertFalse(try moved(13).contains("espn:racing/f1:1"), "13 hours ahead is not")
    }

    /// Mark, 9 Dec 2026 (on 426): the row's cricket internationals are the full members' and the followed ones.
    func testTheRowLeavesOutAssociateInternationals() throws {
        func game(_ base: [String: Any], _ id: String, _ a: String, _ b: String, followed: Bool = false,
                  league: String = "Cricket") -> [String: Any] {
            var g = base
            g["id"] = id; g["league"] = league; g["title"] = "\(a) v \(b)"; g["followed"] = followed
            g.removeValue(forKey: "scores"); g.removeValue(forKey: "situation")
            g["competitors"] = [["id": "1", "name": a, "logo": NSNull()], ["id": "2", "name": b, "logo": NSNull()]]
            return g
        }
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            let base = games[0]
            for var g in [game(base, "c1", "Canada", "Italy"), game(base, "c2", "India", "England"),
                          game(base, "c3", "Ireland", "Scotland"), game(base, "c4", "Nepal", "Australia", followed: true),
                          game(base, "c5", "India Women", "Sri Lanka Women", league: "Women's Cricket"),
                          game(base, "c6", "Jersey", "Uganda", league: "Women's Cricket")] {
                g["start"] = now - 60_000
                games.append(g)
            }
            json["games"] = games
        }
        let ids = Set(rowIDs(front))
        XCTAssertFalse(ids.contains("c1"), "associates")
        XCTAssertTrue(ids.contains("c2"), "two full members")
        XCTAssertFalse(ids.contains("c3"), "one full member is not enough")
        XCTAssertTrue(ids.contains("c4"), "followed, whoever the opponent")
        XCTAssertTrue(ids.contains("c5"), "women's full members")
        XCTAssertFalse(ids.contains("c6"))
        XCTAssertTrue(ids.contains("guide:ev-cricket"), "a guide listing without sides stays")
        XCTAssertTrue(CricketNations.fullMember("West Indies Men"))
        XCTAssertFalse(CricketNations.fullMember("India A"))
    }

    /// 1.3.1: the server's `inRow` (C-R, on every card) decides; without it (an older server) the local rule above.
    func testTheServersInRowDecides() throws {
        func game(_ base: [String: Any], _ id: String, _ a: String, _ b: String, inRow: Any?) -> [String: Any] {
            var g = base
            g["id"] = id; g["league"] = "Cricket"; g["title"] = "\(a) v \(b)"; g["followed"] = false
            g.removeValue(forKey: "scores"); g.removeValue(forKey: "situation")
            g["competitors"] = [["id": "1", "name": a, "logo": NSNull()], ["id": "2", "name": b, "logo": NSNull()]]
            if let inRow { g["inRow"] = inRow } else { g.removeValue(forKey: "inRow") }
            return g
        }
        let front = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            let base = games[0]
            for var g in [game(base, "s1", "Canada", "Italy", inRow: true), game(base, "s2", "India", "England", inRow: false),
                          game(base, "s3", "Nepal", "Oman", inRow: "yes"), game(base, "s4", "Nepal", "Oman", inRow: nil),
                          game(base, "s5", "India", "England", inRow: NSNull())] {
                g["start"] = now - 60_000
                games.append(g)
            }
            json["games"] = games
        }
        XCTAssertEqual(front.game("s1")?.inRow?.value, true)
        XCTAssertNil(try XCTUnwrap(front.game("s3"), "a wrong type keeps the card").inRow?.value)
        XCTAssertNil(front.game("s4")?.inRow, "an older server")
        let ids = Set(SportFrontBannerRules.tvRow(front).live.map(\.id))
        XCTAssertTrue(ids.contains("s1"), "the server says in: associates or not")
        XCTAssertFalse(ids.contains("s2"), "the server says out: full members or not")
        XCTAssertFalse(ids.contains("s3"), "a wrong type: the local rule (associates)")
        XCTAssertFalse(ids.contains("s4"), "absent: the local rule (associates)")
        XCTAssertTrue(ids.contains("s5"), "null: the local rule (full members)")
    }

    /// Mark, 12 Dec 2026 (1.3.1): a followed game shows its score too (before, status only); hidden scores and no scores
    /// feed still show none.
    func testAFollowedGameShowsItsScoreAndHiddenScoresShowNone() throws {
        let front = try self.front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String != nil {
                games[index]["scores"] = ["21", "17"]
                games[index]["freshness"] = "fresh"
            }
            json["games"] = games
            json["scores"] = "fresh"
        }
        let packers = try XCTUnwrap(front.game("espn:football/nfl:401"))
        let nba = try XCTUnwrap(front.game("espn:basketball/nba:1"))
        XCTAssertEqual(packers.followed, true)
        XCTAssertEqual(SportFrontBannerRules.miniScores(packers, in: front, hidden: false), ["21", "17"], "followed: the score too")
        XCTAssertNil(SportFrontBannerRules.miniScores(packers, in: front, hidden: true), "followed, scores hidden")
        XCTAssertEqual(SportFrontBannerRules.miniScores(nba, in: front, hidden: false), ["21", "17"])
        XCTAssertNil(SportFrontBannerRules.miniScores(nba, in: front, hidden: true), "scores hidden")
        let off = try self.front { json in json["scores"] = "unavailable" }
        XCTAssertNil(SportFrontBannerRules.miniScores(try XCTUnwrap(off.game("espn:basketball/nba:1")), in: off, hidden: false))
        XCTAssertNil(SportFrontBannerRules.miniScores(try XCTUnwrap(off.game("espn:football/nfl:401")), in: off, hidden: false),
                     "followed, no scores feed")
        XCTAssertEqual(SportFrontBannerRules.miniStatus(try XCTUnwrap(off.game("espn:basketball/nba:1")), in: off, hidden: false,
                                                        now: Self.now), "", "without the scores feed only the LIVE badge")
    }

    /// Mark (8 Dec, AgreedTV): the row's short times drop ":00" and say the weekday only when it is not today.
    func testCompactTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15, minute: 40))!
        let tonight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 19, minute: 15))!
        let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 7))!
        let today = SportFrontBannerRules.compactWhen(tonight, now: now, calendar: calendar)
        let later = SportFrontBannerRules.compactWhen(thursday, now: now, calendar: calendar)
        XCTAssertTrue(today.hasPrefix("7:15"), today)
        XCTAssertFalse(later.contains(":00"), later)
        XCTAssertTrue(later.hasPrefix("Thu 7"), later)
    }

    // MARK: The card

    /// Spec O4 (13 Dec 2026, additive): a card's `venue` and each competitor's `record` decode; an older server's card
    /// (neither) decodes as before, and a malformed one drops the field, never the card or the competitor.
    func testACardDecodesItsVenueAndRecordsTolerantly() throws {
        let chiefs = try XCTUnwrap(try front().games.first { $0.id == "espn:football/nfl:406" })
        XCTAssertEqual(chiefs.venue?.value, SportsGame.Venue(name: "GEHA Field at Arrowhead Stadium", city: "Kansas City"))
        XCTAssertEqual(chiefs.venueName, "GEHA Field at Arrowhead Stadium")
        XCTAssertEqual(chiefs.competitors.map(\.record), ["7-6", "3-10"])
        let packers = try XCTUnwrap(try front().games.first { $0.id == "espn:football/nfl:401" })
        XCTAssertNil(packers.venue, "an older server: no venue")
        XCTAssertEqual(packers.competitors.map(\.record), [nil, nil], "an older server (or Avoid spoilers): no records")

        let odd = try front { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:406" {
                games[index]["venue"] = ["city": "Kansas City"] // no name
                var sides = games[index]["competitors"] as? [[String: Any]] ?? []
                sides[0]["record"] = 7
                sides[1]["record"] = "  "
                games[index]["competitors"] = sides
            }
            for index in games.indices where games[index]["id"] as? String == "espn:football/nfl:401" {
                games[index]["venue"] = NSNull()
                var sides = games[index]["competitors"] as? [[String: Any]] ?? []
                sides[0]["record"] = " 10-2-1 "
                games[index]["competitors"] = sides
            }
            json["games"] = games
        }
        let malformed = try XCTUnwrap(odd.games.first { $0.id == "espn:football/nfl:406" }, "the card stays")
        XCTAssertNil(malformed.venueName, "a venue without its name is absent")
        XCTAssertEqual(malformed.competitors.map(\.name), ["Chiefs", "Bills"], "the competitors stay")
        XCTAssertEqual(malformed.competitors.map(\.record), [nil, nil], "a record of another type or empty is absent")
        let nulled = try XCTUnwrap(odd.games.first { $0.id == "espn:football/nfl:401" })
        XCTAssertNil(nulled.venueName, "venue null")
        XCTAssertEqual(nulled.competitors.first?.record, "10-2-1", "trimmed")
    }

    // MARK: A game asked for from outside the page

    /// Codex round 1 (medium): a Top Shelf game link (`AppModel` → `SportFrontModel.requestHero`) shows that game on the Sport
    /// home when the page has it: a followed name's game however far off, or one on now or soon.
    func testATopShelfGameLinkRevealsAGameThePageHas() throws {
        let front = try self.front()
        XCTAssertTrue(SportFrontBannerRules.shows("espn:football/nfl:401", front: front), "a followed team's game")
        XCTAssertTrue(SportFrontBannerRules.shows("espn:basketball/nba:1", front: front), "on now, not followed")
        XCTAssertFalse(SportFrontBannerRules.shows("espn:football/nfl:405", front: front), "a result")
        XCTAssertFalse(SportFrontBannerRules.shows("not-a-game", front: front))
        let later = try self.front { json in
            let now = json["now"] as? Double ?? 0
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where ["espn:football/nfl:401", "espn:basketball/nba:1"].contains(games[index]["id"] as? String) {
                games[index]["status"] = "scheduled"
                games[index]["start"] = now + 5 * 86_400_000
            }
            json["games"] = games
        }
        XCTAssertFalse(rowIDs(later).contains("espn:football/nfl:401"), "control: days away")
        XCTAssertTrue(SportFrontBannerRules.shows("espn:football/nfl:401", front: later), "a follow's next game, days away")
        XCTAssertFalse(SportFrontBannerRules.shows("espn:basketball/nba:1", front: later), "days away and nobody's")

        // The model: a request before the answer is resolved when it comes; the page clears it once shown.
        let model = SportFrontModel(client: APIClient(address: try ServerAddress("http://192.0.2.1:3000"), token: "t", info: nil))
        model.requestHero("espn:football/nfl:401")
        XCTAssertNil(model.reveal, "no answer yet")
        model.setFixture(front)
        XCTAssertEqual(model.reveal, "espn:football/nfl:401")
        model.revealed()
        XCTAssertNil(model.reveal)
        model.requestHero("espn:basketball/nba:1")
        XCTAssertEqual(model.reveal, "espn:basketball/nba:1", "with the answer on screen: at once")
        model.revealed()
        model.requestHero("espn:football/nfl:405")
        XCTAssertNil(model.reveal, "not on the page")
        model.setFixture(front)
        XCTAssertNil(model.reveal, "the next answer has it nowhere either: dropped")
    }
}
