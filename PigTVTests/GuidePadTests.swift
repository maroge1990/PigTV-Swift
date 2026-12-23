import XCTest
import UIKit
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import SportCore

/// 1.9.0 (iPad parity, part 2: the TV Guide; SPEC-1.9.0 G1–G4). Before 1.9.0 the iPad Guide had a header row, a details
/// strip, a line of category pills and Now / Earlier / Later / Search tools; a tap on a later programme or a
/// channel pushed a page, and none of these rules existed (the types did not), so every test here fails on the old code.
final class GuidePadTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()

    /// Monday 14 December 2026 (and the days after), Sydney time.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func programme(_ title: String, _ start: Date, _ end: Date) -> GuideProgramme {
        GuideProgramme(title: title, description: nil, startTime: start.timeIntervalSince1970 * 1000,
                       endTime: end.timeIntervalSince1970 * 1000)
    }

    // MARK: G4: the day chips and the lit one

    func testFourChipsAtLunchtime() {
        let chips = GuidePadDays.chips(now: date(14, 12, 40), calendar: calendar)
        XCTAssertEqual(chips.map(\.title), ["Now", "Tonight", "Tomorrow", "Wednesday"])
    }

    func testFourChipsAfterSixTheEveningIsNow() {
        // From 6 pm Tonight has gone (Now runs to midnight), so the next weekday comes in.
        let chips = GuidePadDays.chips(now: date(14, 19, 10), calendar: calendar)
        XCTAssertEqual(chips.map(\.title), ["Now", "Tomorrow", "Wednesday", "Thursday"])
    }

    func testTheLitChipFollowsTheVisibleStartAcrossSixAndMidnight() {
        let now = date(14, 12, 40)
        let chips = GuidePadDays.chips(now: now, calendar: calendar)
        func lit(_ start: Date) -> String? { GuidePadDays.lit(chips, visibleStart: start, now: now)?.title }
        XCTAssertEqual(lit(date(14, 12, 30)), "Now", "the live baseline (before now) is Now")
        XCTAssertEqual(lit(date(14, 17, 30)), "Now", "until 6 pm")
        XCTAssertEqual(lit(date(14, 18, 0)), "Tonight", "from 6 pm")
        XCTAssertEqual(lit(date(14, 23, 30)), "Tonight")
        XCTAssertEqual(lit(date(15, 0, 0)), "Tomorrow", "across midnight")
        XCTAssertEqual(lit(date(15, 18, 0)), "Tomorrow")
        XCTAssertEqual(lit(date(16, 9, 0)), "Wednesday")
        XCTAssertNil(lit(date(17, 9, 0)), "past the four chips nothing is lit")
        XCTAssertEqual(lit(date(13, 22, 0)), "Now", "panned into the past: still Now")
    }

    /// 1.11.1 (item 11): the strip follows the grid mid-scroll. A scroll offset (not yet snapped by the end of the pan) gives
    /// the half hour at the left edge, and the lit chip changes as the day boundary passes under it. Fails before:
    /// `GuidePadDays.edgeStart` did not exist (the strip read only the committed viewport, when scrolling stopped).
    func testTheLitChipFollowsTheLeftEdgeMidScroll() {
        let now = date(14, 12, 40)
        let chips = GuidePadDays.chips(now: now, calendar: calendar)
        let origin = date(14, 0)
        let metrics = GuideGridMetrics()
        func offset(_ time: Date) -> CGFloat { GuideGridMath.offsetX(forViewport: time, origin: origin, metrics: metrics) }
        func lit(_ time: Date) -> String? {
            GuidePadDays.lit(chips, visibleStart: GuidePadDays.edgeStart(offsetX: offset(time), origin: origin, metrics: metrics),
                             now: now)?.title
        }
        XCTAssertEqual(GuidePadDays.edgeStart(offsetX: offset(date(14, 19, 10)), origin: origin, metrics: metrics), date(14, 19, 10),
                       "a mid-scroll offset is the real edge time, to the minute (not the half-hour snap)")
        XCTAssertEqual(lit(date(14, 17, 59)), "Now", "17:59 is not yet Tonight")
        XCTAssertEqual(lit(date(14, 18, 0)), "Tonight", "18:00 is")
        XCTAssertEqual(lit(date(14, 23, 59)), "Tonight")
        XCTAssertEqual(lit(date(15, 0, 0)), "Tomorrow", "midnight is")
    }

    /// 1.11.1 (item 11, Codex round 2): the strip reads the live edge when there is one, else the committed viewport (which
    /// the live update never writes). The programmatic case (a chip jump) is covered by the grid ignoring scrolls that are
    /// neither dragging nor decelerating, and by the commit clearing the edge. Fails before: `visibleStart` did not exist.
    func testTheStripReadsTheLiveEdgeElseTheCommittedViewport() {
        let committed = date(14, 18, 0), edge = date(15, 0, 0)
        XCTAssertEqual(GuidePadDays.visibleStart(edge: edge, committed: committed), edge)
        XCTAssertEqual(GuidePadDays.visibleStart(edge: nil, committed: committed), committed)
    }

    /// 1.11.1 (item 11, fix check 1). Fails before: `allowsLiveEdge` did not exist (the guard was dragging || decelerating
    /// alone, so a jump over a running deceleration let the live edge back in).
    func testALiveEdgeNeverDrivesTheStripDuringAProgrammaticMove() {
        XCTAssertTrue(GuidePadDays.allowsLiveEdge(dragging: true, decelerating: false, programmatic: false))
        XCTAssertTrue(GuidePadDays.allowsLiveEdge(dragging: false, decelerating: true, programmatic: false))
        XCTAssertFalse(GuidePadDays.allowsLiveEdge(dragging: false, decelerating: true, programmatic: true), "a jump over a deceleration")
        XCTAssertFalse(GuidePadDays.allowsLiveEdge(dragging: false, decelerating: false, programmatic: false), "no finger")
    }

    /// 1.11.1 (item 11, fix check 2). Fails before: `suppressesLiveEdge` did not exist (every `setOffset`, a rotation's too,
    /// set the flag, and so skipped the gesture's commit; on the iPhone as well).
    func testOnlyAUserJumpOnTheIPadSuppressesTheLiveEdge() {
        XCTAssertTrue(GuidePadDays.suppressesLiveEdge(userJump: true, edgeEnabled: true))
        XCTAssertFalse(GuidePadDays.suppressesLiveEdge(userJump: false, edgeEnabled: true), "rotation, resize, day origin")
        XCTAssertFalse(GuidePadDays.suppressesLiveEdge(userJump: true, edgeEnabled: false), "the iPhone and the TV")
    }

    func testAfterSixNowRunsToMidnight() {
        let now = date(14, 19, 10)
        let chips = GuidePadDays.chips(now: now, calendar: calendar)
        XCTAssertEqual(GuidePadDays.lit(chips, visibleStart: date(14, 23, 30), now: now)?.title, "Now")
        XCTAssertEqual(GuidePadDays.lit(chips, visibleStart: date(15, 0, 0), now: now)?.title, "Tomorrow")
    }

    func testAChipMovesTheGridToItsTimeAndNowToThePresent() {
        let now = date(14, 12, 40)
        let chips = GuidePadDays.chips(now: now, calendar: calendar)
        XCTAssertEqual(GuidePadDays.target(chips[0], now: now.addingTimeInterval(90)), now.addingTimeInterval(90))
        XCTAssertEqual(GuidePadDays.target(chips[1], now: now), date(14, 18))
        XCTAssertEqual(GuidePadDays.target(chips[2], now: now), date(15, 18), "a day chip moves to its evening, as on the TV")
    }

    // MARK: G1: the tap rule

    func testATapOnNowWatchesAndAnythingElseOpensTheCard() {
        let now = date(14, 12, 40)
        XCTAssertEqual(GuideTapRule.tap(programme("News", date(14, 12), date(14, 13)), now: now), .watch)
        XCTAssertEqual(GuideTapRule.tap(programme("Later", date(14, 13), date(14, 14)), now: now), .card)
        XCTAssertEqual(GuideTapRule.tap(programme("Ended", date(14, 11), date(14, 12)), now: now), .card)
        XCTAssertEqual(GuideTapRule.tap(programme("Ends now", date(14, 12), date(14, 12, 40)), now: now), .card,
                       "a programme ending at this moment is no longer on")
        XCTAssertEqual(GuideTapRule.hold(programme("News", date(14, 12), date(14, 13))), .card, "touch and hold: the card")
    }

    func testTheProgrammeCardsWords() {
        let now = date(14, 12, 40)
        let live = programme("News", date(14, 12), date(14, 13))
        let later = programme("Film", date(15, 19, 30), date(15, 21))
        let ended = programme("Old", date(14, 10), date(14, 11))
        XCTAssertEqual(GuideProgrammeCardText.watchTitle(live, now: now), "Watch live")
        XCTAssertEqual(GuideProgrammeCardText.watchTitle(later, now: now), "Watch")
        XCTAssertNil(GuideProgrammeCardText.watchTitle(ended, now: now))
        XCTAssertTrue(GuideProgrammeCardText.status(live, now: now).hasSuffix("· 20 min left"))
        XCTAssertTrue(GuideProgrammeCardText.status(later, now: now, calendar: calendar).hasPrefix("Tomorrow · "))
        XCTAssertTrue(GuideProgrammeCardText.status(ended, now: now).hasPrefix("Ended · "))
        let list = [live, programme("Weather", date(14, 13), date(14, 13, 30)), later]
        XCTAssertEqual(GuideProgrammeCardText.next(after: live, in: list)?.title, "Weather")
    }

    // MARK: G2: the channel card's list

    func testTheChannelCardListsOnNowThenLaterTodayThenTheNextDays() {
        let now = date(14, 12, 40)
        let list = [
            programme("Ended", date(14, 10), date(14, 11)),
            programme("Tomorrow late", date(15, 21), date(15, 22)),
            programme("On now", date(14, 12), date(14, 13)),
            programme("Afternoon", date(14, 13), date(14, 14)),
            programme("Afternoon again", date(14, 13), date(14, 14)), // a second listing of one slot is drawn once
            programme("After midnight", date(15, 1), date(15, 2)),
            programme("Evening", date(14, 20), date(14, 21)),
            programme("Wednesday", date(16, 9), date(16, 10)),
        ]
        let schedule = GuideChannelCardSchedule.make(list, now: now, calendar: calendar)
        XCTAssertEqual(schedule.onNow?.title, "On now")
        XCTAssertEqual(schedule.sections.map(\.title), ["Later today", "Tomorrow", "Wed 16 Dec"])
        XCTAssertEqual(schedule.sections.map { $0.programmes.map(\.title) },
                       [["Afternoon", "Evening"], ["After midnight", "Tomorrow late"], ["Wednesday"]])
        XCTAssertEqual(schedule.programmes.first?.title, "On now", "on now first, then the rest in order")
        XCTAssertFalse(schedule.programmes.contains { $0.title == "Ended" })
    }

    func testAChannelWithNothingOnNowStartsWithLaterToday() {
        let now = date(14, 12, 40)
        let schedule = GuideChannelCardSchedule.make([programme("Later", date(14, 15), date(14, 16))], now: now,
                                                     calendar: calendar)
        XCTAssertNil(schedule.onNow)
        XCTAssertEqual(schedule.sections.map(\.title), ["Later today"])
    }

    func testTheChannelCardIsAFixedSevenTenthsOfTheScreen() {
        XCTAssertEqual(GuideChannelCardMetrics.height(screen: 1032), 722)
        XCTAssertEqual(GuideChannelCardMetrics.height(screen: 820), 574)
        XCTAssertEqual(GuideChannelCardMetrics.height(screen: 1376), 963)
        XCTAssertLessThanOrEqual(GuideChannelCardMetrics.height(screen: 1180), PadCardMetrics.maxHeight(screen: 1180))
    }

    // MARK: The page

    func testTheBandAndGridAtTheFourSizes() {
        let sizes: [(name: String, width: Double, height: Double, category: Double, chip: Double, span: TimeInterval, rows: Int)] = [
            ("13-inch landscape", 1376, 1032, 420, 219, 2 * 3600, 13),
            ("11-inch landscape", 1180, 820, 420, 172, 2 * 3600, 9),
            ("13-inch portrait", 1032, 1376, 420, 133, 90 * 60, 18),
            ("11-inch portrait", 820, 1180, 300, 112, 90 * 60, 15),
        ]
        for size in sizes {
            let layout = GuidePadLayout.make(width: size.width, height: size.height)
            XCTAssertEqual(layout.categoryWidth, size.category, size.name)
            XCTAssertEqual(layout.chipWidth, size.chip, accuracy: 0.001, size.name)
            XCTAssertEqual(layout.visibleDuration, size.span, size.name)
            XCTAssertEqual(layout.rowsShown, size.rows, size.name)
            // Band and grid share one right edge: both span the content width from the margin.
            let bandRight = layout.metrics.margin + layout.categoryWidth + 4 * (PadMetrics.gap + layout.chipWidth)
            XCTAssertEqual(bandRight, size.width - layout.metrics.margin, accuracy: 0.001, size.name)
        }
        XCTAssertEqual(GuidePadLayout.bandTop, 100)
        XCTAssertEqual(GuidePadLayout.timeTop, 160)
        XCTAssertEqual(GuidePadLayout.gridTop, 188)
    }

    /// Codex (rebase check): a narrow window (a split, Slide Over) gave the four chips what the fixed Category button left,
    /// under a point each at 375 wide. The button shrinks first; past that the band keeps full chips and scrolls.
    func testANarrowWindowKeepsEveryDayChipATouchTarget() {
        let half = GuidePadLayout.make(width: 590, height: 820)
        XCTAssertEqual(half.categoryWidth, 166, accuracy: 0.001)
        XCTAssertEqual(half.chipWidth, GuidePadLayout.minChipWidth, accuracy: 0.001)
        XCTAssertFalse(half.bandScrolls)
        let slim = GuidePadLayout.make(width: 375, height: 820)
        XCTAssertEqual(slim.categoryWidth, GuidePadLayout.minCategoryWidth)
        XCTAssertEqual(slim.chipWidth, GuidePadLayout.minChipWidth)
        XCTAssertTrue(slim.bandScrolls)
        XCTAssertEqual(slim.bandWidth, 140 + 4 * (88 + PadMetrics.gap), accuracy: 0.001)
        for width in stride(from: 320.0, through: 1376, by: 8) {
            let layout = GuidePadLayout.make(width: width, height: 1032)
            XCTAssertGreaterThanOrEqual(layout.chipWidth, PadMetrics.minTarget, "\(width)")
        }
    }

    #if os(iOS)
    func testTheIPadGridMetrics() {
        let was = PadIdiom.isPad
        defer { PadIdiom.isPad = was }
        PadIdiom.isPad = true
        let pad = GuideGridMetrics()
        XCTAssertEqual(pad.channelWidth, 102, "96 pt cells and a 6 pt gap")
        XCTAssertEqual(pad.rowHeight, 62, "56 pt rows and a 6 pt gap")
        XCTAssertEqual(pad.gap, 6)
        XCTAssertEqual(pad.headerHeight, 28, "the time header from y 160 to the grid at 188")
        PadIdiom.isPad = false
        let phone = GuideGridMetrics()
        XCTAssertEqual(phone.channelWidth, 90, "the iPhone's own: 84 pt cells and a 6 pt gap")
        XCTAssertEqual(phone.rowHeight, 52, "46 pt rows and a 6 pt gap")
        XCTAssertEqual(phone.headerHeight, 28)
    }

    /// #449 (1.20.1): a category's lift in Settings › TV Guide is the whole row (from its ≡ at the leading edge, the row's
    /// width and height) on a clear platter shaped as the row's rounded rect, with the app's lift (1.03, none under Reduce
    /// Motion; the rose ring). Fails on 1.20.0: no lift preview was given (`CategoryDragPreview` did not exist), so UIKit
    /// lifted the clear 44 × 52 handle on its default dark platter, the black box.
    @MainActor
    func testACategorysLiftIsTheWholeRowOnAClearPlatter() {
        let handle = CGRect(x: 0, y: 0, width: 44, height: 52)
        let row = CategoryDragPreview.rowRect(handle: handle, rowWidth: 400)
        XCTAssertEqual(row, CGRect(x: 0, y: 0, width: 400, height: 52), "the whole row, not the 44 × 52 handle")
        XCTAssertEqual(CategoryDragPreview.rowRect(handle: handle, rowWidth: 0).size, handle.size,
                       "a width not measured yet: never narrower than the handle")
        let parameters = CategoryDragPreview.parameters(row: row.size)
        XCTAssertEqual(parameters.backgroundColor, UIColor.clear, "a clear platter, not the default dark one")
        XCTAssertEqual(parameters.visiblePath?.bounds, CGRect(origin: .zero, size: row.size), "shown along the row")
        XCTAssertEqual(parameters.shadowPath?.bounds, CGRect(origin: .zero, size: row.size), "shadowed along the row")
        XCTAssertEqual(CategoryDragPreview.cornerRadius, PigRadius.card, "the row's own corners")
        XCTAssertEqual(CategoryDragPreview.liftScale(reduceMotion: false), 1.03, "the app's lift, as SportReorderLift")
        XCTAssertEqual(CategoryDragPreview.liftScale(reduceMotion: true), 1)
        XCTAssertGreaterThan(CategoryDragPreview.ringWidth, 0, "the rose ring")
    }
    #endif
}
