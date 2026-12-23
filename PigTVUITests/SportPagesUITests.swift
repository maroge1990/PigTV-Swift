import XCTest

#if os(tvOS)
// D-43 (Apple 99), laid out as B2 (8 Dec 2026: the sport's title and league pills, no banner): every sport page's
// content, on PigTVTests/Fixtures/sport-pages-d43.json (the server's
// golden answers trimmed and extended; read from the source tree, its times moved to the real clock): Motorsport (F1,
// NASCAR), Australian football (AFL, a C-T league), Cricket (two leagues), Combat (UFC), Tennis (WTA Tour) and Golf (PGA
// Tour), with followed names in each. No server. Screenshots go to the attachments and, with
// TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (T3).
final class SportPagesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// Every time in the fixture moved by the same amount, so its "now" is the real clock.
    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) {
                    dict[key] = number + delta
                } else {
                    dict[key] = shifted(inner, by: delta)
                }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    /// Round 50: the PGA Tour's live event with a whole field of `size` (more players after the fixture's).
    private static func golfField(_ json: inout [String: Any], size: Int) {
        guard var events = json["events"] as? [String: Any], var page = events["PGA Tour"] as? [String: Any],
              var list = page["events"] as? [[String: Any]], var board = list.first?["leaderboard"] as? [[String: Any]] else { return }
        for n in board.count..<size {
            board.append(["pos": "T\(20 + n / 3)", "name": "Player \(n + 1)", "toPar": "-\(max(0, 12 - n / 6))", "rounds": [70, 69, 71, NSNull()]])
        }
        list[0]["leaderboard"] = board
        page["events"] = list
        events["PGA Tour"] = page
        json["events"] = events
    }

    /// Round 2 M5: the EPL's table as two groups of `size` teams (a 24-team group).
    private static func bigGroups(_ json: inout [String: Any], size: Int) {
        guard var leagues = json["leagues"] as? [String: Any], var page = leagues["EPL"] as? [String: Any],
              var standings = page["standings"] as? [String: Any], var groups = standings["groups"] as? [[String: Any]],
              var first = groups.first, let rows = first["rows"] as? [[String: Any]], let last = rows.last else { return }
        func group(_ name: String, prefix: String) -> [String: Any] {
            var g = first
            g["name"] = name
            g["rows"] = (0..<size).map { n -> [String: Any] in
                var row = n < rows.count ? rows[n] : last
                row["id"] = "\(prefix)\(n + 1)"; row["rank"] = n + 1
                if n >= rows.count { row["abbr"] = "X\(n)" }
                return row
            }
            return g
        }
        first["name"] = "Group A"
        groups = [group("Group A", prefix: "a"), group("Group B", prefix: "b")]
        standings["groups"] = groups
        page["standings"] = standings
        leagues["EPL"] = page
        json["leagues"] = leagues
    }

    /// Nobody followed in the C-V events (the "none" mock-ups).
    private static func unfollowed(_ json: inout [String: Any]) {
        guard var events = json["events"] as? [String: Any] else { return }
        for (league, value) in events {
            guard var page = value as? [String: Any] else { continue }
            page["events"] = (page["events"] as? [[String: Any]] ?? []).map { var e = $0; e["followed"] = [String](); return e }
            events[league] = page
        }
        json["events"] = events
    }

    /// Round 50: the NFL's week 8 made a sixteen-game week (two more games), for nine and "All 16 games".
    private static func sixteenGames(_ data: Data) throws -> Data {
        var nfl = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var weeks = try XCTUnwrap(nfl["weeks"] as? [[String: Any]])
        let index = try XCTUnwrap(weeks.firstIndex { $0["current"] as? Bool == true })
        var games = try XCTUnwrap(weeks[index]["games"] as? [[String: Any]])
        for n in 0..<2 {
            var extra = games[games.count - 1 - n]
            extra["id"] = "extra\(n)"
            games.append(extra)
        }
        weeks[index]["games"] = games
        nfl["weeks"] = weeks
        return try JSONSerialization.data(withJSONObject: nfl)
    }

    private func launch(sport: String, spoilers: Bool = false, f1: Bool = false, nobodyFollowed: Bool = false,
                        f1Live: Bool = false, nfl: Bool = false, nflFollow: String? = nil, nflSixteen: Bool = false,
                        leagueState: String? = nil, waitForPage: Bool = true, golfField: Int? = nil,
                        bigGroups: Int? = nil) throws -> XCUIApplication {
        let fixtures = try UIFixture.folder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixtures.appendingPathComponent("sport-pages-d43.json")))
            as? [String: Any])
        if nobodyFollowed { Self.unfollowed(&json) }
        if let golfField { Self.golfField(&json, size: golfField) }
        if let bigGroups { Self.bigGroups(&json, size: bigGroups) }
        if nfl, var front = json["front"] as? [String: Any], var sports = front["sports"] as? [[String: Any]] {
            // The NFL as the server lists it (sportCatalog: American football › NFL), with nothing in the next 72 hours.
            sports.append(["league": "NFL", "sport": "American football", "live": 0, "line": "next"])
            front["sports"] = sports
            json["front"] = front
        }
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_OPEN_SPORT"] = sport
        if spoilers { app.launchEnvironment["PIGTV_UI_TEST_SPOILERS"] = "1" }
        if f1 || f1Live { app.launchEnvironment["PIGTV_UI_TEST_FRONT_F1"] = f1Live ? "live" : "1" }
        if nfl {
            let data = try Data(contentsOf: fixtures.appendingPathComponent("nfl-page-0379.json"))
            app.launchEnvironment["PIGTV_UI_TEST_NFL_JSON"] = try (nflSixteen ? Self.sixteenGames(data) : data).base64EncodedString()
        }
        if let leagueState { app.launchEnvironment["PIGTV_UI_TEST_LEAGUE_STATE"] = leagueState }
        if let nflFollow { app.launchEnvironment["PIGTV_UI_TEST_NFL_FOLLOW"] = nflFollow }
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.page.\(sport)"].waitForExistence(timeout: 15), "\(sport)'s page")
        return app
    }

    /// Down from the pills until `identifier` has focus (or `presses` run out).
    private func moveDown(_ app: XCUIApplication, to identifier: String, presses: Int = 10) {
        for _ in 0..<presses where !focused(app).identifier.hasPrefix(identifier) { XCUIRemote.shared.press(.down) }
    }

    /// Focus up to the strip, then along it to chip `key`.
    private func toChip(_ app: XCUIApplication, _ key: String) {
        let target = "sport.strip.chip.\(key)"
        for _ in 0..<8 where !focused(app).identifier.hasPrefix("sport.strip.chip.") { XCUIRemote.shared.press(.up); usleep(300_000) }
        let chip = app.descendants(matching: .any)[target]
        for _ in 0..<6 where focused(app).identifier != target {
            XCUIRemote.shared.press(focused(app).frame.minX < chip.frame.minX ? .right : .left)
            usleep(300_000)
        }
        XCTAssertEqual(focused(app).identifier, target)
    }

    /// Focus moved down, then right, until `identifier` has it.
    private func reach(_ app: XCUIApplication, _ identifier: String) {
        for direction in [XCUIRemote.Button.down, .right, .down, .left, .down] {
            for _ in 0..<8 where focused(app).identifier != identifier {
                let before = focused(app).identifier
                XCUIRemote.shared.press(direction)
                usleep(300_000)
                if focused(app).identifier == before { break }
            }
        }
    }

    /// Round 50 (R50TvFootball): a league with the server's strip: five week chips, the selected one the live week; the
    /// heading (no counts since 1.4.2); ten games in two columns (no "All" row); the table at the side; focus on the live game.
    @MainActor
    func testFootballShowsTheWeekStripTwoColumnsAndTheTable() throws {
        let app = try launch(sport: "Football")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.grid.1:15"].waitForExistence(timeout: 8), "opens on the selected week")
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).count, 5, "five chips")
        // 1.4.2 (item 11): the heading is the round alone, without "1 live · 3 finished · 6 to come".
        XCTAssertFalse(any["sport.fixture.heading"].label.contains("to come"), any["sport.fixture.heading"].label)
        XCTAssertFalse(any["sport.fixture.heading"].label.contains("finished"), any["sport.fixture.heading"].label)
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.game.'")).count, 10)
        XCTAssertFalse(any["sport.fixture.all"].exists, "ten games fit: no All row")
        XCTAssertTrue(any["sport.fixture.table.all"].exists, "the table")
        XCTAssertFalse(app.scrollViews.containing(.any, identifier: "sport.fixture.grid.1:15").firstMatch.exists, "nothing scrolls")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.fixture.game.epl1503" }, "focus on the live game: \(focused(app).identifier)")
        attach(app, "r50-tv-football")
        toChip(app, "1:14")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.fixture.grid.1:14"].waitForExistence(timeout: 5), "week 14")
        XCTAssertFalse(any["sport.fixture.heading"].label.contains("finished"), any["sport.fixture.heading"].label)
    }

    /// 1.12.0 (item 9, Q3 A with Mark's change; was round 50 rule 51's pushed page): "All 16 games" stays the full-size
    /// row slot, and Select opens the week as a centred card: the league kicker above "All 16 games", three columns at
    /// 1680 (16 games: it scrolls inside past 3 x 5), focus on a game in the card (the next to start: no game is live);
    /// Menu closes it and focus goes back to "All 16 games".
    @MainActor
    func testAllSixteenGamesOpensTheListCardAndMenuGoesBack() throws {
        let app = try launch(sport: "American football", nfl: true, nflSixteen: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.all"].waitForExistence(timeout: 8))
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier.hasPrefix("sport.") })
        reach(app, "sport.fixture.all")
        XCTAssertEqual(focused(app).identifier, "sport.fixture.all")
        XCUIRemote.shared.press(.select)
        let card = any["sport.list.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the full list opens as a card, not a page")
        let heading = card.descendants(matching: .any)["sport.list.heading"]
        XCTAssertTrue(heading.label.contains("All 16 games"), heading.label)
        XCTAssertFalse(heading.label.hasPrefix("All"), "the league kicker above the title: \(heading.label)")
        let games = card.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.game.'"))
        XCTAssertEqual(games.count, 16)
        XCTAssertTrue(waitUntil(3) { abs(card.frame.width - 1680) < 2 }, "three columns at 1680: \(card.frame.width)")
        XCTAssertLessThan(card.frame.width, app.frame.width, "a card over the page")
        XCTAssertTrue(card.descendants(matching: .any)["sport.list.scroll"].exists, "past 3 x 5 it scrolls inside")
        XCTAssertTrue(waitUntil(5) {
            card.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).count > 0
        }, "arrival focus in the card: \(focused(app).identifier)")
        attach(app, "1120-item9-tv-list-card-3-columns")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !card.exists }, "Menu closes the card")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.fixture.all" }, "focus back on All: \(focused(app).identifier)")
    }

    /// Codex round 2 M5: a 24-team group does not fit the side: the group switch stays on screen (above the table) and
    /// the table scrolls in its bounds, the remote reaching its last row on screen.
    @MainActor
    func testATwentyFourTeamGroupScrollsAndKeepsItsGroupSwitch() throws {
        let app = try launch(sport: "Football", bigGroups: 24)
        let any = app.descendants(matching: .any)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(any["sport.table.scroll"].waitForExistence(timeout: 8), "the table scrolls in its bounds")
        let switcher = any["sport.fixture.group.Group B"]
        XCTAssertTrue(switcher.exists, "the next group")
        XCTAssertLessThanOrEqual(switcher.frame.maxY, window.maxY, "the group switch is on screen")
        attach(app, "r50-tv-24-teams")
        for _ in 0..<12 where !focused(app).identifier.hasPrefix("sport.table.row.") {
            let id = focused(app).identifier
            XCUIRemote.shared.press(id == "sport.fixture.group.Group B" ? .down : .right)
            usleep(300_000)
        }
        XCTAssertTrue(focused(app).identifier.hasPrefix("sport.table.row."), focused(app).identifier)
        for _ in 0..<30 where focused(app).identifier != "sport.table.row.a24" { XCUIRemote.shared.press(.down); usleep(250_000) }
        XCTAssertEqual(focused(app).identifier, "sport.table.row.a24", "the remote reaches the last row")
        XCTAssertLessThanOrEqual(focused(app).frame.maxY, window.maxY, "on screen")
        attach(app, "r50-tv-24-teams-last")
    }
}
#endif
