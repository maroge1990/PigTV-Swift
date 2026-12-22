import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

// 1.8.0: iPad-only layouts (the Apple TV keeps its own metrics), so these run on the iPad and iPhone simulators only.
#if os(iOS)

/// 1.8.0 C (SPEC-1.8.0 C1–C8; board IP10FootballPage): the iPad sport page's one-screen layout (SportPadPageLayout.swift)
/// at the four sizes: the 13-inch (1376 x 1032) and the 11-inch (1180 x 820), each in landscape and portrait. Each test
/// names the old value it fails on.
final class SportPadPageLayoutTests: XCTestCase {
    private struct Size {
        let name: String
        let width: Double
        let height: Double
        var landscape: Bool { width > height }
        var layout: SportPadPageLayout { SportPadPageLayout(width: width, height: height, landscape: landscape) }
    }

    private let large = Size(name: "13-inch landscape", width: 1376, height: 1032)
    private let small = Size(name: "11-inch landscape", width: 1180, height: 820)
    private let largePortrait = Size(name: "13-inch portrait", width: 1032, height: 1376)
    private let smallPortrait = Size(name: "11-inch portrait", width: 820, height: 1180)
    private var all: [Size] { [large, small, largePortrait, smallPortrait] }
    private var landscapes: [Size] { [large, small] }
    private var portraits: [Size] { [largePortrait, smallPortrait] }

    /// The old iPad table: a 28 pt head row and rows (`SportSkeletonMetrics.tableRow`) with 4 pt above and below.
    private let oldTableRow = 28.0

    // MARK: A6, C1, C2, C3

    func testTheMarginIs24OnThe13InchAnd20OnThe11Inch() {
        // Old: the page's margin was PigSpacing.xl (24) on every iPad, so the 11-inch fails.
        XCTAssertEqual(large.layout.margin, 24)
        XCTAssertEqual(largePortrait.layout.margin, 24)
        XCTAssertEqual(small.layout.margin, 20)
        XCTAssertEqual(smallPortrait.layout.margin, 20)
    }

    func testTheTitleBlockStartsAtY100AndTheStripSits12BelowTheTitleLine() {
        for size in all {
            let layout = size.layout
            XCTAssertEqual(layout.backTop, 100, size.name)
            XCTAssertEqual(layout.titleBottom - layout.titleTop, 36, "C1: the title and the pills share a 36 pt line, \(size.name)")
            XCTAssertEqual(layout.stripTop - layout.titleBottom, 12, "C2, \(size.name)")
            XCTAssertEqual(layout.stripBottom - layout.stripTop, 48, "C2: 48 pt cells (old chips: 60), \(size.name)")
        }
    }

    func testGameRowsAre72InTwoColumnsOfFiveWith8Between() {
        // Old: SportSkeletonMetrics.gameRow was 92 on iPad (five rows 460 + 4 lines).
        XCTAssertEqual(SportPadPageLayout.gameRow, 72)
        XCTAssertEqual(SportPadPageLayout.rowsPerColumn, 5)
        XCTAssertEqual(SportPadPageLayout.gap, 8)
        for size in all {
            XCTAssertEqual(size.layout.gamesHeight, 5 * 72 + 4 * 8, size.name)
            XCTAssertEqual(size.layout.gamesTop - size.layout.stripBottom, 8, size.name)
        }
    }

    // MARK: C4, landscape

    func testTheLandscapeTableIs400Or340Wide24FromTheGames() {
        // Old: the side column was 359 pt with a 40 pt gutter on every iPad.
        XCTAssertEqual(large.layout.sideWidth, 400)
        XCTAssertEqual(small.layout.sideWidth, 340)
        for size in landscapes {
            let layout = size.layout
            XCTAssertEqual(layout.mainWidth + SportPadPageLayout.tableGap + layout.sideWidth, layout.contentWidth, accuracy: 0.001,
                           size.name)
        }
    }

    func testTheLandscapeTablesTwentyRowsEndOnTheGamesFootAndFitTheScreen() {
        for size in landscapes {
            let layout = size.layout
            let table = layout.table(rows: 20)
            XCTAssertEqual(table.columns, 1, "all 20 rows in one column beside the games, \(size.name)")
            XCTAssertEqual(table.perColumn, 20, size.name)
            XCTAssertTrue(table.fits, size.name)
            XCTAssertEqual(layout.tableBottom(table), layout.gamesBottom, accuracy: 0.5,
                           "C4: the table ends on the left column's foot, \(size.name)")
            XCTAssertLessThanOrEqual(layout.tableBottom(table), layout.foot, size.name)
            XCTAssertGreaterThanOrEqual(table.row, SportPadPageLayout.minTableRow, size.name)
            XCTAssertGreaterThanOrEqual(table.typeSize, PadMetrics.minType, "A6: type at least 12 pt, \(size.name)")
            // Old: 21 rows of 28 from the strip's top end 148 pt below the games' foot.
            let old = layout.stripTop + 8 + 21 * oldTableRow
            XCTAssertGreaterThan(abs(old - layout.gamesBottom), 0.5, "the old row height misses the foot, \(size.name)")
        }
    }

    // MARK: C5, portrait

    func testThePortraitTableSplitsTenAndTenBelowTheGamesAndItsFootIsOnScreen() {
        for size in portraits {
            let layout = size.layout
            let table = layout.table(rows: 20)
            XCTAssertEqual(table.columns, 2, size.name)
            XCTAssertEqual(table.perColumn, 10, "C5: 1–10 and 11–20, \(size.name)")
            XCTAssertEqual(layout.sideTop(), layout.gamesBottom + 16, size.name)
            XCTAssertTrue(table.fits, size.name)
            XCTAssertLessThanOrEqual(layout.tableBottom(table), layout.foot, size.name)
            XCTAssertLessThanOrEqual(table.row, SportPadPageLayout.maxTableRow, "C6: spare height stays empty, \(size.name)")
            // Old: the table's top sat under 92 pt game rows (five 460 + 4 lines) and a "Table" heading, 112 pt lower.
            XCTAssertLessThan(layout.sideTop(), layout.stripBottom + 5 * 92 + 4, size.name)
        }
    }

    func testAPortraitTableUnderTheGamesLinkStillFits() {
        for size in portraits {
            let layout = size.layout
            let table = layout.table(rows: 20, link: true)
            XCTAssertEqual(layout.sideTop(link: true), layout.gamesBottom + 8 + 20 + 16, size.name)
            XCTAssertLessThanOrEqual(layout.tableBottom(table, link: true), layout.foot, size.name)
        }
    }

    // MARK: C7, the other leagues' tables (#387)

    func testTheNFLConferenceFitsUnderItsHeadingAndButtonAtEverySize() {
        let above = SportPadPageLayout.above(heading: true, button: true)
        for size in all {
            let layout = size.layout
            let table = layout.table(rows: 16, above: above)
            XCTAssertTrue(table.fits, size.name)
            XCTAssertLessThanOrEqual(layout.tableBottom(table, above: above), layout.foot, size.name)
            if size.landscape {
                XCTAssertEqual(layout.tableBottom(table, above: above), layout.gamesBottom, accuracy: 0.5, size.name)
            }
        }
    }

    func testTheNFLPctAndTheAFLPercentageAreNoLongerCut() {
        // #387: the NFL's Pct in 35 pt (valueWidth 40 x 7/8) at 15 pt showed "1…"; the AFL's % in 40 pt showed "13…".
        let nfl = SportPadPageLayout.valueWidth(values: ["1.000", ".786", "Pct"], size: 13)
        XCTAssertGreaterThanOrEqual(nfl, SportPadPageLayout.textWidth("1.000", size: 13))
        XCTAssertLessThan(35, SportPadPageLayout.textWidth("1.000", size: 15), "the old width cut it")
        let afl = SportPadPageLayout.valueWidth(values: ["134.5", "98.2", "%"], size: 13)
        XCTAssertGreaterThanOrEqual(afl, SportPadPageLayout.textWidth("134.5", size: 13))
        XCTAssertLessThan(40, SportPadPageLayout.textWidth("134.5", size: 15), "the old width cut it")
        // Played, goal difference and points stay narrow.
        XCTAssertEqual(SportPadPageLayout.valueWidth(values: ["14", "+24", "−33", "GD"], size: 13), 32)
    }

    func testTheAFLsEighteenRowsFitAtEverySize() {
        for size in all {
            let layout = size.layout
            let table = layout.table(rows: 18)
            XCTAssertTrue(table.fits, size.name)
            XCTAssertLessThanOrEqual(layout.tableBottom(table), layout.foot, size.name)
        }
    }

    func testALongTableSplitsIntoMoreColumnsBeforeItWouldScroll() {
        // A 24-team table in a short space: old SportBounded scrolled it; now three columns.
        let table = SportPadPageLayout.fit(rows: 24, height: 300, minColumns: 1)
        XCTAssertGreaterThan(table.columns, 1)
        XCTAssertTrue(table.fits)
        XCTAssertLessThanOrEqual(table.height, 300)
    }

    func testTheTennisDrawSplitsInPortraitOnThe11Inch() {
        // Old: twelve 44 pt rows (and lines) in one column below the main area ran past the 11-inch's foot.
        let row = SportPadPageLayout.listRow + 1
        for size in all {
            let layout = size.layout
            let columns = layout.listColumns(lines: 12, row: row, top: layout.eventSideTop)
            let per = (12 + columns - 1) / columns
            XCTAssertLessThanOrEqual(layout.eventSideTop + Double(per) * row, layout.foot, size.name)
        }
        let layout = smallPortrait.layout
        XCTAssertGreaterThan(layout.eventSideTop + 12 * row, layout.foot, "one column runs past the 11-inch's foot")
        XCTAssertEqual(layout.listColumns(lines: 12, row: row, top: layout.eventSideTop), 2)
    }

    // MARK: C8

    func testTenGamesShowAndTheLinkIsNeverASlot() {
        let games = (1...16).map { Double($0) }
        let key: (Double) -> SportSkeletonText.PickKey = { SportSkeletonText.PickKey(start: $0, followed: false, phase: .upcoming) }
        let pad = SportPadPageLayout.trim(games, slots: 10, key: key)
        XCTAssertEqual(pad.shown.count, 10, "C8: the link sits below the games")
        XCTAssertTrue(pad.trimmed)
        // Old: the tenth slot was the "All 16 games ›" row.
        XCTAssertEqual(SportSkeletonText.pick(games, slots: 10, key: key).shown.count, 9)
    }

    func testTheFullListCardSplitsIntoColumnsBeforeItWouldScroll() {
        for size in all {
            let layout = size.layout
            let card = layout.card(items: 16, row: SportPadPageLayout.gameRow)
            XCTAssertFalse(card.scrolls, size.name)
            XCTAssertLessThanOrEqual(card.width, size.width - 2 * layout.margin, size.name)
            XCTAssertEqual(card.columns * card.perColumn >= 16, true, size.name)
        }
        XCTAssertEqual(small.layout.card(items: 16, row: SportPadPageLayout.gameRow).columns, 2)
        XCTAssertEqual(small.layout.card(items: 4, row: SportPadPageLayout.gameRow).columns, 1)
    }

    // A1: the golf board keeps its link on screen on the 11-inch in landscape (nine rows there, ten elsewhere).
    func testTheGolfBoardFitsTheElevenInchLandscape() {
        XCTAssertEqual(SportPadPageLayout(width: 1180, height: 820, landscape: true).golfRows, 9)
        XCTAssertEqual(SportPadPageLayout(width: 1376, height: 1032, landscape: true).golfRows, 10)
        XCTAssertEqual(SportPadPageLayout(width: 820, height: 1180, landscape: false).golfRows, 10)
    }

    // Codex round 2: 14 golfers in one card of rows (1 pt lines, not 8 pt gaps) fit the 11-inch landscape unscrolled.
    func testAFourteenPlayerGolfCardFitsWithoutScrolling() {
        let layout = SportPadPageLayout(width: 1180, height: 820, landscape: true)
        let card = layout.card(items: 14, row: SportPadPageLayout.listRow, minColumn: SportGolfTable.padRowWidth,
                               rowGap: SportPadPageLayout.rowLine)
        XCTAssertFalse(card.scrolls, "14 rows of 44 with 1 pt lines fit (\(card))")
        XCTAssertEqual(card.columns, 1)
    }

    // Codex round 1: a golf field's rows (five scores) never get columns narrower than they read at; the card widens.
    func testACardsColumnsAreNeverNarrowerThanTheirRows() {
        for size in all {
            let layout = size.layout
            let card = layout.card(items: 70, row: SportPadPageLayout.listRow, minColumn: SportGolfTable.padRowWidth)
            let inner = card.width - 2 * SportPadPageLayout.cardPadding
            let column = (inner - Double(card.columns - 1) * SportPadPageLayout.gap) / Double(card.columns)
            XCTAssertGreaterThanOrEqual(column + 0.001, SportGolfTable.padRowWidth, "\(size.name): \(card.columns) columns of \(column)")
            XCTAssertLessThanOrEqual(card.width, size.width - 2 * layout.margin, size.name)
        }
    }
}
#endif
