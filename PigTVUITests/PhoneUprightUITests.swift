#if os(iOS)
import XCTest

/// Mark, 22 Dec 2026: an iPhone is upright everywhere but the TV Guide and the player, so Sport and Recordings have one
/// iPhone layout each, chosen by the device and never by the width. The Pro Max is the one that matters: turned sideways
/// it reports a regular width, which used to pick the iPad's page. Run it on a Pro Max as well as the gate's iPhone.
final class PhoneUprightUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    @MainActor func testSportAndRecordingsStayUprightWhenThePhoneIsTurned() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("an iPhone only: an iPad turns everywhere") }
        for (screen, element) in [("home", "sport.front.carousel"), ("tab-recordings", "recordings.section.recorded")] {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
            app.launch()
            let page = app.descendants(matching: .any)[element].firstMatch
            XCTAssertTrue(page.waitForExistence(timeout: 15), "\(screen): the iPhone's page")
            let window = app.windows.firstMatch
            for turned in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
                XCUIDevice.shared.orientation = turned
                XCTAssertFalse(waitUntil(4) { window.frame.width > window.frame.height }, "\(screen) turned sideways: \(window.frame)")
                XCTAssertTrue(page.exists, "\(screen): still the iPhone's page")
            }
            app.terminate()
        }
    }
}
#endif
