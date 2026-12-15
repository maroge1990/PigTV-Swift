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
    private func launch(page: String) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = large ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = page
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

    /// R9: the menu rows, each with a value line (no Diagnostics); Score delay changes on the right side, in place.
    @MainActor
    func testTheSportPageIsEditedInPlace() throws {
        #if os(iOS)
        let app = try launch(page: "sport")
        let any = app.descendants(matching: .any)
        let value = any["settings.sport.delay.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 15), "Score delay is on the Sport page itself")
        XCTAssertTrue(waitUntil(5) { value.label.contains("30 seconds") }, value.label)

        for (id, line) in [("sport", "2 sports"), ("tvGuide", "categories shown"), ("account", "tester"), ("appearance", ""),
                           ("labs", ""), ("about", "App ")] {
            let row = app.buttons["settings.menu.\(id)"]
            XCTAssertTrue(row.exists, "the menu's \(id) row")
            XCTAssertTrue(row.label.contains(", "), "\(id): its value line under the name: \(row.label)")
            if !line.isEmpty { XCTAssertTrue(row.label.contains(line), "\(id): \(row.label)") }
        }
        XCTAssertFalse(app.buttons["settings.menu.diagnostics"].exists, "Diagnostics is on the Apple TV only")
        attach(app, "r9-sport-\(device)")

        app.buttons["settings.sport.delay.more"].tap()
        XCTAssertTrue(waitUntil(5) { value.label.contains("40 seconds") }, "+10 changed the delay in place: \(value.label)")
        XCTAssertFalse(app.buttons["settings.back"].exists, "no other page opened")
        XCTAssertTrue(app.buttons["settings.sport.spoilerFree"].exists || app.switches["settings.sport.spoilerFree"].exists,
                      "still the Sport page")
        XCTAssertFalse(app.buttons["settings.sport.delay"].exists, "no Score delay row that opens a page")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R9: a sport's page, its Follow search and Add a sport replace the right side, with "‹ <back>" above; the tab bar stays.
    @MainActor
    func testADeeperStepShowsBackAndKeepsTheTabBar() throws {
        #if os(iOS)
        let app = try launch(page: "sport")
        let football = app.buttons["settings.sport.row.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 15), "the followed sports")
        sleep(2) // the fixture's follows apply after the page appears
        football.tap()

        let back = app.buttons["settings.back"]
        let stop = app.buttons["settings.sport.stop"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "‹ Sport above Football's page")
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "Football's page in place of the right side")
        XCTAssertEqual(back.label, "Back to Sport")
        XCTAssertLessThan(back.frame.maxY, stop.frame.minY, "the back link is above the step")
        XCTAssertGreaterThan(back.frame.minX, app.buttons["settings.menu.sport"].frame.maxX, "on the right side, beside the menu")
        XCTAssertTrue(app.buttons["settings.menu.sport"].isHittable, "the menu stays beside it")
        assertTheTabBarShows(app, "Football")
        attach(app, "r9-step-football-\(device)")

        let follow = app.buttons["settings.sport.follow"]
        for _ in 0..<6 where !(follow.exists && follow.isHittable) { app.swipeUp() }
        follow.tap()
        XCTAssertTrue(waitUntil(5) { back.exists && back.label == "Back to Football" }, "the search goes back to Football: \(back.label)")
        XCTAssertTrue(app.descendants(matching: .any)["settings.sport.search.field"].exists, "the search in place")
        assertTheTabBarShows(app, "Follow a team")
        back.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "back on Football")
        XCTAssertEqual(back.label, "Back to Sport")
        back.tap()
        XCTAssertTrue(football.waitForExistence(timeout: 5), "back on the Sport page")
        XCTAssertFalse(back.exists, "no back link on the page itself")

        let add = app.buttons["settings.sport.add"]
        for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
        add.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.label == "Back to Sport", "Add a sport is a step")
        assertTheTabBarShows(app, "Add a sport")
        attach(app, "r9-step-add-\(device)")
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

    /// R9: Settings › TV Guide lists the categories in two columns (down the left, then the right), each with ≡ and a switch.
    @MainActor
    func testTheTVGuideListsTheCategoriesInTwoColumns() throws {
        #if os(iOS)
        let app = try launch(page: "tvGuide")
        let any = app.descendants(matching: .any)
        let sports = any["settings.categories.row.1:sports"], movies = any["settings.categories.row.1:movies"]
        let news = any["settings.categories.row.1:news"], kids = any["settings.categories.row.1:kids"]
        XCTAssertTrue(sports.waitForExistence(timeout: 15), app.debugDescription)
        Thread.sleep(forTimeInterval: 1)
        attach(app, "r9-tvguide-\(device)")
        XCTAssertEqual(news.frame.minY, sports.frame.minY, accuracy: 2, "News heads the right column, level with Sports")
        XCTAssertGreaterThan(news.frame.minX, sports.frame.maxX - 1, "two columns: \(sports.frame) \(news.frame)")
        XCTAssertGreaterThan(movies.frame.minY, sports.frame.minY + 20, "Movies under Sports")
        XCTAssertEqual(movies.frame.minX, sports.frame.minX, accuracy: 2)
        XCTAssertEqual(kids.frame.minX, news.frame.minX, accuracy: 2)
        for id in ["sports", "movies", "news", "kids"] {
            XCTAssertTrue(any["settings.categories.handle.1:\(id)"].exists, "\(id): its ≡")
        }
        XCTAssertGreaterThan(sports.frame.minX, app.buttons["settings.menu.tvGuide"].frame.maxX, "beside the menu")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
