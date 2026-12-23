import SwiftUI
import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase

/// The look review's TV Guide fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "TV Guide").
final class GuideLookTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private var metrics: GuideGridMetrics { GuideGridMetrics(timelineWidth: 1_440) } // 0.2 pt a second

    /// A programme that began before the window: its elapsed part ends at the now line, however much of it is cut off.
    /// Before, the width was the visible part times the whole programme's progress.
    func testTheElapsedPartEndsAtTheNowLineWhenTheProgrammeBeganBeforeTheWindow() throws {
        let m = metrics
        let start = origin - 3_600, end = origin + 3_600, now = origin + 1_800
        let full = GuideGridMath.programmeFrame(start: start, end: end, row: 0, origin: origin, metrics: m)
        let shown = try XCTUnwrap(GuideGridMath.clipped(full, offsetX: 0, metrics: m))
        XCTAssertGreaterThan(shown.leadingClip, 0, "cut at the channel column")
        let inset = try XCTUnwrap(GuideGridMath.nowInset(start: start, end: end, now: now, metrics: m))
        XCTAssertEqual(shown.frame.maxX - inset, GuideGridMath.x(of: now, origin: origin, metrics: m), accuracy: 0.5)
        XCTAssertNotEqual(shown.frame.width * 0.75, shown.frame.width - inset, accuracy: 10, "the old sum missed it")
    }

    func testNoLineInAProgrammeThatIsNotOn() {
        let m = metrics
        XCTAssertNil(GuideGridMath.nowInset(start: origin, end: origin + 1_800, now: origin - 60, metrics: m))
        XCTAssertNil(GuideGridMath.nowInset(start: origin, end: origin + 1_800, now: origin + 1_800, metrics: m))
        XCTAssertNil(GuideGridMath.nowInset(start: origin, end: origin + 1_800, now: origin + 1_799, metrics: m), "in the gap")
    }

    func testTheNowPillStaysWholeInsideTheHeader() {
        func x(_ now: CGFloat, offset: CGFloat = 100) -> CGFloat? {
            GuideGridMath.nowPillMinX(x: now, width: 60, offsetX: offset, visibleWidth: 1_000)
        }
        XCTAssertEqual(x(600), 570, "centred on the time")
        XCTAssertEqual(x(105), 100, "just after a half hour: whole, at the left edge")
        XCTAssertEqual(x(1_095), 1_040, "whole, at the right edge")
        XCTAssertNil(x(90), "gone with the line")
        XCTAssertNil(x(1_200))
    }

    @MainActor
    func testTheHalfHourLabelThePillMeetsIsHidden() throws {
        let was = PadIdiom.isPad
        defer { PadIdiom.isPad = was }
        PadIdiom.isPad = true
        let header = GuideGridTimeHeader(frame: CGRect(x: 0, y: 0, width: 1_400, height: 56))
        let m = GuideGridMetrics(headerHeight: 56, timelineWidth: 1_440)
        let half = GuideNavigation.rounded(origin)
        func labels() throws -> [UILabel] {
            try XCTUnwrap(header.subviews.first).subviews.compactMap { $0 as? UILabel }.filter { $0.accessibilityIdentifier == nil }
        }
        header.configure(origin: half, duration: 4 * 3_600, metrics: m)
        header.follow(offsetX: 0)
        header.showNow(half + 1_860, origin: half, metrics: m)
        XCTAssertEqual(try labels().filter(\.isHidden).count, 1, "a minute past the half hour")
        header.showNow(half + 2_700, origin: half, metrics: m)
        XCTAssertEqual(try labels().filter(\.isHidden).count, 0, "between two half hours")
        // Codex: a vertical scroll (the same offset, every frame) leaves the labels alone; a sideways one places them.
        let first = try XCTUnwrap(labels().first)
        first.isHidden = true
        header.follow(offsetX: 0)
        XCTAssertTrue(first.isHidden)
        header.follow(offsetX: 40)
        XCTAssertFalse(first.isHidden)
    }

    func testTheNowLineStopsAtTheLastRow() {
        XCTAssertEqual(GuideGridMath.nowLineHeight(offsetY: 0, visibleHeight: 900, contentHeight: 500), 500)
        XCTAssertEqual(GuideGridMath.nowLineHeight(offsetY: 300, visibleHeight: 900, contentHeight: 5_000), 900)
        XCTAssertEqual(GuideGridMath.nowLineHeight(offsetY: 900, visibleHeight: 900, contentHeight: 500), 0)
    }

    /// Mark, 23 Dec 2026: the channel's name (its tile shows a logo) is on the small line, so the title comes first. Before,
    /// it stood in front of the title and cut it.
    @MainActor
    func testTheChannelsNameIsUnderTheTitle() throws {
        let was = PadIdiom.isPad
        defer { PadIdiom.isPad = was }
        PadIdiom.isPad = true
        let programme = GuideProgramme(title: "Hard Quiz", description: nil, startTime: 1_000_000, endTime: 2_800_000)
        let info = GuideGridProgrammeInfo(channelName: "ABC TV", programme: programme, caption: "ABC TV", scheduleStatus: nil,
                                          finished: false, progress: 0.5)
        let screen = try HostedScreen(GuideGridProgrammeView(info: info, focused: false, clip: GuideGridMath.ClipAppearance())
            .frame(width: 700, height: 100))
        defer { screen.close() }
        let title = try XCTUnwrap(screen.elements.first { $0.label == "Hard Quiz" }, "\(screen.words)").frame
        let name = try XCTUnwrap(screen.elements.first { $0.label == "ABC TV" }, "\(screen.words)").frame
        XCTAssertGreaterThan(name.midY, title.maxY, "a line of its own")
        XCTAssertEqual(name.minX, title.minX, accuracy: 2, "both start at the cell's edge")
    }

    func testTheGuideSaysNothingItDoesNotNeed() throws {
        let cells = try SourceFiles.text("GuideGridCells.swift")
        XCTAssertFalse(cells.contains("— watch live"))
        XCTAssertFalse(cells.contains(".opacity(finished ? 0.4 : 1)"), "a finished programme's words were 1.8 to 3.8:1")
        XCTAssertFalse(PageWords.noFavouritesText.contains("Details"), "a press plays: there are no Details there")
    }
}
