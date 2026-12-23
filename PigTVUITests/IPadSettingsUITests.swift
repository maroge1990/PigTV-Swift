import XCTest

// 1.11.0 R9 (iPad Settings), on the offline Settings › Sport fixture (PIGTV_UI_TEST_SCREEN=settings-sport): the right side
// is the live page, edited in place; a deeper step replaces it with "‹ Sport" above it and the tab bar stays; the menu rows
// each have a value line; TV Guide lists the categories in two columns. Runs at the 13-inch in landscape and the 11-inch
// upright (the orientation follows the simulator).
final class IPadSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(iOS)
    private var large: Bool { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 }
    private var device: String { large ? "ipad-13-landscape" : "ipad-11-portrait" }

    /// The fixture on `page`: the 13-inch in landscape, the 11-inch upright.
    private func launch(page: String, environment: [String: String] = [:]) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = large ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = page
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    /// The tab bar is on screen with its tabs (it stays on every Settings step).
    private func assertTheTabBarShows(_ app: XCUIApplication, _ step: String) {
        for tab in ["TV Guide", "Recordings"] {
            let button = app.buttons[tab].firstMatch
            XCTAssertTrue(button.exists && button.isHittable, "\(step): the tab bar's \(tab) is not on screen")
        }
    }
    #endif

    /// R9: a deeper step replaces the right side, with "‹ Sport" above; the tab bar stays. 1.16.0 (Mock 8): a sport opens
    /// Choose competitions (a pop-up). 1.19.0 (#436, Board D2): no Add a sport (every sport is a tile), so the page's one
    /// step is an older server's name picker, from "+ Add favourite" after the choice of sport.
    @MainActor
    func testADeeperStepShowsBackAndKeepsTheTabBar() throws {
        #if os(iOS)
        let app = try launch(page: "sport", environment: ["PIGTV_UI_TEST_NO_TEAM_IDS": "1"])
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"].firstMatch
        XCTAssertTrue(football.waitForExistence(timeout: 15), "the sport tiles")
        sleep(2) // the fixture's follows apply after the page appears
        let back = app.buttons["settings.back"]

        let add = app.buttons["settings.sport.favourite.add"]
        let chosen = app.buttons["settings.chooseSport.Football"]
        func openTheStep() {
            for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
            add.tap()
            XCTAssertTrue(chosen.waitForExistence(timeout: 5), "an older server's Add favourite asks for the sport first")
            chosen.tap()
        }
        openTheStep()
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.label == "Back to Sport", "the name picker is a step")
        XCTAssertGreaterThan(back.frame.minX, app.buttons["settings.menu.sport"].frame.maxX, "on the right side, beside the menu")
        assertTheTabBarShows(app, "Football's names")
        attach(app, "r9-step-follow-\(device)")
        back.tap()
        XCTAssertTrue(football.waitForExistence(timeout: 5), "back on the Sport page")
        XCTAssertFalse(back.exists, "no back link on the page itself")
        openTheStep()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the step again")
        app.buttons["settings.menu.account"].tap()
        XCTAssertTrue(waitUntil(5) { !back.exists }, "a menu row opens its page at its top")
        // Account shows the user and the server (the fixture is signed in to 127.0.0.1).
        // A LabeledContent row may read as one element: its name as the label, the value as its value.
        func shows(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
                .matching(NSPredicate(format: "NOT (identifier BEGINSWITH 'settings.menu.')")).firstMatch
        }
        XCTAssertTrue(shows("tester").waitForExistence(timeout: 5), "Signed in as")
        XCTAssertTrue(shows("127.0.0.1").exists, "the server")
        attach(app, "r9-account-\(device)")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
