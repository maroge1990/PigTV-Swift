import XCTest
@testable import PigBase

// 1.8.0: iPad-only layouts (the Apple TV keeps its own metrics), so these run on the iPad and iPhone simulators only.
#if os(iOS)

/// 1.8.0 (iPad parity, SPEC-1.8.0 A6): the iPad's page metrics.
final class PadMetricsTests: XCTestCase {
    // A6: margins, the same in both orientations.
    func testMarginsFollowTheScreenSize() {
        XCTAssertEqual(PadMetrics(width: 1376, height: 1032).margin, 24)
        XCTAssertEqual(PadMetrics(width: 1032, height: 1376).margin, 24)
        XCTAssertEqual(PadMetrics(width: 1180, height: 820).margin, 20)
        XCTAssertEqual(PadMetrics(width: 820, height: 1180).margin, 20)
    }

    // A2: a list in a card splits into columns before it would scroll.
    func testCardListsSplitBeforeScrolling() {
        XCTAssertEqual(PadCardWidth.columns(items: 12, row: 90, available: 600), 2, "6 rows of 90 fit 600")
        XCTAssertEqual(PadCardWidth.columns(items: 24, row: 90, available: 600), 3, "at most three columns")
        XCTAssertEqual(PadCardWidth.columns(items: 5, row: 90, available: 600), 1)
        XCTAssertEqual(PadCardWidth.wide.fitted(screen: 820), 780, "never wider than the screen less its margins")
        XCTAssertEqual(PadCardWidth.wide.fitted(screen: 1376), 960)
    }
}
#endif
