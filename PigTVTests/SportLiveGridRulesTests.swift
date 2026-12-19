import XCTest
@testable import PigTV

/// 1.20.0 (L2b, Mark's frozen spec): the All live games pop-up on the Apple TV and the iPad draws each game as the Sport
/// home's Live now card at fixed sizes (badge / team name / score: Apple TV 52 / 29 / 40, 13-inch iPad 46 / 25 / 36,
/// 11-inch 40 / 22 / 32), never derived from the card's or the pop-up's size, in an even 3-column grid like the
/// Recordings Library's whose visible area ends partway through the next row's badges. Fails before 1.20.0: there was
/// no `SportLiveGridRules` (the pop-up drew compact tiles whose sizes followed a 116 pt or 96 pt row).
final class SportLiveGridRulesTests: XCTestCase {
    private typealias R = SportLiveGridRules

    // MARK: The size table

    func testEachDeviceDrawsItsFixedSizes() {
        let table: [(R.Device, Double, Double, Double)] = [(.tv, 52, 29, 40), (.pad13, 46, 25, 36), (.pad11, 40, 22, 32)]
        for (device, badge, name, score) in table {
            let sizes = R.sizes(device)
            XCTAssertEqual(sizes.badge, badge, "\(device): badge")
            XCTAssertEqual(sizes.name, name, "\(device): team name")
            XCTAssertEqual(sizes.score, score, "\(device): score")
        }
    }

    /// The 13-inch and 11-inch split is the iPad's own rule (`PadMetrics.size`), in either orientation and for a
    /// window that is neither (Stage Manager: the nearer by its longer side).
    func testTheIPadSplitIsPadMetricsSize() {
        XCTAssertEqual(R.padDevice(width: 1376, height: 1032), .pad13, "13-inch landscape")
        XCTAssertEqual(R.padDevice(width: 1032, height: 1376), .pad13, "13-inch portrait")
        XCTAssertEqual(R.padDevice(width: 1180, height: 820), .pad11, "11-inch landscape")
        XCTAssertEqual(R.padDevice(width: 820, height: 1180), .pad11, "11-inch portrait")
        for (width, height) in [(1376.0, 1032.0), (1180.0, 820.0), (1300.0, 900.0), (1299.0, 900.0), (700.0, 1000.0)] {
            let large = PadMetrics(width: width, height: height).size == .large
            XCTAssertEqual(R.padDevice(width: width, height: height), large ? .pad13 : .pad11, "\(width) x \(height)")
        }
    }

    /// The sizes never follow the card or the pop-up: every window of one iPad size, and any tile size, draws the same.
    func testTheSizesNeverFollowTheCardOrThePopUp() {
        for (width, height) in [(1376.0, 1032.0), (1032.0, 1376.0), (1366.0, 1024.0)] {
            let grid = R.pad(screenWidth: width, screenHeight: height, count: 12)
            XCTAssertEqual(grid.sizes, R.sizes(.pad13), "\(width) x \(height)")
        }
        for (width, height) in [(1180.0, 820.0), (820.0, 1180.0), (1133.0, 744.0)] {
            XCTAssertEqual(R.pad(screenWidth: width, screenHeight: height, count: 12).sizes, R.sizes(.pad11), "\(width) x \(height)")
        }
        XCTAssertEqual(R.tv(count: 4).sizes, R.sizes(.tv))
        XCTAssertEqual(R.tv(count: 40).sizes, R.sizes(.tv))
        // The card metrics carry them whatever the tile's size (on the iPad the home card's live rows grow with it).
        for device in R.Device.allCases {
            let sizes = R.sizes(device)
            for (width, height) in [(233.0, 120.0), (293.0, 168.0), (496.0, 202.0), (700.0, 400.0)] {
                let metrics = SportHomeCardMetrics(width: CGFloat(width), height: CGFloat(height), fixed: sizes)
                XCTAssertEqual(Double(metrics.liveBadge), sizes.badge, "\(device) \(width) x \(height): badge")
                XCTAssertEqual(Double(metrics.liveName), sizes.name, "\(device) \(width) x \(height): name")
                XCTAssertEqual(Double(metrics.liveScore), sizes.score, "\(device) \(width) x \(height): score")
                XCTAssertEqual(Double(metrics.padding), sizes.padding)
                XCTAssertEqual(Double(metrics.topLine), sizes.topLine)
            }
        }
        // Without the fixed sizes the home's cards keep their own (`SportHomeRulesTests`: 13-inch 50 / 26 / 40).
        XCTAssertNil(SportHomeCardMetrics(width: 432, height: 185).fixed)
    }

    /// A tile is its fixed parts: padding, the top line, a gap, two side rows as tall as the badge with a gap, padding;
    /// the name and the score fit in a side row.
    func testATileIsItsFixedParts() {
        for device in R.Device.allCases {
            let s = R.sizes(device)
            XCTAssertEqual(s.tileHeight, 2 * s.padding + s.topLineHeight + s.topGap + 2 * s.badge + s.sideGap, "\(device)")
            XCTAssertEqual(s.badgeTop, s.padding + s.topLineHeight + s.topGap, "\(device)")
            XCTAssertGreaterThanOrEqual(s.topLineHeight, s.topLine * 1.2, "\(device): the top line's text fits")
            XCTAssertLessThanOrEqual(s.score * 1.2, s.sideHeight, "\(device): the score fits its row")
            XCTAssertLessThanOrEqual(s.name * 1.2, s.sideHeight, "\(device): the name fits its row")
        }
        XCTAssertEqual(R.sizes(.tv).tileHeight, 202)
        XCTAssertEqual(R.sizes(.pad13).tileHeight, 168)
        XCTAssertEqual(R.sizes(.pad11).tileHeight, 148)
    }

    // MARK: The 3-column grid

    func testThreeEvenColumnsLikeTheRecordingsLibrary() {
        XCTAssertEqual(R.columns, 3)
        XCTAssertEqual([0, 1, 3, 4, 6, 7, 10].map(R.rows), [0, 1, 1, 2, 2, 3, 4], "rows of three, filled across")
        XCTAssertEqual(R.gap(.tv), 40, "the Library's Apple TV gap")
        XCTAssertEqual(R.gap(.pad13), 16, "the Library's iPad gap")
        XCTAssertEqual(R.gap(.pad11), 16)
        #if os(tvOS)
        XCTAssertEqual(R.gap(.tv), Double(RecordedLayout.gap))
        #else
        XCTAssertEqual(R.gap(.pad13), Double(RecordedLayout.gap))
        #endif
        XCTAssertEqual(R.columnWidth(width: 912, gap: 16), 293, "13-inch: the wide card's 912 inside")
        XCTAssertEqual(R.columnWidth(width: 732, gap: 16), 233, "11-inch portrait: a 780 card")
        // 13-inch landscape: the wide card (960) less its padding (24 a side), three columns of 293, 16 between.
        let pad = R.pad(screenWidth: 1376, screenHeight: 1032, count: 12)
        XCTAssertEqual(pad.width, 912)
        XCTAssertEqual(pad.columnWidth, 293)
        XCTAssertEqual(pad.inset, 0, "no focus room on the iPad")
        // The Apple TV: the 1680 card less its 40 pt sides, the focus room round the grid, 40 between.
        let tv = R.tv(count: 12)
        XCTAssertEqual(tv.width, 1600)
        XCTAssertGreaterThan(tv.inset, 0, "#422: the scrolling grid keeps the tiles' focus room")
        for grid in [pad, tv, R.pad(screenWidth: 820, screenHeight: 1180, count: 12)] {
            let used = 3 * grid.columnWidth + 2 * grid.gap + 2 * grid.inset
            XCTAssertLessThanOrEqual(used, grid.width, "\(grid.device): three columns fit")
            XCTAssertGreaterThan(used, grid.width - 3, "\(grid.device): and fill the width (whole points)")
        }
    }

    // MARK: The next row cut through its badges

    /// A list longer than the room shows the whole rows that fit and the next row down to the middle of its first
    /// badges: the visible area's foot falls inside that row's badges, never between rows or below them.
    func testTheNextRowIsCutThroughItsBadges() {
        let grids: [(String, R.Grid, Double)] = [
            ("tv", R.tv(count: 30), R.tvRoom),
            ("13-inch landscape", R.pad(screenWidth: 1376, screenHeight: 1032, count: 30), 724),
            ("13-inch portrait", R.pad(screenWidth: 1032, screenHeight: 1376, count: 30), 1068),
            ("11-inch landscape", R.pad(screenWidth: 1180, screenHeight: 820, count: 30), 512),
            ("11-inch portrait", R.pad(screenWidth: 820, screenHeight: 1180, count: 30), 872),
        ]
        for (name, grid, room) in grids {
            let s = grid.sizes
            let step = s.tileHeight + grid.gap
            XCTAssertTrue(grid.scrolls, "\(name): 30 games scroll")
            XCTAssertLessThanOrEqual(grid.visibleHeight, room, "\(name): inside the room")
            XCTAssertGreaterThan(grid.visibleHeight + step, room, "\(name): as many whole rows as fit")
            // Where the foot falls in the next row.
            let below = grid.visibleHeight - grid.inset
            let whole = Int((below / step).rounded(.down))
            XCTAssertGreaterThanOrEqual(whole, 1, "\(name): at least one whole row")
            let intoRow = below - Double(whole) * step
            XCTAssertGreaterThan(intoRow, s.badgeTop, "\(name): below the next row's badge tops")
            XCTAssertLessThan(intoRow, s.badgeTop + s.badge, "\(name): above their feet")
            XCTAssertEqual(intoRow, s.badgeTop + s.badge / 2, accuracy: 0.001, "\(name): through the badges' middle")
        }
        // The 13-inch in landscape: 3 whole rows of 168 with 16 between, then 71 of the fourth (20 + 20 + 8 + 23).
        XCTAssertEqual(R.pad(screenWidth: 1376, screenHeight: 1032, count: 30).visibleHeight, 3 * 184 + 71)
    }

    func testAListThatFitsShowsEveryRowUncut() {
        let tv = R.tv(count: 3)
        XCTAssertFalse(tv.scrolls)
        XCTAssertEqual(tv.visibleHeight, 2 * tv.inset + R.sizes(.tv).tileHeight)
        let pad = R.pad(screenWidth: 1376, screenHeight: 1032, count: 6)
        XCTAssertFalse(pad.scrolls)
        XCTAssertEqual(pad.visibleHeight, 2 * 168 + 16)
        XCTAssertEqual(R.pad(screenWidth: 1376, screenHeight: 1032, count: 0).visibleHeight, 0)
        // Exactly the rows that fit with no next row: uncut.
        let four = R.pad(screenWidth: 1376, screenHeight: 1032, count: 12)
        XCTAssertEqual(four.rows, 4)
        XCTAssertEqual(four.scrolls, R.fullHeight(rows: 4, sizes: four.sizes, gap: four.gap) > 724)
    }
}
