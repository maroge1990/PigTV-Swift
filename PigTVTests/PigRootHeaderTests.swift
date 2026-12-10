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

    /// #377: pills that fit lie in one row, `spacing` apart, untouched.
    func testPillsThatFitStayInOneRow() {
        let sizes = [CGSize(width: 100, height: 66), CGSize(width: 150, height: 66), CGSize(width: 80, height: 66)]
        let frames = PigRootPillFlow.frames(sizes, width: 600, spacing: 12)
        XCTAssertEqual(frames, [CGRect(x: 0, y: 0, width: 100, height: 66), CGRect(x: 112, y: 0, width: 150, height: 66),
                                CGRect(x: 274, y: 0, width: 80, height: 66)])
        XCTAssertEqual(PigRootPillFlow.size(of: frames), CGSize(width: 354, height: 66))
        XCTAssertEqual(PigRootPillFlow.frames(sizes, width: nil, spacing: 12), frames, "no width: one row")
        XCTAssertEqual(PigRootPillFlow.frames(sizes, width: .infinity, spacing: 12), frames, "infinite width: one row")
        XCTAssertEqual(PigRootPillFlow.size(of: PigRootPillFlow.frames([], width: 600, spacing: 12)), .zero, "no pills")
    }

    /// #377: a pill that does not fit starts a further row at the left, `spacing` below; a pill that ends exactly at the
    /// row's edge stays on its row.
    func testPillsWrapLeftAlignedWithThePillSpacing() {
        let pill = CGSize(width: 100, height: 66)
        // 100 + 12 + 100 + 12 + 100 = 324: three fit a 324 row exactly, the fourth wraps
        let frames = PigRootPillFlow.frames(Array(repeating: pill, count: 7), width: 324, spacing: 12)
        XCTAssertEqual(frames.map(\.minX), [0, 112, 224, 0, 112, 224, 0])
        XCTAssertEqual(frames.map(\.minY), [0, 0, 0, 78, 78, 78, 156])
        XCTAssertEqual(PigRootPillFlow.size(of: frames), CGSize(width: 324, height: 222), "three rows: 3 × 66 + 2 × 12")
        XCTAssertEqual(PigRootPillFlow.frames([pill, pill], width: 323, spacing: 12).map(\.minY), [0, 0],
                       "212 fits 323")
        XCTAssertEqual(PigRootPillFlow.frames([pill, pill], width: 211, spacing: 12).map(\.minY), [0, 78],
                       "212 does not fit 211")
    }

    /// #377 (Codex medium): a name wider than the row is capped at the row's width, on a row of its own.
    func testAPillWiderThanTheRowIsCappedAtIt() {
        let sizes = [CGSize(width: 100, height: 66), CGSize(width: 2000, height: 66), CGSize(width: 100, height: 66)]
        let frames = PigRootPillFlow.frames(sizes, width: 600, spacing: 12)
        XCTAssertEqual(frames, [CGRect(x: 0, y: 0, width: 100, height: 66), CGRect(x: 0, y: 78, width: 600, height: 66),
                                CGRect(x: 0, y: 156, width: 100, height: 66)])
        XCTAssertEqual(PigRootPillFlow.size(of: frames).width, 600, "nothing runs past the row")
        XCTAssertEqual(PigRootPillFlow.frames([CGSize(width: 2000, height: 66)], width: 600, spacing: 12),
                       [CGRect(x: 0, y: 0, width: 600, height: 66)], "first in its row: capped, no empty row before it")
    }
}
