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
        // 1.16.0: the first row, not HBO (the 7th): on a smaller iPhone (17e) HBO is below the fold and not in the tree
        XCTAssertTrue(list.staticTexts["Sky Sports Main Event"].waitForExistence(timeout: 5), "fixture rows not shown")

        // 1.16.0 (the cloud tier, once): News tapped before the menu had opened. Wait for it, and open again if needed.
        let news = app.buttons["News"].firstMatch
        for _ in 0..<3 where !news.exists {
            app.buttons["All channels"].firstMatch.tap()
            _ = news.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(news.exists, "the category menu did not open")
        news.tap()

        XCTAssertTrue(list.staticTexts["BBC News"].waitForExistence(timeout: 5), "News row missing")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: list.staticTexts["Sky Sports Main Event"])
        wait(for: [gone], timeout: 5)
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
