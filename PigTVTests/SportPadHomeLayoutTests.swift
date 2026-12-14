import XCTest
@testable import PigTV

// 1.8.0: iPad-only layouts (the Apple TV keeps its own metrics), so these run on the iPad and iPhone simulators only.
#if os(iOS)

/// 1.8.0 (iPad parity, SPEC-1.8.0 A6, B, E): the iPad Sport home's one-screen maths at the four sizes, a busy day (24
/// games) and a quiet day (7). Before 1.8.0 the iPad drew the Apple TV page in landscape (one sideways row of fixed tiles,
/// 116 pt high, scrolling) and the iPhone page widened in portrait (a scrolling column): no grid, no link, no cap, so
/// none of these held (the types did not exist).
final class SportPadHomeLayoutTests: XCTestCase {
    private struct Size {
        let name: String
        let width: Double
        let height: Double
    }

    private let large = Size(name: "13-inch landscape", width: 1376, height: 1032)
    private let small = Size(name: "11-inch landscape", width: 1180, height: 820)
    private let largePortrait = Size(name: "13-inch portrait", width: 1032, height: 1376)
    private let smallPortrait = Size(name: "11-inch portrait", width: 820, height: 1180)

    private func layout(_ size: Size, games: Int) -> SportPadHomeLayout {
        SportPadHomeLayout.make(width: size.width, height: size.height, games: games)
    }

    // A6: margins, banner (B5: the same height in both orientations).
    func testMarginsAndBannerFollowTheScreenSize() {
        XCTAssertEqual(PadMetrics(width: 1376, height: 1032).margin, 24)
        XCTAssertEqual(PadMetrics(width: 1032, height: 1376).margin, 24)
        XCTAssertEqual(PadMetrics(width: 1180, height: 820).margin, 20)
        XCTAssertEqual(PadMetrics(width: 820, height: 1180).margin, 20)
        for size in [large, largePortrait] { XCTAssertEqual(layout(size, games: 24).bannerHeight, 220, size.name) }
        for size in [small, smallPortrait] { XCTAssertEqual(layout(size, games: 24).bannerHeight, 196, size.name) }
        XCTAssertEqual(layout(large, games: 3).bannerHeight, layout(large, games: 24).bannerHeight,
                       "B5: the banner never slims on a busy day")
    }

    // B, the table: tiles across, games shown on a busy day, the link.
    func testABusyDay() {
        let cases: [(Size, columns: Int, shown: Int, link: Bool)] = [
            (large, 4, 24, false),
            (small, 4, 16, true),
            (largePortrait, 3, 24, false),
            (smallPortrait, 3, 21, true),
        ]
        for (size, columns, shown, link) in cases {
            let layout = layout(size, games: 24)
            XCTAssertEqual(layout.columns, columns, size.name)
            XCTAssertEqual(layout.shown, shown, size.name)
            XCTAssertEqual(layout.showsLink, link, "\(size.name): B4, the link only when games are hidden")
        }
    }

    // B3/A1: tiles hug (90 on the 13-inch, 95 on the 11-inch), then grow to 108, never past it.
    func testTileHeightsHugThenGrowToTheCap() {
        XCTAssertEqual(layout(small, games: 24).tileHeight, 95, accuracy: 0.5, "11-inch landscape: the hug height")
        XCTAssertEqual(layout(largePortrait, games: 24).tileHeight, 108, accuracy: 0.01, "13-inch portrait: capped")
        let grown = layout(smallPortrait, games: 24).tileHeight
        XCTAssertGreaterThan(grown, 95, "11-inch portrait: the rows grow into the spare height")
        XCTAssertLessThanOrEqual(grown, 108)
        let busy = layout(large, games: 24).tileHeight
        XCTAssertGreaterThanOrEqual(busy, 90)
        XCTAssertLessThanOrEqual(busy, 108)
    }

    // IP8: a quiet day's tiles grow to their cap and the rest stays empty; no link.
    func testAQuietDay() {
        for size in [large, small, largePortrait, smallPortrait] {
            let layout = layout(size, games: 7)
            XCTAssertEqual(layout.shown, 7, size.name)
            XCTAssertFalse(layout.showsLink, size.name)
            XCTAssertEqual(layout.tileHeight, SportPadHomeLayout.tileCap, accuracy: 0.01, size.name)
        }
    }

    // A1: nothing below the screen: the grid ends above the link and the link above the sport buttons, at the foot.
    func testEverythingIsOnOneScreen() {
        for size in [large, small, largePortrait, smallPortrait] {
            for games in [0, 1, 7, 16, 24, 60] {
                let layout = layout(size, games: games)
                XCTAssertEqual(layout.buttonsTop, size.height - 68, "\(size.name): B6, the sport buttons at H - 68")
                XCTAssertLessThanOrEqual(layout.buttonsTop + SportPadHomeLayout.buttonHeight, size.height - 20)
                let limit = layout.showsLink ? layout.linkTop - PadMetrics.gap : layout.buttonsTop - PadMetrics.gap
                XCTAssertLessThanOrEqual(layout.gridBottom, limit + 0.01, "\(size.name), \(games) games")
                XCTAssertEqual(layout.labelTop, SportPadHomeLayout.bannerTop + layout.bannerHeight + 12,
                               "\(size.name): the live count 12 below the banner")
            }
        }
    }

    // B6: six sport buttons fill the row between the margins with 8 pt between them.
    func testSportButtonsSixAcross() {
        for size in [large, small, largePortrait, smallPortrait] {
            let layout = layout(size, games: 24)
            let row = 6 * layout.buttonWidth + 5 * PadMetrics.gap
            XCTAssertEqual(row, size.width - 2 * layout.metrics.margin, accuracy: 0.01, size.name)
        }
        XCTAssertEqual(SportPadHomeMetrics.chipLine("Next Tue 10:33 am", portrait: true), "Tue 10:33 am")
        XCTAssertEqual(SportPadHomeMetrics.chipLine("Next Tue 10:33 am", portrait: false), "Next Tue 10:33 am")
    }

    // B5: the banner's title and last-result strip.
    @MainActor
    func testBannerTitleAndStrip() {
        XCTAssertEqual(SportBannerPad.title(.large), 30)
        XCTAssertEqual(SportBannerPad.title(.small), 26)
        XCTAssertEqual(SportBannerPad.barHeight, 56)
        // Codex round 1 (low): the strip's result buttons are A6 touch targets.
        XCTAssertGreaterThanOrEqual(SportFrontBannerMetrics.pad(.small).tile, CGFloat(PadMetrics.minTarget))
        XCTAssertGreaterThanOrEqual(SportFrontBannerMetrics.pad(.large).tile, CGFloat(PadMetrics.minTarget))
    }

    // A2: a list in a card splits into columns before it would scroll.
    func testCardListsSplitBeforeScrolling() {
        XCTAssertEqual(PadCardWidth.columns(items: 12, row: 90, available: 600), 2, "6 rows of 90 fit 600")
        XCTAssertEqual(PadCardWidth.columns(items: 24, row: 90, available: 600), 3, "at most three columns")
        XCTAssertEqual(PadCardWidth.columns(items: 5, row: 90, available: 600), 1)
        XCTAssertEqual(PadCardWidth.wide.fitted(screen: 820), 780, "never wider than the screen less its margins")
        XCTAssertEqual(PadCardWidth.wide.fitted(screen: 1376), 960)
    }

    // Codex round 1 (high): a busy day's 24 games in the wide card fit on every size without scrolling or clipping. The
    // room is the card's inner size: width 960 (780 on the 11-inch upright) less 48, height (screen − 160) less 48 and the
    // title line (36).
    func testAllGamesCardFitsABusyDayOnEverySize() {
        typealias M = SportPadAllGamesMetrics
        let l11 = M.layout(items: 24, width: 912, height: 576)
        XCTAssertEqual(l11.columns, 4, "11-inch landscape: a fourth column, each 222 wide")
        XCTAssertEqual(l11.rows, 6)
        XCTAssertFalse(l11.scrolls)
        XCTAssertLessThanOrEqual(Double(l11.rows) * l11.row + Double(l11.rows - 1) * PadMetrics.gap, 576 + 0.001, "every row fits")
        XCTAssertGreaterThanOrEqual(l11.row, M.compactRow)
        let l13 = M.layout(items: 24, width: 912, height: 788)
        XCTAssertEqual(l13, M.Fit(columns: 3, rows: 8, row: 90, scrolls: false), "13-inch landscape: three columns at 90")
        let p11 = M.layout(items: 24, width: 732, height: 936)
        XCTAssertEqual(p11, M.Fit(columns: 3, rows: 8, row: 90, scrolls: false), "11-inch upright: too narrow for a fourth")
        XCTAssertTrue(M.layout(items: 60, width: 912, height: 576).scrolls, "only past four columns of 72 pt rows")
    }
}
#endif
