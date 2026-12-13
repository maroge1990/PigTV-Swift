import SwiftUI
import XCTest
@testable import PigTV

/// 1.6.2 (item 26, Mark 09:33Z): every pop-up's backdrop (the Watch card, the record pop-up, the channel chooser) is the
/// agreed board's (RQ1Ask: a dark 42 % scrim over a 14 px blur), so the page stays readable behind the card. It was a
/// regular frost under the page colour at 35 %, which nearly hid the page in light mode.
@MainActor
final class PigPopUpBackdropTests: XCTestCase {
    func testTheBackdropIsALightBlurUnderADarkScrim() {
        XCTAssertEqual(PigPopUpBackdrop.blur, .ultraThin, "a light blur, not the regular frost that hid the page")
        XCTAssertEqual(PigPopUpBackdrop.scrim, Color.pigMediaCanvas, "a dark scrim in both appearances, never the page colour")
        XCTAssertEqual(PigPopUpBackdrop.scrimOpacity, 0.4, accuracy: 0.03, "the board's scrim is about 42 %")
    }
}
