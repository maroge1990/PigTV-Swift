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

    /// Focus onto league pill `index` (B2), then select it.
    private func selectLeague(_ app: XCUIApplication, _ index: Int) {
        let target = "sport.page.pill.\(index)"
        let pill = app.descendants(matching: .any)[target]
        XCTAssertTrue(pill.waitForExistence(timeout: 5), target)
        for _ in 0..<14 where focused(app).identifier != target {
            let id = focused(app).identifier
            if id.hasPrefix("sport.page.pill."), let current = Int(id.dropFirst("sport.page.pill.".count)) {
                XCUIRemote.shared.press(current < index ? .right : .left)
            } else {
                // Above the pills (the tab bar): down; below them: up.
                XCUIRemote.shared.press(focused(app).frame.maxY < pill.frame.minY ? .down : .up)
            }
        }
        XCTAssertEqual(focused(app).identifier, target)
        XCUIRemote.shared.press(.select)
    }

    /// Down from the pills until `identifier` has focus (or `presses` run out).
    private func moveDown(_ app: XCUIApplication, to identifier: String, presses: Int = 10) {
        for _ in 0..<presses where !focused(app).identifier.hasPrefix(identifier) { XCUIRemote.shared.press(.down) }
    }

    @MainActor
    func testMotorsportShowsF1sWeekendAndNASCARsRace() throws {
        let app = try launch(sport: "Motorsport", f1: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.page.league.F1"].waitForExistence(timeout: 5))
        XCTAssertTrue(any["sport.page.pill.0"].label.hasPrefix("Formula 1"), "the catalogue's label: \(any["sport.page.pill.0"].label)")
        XCTAssertFalse(any["sport.banner"].exists, "B2: no banner")
        // Round 50: the sessions are the strip's chips; the result in the main area, both standings at the side.
        XCTAssertTrue(any["sport.strip.chip.race"].waitForExistence(timeout: 5), "the session chips")
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).count, 5)
        XCTAssertTrue(any["f1.results"].exists && any["f1.standings.drivers"].exists && any["f1.standings.constructors"].exists,
                      "the result and both standings")
        attach(app, "r50-tv-f1")
        selectLeague(app, 1)
        XCTAssertTrue(any["sport.page.league.NASCAR"].waitForExistence(timeout: 5), "NASCAR")
        XCTAssertTrue(any["sport.race.entries"].waitForExistence(timeout: 5), "the entry list")
        XCTAssertTrue(any["sport.race.last"].exists && any["sport.race.next"].exists)
        XCTAssertFalse(any["sport.race.standings"].exists, "1.4.2 (item 11): no Standings card that only explained their absence")
        XCTAssertFalse(any["sport.strip.chip.race"].exists)
        attach(app, "d43-motorsport-nascar")
    }

    /// #243 (Apple 168): spoiler-free hides the result and both standings; a race on now is its chip's red "Live" (S1: no
    /// LIVE badge).
    @MainActor
    func testF1SpoilerFreeAndALiveRace() throws {
        var app = try launch(sport: "Motorsport", spoilers: true, f1: true)
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.strip.chip.race"].waitForExistence(timeout: 5), "the session chips")
        XCTAssertTrue(app.staticTexts["Scores hidden"].exists, "spoiler-free hides the results")
        XCTAssertFalse(app.staticTexts["Kimi Antonelli"].exists, "no driver's name is left on screen")
        attach(app, "r50-tv-f1-spoiler-free")
        app.terminate()
        app = try launch(sport: "Motorsport", f1Live: true)
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.strip.chip.race"].waitForExistence(timeout: 5))
        let live = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.' AND label CONTAINS 'Live'"))
        XCTAssertEqual(live.count, 1, "the session on now is Live")
        // S1: no all-caps badge; the word "Live" only beside the dot, inside the session's own chip.
        XCTAssertFalse(app.staticTexts["LIVE"].exists, "S1: no LIVE badge")
        let chip = live.firstMatch.frame
        for word in app.staticTexts.matching(NSPredicate(format: "label == %@", "Live")).allElementsBoundByIndex {
            XCTAssertTrue(chip.contains(word.frame), "S1: \"Live\" outside the live session's chip at \(word.frame)")
        }
        XCTAssertTrue(app.staticTexts["Kimi Antonelli"].exists, "results and standings shown")
        attach(app, "r50-tv-f1-live")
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

    /// Round 50 (R52bTvNFL): the NFL's weeks in the strip; a sixteen-game week shows nine games and "All 16 games";
    /// the side has one conference by seed and the other one row away.
    @MainActor
    func testTheNFLWeekShowsNineAndAllAndAConference() throws {
        var app = try launch(sport: "American football", nfl: true, nflSixteen: true)
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.grid.8"].waitForExistence(timeout: 8), "opens on week 8")
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.game.'")).count, 9, "nine games")
        XCTAssertTrue(any["sport.fixture.all"].label.contains("All 16 games"), any["sport.fixture.all"].label)
        XCTAssertTrue(any["sport.fixture.conference.NFC"].exists, "NFC by seed")
        XCTAssertTrue(any["sport.fixture.group.AFC"].exists, "AFC one row away")
        XCTAssertTrue(any["sport.strip.chip.7"].exists, "week 7 to switch to")
        // N4: no live game: a game row (the followed team's next, else the first), never a chip.
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier.hasPrefix("sport.fixture.game.") }, "arrival on a row: \(focused(app).identifier)")
        attach(app, "r50-tv-nfl")
        toChip(app, "7")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.fixture.grid.7"].waitForExistence(timeout: 5), "week 7")
        XCTAssertTrue(waitUntil(5) { app.staticTexts["24"].exists }, "week 7's finals")
        app.terminate()

        app = try launch(sport: "American football", spoilers: true, nfl: true)
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.standings.hidden"].waitForExistence(timeout: 8), "standings hidden")
        XCTAssertFalse(app.staticTexts["27"].exists, "no score with spoiler-free on")
        attach(app, "r50-tv-nfl-spoiler-free")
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

    @MainActor
    func testAFixtureLeagueShowsItsRoundAndStandings() throws {
        let app = try launch(sport: "Australian football")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.grid.1:21"].waitForExistence(timeout: 8), "opens on the current round")
        XCTAssertTrue(any["sport.fixture.game.1134005"].exists, "Collingwood's live game")
        XCTAssertTrue(any["sport.fixture.table.all"].exists, "one table")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.fixture.game.1134005" }, "focus on the live game")
        attach(app, "r50-tv-afl")
        toChip(app, "1:20")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.fixture.grid.1:20"].waitForExistence(timeout: 5), "the last round")
        XCTAssertFalse(any["sport.fixture.grid.1:21"].exists)
    }

    /// Round 50 §3: a league loading draws its skeleton's blocks under the real title and pills; one that failed, the
    /// pig and one "Try again".
    @MainActor
    func testALeagueLoadingAndFailedKeepTheHeader() throws {
        var app = try launch(sport: "Football", leagueState: "loading")
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.league.loading"].waitForExistence(timeout: 8), "the skeleton's blocks")
        XCTAssertTrue(any["sport.page.title"].exists, "the title stays real")
        attach(app, "r50-tv-loading")
        app.terminate()
        app = try launch(sport: "Football", leagueState: "failed")
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.error.message"].waitForExistence(timeout: 8), "the error")
        XCTAssertTrue(app.buttons["Try again"].exists, "one Try again")
        attach(app, "r50-tv-error")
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

    /// Codex round 2 M6: a league or F1 page whose refresh failed after a populated (live) answer keeps it with its age
    /// and Try again, never silently stale.
    @MainActor
    func testAFailedRefreshShowsItsAgeAndTryAgain() throws {
        var app = try launch(sport: "Football", leagueState: "stale")
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.stale"].waitForExistence(timeout: 8), "the stale notice")
        XCTAssertTrue(any["sport.strip"].exists, "the page stays")
        attach(app, "r50-tv-league-stale")
        app.terminate()
        // Validation: a failed refresh after an empty answer keeps the off-season with its notice and Try again.
        app = try launch(sport: "Football", leagueState: "emptyStale")
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fixture.stale"].waitForExistence(timeout: 8), "the empty page's stale notice")
        XCTAssertTrue(any["sport.fixture.empty"].exists, "the off-season stays")
        XCTAssertTrue(app.buttons["Try again"].exists)
        attach(app, "r50-tv-league-empty-stale")
        app.terminate()
        app = try launch(sport: "Motorsport", f1Live: true, leagueState: "stale")
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["f1.stale"].waitForExistence(timeout: 8), "the F1 weekend's stale notice")
        attach(app, "r50-tv-f1-stale")
    }

    @MainActor
    func testCricketsTwoLeaguesShowTheirOwnMatches() throws {
        let app = try launch(sport: "Cricket")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.page.league.Cricket"].waitForExistence(timeout: 5))
        XCTAssertTrue(any["sport.page.pill.0"].label.hasPrefix("International (men)"), any["sport.page.pill.0"].label)
        XCTAssertTrue(any["cricket.lead.1525661"].waitForExistence(timeout: 5), "the Test leads the internationals")
        attach(app, "d43-cricket-international")
        selectLeague(app, 1)
        XCTAssertTrue(any["sport.page.league.WBBL"].waitForExistence(timeout: 5), "WBBL")
        XCTAssertFalse(any["cricket.lead.1525661"].exists, "the Test is not the WBBL's lead")
        XCTAssertTrue(any["cricket.other.1543947"].waitForExistence(timeout: 5), "the WBBL's matches")
        attach(app, "d43-cricket-wbbl")
    }

    @MainActor
    func testUFCShowsTheMainCardAndThePrelims() throws {
        let app = try launch(sport: "Combat")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fight.main"].waitForExistence(timeout: 5))
        XCTAssertTrue(any["sport.fight.prelims"].exists)
        // Round 50: a bout row's status column has the round and clock; the live bout has focus.
        XCTAssertTrue(any["sport.bout.401914101"].label.contains("R3 3:20"), any["sport.bout.401914101"].label)
        XCTAssertTrue(any["sport.fight.facts"].exists, "the event's facts at the side")
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).count, 2, "the week's two events")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.bout.401914105" }, "focus on the live bout")
        // Round 2 M7: a bout row only shows the bout: focusable, not a button with nothing to do.
        XCTAssertFalse(app.buttons["sport.bout.401914101"].exists, "a display-only row is not a button")
        attach(app, "r50-tv-ufc")
    }

    @MainActor
    func testUFCHidesResultsWhenSpoilerFree() throws {
        let app = try launch(sport: "Combat", spoilers: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.fight.main"].waitForExistence(timeout: 5))
        XCTAssertFalse(any["sport.bout.401914101"].label.contains("R3"), any["sport.bout.401914101"].label)
        XCTAssertTrue(any["sport.bout.401914101"].label.contains("–"), any["sport.bout.401914101"].label)
        attach(app, "r50-tv-ufc-spoiler-free")
    }

    /// Round 50 (R50TvTennis): the event's rounds as chips (short labels), the selected round and the one before it, the
    /// draw at the side.
    @MainActor
    func testTennisRoundsAndTheDraw() throws {
        var app = try launch(sport: "Tennis")
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.tennis.heading"].waitForExistence(timeout: 5))
        XCTAssertTrue(any["sport.tennis.round.current"].exists, "the selected round")
        XCTAssertTrue(any["sport.tennis.draw"].exists, "the draw")
        let chips = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(chips.count, 2)
        for chip in chips { XCTAssertFalse(chip.label.contains("…"), "a chip label is never cut: \(chip.label)") }
        attach(app, "r50-tv-tennis")
        app.terminate()
        app = try launch(sport: "Tennis", spoilers: true)
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.tennis.draw"].waitForExistence(timeout: 5))
        XCTAssertTrue(any["sport.tennis.draw.hidden"].exists, "spoiler-free hides the draw")
        attach(app, "r50-tv-tennis-spoiler-free")
    }

    /// Round 50 (R50TvGolf): R1–R4, one wide board of nine and "All 78 players", This week at the side; the All row
    /// opens the whole field (it scrolls there), Menu goes back.
    @MainActor
    func testGolfLeaderboardNineAndAllPlayers() throws {
        let app = try launch(sport: "Golf", golfField: 78)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.golf.leaderboard"].waitForExistence(timeout: 5))
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.r'")).count, 4, "R1–R4")
        XCTAssertTrue(any["sport.golf.player.Min Woo Lee"].exists, "the followed player is in the nine")
        XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.golf.player.'")).count, 9)
        XCTAssertTrue(any["sport.golf.all"].label.contains("All 78 players"), any["sport.golf.all"].label)
        XCTAssertTrue(any["sport.alsoThisWeek"].exists)
        attach(app, "r50-tv-golf")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier.hasPrefix("sport.") })
        reach(app, "sport.golf.all")
        XCTAssertEqual(focused(app).identifier, "sport.golf.all")
        XCUIRemote.shared.press(.select)
        let heading = any["sport.list.heading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "the whole field")
        XCTAssertFalse(heading.label.contains("all 78 players"), "1.4.2 (item 11): no full-list note: \(heading.label)")
        attach(app, "r50-tv-golf-all")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["sport.golf.all"].waitForExistence(timeout: 5), "back on the page")
    }

    /// 1.6.0 item 18 (CC1Chooser B): Choose a channel is the pop-up card, not the "Choose a channel" page. Focus opens on
    /// the first row's first quality; Down from the third column lands on the next row's first; the quality buttons share
    /// one width. On the D-65 fixture (a live F1 race: Sky Sports F1 in six qualities, Sky Sports Main Event in two).
    @MainActor
    func testChooseAChannelIsACardWithQualityColumns() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "sport-picker-qualities"
        app.launch()
        let card = app.descendants(matching: .any)["sport.channelCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 15), "no Choose a channel card")
        XCTAssertFalse(app.staticTexts["Choose a channel"].exists, "the old page's title")
        let rows = card.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.channelGroup.'"))
        XCTAssertEqual(rows.count, 2)
        let first = rows.element(boundBy: 0).buttons
        let second = rows.element(boundBy: 1).buttons
        XCTAssertGreaterThanOrEqual(first.count, 3)
        XCTAssertTrue(waitUntil(5) { first.element(boundBy: 0).hasFocus }, "focus is not on the first row's best quality")
        attach(app, "item18-choose-a-channel")
        let resting = card.buttons.allElementsBoundByIndex.filter { !$0.hasFocus }.map { $0.frame.width }
        XCTAssertLessThanOrEqual((resting.max() ?? 0) - (resting.min() ?? 0), 1, "quality buttons of several widths: \(resting)")
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil(3) { first.element(boundBy: 2).hasFocus }, "Right did not reach the third column")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { second.element(boundBy: 0).hasFocus }, "Down from column 3 is not on the next row's first")
    }

}
#endif
