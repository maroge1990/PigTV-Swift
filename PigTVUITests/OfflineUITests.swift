import XCTest

#if os(tvOS)
/// D-44 batch 6 (R5-Offline-TV): offline, the pig sits in a ring that empties until the next retry, with Try again (focused)
/// and Use a different server, which opens Sign in at the server (PIGTV_UI_TEST_SCREEN=unreachable).
final class OfflineUITests: XCTestCase {
    @MainActor
    func testADifferentServerOpensSignInAtTheServer() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "unreachable"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let tryNow = app.buttons["offline.tryNow"]
        XCTAssertTrue(tryNow.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.staticTexts["offline.countdown"].exists, "N11: the ring alone shows the wait")
        XCTAssertTrue(waitUntil(5) { tryNow.hasFocus }, "Try now should take the focus")
        let other = app.buttons["offline.otherServer"]
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil(5) { other.hasFocus })
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["signin.address"].waitForExistence(timeout: 5), "Sign in should open at the server")
        // #647: Menu goes back to the Offline screen (before: nothing did, and it no longer tried again).
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(tryNow.waitForExistence(timeout: 5), "Menu should go back to the Offline screen")
        XCTAssertFalse(app.textFields["signin.address"].exists)
    }
}
#endif
