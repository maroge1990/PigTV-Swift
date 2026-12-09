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
}
