import XCTest
import SwiftUI
@testable import PigTV

/// Round 53 (TV-TABS-DECISIONS.md), the Apple TV Guide: F3 B the day strip (Now, Tonight, Tomorrow, the weekdays to seven
/// days (no recording dots since 1.4.2); Play/Pause returns to Now; Earlier / Later / Jump to… gone), F2 A the focused programme's
/// display-only panel, the 84 pitch grid. Before build 467 the Guide had a Now / Earlier / Later / Jump to… tool row and
/// a strip with a Details button.
final class GuideDayStripTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testTheChipsAtLunchtime() {
        // Wed 9 Dec 2026, 12:40 pm (the mock's sample time)
        let now = date(9, 12, 40)
        let chips = GuideDayStrip.chips(now: now, calendar: calendar)
        XCTAssertEqual(chips.map(\.title), ["Now", "Tonight", "Tomorrow", "Friday", "Saturday", "Sunday", "Monday", "Tuesday"])
        XCTAssertEqual(chips[0].detail, "12:40 pm")
        XCTAssertEqual(chips[1].detail, "From 6:00 pm")
        XCTAssertEqual(chips[2].detail, "Thu 10 Dec")
        XCTAssertEqual(chips[3].detail, "Fri 11 Dec")
        XCTAssertEqual(chips[0].target, now)
        XCTAssertEqual(chips[1].target, date(9, 18))
        XCTAssertEqual(chips[2].target, date(10, 18), "a day chip moves to its evening")
        XCTAssertEqual(chips.last?.span.upperBound, date(16, 0), "seven days")
    }

    /// Codex round 1, M2: a clock tick keeps every chip's identity, so the focused Now chip is not rebuilt.
    func testChipIdentitiesHoldAcrossAClockTick() {
        let before = GuideDayStrip.chips(now: date(9, 12, 40), calendar: calendar)
        let after = GuideDayStrip.chips(now: date(9, 12, 40).addingTimeInterval(30), calendar: calendar)
        XCTAssertEqual(before.first?.id, "now")
        XCTAssertEqual(before.first?.id, after.first?.id, "the Now chip keeps its id")
        XCTAssertEqual(before.map(\.id), after.map(\.id))
        XCTAssertEqual(Set(before.map(\.id)).count, before.count, "ids are unique")
    }

    /// Codex round 1, M3: the chosen chip and the heading come from the committed viewport alone, so a reset to the live
    /// baseline after Tomorrow (a category change) chooses Now again; the slot changes whenever the choice can.
    func testTheChosenChipFollowsTheViewport() {
        let now = date(9, 12, 40)
        let chips = GuideDayStrip.chips(now: now, calendar: calendar)
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: date(10, 18))?.title, "Tomorrow")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: max(date(9, 12, 30), now))?.title, "Now", "back at the live baseline")
        XCTAssertEqual(GuideDayStrip.heading(viewport: date(10, 18), now: now, calendar: calendar).title, "Tomorrow")
        XCTAssertEqual(GuideDayStrip.heading(viewport: now, now: now, calendar: calendar).title, "Today")
        XCTAssertEqual(GuideDayStrip.slot(of: date(9, 17, 30), calendar: calendar), date(9, 0))
        XCTAssertEqual(GuideDayStrip.slot(of: date(9, 18), calendar: calendar), date(9, 18), "Now and Tonight are different slots")
        XCTAssertEqual(GuideDayStrip.slot(of: date(10, 18), calendar: calendar), date(10, 18))
        XCTAssertNotEqual(GuideDayStrip.slot(of: date(10, 18), calendar: calendar), GuideDayStrip.slot(of: date(9, 12, 30), calendar: calendar))
    }

    /// Review of 480 (structural; no fixture delays the categories): a header pill keeps its view identity whether or not it
    /// is the last one, so the categories arriving while Favourites is focused do not replace its button. The modifier
    /// applies onMoveCommand unconditionally and checks `isLast` inside, with no branch on it.
    func testTheLastPillModifierKeepsThePillsIdentity() throws {
        let source = try SourceFiles.text("PigRootHeader.swift")
        let start = try XCTUnwrap(source.range(of: "private struct PigRootLastPill: ViewModifier {"))
        let end = try XCTUnwrap(source.range(of: "\n}\n", range: start.upperBound..<source.endIndex))
        let body = String(source[start.lowerBound..<end.upperBound])
        XCTAssertTrue(body.contains("content.onMoveCommand"), "the handler is on every pill")
        XCTAssertTrue(body.contains("if isLast, direction == .right"), "only the last pill sends Right to Search")
        XCTAssertFalse(body.contains("if isLast {"), "a branch on isLast replaces the pill when it flips")
        XCTAssertFalse(body.contains("@ViewBuilder"), "no conditional content")
    }

    /// Review of 481: an out-of-window Show guide with Search focus already restored starts exactly one reload; the
    /// focus hand-off never moves the viewport again.
    func testShowGuidesReturnReloadsOnce() {
        let loadedFrom = date(9, 10), loadedUntil = date(10, 10)
        let jump = date(12, 21)
        XCTAssertTrue(GuideNavigation.needsReload(viewport: jump, loadedFrom: loadedFrom, until: loadedUntil), "out of window")
        for restored in [true, false] {
            var window = loadedFrom
            var reloads = 0
            let steps = GuideJumpReturn.steps(jump: jump, searchFocused: restored)
                + (restored ? [] : GuideJumpReturn.stepsOnSearchFocus())
            for step in steps {
                // As setViewport: a reload moves the window's start; the loaded end stays until the load lands.
                if case .moveTo(let viewport) = step,
                   GuideNavigation.needsReload(viewport: viewport, loadedFrom: window, until: loadedUntil) {
                    reloads += 1
                    window = viewport.addingTimeInterval(-GuideNavigation.leadIn)
                }
            }
            XCTAssertEqual(reloads, 1, "Search restored: \(restored)")
            XCTAssertEqual(steps.filter { if case .moveTo = $0 { true } else { false } }.count, 1)
            XCTAssertEqual(steps.last, .focusGrid, "focus goes to the grid, focus only")
        }
        XCTAssertEqual(GuideJumpReturn.stepsOnSearchFocus(), [.focusGrid])
    }

    func testAfterSixThereIsNoTonightChip() {
        let chips = GuideDayStrip.chips(now: date(9, 20, 15), calendar: calendar)
        XCTAssertEqual(chips.prefix(2).map(\.title), ["Now", "Tomorrow"])
        XCTAssertEqual(chips[0].span.upperBound, date(10, 0))
    }

    /// 1.4.2 (TestFlight 1.4.1 item 15, Mark): no day chip, Now included, says anything about recordings (F3's rose dots
    /// reversed). Before: each chip carried a `mark` (a ring for a day with a schedule, filled on Now while one recorded),
    /// drawn at the chip's right, which cut "Tomorrow" to "Tomorr…".
    func testNoDayChipCarriesARecordingMark() throws {
        let chips = GuideDayStrip.chips(now: date(9, 12, 40), calendar: calendar)
        XCTAssertEqual(chips.count, 8)
        for chip in chips {
            XCTAssertFalse(Mirror(reflecting: chip).children.contains { $0.label == "mark" }, "\(chip.title) has a recording mark")
        }
        let source = try SourceFiles.text("GuideDayStrip.swift")
        let label = try XCTUnwrap(source.range(of: "private struct GuideDayChipLabel")).upperBound
        let end = try XCTUnwrap(source.range(of: "struct GuideDayChipStyle", range: label..<source.endIndex)).lowerBound
        XCTAssertFalse(source[label..<end].contains("PigRecordingMark"), "the chip draws no recording mark")
        let guide = try SourceFiles.text("GuideView.swift")
        XCTAssertFalse(guide.contains("GuideDayStrip.chips(now: now, scheduled"), "the Guide passes no schedules to the strip")
    }

    #if os(tvOS)
    /// 1.4.2 (item 15): with no mark beside it, every day's name fits its chip whole ("Tomorrow" was "Tomorr…").
    func testEveryDayNameFitsItsChip() {
        let font = UIFont.systemFont(ofSize: PigType.cardTitle, weight: .bold)
        let room = GuideDayStripMetrics.chipWidth - 2 * PigSpacing.l
        for name in ["Now", "Tonight", "Tomorrow"] + calendar.weekdaySymbols {
            let width = (name as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(width.rounded(.up), room, "\(name) is \(width) wide")
        }
    }
    #endif

    func testTheChosenChipAndTheHeading() {
        let now = date(9, 12, 40)
        let chips = GuideDayStrip.chips(now: now, calendar: calendar)
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: date(9, 13))?.title, "Now")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: date(9, 21))?.title, "Tonight")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: date(11, 9))?.title, "Friday")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: date(9, 12))?.title, "Now", "a viewport just before now")
        XCTAssertTrue(GuideDayStrip.heading(viewport: now, now: now, calendar: calendar) == ("Today", "Wed 9 Dec"))
        XCTAssertTrue(GuideDayStrip.heading(viewport: date(10, 18), now: now, calendar: calendar) == ("Tomorrow", "Thu 10 Dec"))
    }

    func testPlayPauseReturnsToNow() throws {
        let now = date(9, 12, 40)
        XCTAssertEqual(GuideDayStrip.playPauseTarget(now: now), now)
        let text = try SourceFiles.text("GuideView.swift")
        XCTAssertTrue(text.contains(".onPlayPauseCommand { backToNow() }"))
    }

    func testTheFocusPanelIsDisplayOnlyAndTheToolsAreGone() throws {
        let strip = try SourceFiles.text("GuideDayStrip.swift")
        let panel = try XCTUnwrap(strip.range(of: "struct GuideFocusPanel"))
        let body = strip[panel.lowerBound...]
        XCTAssertFalse(body.contains("Button"), "F2 A: no button in the panel")
        XCTAssertTrue(body.contains(".focusable(false)"), "F2 A: never a focus stop")
        XCTAssertEqual(GuideDayStripMetrics.panelHeight, 140)
        XCTAssertEqual(GuideDayStripMetrics.panelWidth, 872, "C-AB: half the band")
        XCTAssertEqual(GuideDayStripMetrics.chipWidth, 206)
        XCTAssertEqual(GuideDayStripMetrics.chipHeight, 62, "C-AB: one-line day chips under the category button")
        let text = GuideStripText(title: "Live Cricket", times: "11:00 am – 6:30 pm",
                                  detail: "Fox Cricket 501 · On now · Day 1 of the second Test", recording: false)
        XCTAssertEqual(GuideDayStrip.panelDescription(text), "Day 1 of the second Test")
        #if os(tvOS)
        XCTAssertEqual(GuideGridMetrics().rowHeight, 84, "the 84 pitch")
        #endif
    }
}
