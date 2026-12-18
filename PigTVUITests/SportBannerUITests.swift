import XCTest

#if os(tvOS)
// D-43 (1 Nov) and B2 (8 Dec 2026): the sport pages (sport-followed-redesign: the front page's D-43 banner list and rail
// headers are gone; B2: the sport pages' banner is gone too, a title and league pills in its place, and its tests with
// it), on PigTVTests/Fixtures/sport-front-0427.json (read from the source tree: simulator runs are on the Mac) with its
// times moved to the real clock: Football (EPL with the followed Liverpool live, Champions League), Motorsport (F1 only),
// Basketball (NBA, NBL, nothing on for the account), Tennis (nothing in 72 hours); seven follows. No server.
// 1.14.0 (SPEC-sport-home.md): the Apple TV Sport home has no sport chips any more, so each test opens its sport page with
// PIGTV_UI_TEST_OPEN_SPORT (as SportPagesUITests does); the chip's own focus return after Menu went with the chips.
// Screenshots go to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (T3).
final class SportBannerUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Build 2 (D9/D12): mid-glide of the banner strip nothing may hold focus for a moment; wait for it to land.
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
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

    /// Every time in the answer moved by the same amount, so "now" is the real clock.
    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if ["now", "start", "end", "observedAt"].contains(key), let number = inner as? Double {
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

    /// The front page, then (PIGTV_UI_TEST_OPEN_SPORT, once a launch) `sport`'s page pushed over it.
    private func launch(sport: String) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0427.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_F1"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_OPEN_SPORT"] = sport
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        // PIGTV_UI_TEST_OPEN_SPORT pushes the sport page 0.8 s after the home is up (the home has no chips).
        _ = app.descendants(matching: .any)["sport.front"].waitForExistence(timeout: 15)
        return app
    }

    /// 1.14.0: the test hook pushes the sport page while focus may still be in the tab bar; down into the page (as a
    /// viewer arriving there would be), so Up reaches the pills and Menu goes back.
    private func enterPage(_ app: XCUIApplication) {
        for _ in 0..<3 {
            let at = focused(app)
            guard !at.exists || at.frame.maxY <= 140 else { return }
            XCUIRemote.shared.press(.down)
            usleep(400_000)
        }
    }

    @MainActor
    func testASportPageOpensWithItsLeaguePills() throws {
        let app = try launch(sport: "Football")
        let any = app.descendants(matching: .any)
        let page = any["sport.page.Football"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Football's sport page")
        enterPage(app)
        // B2 (8 Dec 2026): no banner; the sport's title with its leagues as pills, in the order sent.
        XCTAssertFalse(any["sport.banner"].exists, "no banner")
        XCTAssertEqual(any["sport.page.title"].label, "Football")
        XCTAssertTrue(any["sport.page.pill.0"].label.hasPrefix("EPL"), any["sport.page.pill.0"].label)
        XCTAssertTrue(any["sport.page.pill.0"].label.hasSuffix("live"), "a league playing now: \(any["sport.page.pill.0"].label)")
        XCTAssertTrue(any["sport.page.pill.1"].label.hasPrefix("Champions League"))
        XCTAssertFalse(any["sport.page.pill.2"].exists)
        XCTAssertTrue(any["sport.page.league.EPL"].waitForExistence(timeout: 5), "opens on the league of the follow live")
        // Round 50 (rule 11): focus opens on the live game, not the pills.
        XCTAssertTrue(waitUntil(5) { !self.focused(app).identifier.hasPrefix("sport.page.pill.") }, focused(app).identifier)
        attach(app, "b2-sport-two-leagues")

        // The other pill flips the content below.
        for _ in 0..<8 where !focused(app).identifier.hasPrefix("sport.page.pill.") { XCUIRemote.shared.press(.up) }
        for _ in 0..<3 where focused(app).identifier != "sport.page.pill.1" { XCUIRemote.shared.press(.right) }
        XCTAssertEqual(focused(app).identifier, "sport.page.pill.1")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.league.Champions League"].waitForExistence(timeout: 5), "the league flipped")
        XCTAssertFalse(any["sport.page.league.EPL"].exists)
        XCTAssertTrue(any["sport.front.game.espn:soccer/uefa.champions:1"].exists, "its games as cards")
        attach(app, "b2-sport-league-flipped")

        // Back to the Sport home.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !page.exists }, "back on the Sport home")
    }

    @MainActor
    func testAOneLeagueSportHasItsTitleAndNoPills() throws {
        let app = try launch(sport: "Motorsport")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.page.Motorsport"].waitForExistence(timeout: 10), "Motorsport's sport page")
        // Round 50 (Mark): the catalogue has five motorsport leagues, so the sport's name even with F1 alone.
        XCTAssertEqual(any["sport.page.title"].label, "Motorsport")
        XCTAssertTrue(any["sport.page.pill.0"].exists, "round 50: one league, one pill")
        XCTAssertFalse(any["sport.page.pill.1"].exists)
        XCTAssertFalse(any["sport.banner"].exists, "no banner")
        XCTAssertTrue(any["sport.page.league.F1"].exists, "the F1 page under the title")
        XCTAssertTrue(any["f1.standings.drivers"].waitForExistence(timeout: 5), "the F1 page's standings (D-43: drivers and constructors apart)")
        XCTAssertTrue(any["f1.weekend"].exists, "the weekend's name heads its sessions")
        XCTAssertFalse(any["f1.following"].exists, "without its own header")
        attach(app, "b2-sport-one-league")
    }

    @MainActor
    func testAQuietSportShowsItsGamesAndATennisPageItsOwnContent() throws {
        var app = try launch(sport: "Basketball")
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.page.Basketball"].waitForExistence(timeout: 10))
        enterPage(app)
        XCTAssertTrue(any["sport.page.league.NBA"].waitForExistence(timeout: 5), "opens on the league with the next game")
        XCTAssertTrue(any["sport.front.game.espn:basketball/nba:2"].exists, "the league's next game, as a card")
        attach(app, "b2-sport-quiet")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !any["sport.page.Basketball"].exists })

        // PIGTV_UI_TEST_OPEN_SPORT opens one page a launch: Tennis in a second one.
        app.terminate()
        app = try launch(sport: "Tennis")
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.page.Tennis"].waitForExistence(timeout: 10), "a sport with nothing on has its page too")
        enterPage(app)
        // The page draws the league's own content (C-V's events, `sport.events.*`, or its games), or the off-season words
        // when the sport has nothing; never a blank page. Which of them is SportPageTests' (unit).
        let own = NSPredicate(format: "identifier BEGINSWITH 'sport.events.' OR identifier BEGINSWITH 'sport.page.league.' OR identifier == 'sport.page.offSeason' OR identifier == 'sport.league.empty'")
        let found = any.matching(own).firstMatch.waitForExistence(timeout: 10)
        if !found {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "tennis-page-tree"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(found, "the tennis page's own content")
        attach(app, "b2-sport-events")
        // 1.14.0: the test hook pushes the page with focus in the tab bar, and a page with nothing focusable keeps it
        // there (Menu from the tab bar leaves the app, it does not pop the page); the way back is checked when focus
        // reached the page. On Apple TV and iPad no control opens a sport page since 1.14.0 (pack decision).
        if focused(app).frame.maxY > 140 {
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(waitUntil(5) { !any["sport.page.Tennis"].exists }, "back on the front page")
        }
    }
}
#endif
