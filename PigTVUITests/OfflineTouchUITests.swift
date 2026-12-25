import XCTest

#if os(iOS)
/// #647: on iPhone and iPad the server step opened from the Offline screen has a Back button.
final class OfflineTouchUITests: XCTestCase {
    @MainActor
    func testADifferentServerOpensSignInAtTheServerAndBackReturns() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "unreachable"
        app.launch()
        let other = app.buttons["offline.otherServer"]
        XCTAssertTrue(other.waitForExistence(timeout: 10), app.debugDescription)
        other.tap()
        XCTAssertTrue(app.textFields["signin.address"].waitForExistence(timeout: 5), "Sign in should open at the server")
        app.buttons["signin.server.back"].tap()
        XCTAssertTrue(other.waitForExistence(timeout: 5), "Back should go back to the Offline screen")
    }
}
#endif
