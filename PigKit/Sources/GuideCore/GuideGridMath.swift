import CoreGraphics
import Foundation
import PigBase

// A2.1: the pure maths behind the UIKit guide grid (GuideGridLayout /
// GuideGridView), kept free of UIKit so it is unit-tested directly.
//
// Coordinates: the grid's content is one very wide sheet. The channel column
// occupies the first `channelWidth` points of the *visible* area and is pinned
// (sticky); time runs from `origin` (the loaded window's start) at content x
// `channelWidth`. Scrolling horizontally is contentOffset.x, so the time shown
// at the left edge of the timeline (the "viewport") is
// `origin + contentOffset.x / pointsPerSecond`.

extension GuideGridMetrics {
    /// #372: a section heading's hairline.
    #if os(tvOS)
    package static let headingRule: CGFloat = 2
    #else
    package static let headingRule: CGFloat = 1
    #endif

    #if os(tvOS)
    /// Brand 1.8 §15 (#279, owner's choice): the time line at 23 pt above one title line cut with an ellipsis, so the
    /// 80 pt row pitch (and the number of channels on screen) stays.
    package static let cellLineSpacing: CGFloat = PigSpacing.xxs
    package static func titleLines(caption: Bool) -> Int { 1 }
    #else
    package static let cellLineSpacing: CGFloat = PigSpacing.xs
    package static func titleLines(caption: Bool) -> Int { caption ? 1 : 2 }
    #endif
}

/// Where the Apple TV's Guide opens when the viewer comes back to it (#642): after a long time away always at now, whatever
/// day was shown (Mark's choice). Sooner, a later day keeps its place, and today's moves only once now has left the screen. Pure.
nonisolated package enum GuideReturn {
    package static let away: TimeInterval = 3600

    /// `shown`: the time at the grid's left edge; `seen`: when the Guide was last on screen.
    package static func atNow(shown: Date, seen: Date, now: Date) -> Bool {
        guard GuideNavigation.rounded(now) != shown else { return false }
        return now.timeIntervalSince(seen) >= away || now >= shown.addingTimeInterval(GuideNavigation.visibleDuration)
    }
}

nonisolated package struct GuideGridMetrics: Equatable, Sendable {
    // Same numbers as GuideView (R16): one 8 pt gap everywhere. Round 53: the television's rows are on an 84 pitch (two
    // lines: the title, then the times and tags).
    // 1.9.0 (SPEC-1.9.0, iPad): channel cells 96 wide and rows 56 high, 6 apart, under a 28 pt time header
    // (GuidePadLayout). The iPhone sideways: 84, 46 and 6 (GuidePhoneLayout).
    #if os(tvOS)
    package var channelWidth: CGFloat = 176
    package var rowHeight: CGFloat = 84
    #else
    package var channelWidth: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.channelColumn) : CGFloat(GuidePhoneLayout.channelColumn)
    package var rowHeight: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.rowPitch) : CGFloat(GuidePhoneLayout.rowPitch)
    #endif
    /// #372: a divider channel's section heading, about half a row (GuideGridRowGeometry).
    #if os(tvOS)
    package var headingHeight: CGFloat = 42 // round 53: half the 84 pitch
    package var gap: CGFloat = 8
    #else
    package var headingHeight: CGFloat = PadIdiom.isPad ? 32 : CGFloat(GuidePhoneLayout.headingHeight)
    package var gap: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.gap) : CGFloat(GuidePhoneLayout.gap)
    #endif
    // Time header above the rows (a separate view that follows the
    // horizontal offset; the rows scroll beneath it, never under it).
    #if os(tvOS)
    package var headerHeight: CGFloat = 56
    #else
    package var headerHeight: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.headerHeight) : CGFloat(GuidePhoneLayout.headerHeight)
    #endif
    // Visible width of the timeline (the collection view width minus the
    // channel column); `visibleDuration` of programme time fits in it.
    package var timelineWidth: CGFloat = 1696
    package var visibleDuration: TimeInterval = GuideNavigation.visibleDuration

    package var inset: CGFloat { gap / 2 }
    package var pointsPerSecond: CGFloat { timelineWidth / CGFloat(visibleDuration) }
    package var columnWidth: CGFloat { CGFloat(GuideNavigation.step) * pointsPerSecond }

    #if os(tvOS)
    package init(
        channelWidth: CGFloat = 176,
        rowHeight: CGFloat = 84,
        headingHeight: CGFloat = 42,
        gap: CGFloat = 8,
        headerHeight: CGFloat = 56,
        timelineWidth: CGFloat = 1696,
        visibleDuration: TimeInterval = GuideNavigation.visibleDuration
    ) {
        self.channelWidth = channelWidth
        self.rowHeight = rowHeight
        self.headingHeight = headingHeight
        self.gap = gap
        self.headerHeight = headerHeight
        self.timelineWidth = timelineWidth
        self.visibleDuration = visibleDuration
    }
    #else
    package init(
        channelWidth: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.channelColumn) : CGFloat(GuidePhoneLayout.channelColumn),
        rowHeight: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.rowPitch) : CGFloat(GuidePhoneLayout.rowPitch),
        headingHeight: CGFloat = PadIdiom.isPad ? 32 : CGFloat(GuidePhoneLayout.headingHeight),
        gap: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.gap) : CGFloat(GuidePhoneLayout.gap),
        headerHeight: CGFloat = PadIdiom.isPad ? CGFloat(GuidePadLayout.headerHeight) : CGFloat(GuidePhoneLayout.headerHeight),
        timelineWidth: CGFloat = 1696,
        visibleDuration: TimeInterval = GuideNavigation.visibleDuration
    ) {
        self.channelWidth = channelWidth
        self.rowHeight = rowHeight
        self.headingHeight = headingHeight
        self.gap = gap
        self.headerHeight = headerHeight
        self.timelineWidth = timelineWidth
        self.visibleDuration = visibleDuration
    }
    #endif
}

nonisolated package enum GuideGridMath {
    // MARK: Positions

    /// Content x of a time (the timeline starts at `channelWidth`).
    package static func x(of time: Date, origin: Date, metrics m: GuideGridMetrics) -> CGFloat {
        m.channelWidth + CGFloat(time.timeIntervalSince(origin)) * m.pointsPerSecond
    }

    /// contentOffset.x that puts `viewport` at the left edge of the timeline.
    package static func offsetX(forViewport viewport: Date, origin: Date, metrics m: GuideGridMetrics) -> CGFloat {
        CGFloat(viewport.timeIntervalSince(origin)) * m.pointsPerSecond
    }

    /// Time at the left edge of the timeline for a contentOffset.x.
    package static func viewport(forOffsetX offsetX: CGFloat, origin: Date, metrics m: GuideGridMetrics) -> Date {
        guard m.pointsPerSecond > 0 else { return origin }
        return origin.addingTimeInterval(TimeInterval(offsetX / m.pointsPerSecond))
    }

    /// Total content width for `duration` seconds of loaded programme data.
    package static func contentWidth(duration: TimeInterval, metrics m: GuideGridMetrics) -> CGFloat {
        m.channelWidth + CGFloat(duration) * m.pointsPerSecond
    }

    /// Largest viewport the content can show (the last two hours end at the
    /// content end).
    package static func maximumOffsetX(duration: TimeInterval, metrics m: GuideGridMetrics) -> CGFloat {
        max(0, CGFloat(duration - m.visibleDuration) * m.pointsPerSecond)
    }

    package static func clampedOffsetX(_ x: CGFloat, duration: TimeInterval, metrics m: GuideGridMetrics) -> CGFloat {
        min(max(0, x), maximumOffsetX(duration: duration, metrics: m))
    }

    /// maroge1990/PigTV#393: the time at the grid's left edge for a committed viewport: the viewport itself while the loaded
    /// data reaches it, else where the offset clamps (the data's start, or its last screenful). The day strip's chosen chip,
    /// the header's day and Jump to's day read this, never a viewport the grid was asked for but cannot show yet (its load
    /// slow or failed).
    package static func shownStart(viewport: Date, origin: Date, duration: TimeInterval, metrics m: GuideGridMetrics) -> Date {
        let x = offsetX(forViewport: viewport, origin: origin, metrics: m)
        let clamped = clampedOffsetX(x, duration: duration, metrics: m)
        return clamped == x ? viewport : GuideGridMath.viewport(forOffsetX: clamped, origin: origin, metrics: m)
    }

    /// Codex review of 1.18.1 (medium, #393): the time at the grid's left edge from where the grid actually is: at the
    /// committed viewport's place (within half a point), exactly `shownStart`; anywhere else (a move not finished, or
    /// stopped part way), the time at that offset. The chips follow this, never a destination the grid has not reached.
    package static func shownAt(offsetX: CGFloat, viewport: Date, origin: Date, duration: TimeInterval, metrics m: GuideGridMetrics) -> Date {
        let target = clampedOffsetX(self.offsetX(forViewport: viewport, origin: origin, metrics: m), duration: duration, metrics: m)
        if abs(offsetX - target) < 0.5 { return shownStart(viewport: viewport, origin: origin, duration: duration, metrics: m) }
        return self.viewport(forOffsetX: offsetX, origin: origin, metrics: m)
    }

    /// #393: a move the grid could not make yet (its viewport lies beyond the loaded data): the time it is waiting for, nil
    /// once the grid shows it. The grid moves on to it when the data grows to reach it (a forward extension, a reload).
    package static func pendingJump(viewport: Date, shown: Date) -> Date? { shown == viewport ? nil : viewport }

    /// Build 29 (iPad free scrolling): where a pan's deceleration should end,
    /// the nearest whole half hour to the proposed offset, within the loaded
    /// content. Half hours are clock times, so this holds when `origin` (the
    /// loaded window's start) is not itself on a half hour.
    package static func snappedOffsetX(_ proposed: CGFloat, origin: Date, duration: TimeInterval,
                               metrics m: GuideGridMetrics) -> CGFloat {
        let clamped = clampedOffsetX(proposed, duration: duration, metrics: m)
        let x = offsetX(forViewport: snapped(viewport(forOffsetX: clamped, origin: origin, metrics: m)), origin: origin, metrics: m)
        if x <= maximumOffsetX(duration: duration, metrics: m) + 0.5, x >= -0.5 {
            return clampedOffsetX(x, duration: duration, metrics: m)
        }
        // The nearest half hour lies outside the loaded content: the one
        // inside it, a column the other way.
        let step = CGFloat(GuideNavigation.step) * m.pointsPerSecond
        return clampedOffsetX(x < 0 ? x + step : x - step, duration: duration, metrics: m)
    }

    package static func rowMinY(_ row: Int, metrics m: GuideGridMetrics) -> CGFloat {
        CGFloat(row) * m.rowHeight
    }

    /// Unclipped content frame of a programme cell: inset by half a gap on
    /// every side, like GuideView's cells.
    package static func programmeFrame(start: Date, end: Date, row: Int, origin: Date,
                               metrics m: GuideGridMetrics) -> CGRect {
        programmeFrame(start: start, end: end, minY: rowMinY(row, metrics: m), origin: origin, metrics: m)
    }

    /// #372: the same at a row's top (`GuideGridRowGeometry.minY`), for a guide with section headings.
    package static func programmeFrame(start: Date, end: Date, minY: CGFloat, origin: Date, metrics m: GuideGridMetrics) -> CGRect {
        let minX = x(of: start, origin: origin, metrics: m) + m.inset
        let width = max(1, CGFloat(end.timeIntervalSince(start)) * m.pointsPerSecond - m.gap)
        return CGRect(x: minX, y: minY + m.inset, width: width, height: m.rowHeight - m.gap)
    }

    /// Left edge of the visible timeline in content coordinates: cells are
    /// clipped here so they slide under the pinned channel column with the
    /// same 8 pt gap as everywhere else.
    package static func clipX(offsetX: CGFloat, metrics m: GuideGridMetrics) -> CGFloat {
        offsetX + m.channelWidth + m.inset
    }

    /// A programme frame clipped at the timeline's left edge, with the amount
    /// clipped (the cell uses it to keep its title on screen, like
    /// GuideView's `hiddenLeading`). Nil when the cell is wholly hidden.
    package static func clipped(_ frame: CGRect, offsetX: CGFloat, metrics m: GuideGridMetrics)
        -> (frame: CGRect, leadingClip: CGFloat)? {
        let edge = clipX(offsetX: offsetX, metrics: m)
        guard frame.maxX > edge + 0.5 else { return nil }
        guard frame.minX < edge else { return (frame, 0) }
        var result = frame
        result.origin.x = edge
        result.size.width = frame.maxX - edge
        return (result, edge - frame.minX)
    }

    /// What a programme cell draws differently when clipped: square
    /// leading corners, and a title shifted left (≤ 0, whole points) once the
    /// visible part is narrower than the 160 pt the title needs. The cell
    /// re-renders its SwiftUI content only when this changes, not on every
    /// scroll frame that changes the clipped amount.
    package struct ClipAppearance: Equatable {
        package var clipped = false
        package var titleShift: CGFloat = 0

        package init(clipped: Bool = false, titleShift: CGFloat = 0) {
            self.clipped = clipped
            self.titleShift = titleShift
        }
    }

    package static func clipAppearance(leadingClip: CGFloat, visibleWidth: CGFloat) -> ClipAppearance {
        guard leadingClip > 0.5 else { return ClipAppearance() }
        return ClipAppearance(clipped: true, titleShift: min(0, (visibleWidth - 160).rounded()))
    }

    /// The pinned channel tile: always at the left of the visible area.
    package static func tileFrame(row: Int, offsetX: CGFloat, metrics m: GuideGridMetrics) -> CGRect {
        tileFrame(minY: rowMinY(row, metrics: m), offsetX: offsetX, metrics: m)
    }

    package static func tileFrame(minY: CGFloat, offsetX: CGFloat, metrics m: GuideGridMetrics) -> CGRect {
        CGRect(x: offsetX + m.inset, y: minY + m.inset, width: m.channelWidth - m.gap, height: m.rowHeight - m.gap)
    }

    /// The no-programme-information placeholder spans the whole loaded day,
    /// so it always lies under the time anchor.
    package static func placeholderFrame(row: Int, duration: TimeInterval, metrics m: GuideGridMetrics) -> CGRect {
        placeholderFrame(minY: rowMinY(row, metrics: m), duration: duration, metrics: m)
    }

    package static func placeholderFrame(minY: CGFloat, duration: TimeInterval, metrics m: GuideGridMetrics) -> CGRect {
        CGRect(x: m.channelWidth + m.inset, y: minY + m.inset,
               width: max(1, CGFloat(duration) * m.pointsPerSecond - m.gap), height: m.rowHeight - m.gap)
    }

    /// #372: a section heading's band, pinned like the channel tile: from the channel column's left edge across the
    /// whole visible width (`visibleWidth`, the grid's width), half a gap in from each side, half a row high.
    package static func headingFrame(minY: CGFloat, offsetX: CGFloat, visibleWidth: CGFloat, metrics m: GuideGridMetrics) -> CGRect {
        CGRect(x: offsetX + m.inset, y: minY + m.inset, width: max(1, visibleWidth - m.gap), height: m.headingHeight - m.gap)
    }

    /// x of a half-hour label in the time header, whose left edge is the
    /// timeline's clip edge: labels line up with the cells below and slide
    /// with the content (the header clips them at the same edge).
    package static func headerLabelX(mark: Date, origin: Date, offsetX: CGFloat, metrics m: GuideGridMetrics) -> CGFloat {
        x(of: mark, origin: origin, metrics: m) + m.inset - clipX(offsetX: offsetX, metrics: m)
    }

    /// Look review: how far the now line is from a cell's trailing edge (`end`, less half the gap), nil when it isn't in
    /// the cell. Measured from the trailing edge because that one never clips: a programme that began before the window
    /// is cut at its leading edge, and its share of the time gone by, taken of what is left of it, missed the line.
    package static func nowInset(start: Date, end: Date, now: Date, metrics m: GuideGridMetrics) -> CGFloat? {
        guard now > start, now < end else { return nil }
        let inset = CGFloat(end.timeIntervalSince(now)) * m.pointsPerSecond - m.inset
        return inset >= 1 ? inset : nil
    }

    /// The now line's height: down to the last row, never on down an empty page.
    package static func nowLineHeight(offsetY: CGFloat, visibleHeight: CGFloat, contentHeight: CGFloat) -> CGFloat {
        max(0, min(visibleHeight, contentHeight - offsetY))
    }

    /// The now pill's left edge in the header's strip: centred on `x`, kept whole inside what shows (`offsetX` and
    /// `visibleWidth` across). Nil once the time itself is off either side, as the line then is.
    package static func nowPillMinX(x: CGFloat, width: CGFloat, offsetX: CGFloat, visibleWidth: CGFloat) -> CGFloat? {
        guard x >= offsetX, x <= offsetX + visibleWidth else { return nil }
        return max(offsetX, min(x - width / 2, offsetX + visibleWidth - width))
    }

    /// Half-hour marks covering the loaded day (the first at or before origin).
    package static func headerMarks(origin: Date, duration: TimeInterval) -> [Date] {
        let first = GuideNavigation.rounded(origin)
        let count = Int(ceil(origin.addingTimeInterval(duration).timeIntervalSince(first) / GuideNavigation.step)) + 1
        return (0..<max(0, count)).map { first.addingTimeInterval(Double($0) * GuideNavigation.step) }
    }

    /// Rows intersecting a vertical range.
    package static func rows(in minY: CGFloat, _ maxY: CGFloat, count: Int, metrics m: GuideGridMetrics) -> Range<Int> {
        guard count > 0, m.rowHeight > 0 else { return 0..<0 }
        let first = max(0, Int(floor(minY / m.rowHeight)))
        let last = min(count - 1, Int(floor(maxY / m.rowHeight)))
        return first <= last ? first..<(last + 1) : 0..<0
    }

    /// Programmes (ordered by start) that overlap [from, to): a binary search
    /// for the first start ≥ `to` bounds the scan.
    package static func indices(of programmes: [GuideProgramme], overlapping from: Date, _ to: Date) -> [Int] {
        let toMs = to.timeIntervalSince1970 * 1000
        let fromMs = from.timeIntervalSince1970 * 1000
        var low = 0, high = programmes.count
        while low < high {
            let mid = (low + high) / 2
            if programmes[mid].startTime < toMs { low = mid + 1 } else { high = mid }
        }
        return (0..<low).filter { programmes[$0].endTime > fromMs }
    }

    /// Cubic ease-in-out for the grid's own scroll animation (t in 0…1).
    package static func easeInOut(_ t: Double) -> CGFloat {
        let t = min(1, max(0, t))
        return CGFloat(t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2)
    }

    // MARK: Navigation policy

    /// The live baseline: the current half hour, where the guide opens and
    /// where "Now" and Left return to.
    package static func liveBaseline(now: Date) -> Date { GuideNavigation.rounded(now) }

    /// Column snapping: a viewport is always a whole half hour.
    package static func snapped(_ viewport: Date) -> Date {
        Date(timeIntervalSince1970: (viewport.timeIntervalSince1970 / GuideNavigation.step).rounded() * GuideNavigation.step)
    }

    /// The time anchor Up/Down keeps: the focused programme's start, or the
    /// viewport when it started earlier (as GuideView's `anchor`).
    package static func anchor(for programme: GuideProgramme, viewport: Date) -> Date {
        max(programme.start, viewport)
    }

    /// Viewport after focus lands on `programme` by a sideways move within a
    /// row. A programme starting in the last half column (or beyond) is
    /// brought a whole column inside the right edge; a future programme
    /// clipped on the left brings its start column into view; a live one
    /// returns to the baseline. Otherwise the grid stays put.
    package static func horizontalTarget(for programme: GuideProgramme, viewport: Date, now: Date,
                                 duration: TimeInterval = GuideNavigation.visibleDuration) -> Date {
        if programme.start > viewport.addingTimeInterval(duration - GuideNavigation.step / 2) {
            return GuideNavigation.revealAhead(programme, from: viewport, duration: duration)
        }
        if programme.start < viewport {
            return GuideNavigation.revealMovingLeft(programme, from: viewport, now: now)
        }
        return viewport
    }

    /// Up/Down target in an adjacent row: the programme under the anchor
    /// (never a finished one: before now the anchor is treated as now), else
    /// the nearest unfinished programme, else nil (the channel tile).
    package static func verticalTarget(in programmes: [GuideProgramme], anchor: Date, now: Date) -> GuideProgramme? {
        let at = max(anchor, now)
        let open = programmes.filter { $0.end > now && $0.end > $0.start }
        if let hit = open.first(where: { $0.start <= at && at < $0.end }) { return hit }
        func distance(_ p: GuideProgramme) -> TimeInterval {
            if p.start > at { return p.start.timeIntervalSince(at) }
            return at.timeIntervalSince(p.end)
        }
        return open.min { distance($0) < distance($1) }
    }

    /// #377: how much of a cell (its full `frame`, gap included) is drawn on the visible timeline: after the layout's
    /// clipping at the pinned column (`clipped`, the layout's own rule) and left of the grid's right edge. 0: none.
    package static func drawnWidth(of frame: CGRect, offsetX: CGFloat, viewWidth: CGFloat, metrics m: GuideGridMetrics) -> CGFloat {
        guard let drawn = clipped(frame, offsetX: offsetX, metrics: m)?.frame else { return 0 }
        return max(0, min(drawn.maxX, offsetX + viewWidth) - drawn.minX)
    }

    /// #377: the programme focus coming down from the day strip takes in a row: the unfinished one nearest the anchor
    /// among those drawn at least 1 pt wide on screen (`drawnWidth`). A nearer airing hidden under the pinned column, or
    /// a sliver lost to the gap, never wins over a visible later one. nil: none drawn.
    package static func entryTarget(in programmes: [GuideProgramme], anchor: Date, now: Date,
                            drawnWidth: (GuideProgramme) -> CGFloat) -> GuideProgramme? {
        verticalTarget(in: programmes.filter { drawnWidth($0) >= 1 }, anchor: anchor, now: now)
    }

    /// #377: the handoff of a Down from the day strip to the grid's entry cell. After a handoff that failed (focus not
    /// in the grid half a second later), Down from outside is never refused until focus lands in the grid: UIKit may
    /// ask several times per move, so asking (`mayRefuse`) changes nothing.
    package struct EntryHandoff {
        private(set) package var pending: IndexPath?
        private(set) package var failed = false

        package var mayRefuse: Bool { !failed }

        /// Starts a handoff to `entry`; false when it is already under way (a repeated ask for the same move).
        mutating package func begin(_ entry: IndexPath) -> Bool {
            guard pending != entry else { return false }
            pending = entry
            return true
        }

        /// The half-second check on the handoff to `entry`: true when it failed.
        mutating package func expire(_ entry: IndexPath, focusInGrid: Bool) -> Bool {
            guard pending == entry else { return false }
            pending = nil
            if !focusInGrid { failed = true }
            return failed
        }

        /// Focus is in the grid: the handoff is over, and Down from outside may be refused again.
        mutating package func landed() {
            pending = nil
            failed = false
        }

        package init(pending: IndexPath? = nil, failed: Bool = false) {
            self.pending = pending
            self.failed = failed
        }
    }

    package enum LeftStep: Equatable {
        /// Leave focus on the channel tile (the grid is at the live baseline).
        case tile
        /// Move the grid to `viewport` and focus the programme starting at
        /// `start` (milliseconds), or the tile when nil.
        case move(viewport: Date, start: Double?)
    }

    /// Left from a programme when the focus engine would otherwise land on
    /// the channel tile (nothing further left is drawn). At the live baseline
    /// that is right; ahead of it the grid steps back onto the previous
    /// unfinished programme, or returns to live when only finished ones lie
    /// behind (GuideView's `reachedEdge`, R02/R19).
    package static func leftStep(from startTime: Double?, in programmes: [GuideProgramme], viewport: Date, now: Date) -> LeftStep {
        let baseline = liveBaseline(now: now)
        guard viewport > baseline else { return .tile }
        if let startTime, startTime >= 0,
           let previous = GuideNavigation.neighbour(of: startTime, in: programmes, forward: false),
           previous.end > now, !previous.isLive(at: now) {
            let destination = max(baseline, min(viewport.addingTimeInterval(-GuideNavigation.step),
                GuideNavigation.revealMovingLeft(previous, from: viewport, now: now)))
            return .move(viewport: destination, start: previous.startTime)
        }
        let live = GuideNavigation.programme(in: GuideNavigation.ordered(programmes), at: now)
            ?? programmes.first { $0.end > now }
        return .move(viewport: baseline, start: live?.startTime)
    }
}

/// #372: where the grid's rows sit when some are section headings (half a row high, `GuideGridMetrics.headingHeight`).
/// Without headings every answer is the plain one (`row × rowHeight`, `GuideGridMath.rows(in:)`), computed the same way,
/// so a guide with no divider channels lays out exactly as before. With them, a row's top is found by counting the
/// headings above it (a binary search of `headings`), never by walking the rows.
nonisolated package struct GuideGridRowGeometry: Equatable, Sendable {
    /// The heading rows, ascending.
    package let headings: [Int]
    package let rowHeight: CGFloat
    package let headingHeight: CGFloat

    package init(headings: [Int] = [], metrics m: GuideGridMetrics = GuideGridMetrics()) {
        self.headings = headings
        rowHeight = m.rowHeight
        headingHeight = m.headingHeight
    }

    package var hasHeadings: Bool { !headings.isEmpty }

    /// Headings above `row` (rows before it).
    package func headingsBefore(_ row: Int) -> Int {
        var low = 0, high = headings.count
        while low < high {
            let mid = (low + high) / 2
            if headings[mid] < row { low = mid + 1 } else { high = mid }
        }
        return low
    }

    package func isHeading(_ row: Int) -> Bool {
        guard hasHeadings else { return false }
        let index = headingsBefore(row)
        return index < headings.count && headings[index] == row
    }

    package func minY(_ row: Int) -> CGFloat {
        guard hasHeadings else { return CGFloat(row) * rowHeight }
        return CGFloat(row) * rowHeight - CGFloat(headingsBefore(row)) * (rowHeight - headingHeight)
    }

    package func height(_ row: Int) -> CGFloat { isHeading(row) ? headingHeight : rowHeight }

    package func maxY(_ row: Int) -> CGFloat { minY(row) + height(row) }

    /// The content's height for `count` rows.
    package func contentHeight(count: Int) -> CGFloat { minY(max(0, count)) }

    /// The row whose band holds `y` (clamped to 0 ..< count; 0 when there are no rows).
    package func row(at y: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        guard hasHeadings else { return min(count - 1, max(0, Int(floor(y / rowHeight)))) }
        var low = 0, high = count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if minY(mid) <= y { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// Rows intersecting a vertical range (`GuideGridMath.rows(in:)` when there are no headings).
    package func rows(in minY: CGFloat, _ maxY: CGFloat, count: Int) -> Range<Int> {
        guard count > 0, rowHeight > 0 else { return 0..<0 }
        guard hasHeadings else {
            // GuideGridMath.rows(in:)'s own arithmetic.
            let first = max(0, Int(floor(minY / rowHeight)))
            let last = min(count - 1, Int(floor(maxY / rowHeight)))
            return first <= last ? first..<(last + 1) : 0..<0
        }
        guard maxY >= 0, minY < contentHeight(count: count) else { return 0..<0 }
        let first = row(at: max(0, minY), count: count)
        let last = row(at: maxY, count: count)
        return first <= last ? first..<(last + 1) : 0..<0
    }

    /// The first row at or below `y` whose top is not above it (a row wholly on screen from `y` down), as
    /// `ceil(y / rowHeight)` without headings.
    package func firstRow(atOrBelow y: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        guard hasHeadings else { return min(max(0, Int((y / rowHeight).rounded(.up))), count - 1) }
        let row = row(at: y, count: count)
        return minY(row) < y && row + 1 < count ? row + 1 : row
    }

    /// The nearest row to `row` that is not a heading: itself, else the next one down, else the next one up; nil when
    /// every row is a heading.
    package func nearestChannel(to row: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let start = min(max(0, row), count - 1)
        guard hasHeadings else { return start }
        var down = start
        while down < count, isHeading(down) { down += 1 }
        if down < count { return down }
        var up = start
        while up >= 0, isHeading(up) { up -= 1 }
        return up >= 0 ? up : nil
    }
}

// The guide's row filter (category, channel-name search, favourites), shared
// by GuideView and the UIKit grid. Favourites match on the stable identity,
// and a cross-listed channel is shown once in the Favourites filter (server
// 0097 semantics).
nonisolated package enum GuideRowFilter {
    package static func rows(from guide: [GuideChannel], category: PigBase.Category?, search: String,
                     onlyFavourites: Bool, favouriteKeys: Set<String>) -> [GuideChannel] {
        rows(from: guide, categories: category.map { [$0] }, search: search, onlyFavourites: onlyFavourites,
             favouriteKeys: favouriteKeys)
    }

    /// D-44 (Apple 106): `categories` nil shows every channel; else a channel in any of them (the Sport chip is every
    /// sport category). C-AB: `hidden`, the account's hidden categories, leave All (no category, not Favourites): a
    /// listing in one of them is not shown; the same channel listed in a shown category still is.
    package static func rows(from guide: [GuideChannel], categories: [PigBase.Category]?, search: String,
                     onlyFavourites: Bool, favouriteKeys: Set<String>, hidden: [PigBase.Category] = []) -> [GuideChannel] {
        var shownFavourites = Set<String>()
        let leavesOut = categories == nil && !onlyFavourites && !hidden.isEmpty
        return guide.filter { channel in
            (!leavesOut || !hidden.contains { channel.matches($0) }) &&
            (categories.map { list in list.contains { channel.matches($0) } } ?? true) &&
            (search.isEmpty || channel.name.localizedStandardContains(search)) &&
            // Last, so a listing is only counted as shown once it passes.
            (!onlyFavourites || ((favouriteKeys.contains(channel.identityKey) || favouriteKeys.contains(channel.id))
                                 && shownFavourites.insert(channel.identityKey).inserted))
        }
    }
}
