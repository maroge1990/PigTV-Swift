import XCTest

#if os(tvOS)
/// TV Guide categories (1.2.0, spec of 12 Dec 2026; server C-AB): the Guide's band leads with the Category button over the
/// day chips. Select opens the list card on the chosen row (All, Favourites, Sport, then the shown categories); Select on a
/// row chooses it and closes the card onto the button; Menu closes it with no change; "Edit categories…" opens Settings ›
/// TV Guide. There, Select shows or hides a category and the Guide's list follows at once. On the offline fixture
/// (PIGTV_UI_TEST_SCREEN=home, or settings-sport with PIGTV_UI_TEST_SETTINGS_PAGE=tvGuide). The replacement for the
/// one-line pill strip's tests (A17), which this redesign removes.
final class GuideCategoriesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The Guide's filter is stored on the simulator (pigtv.guide.filter): a test here that chose Favourites left the
    /// next suites' Guide on it. Each test ends by launching once on All.
    override func tearDown() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = "all"
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        app.terminate()
        super.tearDown()
    }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    /// A screenshot to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (mac-gate --shots).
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

    /// The Guide tab on the Home fixture, focus on the Category button.
    private func launchGuide(filter: String = "all", many: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = filter
        if many {
            app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
            app.launchEnvironment["PIGTV_UI_TEST_VERY_LONG_CATEGORY"] = "1" // the fixture adds the sixty extra after it
            app.launchEnvironment["PIGTV_UI_TEST_MANY_CATEGORIES"] = "1"
        }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].waitForExistence(timeout: 15))
        for _ in 0..<3 where !app.tabBars.buttons["TV Guide"].hasFocus {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(2) { app.tabBars.buttons["TV Guide"].hasFocus }
        }
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].hasFocus, "could not reach the TV Guide tab")
        let button = app.buttons["guide.category"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no Category button")
        for _ in 0..<6 where !button.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(2) { button.hasFocus } }
        XCTAssertTrue(button.hasFocus, "Down from the tab bar did not reach the Category button: \(focusedID(app))")
        return app
    }

    private func openCard(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["guide.categories"].waitForExistence(timeout: 5), "the card did not open")
    }

    /// C8: the band is the page's first row under the tab bar: the button (872 wide) over the day chips, the panel beside.
    @MainActor
    func testTheBandLeadsWithTheCategoryButtonOverTheDays() {
        let app = launchGuide()
        let button = app.buttons["guide.category"]
        XCTAssertEqual(button.label, "All")
        XCTAssertGreaterThan(button.frame.minY, app.tabBars.firstMatch.frame.maxY - 12, "the button is under the tab bar")
        XCTAssertEqual(button.frame.width, 872, accuracy: 16, "C8: half the band (the frame takes in the focus lift)")
        let now = app.buttons["guide.day.Now"]
        XCTAssertTrue(now.exists)
        XCTAssertGreaterThan(now.frame.minY, button.frame.maxY - 12, "the days sit under the button")
        XCTAssertEqual(now.frame.minX, button.frame.minX, accuracy: 12, "lined up on the left")
        XCTAssertFalse(app.descendants(matching: .any)["guide.days.heading"].exists, "no day heading")
        XCTAssertFalse(app.buttons["guide.filter.all"].exists, "no pill strip: the categories are in the card")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(2) { self.focusedID(app).hasPrefix("guide.day.") }, "Down from the button: \(focusedID(app))")
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(2) { button.hasFocus }, "Up from the days: \(focusedID(app))")
        attach(app, "guide-categories-band")
    }

    /// 1.6.1 (A4, #377): Up from the band's first row reaches the tab bar, and on any filter (Favourites included) Up
    /// from the button never sticks on the page. The old pill line's dead ends (build 2 D2) must not come back.
    @MainActor
    func testUpFromTheBandReachesTheTabBar() {
        for filter in ["all", "favourites"] {
            let app = launchGuide(filter: filter)
            let button = app.buttons["guide.category"]
            XCUIRemote.shared.press(.up)
            XCTAssertTrue(waitUntil(3) { app.tabBars.buttons["TV Guide"].hasFocus },
                          "\(filter): Up from the button: \(focusedID(app))")
            // Down from the tab bar lands by the tab's place (it can be the band's calendar first), as in launchGuide.
            for _ in 0..<6 where !button.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(2) { button.hasFocus } }
            XCTAssertTrue(button.hasFocus, "\(filter): back down to the button: \(focusedID(app))")
            XCUIRemote.shared.press(.down)
            XCTAssertTrue(waitUntil(2) { self.focusedID(app).hasPrefix("guide.day.") }, "\(filter): Down to the days: \(focusedID(app))")
            XCUIRemote.shared.press(.up)
            XCTAssertTrue(waitUntil(2) { button.hasFocus }, "\(filter): Up from the days: \(focusedID(app))")
            XCUIRemote.shared.press(.up)
            XCTAssertTrue(waitUntil(3) { app.tabBars.buttons["TV Guide"].hasFocus },
                          "\(filter): Up again from the button: \(focusedID(app))")
            app.terminate()
        }
    }

    /// C4: the card opens on the chosen row; Down then Select chooses Favourites and closes onto the button, which says it.
    @MainActor
    func testTheCardChoosesACategoryAndClosesOntoTheButton() {
        let app = launchGuide()
        openCard(app)
        XCTAssertTrue(waitUntil(3) { self.focusedID(app) == "guide.filter.all" }, "the card opened on \(focusedID(app))")
        XCTAssertTrue(app.buttons["guide.filter.all"].isSelected, "the chosen row is marked")
        XCTAssertTrue(app.buttons["guide.filter.sport"].exists, "the Sport row")
        XCTAssertFalse(app.buttons["guide.filter.1:sports"].exists, "a sport category is the Sport row, not listed again")
        XCTAssertTrue(app.buttons["guide.filter.1:movies"].exists)
        XCTAssertTrue(app.buttons["guide.categories.edit"].exists, "Edit categories… at the foot")
        attach(app, "guide-categories-card")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(2) { self.focusedID(app) == "guide.filter.favourites" }, "Down: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        let button = app.buttons["guide.category"]
        XCTAssertTrue(waitUntil(3) { !app.descendants(matching: .any)["guide.categories"].exists }, "the card stayed open")
        XCTAssertTrue(waitUntil(3) { button.hasFocus }, "focus did not return to the button: \(focusedID(app))")
        XCTAssertEqual(button.label, "Favourites")
    }

    /// C4: Menu closes the card with no change; the next open starts on the chosen row, scrolled to it.
    @MainActor
    func testMenuClosesTheCardWithNoChange() {
        let app = launchGuide(filter: "1:extra-40", many: true)
        let button = app.buttons["guide.category"]
        XCTAssertEqual(button.label, "Extra Category 40")
        openCard(app)
        XCTAssertTrue(waitUntil(3) { self.focusedID(app) == "guide.filter.1:extra-40" }, "opened on \(focusedID(app))")
        let row = focused(app).frame, card = app.descendants(matching: .any)["guide.categories"].frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(CGPoint(x: row.midX, y: row.midY)), "the chosen row is on screen")
        XCTAssertGreaterThan(card.height, 0)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { button.hasFocus }, "Menu did not close onto the button: \(focusedID(app))")
        XCTAssertEqual(button.label, "Extra Category 40", "Menu changes nothing")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { app.tabBars.buttons["TV Guide"].hasFocus }, "Menu from the button goes to the tab bar")
    }

    /// C5, C6: Edit categories… opens Settings › TV Guide; Select hides a category, which leaves the Guide's card at once.
    @MainActor
    func testEditCategoriesHidesOneAndTheGuideFollows() {
        let app = launchGuide()
        openCard(app)
        let edit = app.buttons["guide.categories.edit"]
        for _ in 0..<12 where !edit.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { edit.hasFocus } }
        XCTAssertTrue(edit.hasFocus, "could not reach Edit categories…: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        let movies = app.buttons["settings.categories.row.1:movies"]
        XCTAssertTrue(movies.waitForExistence(timeout: 8), "Settings › TV Guide did not open")
        XCTAssertTrue(app.staticTexts["Categories"].exists, "the page's heading")
        XCTAssertEqual(movies.value as? String, "On")
        for _ in 0..<8 where !movies.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { movies.hasFocus } }
        XCTAssertTrue(movies.hasFocus, "could not reach Movies: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(3) { (movies.value as? String) == "Off" }, "Select did not hide Movies")
        XCTAssertTrue(waitUntil(3) { !(movies.label.first?.isNumber ?? false) }, "a hidden row has no number: \(movies.label)")
        attach(app, "settings-tv-guide-categories")
        // Back to the tab bar (Menu), then Left along it to the TV Guide.
        let tabs = app.tabBars.firstMatch
        let onTabBar = { tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists }
        for _ in 0..<4 where !onTabBar() { XCUIRemote.shared.press(.menu); _ = waitUntil(1) { onTabBar() } }
        XCTAssertTrue(onTabBar(), "Menu did not reach the tab bar: \(focusedID(app))")
        for _ in 0..<6 where !app.tabBars.buttons["TV Guide"].hasFocus {
            XCUIRemote.shared.press(.left); _ = waitUntil(1) { app.tabBars.buttons["TV Guide"].hasFocus }
        }
        let button = app.buttons["guide.category"]
        for _ in 0..<6 where !button.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(2) { button.hasFocus } }
        XCTAssertTrue(button.hasFocus, "back on the Guide: \(focusedID(app))")
        openCard(app)
        XCTAssertFalse(app.buttons["guide.filter.1:movies"].exists, "a hidden category leaves the card")
        XCTAssertTrue(app.buttons["guide.filter.1:news"].exists)
    }

    /// C6, D14: hold Select lifts a shown row; Down moves it; Select drops it there.
    @MainActor
    func testHoldMovesACategory() {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "tvGuide"
        app.launch()
        let movies = app.buttons["settings.categories.row.1:movies"]
        XCTAssertTrue(movies.waitForExistence(timeout: 10), app.debugDescription)
        let news = app.buttons["settings.categories.row.1:news"]
        XCTAssertTrue(movies.label.hasPrefix("2, "), movies.label)
        for _ in 0..<14 where !movies.hasFocus {
            XCUIRemote.shared.press(focusedID(app) == "settings.menu.tvGuide" ? .select : .down)
            _ = waitUntil(1) { movies.hasFocus }
        }
        XCTAssertTrue(movies.hasFocus, "could not reach Movies: \(focusedID(app))")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(3) { movies.label.hasPrefix("3, ") && news.label.hasPrefix("2, ") },
                      "the move did not land: \(movies.label) / \(news.label)")
        attach(app, "settings-tv-guide-moved")
        // Kept: back to the menu and in again, the order holds (the model's list, not the move's drawing).
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { self.focusedID(app) == "settings.menu.tvGuide" }, "Menu: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { movies.exists && movies.label.hasPrefix("3, ") && news.label.hasPrefix("2, ") },
                      "the move was not kept: \(movies.label) / \(news.label)")
        // Menu during a move puts the row back.
        // The page opens on its first row (Sports), above News.
        XCTAssertTrue(waitUntil(3) { self.focusedID(app).hasPrefix("settings.categories.row.") }, "focus: \(focusedID(app))")
        for _ in 0..<4 where !news.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { news.hasFocus } }
        XCTAssertTrue(news.hasFocus, "could not reach News: \(focusedID(app))")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { news.label.hasPrefix("2, ") && movies.label.hasPrefix("3, ") },
                      "Menu did not put the row back: \(news.label) / \(movies.label)")
        XCTAssertTrue(news.exists, "Menu during a move stays on the page")
    }
}
#endif
