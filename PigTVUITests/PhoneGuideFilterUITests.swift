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
        let list = app.scrollViews["guide.onNow"]
        XCTAssertTrue(list.waitForExistence(timeout: 15), "On now list not shown")
        // 1.16.0 (the new cloud tier): the category is kept, so on a simulator that ran this test before, the Guide opened
        // on News and HBO was not there. Start from All channels.
        choose("All channels", in: app)
        XCTAssertTrue(logo("HBO", in: app).waitForExistence(timeout: 5), "fixture rows not shown")

        choose("News", in: app)

        XCTAssertTrue(logo("BBC News", in: app).waitForExistence(timeout: 5), "News row missing")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: logo("HBO", in: app))
        wait(for: [gone], timeout: 5)
    }

    @MainActor
    private func logo(_ channel: String, in app: XCUIApplication) -> XCUIElement { app.buttons["Schedule for \(channel)"].firstMatch }

    /// The Category button shows the chosen category; its list comes up from the bottom.
    @MainActor
    private func choose(_ name: String, in app: XCUIApplication) {
        let category = app.buttons["guide.category"].firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5), "no category button")
        if category.label == name { return }
        category.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.filter.' AND label == %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(name) in the list")
        row.tap()
        XCTAssertTrue(waitUntil(5) { category.exists && category.label == name }, "the category did not change")
    }

    /// The gestures a hosted test can't make: a hold opens the programme's sheet (and never also plays), a pull down on the
    /// sheet closes it, and the list still scrolls from a card.
    @MainActor
    func testAHoldOpensTheProgrammeAPullClosesItAndTheListScrolls() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = "all"
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.onNow.row.'")).element(boundBy: 1)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no channels")
        row.press(forDuration: 1.0)
        let record = app.buttons["card.record"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5), "no programme sheet")
        let status = app.descendants(matching: .any)["card.programme.status"].firstMatch
        let from = status.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 320)))
        XCTAssertTrue(waitUntil(5) { !record.exists }, "a pull down did not close it")
        let before = row.frame.minY
        app.swipeUp()
        XCTAssertTrue(waitUntil(5) { !row.exists || row.frame.minY < before - 50 }, "the list did not scroll")
    }
}
#endif
