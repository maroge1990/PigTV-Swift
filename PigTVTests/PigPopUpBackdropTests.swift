import SwiftUI
import XCTest
@testable import PigBase

/// 1.6.2 (item 26, Mark 09:33Z): every pop-up's backdrop keeps the page readable behind the card. 1.12.0 (item 1, S16,
/// Mark 14 Dec): on the Apple TV it is the iPad's standard, the page blurred 6 pt under a 15 % media-canvas scrim with no
/// frost (drawn from a capture of the page: `PigPopUpMotion.backdropLook`); before, the TV's cover frosted the page
/// (ultraThinMaterial) under a 40 % scrim, so the TV assertions below failed. The iPhone keeps its cover backdrop.
@MainActor
final class PigPopUpBackdropTests: XCTestCase {
    #if os(tvOS)
    func testTheTVBackdropIsTheS16BlurUnderAFifteenPercentScrim() {
        XCTAssertEqual(PigPopUpBackdrop.scrim, Color.pigMediaCanvas, "a dark scrim in both appearances, never the page colour")
        XCTAssertEqual(PigPopUpMotion.dim(reduceTransparency: false), 0.15, accuracy: 0.0001)
        XCTAssertEqual(PigPopUpMotion.blur(.open, reduceTransparency: false), 6)
    }
    #else
    func testTheBackdropIsALightBlurUnderADarkScrim() {
        XCTAssertEqual(PigPopUpBackdrop.blur, .ultraThin, "a light blur, not the regular frost that hid the page")
        XCTAssertEqual(PigPopUpBackdrop.scrim, Color.pigMediaCanvas, "a dark scrim in both appearances, never the page colour")
        XCTAssertEqual(PigPopUpBackdrop.scrimOpacity, 0.4, accuracy: 0.03, "the board's scrim is about 42 %")
    }
    #endif
}
