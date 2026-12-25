import SwiftUI
import XCTest
@testable import PigBase
@testable import SettingsUI
@testable import SportUI

/// The look review's Settings fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md).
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

    /// Codex: large text or a long address puts the value under its label, whole; it was one line with an ellipsis.
    @MainActor
    func testALongValueGoesUnderItsLabelWhole() {
        func height(_ value: String, _ size: DynamicTypeSize) -> CGFloat {
            UIHostingController(rootView: SettingsPadValueRow("Signed in as", value: value).environment(\.dynamicTypeSize, size))
                .sizeThatFits(in: CGSize(width: 340, height: 2_000)).height
        }
        XCTAssertEqual(height("mark", .large), SettingsPadColumns.rowHeight, accuracy: 0.5, "a short one stays on one line")
        XCTAssertGreaterThan(height("a-long-name@a-long-server-name.example", .accessibility3), height("m", .accessibility3) + 40)
    }

    /// Codex: Sign out's two buttons stay inside the half-width card of an iPad mini on its side.
    @MainActor
    func testTheAccountQuestionsButtonsStackInAHalfWidthCard() {
        func size(_ width: CGFloat) -> CGSize {
            UIHostingController(rootView: SettingsPadPair {
                Button("Stay signed in") {}.buttonStyle(SettingsPadButtonStyle(primary: true))
                Button("Sign out") {}.buttonStyle(SettingsPadButtonStyle())
            }).sizeThatFits(in: CGSize(width: width, height: 2_000))
        }
        XCTAssertLessThanOrEqual(size(330).width, 330)
        XCTAssertGreaterThan(size(330).height, size(400).height + 40)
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
}
