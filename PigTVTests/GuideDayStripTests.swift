import XCTest
import SwiftUI
import UIKit
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SportCore
@testable import SportUI

/// Round 53 (TV-TABS-DECISIONS.md), the Apple TV Guide: F3 B the day strip (Now, Tonight, Tomorrow, the weekdays to seven
/// days (no recording dots since 1.4.2); Play/Pause returns to Now; Earlier / Later gone; Jump to… gone for good in 1.12.0), F2 A the focused programme's
/// display-only panel, the 84 pitch grid. Before build 467 the Guide had a Now / Earlier / Later tool row and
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

    // MARK: maroge1990/PigTV#393 (Codex review of 1.9.0): the chosen chip is what the grid shows

    /// A chip tapped for a time beyond the loaded data: the grid stops at its clamp until the data comes, so the chosen chip
    /// stays on the day the grid shows, and the move waits apart (`pendingJump`). Before: the chip was chosen from the time
    /// asked for (`GuideDayStrip.chosen(chips, viewport: max(viewport, now))`), so Tonight lit over a grid at 2:30 pm.
    func testTheChosenChipFollowsWhatTheGridShowsNotTheTimeAskedFor() {
        let now = date(9, 12, 40)
        let chips = GuideDayStrip.chips(now: now, calendar: calendar)
        // 2 h across 1800 pt: a quarter point a second, exact in binary.
        let m = GuideGridMetrics(channelWidth: 176, rowHeight: 84, gap: 8, headerHeight: 56, timelineWidth: 1800, visibleDuration: 7200)
        let origin = date(9, 10, 30)
        let loaded: TimeInterval = 6 * 3600 // to 4:30 pm: the last screenful starts at 2:30 pm
        let tonight = date(9, 18)

        // Slow, or failed: the data still ends at 4:30 pm.
        let waiting = GuideGridMath.shownStart(viewport: tonight, origin: origin, duration: loaded, metrics: m)
        XCTAssertEqual(waiting, date(9, 14, 30), "the grid stops at the loaded data's last screenful")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: max(waiting, now))?.title, "Now", "the chip of what the grid shows")
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: max(tonight, now))?.title, "Tonight", "(the old rule's choice)")
        XCTAssertEqual(GuideGridMath.pendingJump(viewport: tonight, shown: waiting), tonight, "the move waits, tracked apart")
        XCTAssertEqual(GuideDayStrip.slot(of: waiting, calendar: calendar), GuideDayStrip.slot(of: now, calendar: calendar),
                       "so the strip is not redrawn for it")

        // Success: a reload from 4 pm reaches 6 pm, so the grid is there and only now is Tonight chosen.
        let reloaded = GuideGridMath.shownStart(viewport: tonight, origin: date(9, 16), duration: 24 * 3600, metrics: m)
        XCTAssertEqual(reloaded, tonight)
        XCTAssertEqual(GuideDayStrip.chosen(chips, viewport: max(reloaded, now))?.title, "Tonight")
        XCTAssertNil(GuideGridMath.pendingJump(viewport: tonight, shown: reloaded))
        // A forward extension reaching it does the same.
        XCTAssertEqual(GuideGridMath.shownStart(viewport: tonight, origin: origin, duration: 30 * 3600, metrics: m), tonight)

        // Tomorrow, failed: the grid still shows today, so the iPad's lit chip is Now and Jump to opens on today.
        let tomorrow = date(10, 18)
        let stuck = GuideGridMath.shownStart(viewport: tomorrow, origin: origin, duration: loaded, metrics: m)
        let padChips = GuidePadDays.chips(now: now, calendar: calendar)
        XCTAssertEqual(GuidePadDays.lit(padChips, visibleStart: GuidePadDays.visibleStart(edge: nil, committed: stuck), now: now)?.title, "Now")
        XCTAssertEqual(GuidePadDays.lit(padChips, visibleStart: tomorrow, now: now)?.title, "Tomorrow", "(the old rule's choice)")
        XCTAssertTrue(calendar.isDate(stuck, inSameDayAs: now), "the day the grid shows")
        XCTAssertEqual(GuideDayStrip.heading(viewport: stuck, now: now, calendar: calendar).title, "Today")
        // Within the data the grid shows exactly what was asked; before it, the data's start.
        XCTAssertEqual(GuideGridMath.shownStart(viewport: date(9, 13), origin: origin, duration: loaded, metrics: m), date(9, 13))
        XCTAssertEqual(GuideGridMath.shownStart(viewport: date(9, 9), origin: origin, duration: loaded, metrics: m), origin)
    }

    /// The grid itself (the Apple TV's and the iPad's one mechanism): a request beyond the loaded data reports the clamp it
    /// stops at, a failed load leaves it there, and data that reaches the time (a longer load, or a reload's new start)
    /// moves the grid on and reports the time asked for. Before: there was no report (the chip read the request), and a
    /// longer load never moved a grid that had stopped short ("wider content only").
    @MainActor
    func testTheGridReportsWhatItShowsAndMovesOnOnceTheDataArrives() throws {
        let controller = GuideGridViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        let model = BrowseModel(client: try APIClient(address: ServerAddress("http://tv.local:3000"), token: "t"))
        let clock = Date()
        let origin = GuideNavigation.rounded(clock).addingTimeInterval(-GuideNavigation.leadIn)
        let hour: TimeInterval = 3600
        var shown: [Date] = []
        func grid(origin: Date, duration: TimeInterval, request: GuideGridRequest?) -> GuideGridView {
            GuideGridView(rows: [], rowsVersion: 1, model: model, origin: origin, loadedDuration: duration, clock: clock,
                          scheduled: [:], recording: [], request: request, resetToken: 0,
                          actions: GuideGridActions(select: { _, _ in }, play: { _ in }, focusChanged: { _, _ in },
                                                    viewportChanged: { _ in }, shownChanged: { shown.append($0) }))
        }
        // Codex review of 1.18.1 (medium): a move reports once it has got there (0.2 s), so each step waits it out.
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.5)) }

        controller.update(from: grid(origin: origin, duration: 6 * hour, request: nil))
        settle()
        XCTAssertFalse(shown.isEmpty, "the first appearance says what the grid shows")

        // A day chip for a time ten hours on: six are loaded.
        let target = origin.addingTimeInterval(10 * hour)
        let request = GuideGridRequest(viewport: target, focus: false)
        controller.update(from: grid(origin: origin, duration: 6 * hour, request: request))
        settle()
        let waiting = try XCTUnwrap(shown.last)
        XCTAssertLessThan(waiting, target, "the grid stops short of the time asked for")
        XCTAssertLessThanOrEqual(waiting, origin.addingTimeInterval(6 * hour), "at the loaded data's last screenful")

        // Failed: the data never grows. The grid still shows (and says) the clamp.
        controller.update(from: grid(origin: origin, duration: 6 * hour, request: request))
        settle()
        XCTAssertEqual(shown.last, waiting, "a failed load: the chip stays on what the grid shows")

        // Success: the data now reaches it, and the grid moves on and reports the time asked for.
        controller.update(from: grid(origin: origin, duration: 24 * hour, request: request))
        settle()
        XCTAssertEqual(shown.last, target, "the data reached it: the grid is there now")

        // A reload: a time beyond the 24 hours, then the new day's data from two hours before it.
        let later = origin.addingTimeInterval(30 * hour)
        let second = GuideGridRequest(viewport: later, focus: false)
        controller.update(from: grid(origin: origin, duration: 24 * hour, request: second))
        settle()
        XCTAssertLessThan(try XCTUnwrap(shown.last), later, "short of it while the reload is slow")
        let day = later.addingTimeInterval(-GuideNavigation.leadIn)
        controller.update(from: grid(origin: day, duration: 24 * hour, request: second))
        settle()
        XCTAssertEqual(shown.last, later, "the reload's data: the grid is there")
    }

    /// Codex review of 1.18.1 (medium, #393): the grid says what it shows once a move has got there, from where it is; a
    /// move replaced part way by another never reports its destination. Fails on 1.18.1's first cut, which reported the
    /// destination before the grid had moved.
    @MainActor
    func testTheGridReportsOnlyWhereItHasGotNotWhereItIsGoing() throws {
        let controller = GuideGridViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        let model = BrowseModel(client: try APIClient(address: ServerAddress("http://tv.local:3000"), token: "t"))
        let clock = Date()
        let origin = GuideNavigation.rounded(clock).addingTimeInterval(-GuideNavigation.leadIn)
        let hour: TimeInterval = 3600
        var shown: [Date] = []
        func grid(_ request: GuideGridRequest?) -> GuideGridView {
            GuideGridView(rows: [], rowsVersion: 1, model: model, origin: origin, loadedDuration: 24 * hour, clock: clock,
                          scheduled: [:], recording: [], request: request, resetToken: 0,
                          actions: GuideGridActions(select: { _, _ in }, play: { _ in }, focusChanged: { _, _ in },
                                                    viewportChanged: { _ in }, shownChanged: { shown.append($0) }))
        }
        controller.update(from: grid(nil))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let first = try XCTUnwrap(shown.last)
        let far = GuideGridRequest(viewport: origin.addingTimeInterval(8 * hour), focus: false)
        controller.update(from: grid(far))
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertEqual(shown.last, first, "moving: nothing reported yet")
        }
        let near = GuideGridRequest(viewport: origin.addingTimeInterval(4 * hour), focus: false)
        controller.update(from: grid(near)) // replaces the first move part way
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertFalse(shown.contains(origin.addingTimeInterval(8 * hour)), "the replaced move's destination is never told")
        XCTAssertEqual(shown.last, origin.addingTimeInterval(4 * hour), "the move that got there")
    }

    #if os(iOS)
    /// Fails before the iPhone review's fix: the iPhone's grid rests where it is let go, and a rest inside the same half
    /// hour told nothing, so the day button of the last whole half hour stayed lit.
    @MainActor
    func testARestInsideTheSameHalfHourIsToldWhereItIs() throws {
        let wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
        defer { PadIdiom.isPad = wasPad }
        let controller = GuideGridViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        let model = BrowseModel(client: try APIClient(address: ServerAddress("http://tv.local:3000"), token: "t"))
        let clock = Date()
        let origin = GuideNavigation.rounded(clock).addingTimeInterval(-GuideNavigation.leadIn)
        var shown: [Date] = []
        let target = origin.addingTimeInterval(4 * 3600)
        controller.update(from: GuideGridView(
            rows: [], rowsVersion: 1, model: model, origin: origin, loadedDuration: 24 * 3600, clock: clock, scheduled: [:],
            recording: [], request: GuideGridRequest(viewport: target, focus: false), resetToken: 0,
            actions: GuideGridActions(select: { _, _ in }, play: { _ in }, focusChanged: { _, _ in }, viewportChanged: { _ in },
                                      shownChanged: { shown.append($0) })))
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(shown.last, target)
        let grid = try XCTUnwrap(controller.collectionView)
        let metrics = try XCTUnwrap((grid.collectionViewLayout as? GuideGridLayout)?.metrics)
        let halfHour = GuideGridMath.offsetX(forViewport: target, origin: origin, metrics: metrics)
            - GuideGridMath.offsetX(forViewport: target.addingTimeInterval(-1800), origin: origin, metrics: metrics)
        grid.setX(grid.contentOffset.x - halfHour / 3) // ten minutes back: still this half hour's viewport
        controller.scrollViewDidEndDecelerating(grid)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(try XCTUnwrap(shown.last).timeIntervalSince(target), -600, accuracy: 30)
    }
    #endif

    /// #360 (G1), PigTV#469: the focus is observable, so whatever body reads it is re-evaluated by every press in the grid:
    /// only the panel may (it is the last type in the file), and the page reports it without reading it.
    func testOnlyThePanelReadsTheGridsFocus() throws {
        let view = try SourceFiles.text("GuideView.swift")
        let parts = view.components(separatedBy: "private struct GuideFocusedPanel: View {")
        XCTAssertEqual(parts.count, 2)
        let page = parts[0].components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        XCTAssertEqual(page.filter { $0.contains("moment.focus") }, [])
        XCTAssertTrue(parts[1].contains("moment.focus"))
    }

    /// The wiring: the TV's chosen chip, the lit chip on the iPad and the iPhone sideways read what the grid reports.
    func testTheStripsReadWhatTheGridShows() throws {
        let view = try SourceFiles.text("GuideView.swift")
        XCTAssertTrue(view.contains("GuideDayStrip.chosen(chips, viewport: max(moment.shown, now))"), "the TV's chosen chip")
        XCTAssertFalse(view.contains("GuideDayStrip.chosen(chips, viewport: max(viewport, now))"), "not the time asked for")
        XCTAssertTrue(view.contains("visibleStart(edge: moment.stripEdge, committed: moment.shown)"), "the iPad's lit chip")
        XCTAssertFalse(view.contains("committed: viewport)"))
        XCTAssertTrue(view.contains("shownChanged: { gridShows($0) }"), "the grid's report reaches the strip")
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
