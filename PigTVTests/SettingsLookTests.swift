import SwiftUI
import XCTest
@testable import PigBase
@testable import SettingsUI
@testable import SportUI

/// The look review's Settings, Search and setup fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md).
final class SettingsLookTests: XCTestCase {
    #if os(iOS)
    /// Mark, 22 Dec 2026: short rows two side by side, one column on an upright iPad. The page is the window less the menu
    /// (280), the columns' gap (12) and its own margins (20 each side).
    func testShortRowsGoTwoAcrossOnlyOnItsSide() {
        func columns(_ window: Double) -> Int { SettingsPadColumns.count(width: window - 280 - 12 - 40) }
        XCTAssertEqual(columns(1_376), 2, "13-inch")
        XCTAssertEqual(columns(1_180), 2, "11-inch")
        XCTAssertEqual(columns(1_133), 2, "iPad mini")
        XCTAssertEqual(columns(1_032), 1, "13-inch, upright")
        XCTAssertEqual(columns(820), 1, "11-inch, upright")
    }

    func testTheSideListStartsAtThePagesMarginAndTheContentsTop() {
        XCTAssertEqual(SettingsMetrics.menuPadding.top, 5, "SettingsPageBody's top margin")
        XCTAssertEqual(SettingsMetrics.menuLeading(margin: PadMetrics(width: 1_376, height: 1_032).margin), 24)
        XCTAssertEqual(SettingsMetrics.menuLeading(margin: PadMetrics(width: 1_180, height: 820).margin), 20)
    }
    #endif

    /// A category is a value (the text colour), not a label (grey), and VoiceOver reads its name alone.
    func testTheTVGuideSummaryDrawsItsCategoriesAsValues() {
        let line = SettingsSummaryLine(label: "", value: "Sports")
        XCTAssertEqual(line.spoken, "Sports")
    }

    func testSetupSaysAnotherDevice() {
        XCTAssertTrue(SignInMetrics.pairDetail.contains("on another device"), SignInMetrics.pairDetail)
        XCTAssertFalse(SignInMetrics.pairDetail.contains("phone"), SignInMetrics.pairDetail)
    }

    /// Sources: the glow follows the pig it is given, and the Search tab stands on the page's backdrop.
    func testTheGlowAndTheSearchTabsBackdrop() throws {
        XCTAssertTrue(try SourceFiles.text("SignInView.swift").contains("PigIdentityBackdrop(pigInkWidth: SignInMetrics.pigInk)"))
        XCTAssertTrue(try SourceFiles.text("SearchTabPad.swift").contains(".pigTabRootBackdrop()"))
    }
}
