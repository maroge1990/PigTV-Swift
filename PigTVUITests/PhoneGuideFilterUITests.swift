import XCTest

#if os(iOS)
// Bug (16 Oct): on iPhone the On now list ignored a category change until another tab was visited
// and the Guide reappeared. The category observer was attached to the iPad/tvOS grid only.
// Run on an iPhone simulator (the tvOS tiers skip it): the offline guide fixture, no server.
final class PhoneGuideFilterUITests: XCTestCase {
    @MainActor
    func testChoosingACategoryRefreshesTheOnNowListAtOnce() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        let list = app.collectionViews["guide.onNow"]
        XCTAssertTrue(list.waitForExistence(timeout: 15), "On now list not shown")
        // 1.16.0 (the new cloud tier): the category is kept, so on a simulator that ran this test before, the Guide opened
        // on News and HBO was not there. Start from All channels.
        choose("All channels", in: app)
        XCTAssertTrue(list.staticTexts["HBO"].waitForExistence(timeout: 5), "fixture rows not shown")

        choose("News", in: app)

        XCTAssertTrue(list.staticTexts["BBC News"].waitForExistence(timeout: 5), "News row missing")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: list.staticTexts["HBO"])
        wait(for: [gone], timeout: 5)
    }

    /// The category menu's button shows the chosen category; its menu lists the categories as buttons.
    @MainActor
    private func choose(_ name: String, in app: XCUIApplication) {
        let menu = app.buttons.containing(.image, identifier: "line.3.horizontal.decrease.circle").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "no category menu")
        for _ in 0..<3 where menu.label != name {
            menu.tap()
            let item = app.buttons[name].firstMatch
            if item.waitForExistence(timeout: 3) { item.tap() }
            _ = waitUntil(3) { menu.label == name }
        }
        XCTAssertEqual(menu.label, name, "the category did not change")
    }

    /// #219 (Codex batch 4 round 2): a failed action from the On now context menu said nothing: the menu closed and the
    /// error was dropped. The fixture has no server, so Record this programme fails, and says so after the menu closes.
    @MainActor
    func testAFailedOnNowMenuActionSaysWhy() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        let list = app.collectionViews["guide.onNow"]
        XCTAssertTrue(list.waitForExistence(timeout: 15), "On now list not shown")
        let row = list.cells.element(boundBy: 1)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.2)
        let record = app.buttons["Record this programme"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5), "the menu offers Record this programme")
        record.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "the failure was not shown")
        // 1.16.0: tf/648 and tf/651 failed here. Record checks the recordings first, and the fixture (no server) fails that
        // check, so the alert says nothing was recorded (PageState's scheduleCheckFailed), not "schedule".
        let why = NSPredicate(format: "label CONTAINS[c] 'nothing was recorded' OR label CONTAINS[c] 'schedule'")
        XCTAssertTrue(alert.staticTexts.containing(why).firstMatch.exists, alert.debugDescription)
        alert.buttons["OK"].tap()
    }
}
#endif
