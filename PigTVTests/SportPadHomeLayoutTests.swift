import SwiftUI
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
        // 1.11.1 (R2.1): 264 and 240 (were 220 and 196).
        for size in [large, largePortrait] { XCTAssertEqual(layout(size, games: 24).bannerHeight, 264, size.name) }
        for size in [small, smallPortrait] { XCTAssertEqual(layout(size, games: 24).bannerHeight, 240, size.name) }
        XCTAssertEqual(layout(large, games: 3).bannerHeight, layout(large, games: 24).bannerHeight,
                       "B5: the banner never slims on a busy day")
    }

    // B, the table: tiles across, games shown on a busy day, the link. 1.11.1 (R2.7): the 11-inch upright now fits all
    // 24 (it showed 21 and the link).
    func testABusyDay() {
        let cases: [(Size, columns: Int, shown: Int, link: Bool)] = [
            (large, 4, 24, false),
            (small, 4, 16, true),
            (largePortrait, 3, 24, false),
            (smallPortrait, 3, 24, false),
        ]
        for (size, columns, shown, link) in cases {
            let layout = layout(size, games: 24)
            XCTAssertEqual(layout.columns, columns, size.name)
            XCTAssertEqual(layout.shown, shown, size.name)
            XCTAssertEqual(layout.showsLink, link, "\(size.name): B4, the link only when games are hidden")
        }
    }

    // 1.11.1 (R2.7, with R1's content top): the most games one screen shows: 24 on the 13-inch landscape, 16 on the
    // 11-inch, 33 and 24 upright; the same on the 11-inch M4's 1210 x 834. Before, with 90 and 95 pt tiles under a 220/196
    // banner, the uprights showed 27 and 21.
    func testAFullDayFillsTheScreen() {
        let m4 = Size(name: "11-inch (M4) landscape", width: 1210, height: 834)
        let m4Portrait = Size(name: "11-inch (M4) portrait", width: 834, height: 1210)
        let cases: [(Size, shown: Int)] = [(large, 24), (small, 16), (m4, 16), (largePortrait, 33), (smallPortrait, 24),
                                           (m4Portrait, 24)]
        for (size, shown) in cases {
            let layout = layout(size, games: 60)
            XCTAssertEqual(layout.shown, shown, "\(size.name) (content top \(PadMetrics.contentTop))")
            XCTAssertTrue(layout.showsLink, size.name)
        }
    }

    // B3/A1: tiles hug (1.11.1 R2.7: 72 on the 13-inch, 76 on the 11-inch; were 90 and 95), then grow to 108, never past.
    func testTileHeightsHugThenGrowToTheCap() {
        XCTAssertEqual(SportPadHomeLayout.hug(.large), 72)
        XCTAssertEqual(SportPadHomeLayout.hug(.small), 76)
        let full = layout(largePortrait, games: 60)
        XCTAssertEqual(full.rows, 11)
        XCTAssertGreaterThanOrEqual(full.tileHeight, 72)
        XCTAssertLessThan(full.tileHeight, 76, "13-inch portrait, a full day: (about) the hug height")
        for size in [large, small, largePortrait, smallPortrait] {
            let hug = SportPadHomeLayout.hug(PadMetrics(width: size.width, height: size.height).size)
            for games in [24, 60] {
                let tile = layout(size, games: games).tileHeight
                XCTAssertGreaterThanOrEqual(tile, hug, "\(size.name), \(games) games")
                XCTAssertLessThanOrEqual(tile, SportPadHomeLayout.tileCap, "\(size.name), \(games) games")
            }
        }
        XCTAssertGreaterThan(layout(smallPortrait, games: 24).tileHeight, 76, "11-inch portrait: the rows grow into the spare height")
    }

    // 1.11.1 (R2.7): a tile's content fits its hug height: 6 pt above and below at 72, 8 at 76, around two team lines,
    // the 1 pt gap and the 22 pt time line (the venue and channel line has gone). Before, the tile drew that line and its
    // padding was 8 at every height (95 pt of content: 72 pt rows clipped it).
    @MainActor
    func testATileFitsItsHugHeight() {
        typealias T = SportPadTileMetrics
        let content = 2 * T.sideHeight + T.sidesGap + T.timeGap + SportRowTile.badgeHeight
        XCTAssertEqual(SportPadHomeLayout.tilePadding(72), 6)
        XCTAssertEqual(SportPadHomeLayout.tilePadding(76), 8)
        XCTAssertEqual(SportPadHomeLayout.tilePadding(108), 8)
        for size in [PadMetrics.Size.large, .small] {
            let hug = SportPadHomeLayout.hug(size)
            XCTAssertEqual(Double(content) + 2 * SportPadHomeLayout.tilePadding(hug), hug, "\(size)")
        }
        XCTAssertEqual(SportPadAllGamesMetrics.compactRow, SportPadHomeLayout.hug(.large), "the full list's compact row fits")
        if let source = SourceFiles.textIfAvailable("SportFrontPadPage.swift") {
            XCTAssertFalse(source.contains("game.venueName"), "the grid tile has no venue line")
        }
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
        XCTAssertEqual(SportBannerPad.barHeight, 88, "1.11.1 (R2.1): was 56")
        // Codex round 1 (low): the strip's result buttons are A6 touch targets.
        XCTAssertGreaterThanOrEqual(SportFrontBannerMetrics.pad(.small).tile, CGFloat(PadMetrics.minTarget))
        XCTAssertGreaterThanOrEqual(SportFrontBannerMetrics.pad(.large).tile, CGFloat(PadMetrics.minTarget))
    }

    // 1.11.1 (R2.2-R2.6): the Apple TV bar scaled. Ladder 240 (180 on a window under 900 wide) with 24 pt rows, a 20 pt
    // position column and a 6 pt bleed; 64 pt tiles with 36 pt logos, the open one 280 (200); the recording mark's disc 16
    // (under half the logo) with a 7 pt mark; 44 pt buttons. The Apple TV and the iPhone keep theirs. Before: ladder 120
    // with 15 pt rows, 44 pt tiles with 22 pt logos under a 22 pt disc, no narrow window and the styles' 36 pt buttons
    // (`pad(_:narrow:)`, the bleed, the disc and the button height did not exist).
    @MainActor
    func testTheBannerIsTheTVBarScaled() {
        for size in [PadMetrics.Size.large, .small] {
            let wide = SportFrontBannerMetrics.pad(size)
            let narrow = SportFrontBannerMetrics.pad(size, narrow: true)
            XCTAssertEqual(wide.ladderWidth, 240)
            XCTAssertEqual(narrow.ladderWidth, 180)
            XCTAssertEqual(wide.openTile, 280)
            XCTAssertEqual(narrow.openTile, 200)
            XCTAssertFalse(wide.dropsPast)
            XCTAssertTrue(narrow.dropsPast, "one past game fewer")
            for m in [wide, narrow] {
                XCTAssertEqual(m.barHeight, 88)
                XCTAssertEqual(m.ladderRow, 24)
                XCTAssertLessThanOrEqual(CGFloat(SportFrontBannerRules.ladderRows) * m.ladderRow
                                         + CGFloat(SportFrontBannerRules.ladderRows - 1) * PigSpacing.xxs, m.barHeight,
                                         "three rows fit the bar")
                XCTAssertEqual(m.ladderPos, 20)
                XCTAssertEqual(m.ladderBleed, 6)
                XCTAssertEqual(m.ladderRowPadding, m.ladderBleed, "the digits line up with the title's inset")
                XCTAssertEqual(m.barInset, m.topInset.leading)
                XCTAssertEqual(m.tile, 64)
                XCTAssertEqual(m.tile + 2 * PigSpacing.m, m.barHeight, "the tiles fill the bar")
                XCTAssertEqual(m.tileLogo, 36)
                XCTAssertEqual(m.chipPadding, 5)
                XCTAssertEqual(m.recDisc, 16)
                XCTAssertEqual(m.recMark, 7)
                XCTAssertLessThan(m.recDisc, m.tileLogo / 2, "the mark never covers the logo")
                XCTAssertEqual(m.buttonHeight, 44)
                XCTAssertEqual(m.topInset.bottom, 12, "the buttons 12 above the head's bottom edge")
                XCTAssertEqual(m.buttonWords(primary: true), 30)
                XCTAssertEqual(m.buttonWords(primary: false), 44 - 2 * PigSpacing.s)
            }
        }
        XCTAssertTrue(SportBannerPad.narrow(width: 834), "the 11-inch upright")
        XCTAssertTrue(SportBannerPad.narrow(width: 820))
        XCTAssertFalse(SportBannerPad.narrow(width: 1032), "the 13-inch upright")
        XCTAssertFalse(SportBannerPad.narrow(width: 1180))
        let standard = SportFrontBannerMetrics.standard
        XCTAssertNil(standard.buttonHeight)
        XCTAssertNil(standard.buttonWords(primary: true))
        XCTAssertEqual(standard.ladderBleed, 0)
        XCTAssertEqual(standard.ladderRowPadding, PigSpacing.s)
        XCTAssertEqual(standard.chipPadding, PigSpacing.xs)
        XCTAssertEqual(standard.recDisc, PigRecordingMarkMetrics.tileDisc)
        XCTAssertEqual(standard.recMark, PigRecordingMarkMetrics.tileMark)
        XCTAssertFalse(standard.dropsPast)
    }

    // Codex round 2 (medium): the ladder's full names (the name's priority, the value never cut) and the bleed are the
    // iPad banner's only; the Apple TV and the iPhone lay the row out exactly as before 1.11.1. Before this fix the shared
    // row gave every platform the name's priority and the fixed value (`ladderFullNames` did not exist).
    @MainActor
    func testTheLadderTextSizingIsTheIPadBannersOnly() throws {
        XCTAssertTrue(SportFrontBannerMetrics.pad(.large).ladderFullNames)
        XCTAssertTrue(SportFrontBannerMetrics.pad(.small, narrow: true).ladderFullNames)
        XCTAssertFalse(SportFrontBannerMetrics.standard.ladderFullNames)
        let source = try SourceFiles.text("SportFrontBanners.swift")
        let rows = try XCTUnwrap(source.range(of: "private func ladderRows("))
        let end = try XCTUnwrap(source.range(of: "private func tiles(", range: rows.upperBound..<source.endIndex))
        let body = String(source[rows.upperBound..<end.lowerBound])
        let full = try XCTUnwrap(body.range(of: "if m.ladderFullNames {"))
        let plain = try XCTUnwrap(body.range(of: "} else {", range: full.upperBound..<body.endIndex))
        let fullBranch = body[full.upperBound..<plain.lowerBound]
        XCTAssertTrue(fullBranch.contains("name.layoutPriority(1)"))
        XCTAssertTrue(fullBranch.contains("value.fixedSize()"))
        XCTAssertEqual(body.components(separatedBy: "layoutPriority").count - 1, 1, "the priority only on the iPad branch")
        XCTAssertEqual(body.components(separatedBy: "fixedSize").count - 1, 1, "the fixed value only on the iPad branch")
        XCTAssertFalse(body.contains(".padding(.leading, -m.ladderBleed)"), "no bleed padding on the standard row")
    }

    // 1.11.1 (item 2): the iPad's banners are one paging scroll that follows the finger and rests on a card, one a swipe;
    // the card it rests on becomes the current one, and the cards carry no drag of their own. Before, a drag on the top
    // moved nothing until it was lifted, then stepped one card (`SportBannerPaging` and the paging strip did not exist).
    func testTheBannersPageWithTheFinger() throws {
        let keys = ["Arsenal", "Chiefs", "Piastri"]
        XCTAssertEqual(SportBannerPaging.settled(on: "Chiefs", keys: keys, current: 0), "Chiefs", "the next card")
        XCTAssertEqual(SportBannerPaging.settled(on: "Arsenal", keys: keys, current: 1), "Arsenal", "the previous card")
        XCTAssertNil(SportBannerPaging.settled(on: "Arsenal", keys: keys, current: 0), "it rests where it was")
        XCTAssertNil(SportBannerPaging.settled(on: "Gone", keys: keys, current: 0), "a card no longer in the list")
        XCTAssertNil(SportBannerPaging.settled(on: nil, keys: keys, current: 0))
        let source = try SourceFiles.text("SportFrontBanners.swift")
        let strip = try XCTUnwrap(source.range(of: "private func pagingStrip("))
        let end = try XCTUnwrap(source.range(of: "#endif", range: strip.upperBound..<source.endIndex))
        let paging = source[strip.upperBound..<end.lowerBound]
        XCTAssertTrue(paging.contains(".scrollTargetBehavior(.viewAligned(limitBehavior: .always))"), "one card a swipe")
        XCTAssertTrue(paging.contains(".scrollPosition(id: $scrolledKey)"), "the card it rests on is known")
        XCTAssertFalse(paging.contains("DragGesture"))
        XCTAssertTrue(source.contains("enabled: live, paging: pages)"), "the iPad's cards carry no swipe gesture of their own")
    }

    // 1.11.1 (item 9): on the team colour every banner label is solid white (S6). On the iPad the second button (From
    // start beside Resume, Watched, Delete) took the touch secondary style's grey words; the Apple TV's style draws them
    // white. Before, the banner had no colour of its own for them (`secondaryWords` did not exist).
    @MainActor
    func testTheBannersSecondButtonIsWhiteOnTheTeamColour() throws {
        XCTAssertEqual(SportFrontBannerMetrics.pad(.large).secondaryWords, Color.pigMediaText)
        XCTAssertEqual(SportFrontBannerMetrics.pad(.small, narrow: true).secondaryWords, Color.pigMediaText)
        XCTAssertNil(SportFrontBannerMetrics.standard.secondaryWords, "the Apple TV and the iPhone as they were")
        let source = try SourceFiles.text("SportFrontBanners.swift")
        XCTAssertTrue(source.contains("let colour = primary ? nil : m.secondaryWords"), "the primary keeps its own words")
    }

    // 1.11.1 (R2.5): a narrow window's bar leaves out its oldest finished game, never the chosen one or the only one.
    func testANarrowBarDropsOnePastGame() {
        let bar = [true, true, true, false, false]
        XCTAssertEqual(SportBannerPad.droppedPast(finished: bar, open: 3), 0)
        XCTAssertEqual(SportBannerPad.droppedPast(finished: bar, open: nil), 0)
        XCTAssertNil(SportBannerPad.droppedPast(finished: bar, open: 0), "the chosen game stays")
        XCTAssertNil(SportBannerPad.droppedPast(finished: [true, false, false], open: 1), "the only result stays")
        XCTAssertNil(SportBannerPad.droppedPast(finished: [false, false], open: 0))
        XCTAssertNil(SportBannerPad.droppedPast(finished: [], open: nil))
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
    // room is the card's inner size: width 960 (780 on the 11-inch upright) less 48, height (screen − 200) less 48 and the
    // title line (36).
    func testAllGamesCardFitsABusyDayOnEverySize() {
        typealias M = SportPadAllGamesMetrics
        let l11 = M.layout(items: 24, width: 912, height: 536)
        XCTAssertEqual(l11.columns, 4, "11-inch landscape: a fourth column, each 222 wide")
        XCTAssertEqual(l11.rows, 6)
        XCTAssertFalse(l11.scrolls)
        XCTAssertLessThanOrEqual(Double(l11.rows) * l11.row + Double(l11.rows - 1) * PadMetrics.gap, 536 + 0.001, "every row fits")
        XCTAssertGreaterThanOrEqual(l11.row, M.compactRow)
        let l13 = M.layout(items: 24, width: 912, height: 748)
        XCTAssertEqual(l13, M.Fit(columns: 4, rows: 6, row: 90, scrolls: false), "13-inch landscape: four columns at 90")
        let p11 = M.layout(items: 24, width: 732, height: 896)
        XCTAssertEqual(p11, M.Fit(columns: 3, rows: 8, row: 90, scrolls: false), "11-inch upright: too narrow for a fourth")
        XCTAssertTrue(M.layout(items: 60, width: 912, height: 536).scrolls, "only past four columns of 72 pt rows")
    }
}
#endif
