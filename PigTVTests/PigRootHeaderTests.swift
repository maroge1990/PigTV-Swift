import SwiftUI
import XCTest
@testable import PigTV

/// Round 53, F1 B (TV-TABS-DECISIONS.md): every Apple TV tab root leads with the pig (66 high, was 48) and a 46 pt title
/// (was 32), filter pills beside it (the chosen one on the rose selection tint) and a Search pill (magnifier and word,
/// 168 wide) on the right; Settings has none. The splash lands on the pig (#342, unchanged: it reads the mark's frame).
@MainActor
final class PigRootHeaderTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("PigTV")

    func testTheRootHeaderSizes() {
        #if os(tvOS) // the type roles are the television's (the header is the TV's)
        XCTAssertEqual(PigRootHeaderMetrics.markHeight, 66)
        XCTAssertEqual(PigRootHeaderMetrics.titleSize, 46)
        XCTAssertEqual(PigRootHeaderMetrics.pillSize, 26)
        XCTAssertEqual(PigRootHeaderMetrics.searchWidth, 168)
        XCTAssertEqual(PigPageHeaderMetrics.markHeight, 66, "the tab header is the root header on the TV")
        #endif
    }

    func testTheChosenPillIsTheRoseTint() {
        XCTAssertEqual(PigRootPillStyle.fill(selected: true, focused: false), Color.pigSelection)
        XCTAssertEqual(PigRootPillStyle.fill(selected: false, focused: false), Color.pigFillSecondary)
        XCTAssertEqual(PigRootPillStyle.fill(selected: true, focused: true), PigFocus.fill)
    }

    func testTheSplashLandsOnTheRootPigAndSettingsHasNoSearch() throws {
        let header = try String(contentsOf: Self.sources.appendingPathComponent("PigRootHeader.swift"), encoding: .utf8)
        XCTAssertTrue(header.contains(".splashLandingSpot(title)"))
        let settings = try String(contentsOf: Self.sources.appendingPathComponent("SettingsView.swift"), encoding: .utf8)
        XCTAssertTrue(settings.contains("PigRootHeader(title: \"Settings\", search: false)"))
    }

    #if os(tvOS)
    /// #377: the pill row slides only to bring the focused pill into view, never past its overflow, and not at all when
    /// the pills fit.
    func testThePillRowSlidesToTheFocusedPill() {
        let width: CGFloat = 600
        func shift(_ from: CGFloat, _ minX: CGFloat, _ maxX: CGFloat, content: CGFloat = 1000) -> CGFloat {
            PigRootPillRowSpace.shift(from, toShow: CGRect(x: minX, y: 0, width: maxX - minX, height: 66), width: width,
                                      contentWidth: content)
        }
        XCTAssertEqual(shift(0, 100, 200), 0, "in view: no slide")
        XCTAssertEqual(shift(0, 650, 750), 150, "past the right edge: slides until its right edge shows")
        XCTAssertEqual(shift(400, 100, 200), 100, "past the left edge: slides back to its left edge")
        XCTAssertEqual(shift(0, 900, 1100), 400, "never past the overflow")
        XCTAssertEqual(shift(0, 500, 700, content: 550), 0, "the pills fit: no slide")
    }

    /// #377: no header pill sits in a ScrollView: from one, Up never reached the tab bar (TabSwitchUITests).
    func testTheGuidePillsAreNotInAScrollView() throws {
        let guide = try String(contentsOf: Self.sources.appendingPathComponent("GuideView.swift"), encoding: .utf8)
        let header = try XCTUnwrap(guide.range(of: "PigRootHeader(title: \"TV Guide\")"))
        let end = try XCTUnwrap(guide.range(of: ".searchFocus(", range: header.upperBound..<guide.endIndex))
        XCTAssertFalse(guide[header.upperBound..<end.lowerBound].contains("ScrollView("))
    }
    #endif
}
