import SwiftUI
import XCTest
@testable import PigTV

/// Round 53, F1 B (TV-TABS-DECISIONS.md): every Apple TV tab root leads with the pig (66 high, was 48) and a 46 pt title
/// (was 32), filter pills beside it (the chosen one on the rose selection tint) and a Search pill (magnifier and word,
/// 168 wide) on the right; Settings has none. The splash lands on the pig (#342, unchanged: it reads the mark's frame).
@MainActor
final class PigRootHeaderTests: XCTestCase {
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

    /// #377 (Codex high on 499): at most two rows. Pills that fit in two show whole, with no More.
    func testTheCutLeavesPillsThatFitInTwoRows() {
        let pill = CGSize(width: 100, height: 66) // three to a 324 row
        let six = Array(repeating: pill, count: 6)
        XCTAssertNil(PigRootPillFlow.cut(six, selected: 5, more: pill, width: 324, spacing: 12), "two full rows: no More")
        XCTAssertEqual(PigRootPillFlow.maxRows, 2)
    }

    /// #377: past two rows, the first pills that fit there with More after them.
    func testTheCutShowsTheFirstPillsAndMore() {
        let pill = CGSize(width: 100, height: 66)
        let seven = Array(repeating: pill, count: 7)
        XCTAssertEqual(PigRootPillFlow.cut(seven, selected: nil, more: pill, width: 324, spacing: 12), [0, 1, 2, 3, 4],
                       "five and More fill two rows")
        XCTAssertEqual(PigRootPillFlow.cut(seven, selected: 2, more: pill, width: 324, spacing: 12), [0, 1, 2, 3, 4],
                       "the chosen one shows already: no change")
        XCTAssertEqual(PigRootPillFlow.cut(Array(repeating: pill, count: 40), selected: nil, more: pill, width: 324,
                                           spacing: 12)?.count, 5, "however many there are, two rows")
    }

    /// #377: a chosen pill that would be hidden takes the last place; a wider one pushes out as many as it needs.
    func testTheChosenPillTakesTheLastPlace() {
        let pill = CGSize(width: 100, height: 66)
        var sizes = Array(repeating: pill, count: 7)
        XCTAssertEqual(PigRootPillFlow.cut(sizes, selected: 6, more: pill, width: 324, spacing: 12), [0, 1, 2, 3, 6])
        sizes[6] = CGSize(width: 210, height: 66)
        XCTAssertEqual(PigRootPillFlow.cut(sizes, selected: 6, more: pill, width: 324, spacing: 12), [0, 1, 2, 6],
                       "210 + 12 + More 100 fills the second row alone")
    }

    /// #377: with More, a long name counts at the cap (the page caps it there), so it shares its row with More.
    func testTheCutCountsALongNameAtTheCap() {
        let pill = CGSize(width: 100, height: 66)
        let sizes = [pill, CGSize(width: 1000, height: 66)] + Array(repeating: pill, count: 5)
        // 100 + 12 + 212 fills the first row; two and More the second
        XCTAssertEqual(PigRootPillFlow.cut(sizes, selected: 1, more: pill, width: 324, spacing: 12, cap: 212), [0, 1, 2, 3])
        XCTAssertEqual(PigRootPillFlow.cut(sizes, selected: 6, more: pill, width: 324, spacing: 12, cap: 212), [0, 1, 2, 6])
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

    /// A17: the Guide's categories are one line that scrolls: the chosen one is brought into view (the first at the
    /// leading edge, the last at the trailing edge, any other centred), and a pill never runs wider than a cap.
    func testTheGuideCategoryLineScrollsToTheChosenOne() {
        let ids = ["all", "favourites", "sport", "news"]
        XCTAssertEqual(GuideCategoryStrip.anchor("all", in: ids), .leading)
        XCTAssertEqual(GuideCategoryStrip.anchor("sport", in: ids), .center)
        XCTAssertEqual(GuideCategoryStrip.anchor("news", in: ids), .trailing)
        XCTAssertNil(GuideCategoryStrip.anchor("films", in: ids))
        XCTAssertEqual(GuideCategoryStrip.width(ideal: 120), 120)
        XCTAssertEqual(GuideCategoryStrip.width(ideal: 2200), GuideCategoryStrip.maxPill, "a very long name is cut short")
        XCTAssertEqual(GuideCategoryStrip.width(ideal: -4), 0)
    }
}
