import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// 1.20.0 (L2b, Mark's frozen spec): the All live games pop-up on the Apple TV and the iPad draws each game as the Sport
/// home's Live now card at fixed sizes (badge / team name / score: Apple TV 52 / 29 / 40, 13-inch iPad 46 / 25 / 36,
/// 11-inch 40 / 22 / 32), never derived from the card's or the pop-up's size, in an even 3-column grid like the
/// Recordings Library's whose visible area ends partway through the next row's badges. Fails before 1.20.0: there was
/// no `SportLiveGridRules` (the pop-up drew compact tiles whose sizes followed a 116 pt or 96 pt row).
final class SportLiveGridRulesTests: XCTestCase {
    private typealias R = SportLiveGridRules

    // MARK: The size table

    /// #454 (1.20.1, Board F, F1): the iPad's sizes are Board F's (13-inch 50 / 26 / 40, 11-inch 42 / 23 / 33) in the
    /// home's card family; the Apple TV's are unchanged. Fails before 1.20.1: the iPad drew 46 / 25 / 36 and 40 / 22 / 32.
    func testEachDeviceDrawsItsFixedSizes() {
        let table: [(R.Device, Double, Double, Double)] = [(.tv, 52, 29, 40), (.pad13, 50, 26, 40), (.pad11, 42, 23, 33)]
        for (device, badge, name, score) in table {
            let sizes = R.sizes(device)
            XCTAssertEqual(sizes.badge, badge, "\(device): badge")
            XCTAssertEqual(sizes.name, name, "\(device): team name")
            XCTAssertEqual(sizes.score, score, "\(device): score")
        }
        let thirteen = R.sizes(.pad13), eleven = R.sizes(.pad11)
        XCTAssertEqual([thirteen.topLine, thirteen.overs ?? 0, thirteen.padding, thirteen.side ?? 0, thirteen.bottom ?? 0, thirteen.tileHeight],
                       [17, 15, 13, 18, 12, 190])
        XCTAssertEqual([eleven.topLine, eleven.overs ?? 0, eleven.padding, eleven.side ?? 0, eleven.bottom ?? 0, eleven.tileHeight],
                       [15.5, 13.5, 12, 16, 11, 186])
        XCTAssertTrue(thirteen.spread && eleven.spread, "the home's card: rows evenly spaced")
        XCTAssertFalse(R.sizes(.tv).spread, "the Apple TV's pop-up unchanged")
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
            if s.spread {
                // #454 (F1): the card's fixed height; the top line, the rows and the foot evenly spaced in it.
                let gap = (s.tileHeight - s.padding - s.topLineHeight - (s.bottom ?? s.padding) - 2 * s.badge) / 3
                XCTAssertGreaterThan(gap, 0, "\(device): room between the rows")
                XCTAssertEqual(s.badgeTop, s.padding + s.topLineHeight + gap, accuracy: 0.001, "\(device)")
            } else {
                XCTAssertEqual(s.tileHeight, 2 * s.padding + s.topLineHeight + s.topGap + 2 * s.badge + s.sideGap, "\(device)")
                XCTAssertEqual(s.badgeTop, s.padding + s.topLineHeight + s.topGap, "\(device)")
            }
            XCTAssertGreaterThanOrEqual(s.topLineHeight, s.topLine * 1.2, "\(device): the top line's text fits")
            XCTAssertLessThanOrEqual(s.score * 1.2, s.sideHeight, "\(device): the score fits its row")
            XCTAssertLessThanOrEqual(s.name * 1.2, s.sideHeight, "\(device): the name fits its row")
        }
        XCTAssertEqual(R.sizes(.tv).tileHeight, 202)
        XCTAssertEqual(R.sizes(.pad13).tileHeight, 190)
        XCTAssertEqual(R.sizes(.pad11).tileHeight, 186)
    }

    // MARK: The 3-column grid

    func testThreeEvenColumnsLikeTheRecordingsLibrary() {
        XCTAssertEqual(R.columns, 3)
        XCTAssertEqual([0, 1, 3, 4, 6, 7, 10].map(R.rows), [0, 1, 1, 2, 2, 3, 4], "rows of three, filled across")
        // #460 (H1): the Library now spaces the Sport hub's cards by the hub's gap; the Apple TV pop-up keeps its 40.
        XCTAssertEqual(R.gap(.tv), 40, "the Apple TV pop-up's gap")
        XCTAssertEqual(R.gap(.pad13), 12, "#454 F1: the 13-inch pop-up's gap")
        XCTAssertEqual(R.gap(.pad11), 11)
        XCTAssertEqual(R.columnWidth(width: 912, gap: 16), 293, "three even columns, whole points")
        // #454 (F1) 13-inch landscape: the pop-up 1328 wide (the screen less 24 a side) less its padding (28 a side),
        // three cards of 416, 12 between; 11-inch 1162 less 24 a side, cards of 364, 11 between.
        let pad = R.pad(screenWidth: 1376, screenHeight: 1032, count: 12)
        XCTAssertEqual(pad.width, 1272)
        XCTAssertEqual(pad.columnWidth, 416)
        XCTAssertEqual(pad.inset, 0, "no focus room on the iPad")
        let eleven = R.pad(screenWidth: 1210, screenHeight: 834, count: 12)
        XCTAssertEqual(eleven.width, 1114)
        XCTAssertEqual(eleven.columnWidth, 364)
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

    /// The Apple TV: a list longer than the room shows the whole rows that fit and the next row down to the middle of
    /// its first badges: the visible area's foot falls inside that row's badges, never between rows or below them.
    func testTheNextRowIsCutThroughItsBadges() {
        let grid = R.tv(count: 30), room = R.tvRoom
        let s = grid.sizes
        let step = s.tileHeight + grid.gap
        XCTAssertTrue(grid.scrolls, "30 games scroll")
        XCTAssertLessThanOrEqual(grid.visibleHeight, room, "inside the room")
        XCTAssertGreaterThan(grid.visibleHeight + step, room, "as many whole rows as fit")
        let below = grid.visibleHeight - grid.inset
        let whole = Int((below / step).rounded(.down))
        XCTAssertGreaterThanOrEqual(whole, 1, "at least one whole row")
        let intoRow = below - Double(whole) * step
        XCTAssertEqual(intoRow, s.badgeTop + s.badge / 2, accuracy: 0.001, "through the badges' middle")
    }

    /// #454 (1.20.1, F1): the iPad pop-up is the screen less 24 pt a side (1328 x 984, 1162 x 786); a long list runs to
    /// its bottom edge (the room under the top padding and the header), so 12 whole games and part of the next row show
    /// on the 13-inch, 9 and part of the next on the 11-inch. Fails before 1.20.1: the pop-up was the wide PadCard (960
    /// wide, under the tab line's room) and its grid stopped through the next row's badges.
    func testTheIPadPopUpIsTheScreenLessItsMarginAndScrollsUnderItsFoot() {
        let thirteen = R.pad(screenWidth: 1376, screenHeight: 1032, count: 30)
        XCTAssertEqual([thirteen.popUpWidth, thirteen.popUpHeight, thirteen.popUpPadding, thirteen.popUpCorner],
                       [1328, 984, 28, 32])
        XCTAssertTrue(thirteen.scrolls)
        XCTAssertEqual(thirteen.visibleHeight, 984 - 28 - R.padHeader - R.padHeaderGap, "to the pop-up's foot")
        let step13 = thirteen.sizes.tileHeight + thirteen.gap
        XCTAssertEqual(Int(thirteen.visibleHeight / step13), 4, "12 whole games (four rows of three)")
        XCTAssertGreaterThan(thirteen.visibleHeight - 4 * step13, 0, "and part of the next row")

        let eleven = R.pad(screenWidth: 1210, screenHeight: 834, count: 30)
        XCTAssertEqual([eleven.popUpWidth, eleven.popUpHeight, eleven.popUpPadding, eleven.popUpCorner],
                       [1162, 786, 24, 28])
        let step11 = eleven.sizes.tileHeight + eleven.gap
        XCTAssertEqual(Int(eleven.visibleHeight / step11), 3, "9 whole games")
        XCTAssertGreaterThan(eleven.visibleHeight - 3 * step11, 0)

        // A window smaller than the pop-up (portrait): no wider or taller than it less the margin, cards narrower.
        let portrait = R.pad(screenWidth: 1032, screenHeight: 1376, count: 30)
        XCTAssertEqual(portrait.popUpWidth, 1032 - 48)
        XCTAssertEqual(portrait.popUpHeight, 984)
        XCTAssertLessThanOrEqual(3 * portrait.columnWidth + 2 * portrait.gap, portrait.width)
        XCTAssertEqual(portrait.sizes, R.sizes(.pad13), "the sizes never follow the frame")
    }

    func testAListThatFitsShowsEveryRowUncut() {
        let tv = R.tv(count: 3)
        XCTAssertFalse(tv.scrolls)
        XCTAssertEqual(tv.visibleHeight, 2 * tv.inset + R.sizes(.tv).tileHeight)
        let pad = R.pad(screenWidth: 1376, screenHeight: 1032, count: 6)
        XCTAssertFalse(pad.scrolls)
        XCTAssertEqual(pad.visibleHeight, 2 * 190 + 12, "the cards keep their height; the pop-up gets shorter")
        XCTAssertEqual(R.pad(screenWidth: 1376, screenHeight: 1032, count: 0).visibleHeight, 0)
        // Exactly the rows that fit with no next row: uncut.
        let four = R.pad(screenWidth: 1376, screenHeight: 1032, count: 12)
        XCTAssertEqual(four.rows, 4)
        XCTAssertFalse(four.scrolls, "four rows of 190 fit the 13-inch pop-up")
    }
}
