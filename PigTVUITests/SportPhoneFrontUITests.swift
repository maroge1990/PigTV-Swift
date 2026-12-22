import XCTest

#if os(iOS)
// sport-followed-redesign (8 Dec 2026, AgreedPhone): the iPhone Sport front page on PigTVTests/Fixtures/sport-pages-d43.json
// (times moved to the clock): the follow cards, one part per sport with its games, a sport's header opens its page, and
// spoiler-free says so and draws no score; with the server's banners (sport-front-banners.json), a game box puts its game
// at the top of the card. Run on an iPhone simulator (the tvOS tiers skip it).
final class SportPhoneFrontUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    private func launch(spoilers: Bool = false, idiom: UIUserInterfaceIdiom = .phone,
                        environment: [String: String] = [:], frontSpoilerFree: Bool = false,
                        front change: ((inout [String: Any]) -> Void)? = nil) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == idiom else { throw XCTSkip("\(idiom == .pad ? "iPad" : "iPhone") layout only") }
        XCUIDevice.shared.orientation = .portrait
        let fixture = try UIFixture.url("sport-pages-d43.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        if frontSpoilerFree, var front = json["front"] as? [String: Any] {
            front["spoilerFree"] = true
            json["front"] = front
        }
        if let change, var front = json["front"] as? [String: Any] {
            change(&front)
            json["front"] = front
        }
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if spoilers { app.launchEnvironment["PIGTV_UI_TEST_SPOILERS"] = "1" }
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        return app
    }

    @MainActor
    func testTheCarouselAndOneCardPerSport() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.carousel"].waitForExistence(timeout: 15), "the follows' carousel")
        XCTAssertTrue(any["sport.front.follow.0"].exists, "the first follow's card")
        XCTAssertFalse(any["sport.front.scores"].exists, "build 2 (D7): no Scores chip on Sport home")
        XCTAssertTrue(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.group.'")).count >= 2, "a card per sport")
        XCTAssertTrue(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).count >= 2, "fixture rows")
        let header = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.rail.header.'")).firstMatch
        XCTAssertTrue(header.exists)
        let sport = String(header.identifier.dropFirst("sport.rail.header.".count))
        header.tap()
        XCTAssertTrue(any["sport.page.\(sport)"].waitForExistence(timeout: 5), "the header opens \(sport)'s page")
    }

    @MainActor
    func testSpoilerFreeSaysSoAndDrawsNoScore() throws {
        let app = try launch(spoilers: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.carousel"].waitForExistence(timeout: 15))
        XCTAssertFalse(any["sport.front.scores"].exists, "build 2 (D7): no Scores chip; hidden scores show by their absence")
        let scored = any.matching(NSPredicate(format: "label MATCHES '.*[0-9]+–[0-9]+.*'"))
        XCTAssertEqual(scored.count, 0, "no score anywhere: \(scored.allElementsBoundByIndex.map(\.label))")
    }

    /// B2 (8 Dec 2026): a sport's page on the iPhone is "‹ Sport", the title, the league chips, then the league's own page
    /// inline (the AFL's round as rows in one column, its table under them); no carousel. Before B2 (D-44, Apple 142,
    /// #177) the page led with a carousel of the league's games and pushed the rounds and standings as a page of their own.
    @MainActor
    func testASportPageShowsItsLeaguesRoundAndTableInline() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        let header = app.buttons["sport.rail.header.Australian football"]
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        header.tap()
        XCTAssertTrue(any["sport.page.Australian football"].waitForExistence(timeout: 5))
        XCTAssertFalse(any["sport.page.phone.carousel"].exists, "no carousel")
        XCTAssertFalse(app.buttons["sport.page.more"].exists, "no page of its own to push")
        let grid = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.grid.'")).firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 10), "the round inline")
        let table = any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.table.'")).firstMatch
        XCTAssertTrue(table.exists, "the table inline")
        XCTAssertGreaterThan(table.frame.minY, grid.frame.maxY - 1, "under the round's games")
        app.buttons["sport.page.back"].firstMatch.tap()
        XCTAssertTrue(waitUntil(5) { !any["sport.page.Australian football"].exists }, "back on the front page")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// #226 (Mark, 4 Nov 2026): the iPhone Sport front page's header is every tab's: the same pig, title size and place as
    /// the TV Guide's. Before Apple 147 it drew its own (a 34 pt heavy title at another edge than the other tabs' 20 pt one).
    @MainActor
    func testTheSportHeaderIsEveryTabsHeader() throws {
        let app = try launch()
        let title = { (name: String) in
            app.staticTexts.matching(identifier: "page.header.title").matching(NSPredicate(format: "label == %@", name)).firstMatch
        }
        XCTAssertTrue(title("Sport").waitForExistence(timeout: 15))
        let sport = title("Sport").frame
        shot(app, "226-iphone-sport-header")
        app.tabBars.buttons["TV Guide"].firstMatch.tap()
        XCTAssertTrue(title("TV Guide").waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        let guide = title("TV Guide").frame
        print(String(format: "HEADER2 Sport x %.1f y %.1f h %.1f · Guide x %.1f y %.1f h %.1f", sport.minX, sport.minY, sport.height, guide.minX, guide.minY, guide.height))
        XCTAssertEqual(sport.minX, guide.minX, accuracy: 0.5, "title x")
        XCTAssertEqual(sport.minY, guide.minY, accuracy: 0.5, "title y")
        XCTAssertEqual(sport.height, guide.height, accuracy: 0.5, "title size")
    }

    /// Every time in a fixture moved by the same amount, so its "now" is the real clock.
    private static func moved(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if ["now", "start", "end", "observedAt"].contains(key), let number = inner as? Double {
                    dict[key] = number + delta
                } else {
                    dict[key] = moved(inner, by: delta)
                }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { moved($0, by: delta) } }
        return value
    }

    /// sport-followed-redesign (8 Dec 2026, AgreedPhone): the follow cards come from the server's banners (C-Z). On
    /// Arsenal's card (the second, a swipe away) tapping the Brentford box puts that game at the top: its kicker says how
    /// far into the recording this login is, and Resume and From start sit side by side, the same size. Before, the
    /// iPhone's cards showed each follow's next game with Watch and Record.
    @MainActor
    func testTappingAGameBoxPutsItAtTheTopOfTheCard() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let read = { (name: String) throws -> [String: Any] in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: UIFixture.url(name))) as? [String: Any])
        }
        let front = try read("sport-front-0427.json")
        let banners = try read("sport-front-banners.json")
        let clock = Date().timeIntervalSince1970 * 1000
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(
            withJSONObject: Self.moved(front, by: clock - (front["now"] as? Double ?? 0))).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_BANNERS_JSON"] = try JSONSerialization.data(
            withJSONObject: Self.moved(banners, by: clock - (banners["now"] as? Double ?? 0))).base64EncodedString()
        app.launch()
        let any = app.descendants(matching: .any)
        let title = any.bannerTitle
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the first follow's card")
        XCTAssertEqual(title.label, "Bahrain Grand Prix", "Oscar Piastri's featured race")
        title.swipeLeft()
        XCTAssertTrue(waitUntil(5) { any.bannerTitle.label == "Arsenal v Real Madrid" },
                      "Arsenal's card opens on its live game: \(any.bannerTitle.label)")
        let box = app.buttons["sport.front.banner.event.1"]
        XCTAssertTrue(box.waitForExistence(timeout: 5), "the Brentford box")
        box.tap()
        XCTAssertTrue(waitUntil(5) { any.bannerTitle.label == "Arsenal v Brentford" }, "the box's game on top")
        XCTAssertEqual(any["sport.front.banner.kicker"].label, "Premier League · 34 of 112 min")
        let resume = app.buttons["sport.front.banner.button.0"]
        let fromStart = app.buttons["sport.front.banner.button.1"]
        XCTAssertEqual(resume.label, "Resume")
        XCTAssertEqual(fromStart.label, "From start")
        XCTAssertEqual(resume.frame.width, fromStart.frame.width, accuracy: 1, "\(resume.frame) and \(fromStart.frame)")
        XCTAssertEqual(resume.frame.midY, fromStart.frame.midY, accuracy: 2, "side by side")
        shot(app, "phone-front-follow-card")
    }

    /// maroge1990/PigTV#310 (iPad): a game card with a record mark is the same size as the card without one: the mark is
    /// drawn on the card, not a row. Before, the marked card grew by a row.
    @MainActor
    func testAnIPadCardWithARecordMarkIsAsTallAsWithout() throws {
        // 1.14.0 (SPEC-sport-home.md): the iPad's Sport home is the three sections, so the card is Live now's first,
        // whichever game that is (before: the 1.8.0 grid's first tile).
        let plain = try launch(idiom: .pad)
        let live = plain.descendants(matching: .any)["sport.home.liveNow"]
        XCTAssertTrue(live.waitForExistence(timeout: 15), "Live now")
        let first = live.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "a live game card")
        let id = String(first.identifier.dropFirst("sport.front.game.".count))
        let card = { (app: XCUIApplication) in app.descendants(matching: .any)["sport.front.game.\(id)"] }
        let before = card(plain).frame
        shot(plain, "310-ipad-card-plain")
        plain.terminate()
        let marked = try launch(idiom: .pad, front: { front in
            var games = front["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == id {
                games[index]["recording"] = ["scheduleId": 93, "status": "scheduled", "ruleId": 4]
            }
            front["games"] = games
        })
        XCTAssertTrue(card(marked).waitForExistence(timeout: 15), "the card, set to record")
        // 1.14.0: the home card's mark is drawn (the rose ring) and spoken in its label, no icon element of its own.
        XCTAssertTrue(card(marked).label.contains("Set to record"), "the record mark: \(card(marked).label)")
        shot(marked, "310-ipad-card-set-to-record")
        XCTAssertEqual(card(marked).frame.height, before.height, accuracy: 0.5, "\(card(marked).frame) against \(before)")
    }

    /// #228 (Mark's iPad test, 4 Nov 2026): an 11-inch iPad in landscape keeps a league's standings beside the round's
    /// games without covering them, a gap between the two. Run on an iPad simulator. Before Apple 144 a standings row was
    /// wider than its 380 pt column, so the table spread left over the second column of game cards.
    @MainActor
    func testAnIPadInLandscapeKeepsTheStandingsBesideTheGamesWithoutCoveringThem() throws {
        let app = try launch(idiom: .pad, environment: ["PIGTV_UI_TEST_OPEN_SPORT": "Australian football"])
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let table = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.table.'")).firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 15), "the standings")
        let grid = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.grid.'")).firstMatch
        // The turn takes a moment: read before it, an iPad's upright width would skip the test.
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame
            return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 15), .completed, "the iPad turned sideways")
        let window = app.windows.firstMatch.frame
        guard window.width >= 1100 else { throw XCTSkip("stacked below 1100 pt (\(window.width))") }
        XCTAssertLessThan(table.frame.minY, grid.frame.maxY, "beside the games")
        XCTAssertGreaterThanOrEqual(table.frame.minX, grid.frame.maxX + 8, "a gap, not an overlap: \(table.frame) beside \(grid.frame)")
        XCTAssertLessThanOrEqual(table.frame.maxX, window.maxX + 1, "inside the page")
        shot(app, "228-ipad-landscape-standings")
    }

    /// D-44 (Apple 142): an iPad in portrait stacks a league's panels, so the AFL standings sit inside the page rather
    /// than running off its right edge beside the round's games. Run on an iPad simulator. Before Apple 142 the table
    /// was drawn beside the games at a fixed width, wider than the space left.
    @MainActor
    func testAnIPadInPortraitStacksTheStandingsInsideThePage() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = try launch(idiom: .pad, environment: ["PIGTV_UI_TEST_OPEN_SPORT": "Australian football"])
        let table = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.table.'")).firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 15), "the standings")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(table.frame.minX, window.minX, "the table starts inside the page")
        XCTAssertLessThanOrEqual(table.frame.maxX, window.maxX + 1, "the table ends inside the page: \(table.frame) in \(window)")
        let grid = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.grid.'")).firstMatch
        XCTAssertGreaterThan(table.frame.minY, grid.frame.maxY - 1, "under the round's games, not beside them")
    }

    /// #192 (Codex batch 7b, high, Apple 143): the answer says spoiler-free while the account's preference is confirmed
    /// off. Each league's own page (the AFL's rounds and standings, the cricket scoreboard, golf's leaderboard, the UFC
    /// card) shows no score, result or standing, on screen or to VoiceOver. Before Apple 143 those panels read only the
    /// preference and drew Geelong's 101, the % column, 294/5, -23 and R3 2:11 under a "Scores hidden" header.
    @MainActor
    func testLeaguePagesHideScoresWhenTheAnswerIsSpoilerFree() throws {
        // `shown`: words that stay visible once the page has its data.
        let pages: [(sport: String, league: String, shown: String, hidden: [String])] = [
            ("Australian football", "AFL", "Geelong Cats", ["101", "137.0"]),
            ("Cricket", "Cricket", "Australia in South Africa", ["294/5", "329"]),
            ("Golf", "PGA Tour", "Leaderboard", ["-23", "−23"]),
            ("Combat", "UFC", "Main card", ["R3 2:11"]),
        ]
        for page in pages {
            let app = try launch(environment: ["PIGTV_UI_TEST_OPEN_SPORT": page.sport, "PIGTV_UI_TEST_OPEN_LEAGUE": page.league],
                                 frontSpoilerFree: true)
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["sport.page.more.\(page.league)"].waitForExistence(timeout: 15), "\(page.league)'s own page")
            let content = any.matching(NSPredicate(format: "label CONTAINS %@", page.shown)).firstMatch
            XCTAssertTrue(content.waitForExistence(timeout: 10), "\(page.league)'s content")
            XCTAssertEqual(any["sport.page.scores"].firstMatch.label, "Scores hidden")
            for token in page.hidden {
                let shown = any.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", token, token))
                XCTAssertEqual(shown.count, 0, "\(page.league) shows \(token): \(shown.allElementsBoundByIndex.map(\.label))")
            }
            app.terminate()
        }
    }
}
#endif
