import SwiftUI
import XCTest
@testable import PigBase

/// Round 53, F1 B (TV-TABS-DECISIONS.md): every Apple TV tab root leads with the pig (66 high, was 48) and a 46 pt title
/// (was 32), filter pills beside it (the chosen one on the rose selection tint). The splash lands on the pig
/// (#342, unchanged: it reads the mark's frame).
@MainActor
final class PigRootHeaderTests: XCTestCase {
    func testTheRootHeaderSizes() {
        #if os(tvOS) // the type roles are the television's (the header is the TV's)
        XCTAssertEqual(PigRootHeaderMetrics.markHeight, 66)
        XCTAssertEqual(PigRootHeaderMetrics.titleSize, 46)
        XCTAssertEqual(PigRootHeaderMetrics.pillSize, 26)
        XCTAssertEqual(PigPageHeaderMetrics.markHeight, 66, "the tab header is the root header on the TV")
        #endif
    }

    func testTheChosenPillIsTheRoseTint() {
        XCTAssertEqual(PigRootPillStyle.fill(selected: true, focused: false), Color.pigSelection)
        XCTAssertEqual(PigRootPillStyle.fill(selected: false, focused: false), Color.pigFillSecondary)
        XCTAssertEqual(PigRootPillStyle.fill(selected: true, focused: true), PigFocus.fill)
    }

    /// Build 2 (D2, D4): no Apple TV tab root draws the root header any more (the tab view's corner pig, PigCornerMark,
    /// is where the splash lands: PigCornerMarkTests), and the shared page header draws nothing on the TV.
    func testNoTabRootDrawsTheRootHeader() throws {
        for file in ["SettingsView.swift", "GuideView.swift", "RecordingsView.swift"] {
            let text = try SourceFiles.text(file) // read first: inside the assertion a skip would fail (tf/532)
            XCTAssertFalse(text.contains("PigRootHeader("), "\(file) still draws the root header")
        }
        let header = try SourceFiles.text("PigRootHeader.swift")
        XCTAssertFalse(header.contains(".splashLandingSpot("))
    }
}
