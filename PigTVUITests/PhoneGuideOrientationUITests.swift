#if os(iOS)
import XCTest

/// 1.6.1 (B2, Codex second fix check on tf/510): the Guide's UI test screens (`guide`, `tab-guide`) kept the Guide's
/// sideways mask for the life of the process (`OrientationLock.fixtureGuide`), so a fixture launched sideways stayed
/// sideways on every other tab and could not check the portrait reset. The mask now holds only until the fixture's
/// Guide first reports itself showing.
final class PhoneGuideOrientationUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    @MainActor func testTheGuideFixtureLaunchedSidewaysTurnsUprightOnSettings() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("an iPhone only: an iPad turns everywhere") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-guide"
        app.launch()
        let settings = app.tabBars.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        let window = app.windows.firstMatch
        XCTAssertTrue(waitUntil(8) { window.frame.width > window.frame.height }, "the Guide stays sideways: \(window.frame)")
        settings.tap()
        XCTAssertTrue(waitUntil(8) { window.frame.width < window.frame.height }, "Settings turns the phone upright: \(window.frame)")
    }
}
#endif
