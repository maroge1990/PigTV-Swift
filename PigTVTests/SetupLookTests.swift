import XCTest
@testable import SettingsUI

/// The look review's setup fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md).
final class SetupLookTests: XCTestCase {
    func testSetupSaysAnotherDevice() {
        XCTAssertTrue(SignInMetrics.pairDetail.contains("on another device"), SignInMetrics.pairDetail)
        XCTAssertFalse(SignInMetrics.pairDetail.contains("phone"), SignInMetrics.pairDetail)
    }

    /// The glow follows the pig it is given.
    func testTheGlowIsCentredOnThePig() throws {
        XCTAssertTrue(try SourceFiles.text("SignInView.swift").contains("PigIdentityBackdrop(pigInkWidth: SignInMetrics.pigInk)"))
    }
}
