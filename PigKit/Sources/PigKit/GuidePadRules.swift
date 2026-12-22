import Foundation

// 1.9.0 (iPad parity, part 2: the TV Guide; SPEC-1.9.0 G1–G4 on the Apple TV Guide's C1–C10 and SPEC-1.8.0 A1–A6): the iPad
// Guide's pure rules. Only an iPad (`PadIdiom.isPad`) draws from these; the Apple TV and the iPhone keep their own.

/// The iPad Guide's page, top to bottom: the tab line (A3), the one-line band at y 100 (the Category button, then four equal
/// day chips), the time header at y 160 and the grid from y 188 to the foot less the margin. Band and grid share the page's
/// margins, so they share one right edge.
nonisolated package struct GuidePadLayout: Equatable, Sendable {
    package static let bandTop: Double = PadMetrics.contentTop
    package static let bandHeight: Double = 44
    /// 1.11.1 (R1): follow the content top (100): the time header 60 below it, the grid 88 below it (y 160 and 188).
    package static let timeTop: Double = PadMetrics.contentTop + 60
    package static let gridTop: Double = PadMetrics.contentTop + 88
    /// Channel cells 96 wide, rows 56 high, 6 apart (the grid's pitch carries the gap, as on the TV).
    package static let cellWidth: Double = 96
    package static let cellHeight: Double = 56
    package static let gap: Double = 6
    package static var rowPitch: Double { cellHeight + gap }
    package static var channelColumn: Double { cellWidth + gap }
    /// The time header's height: from its top to the grid's.
    package static var headerHeight: Double { gridTop - timeTop }
    /// Titles 15 bold over a 13 pt time line.
    package static let titleSize: Double = 15
    package static let lineSize: Double = 13
    /// The Category button's name, 16 heavy.
    package static let categorySize: Double = 16
    /// What the grid shows across: two hours in landscape, ninety minutes in portrait.
    package static let landscapeSpan: TimeInterval = 2 * 3600
    package static let portraitSpan: TimeInterval = 90 * 60
    /// Four equal day chips after the Category button.
    package static let chipCount = 4

    package let metrics: PadMetrics
    package let categoryWidth: Double
    package let chipWidth: Double
    package let visibleDuration: TimeInterval

    /// The Category button: 420 on the 13-inch, 300 on the 11-inch in portrait (420 there in landscape too: it leaves the
    /// chips 158 each).
    package static func categoryWidth(_ metrics: PadMetrics) -> Double {
        metrics.size == .small && !metrics.landscape ? 300 : 420
    }

    /// The narrowest a day chip gets ("Tomorrow" at 16 bold, 0.8 scaled, inside its padding) and the narrowest the Category
    /// button gets. A narrow window (a split, Slide Over) shrinks the button first; past that the band scrolls sideways, so
    /// every chip stays a full touch target.
    package static let minChipWidth: Double = 88
    package static let minCategoryWidth: Double = 140
    /// A scrolling band's trailing fade (and the content's trailing margin, so the last chip clears it).
    package static let bandFade: Double = 32

    /// The band's full width: the button, the chips and the gaps between them.
    package var bandWidth: Double { categoryWidth + Double(Self.chipCount) * (chipWidth + PadMetrics.gap) }
    /// True when the band is wider than the page and scrolls sideways.
    package var bandScrolls: Bool { bandWidth > metrics.contentWidth + 0.5 }

    package static func make(width: Double, height: Double) -> GuidePadLayout {
        let metrics = PadMetrics(width: width, height: height)
        let gaps = PadMetrics.gap * Double(chipCount)
        let roomForCategory = metrics.contentWidth - gaps - minChipWidth * Double(chipCount)
        let category = max(minCategoryWidth, min(categoryWidth(metrics), roomForCategory))
        let chips = (metrics.contentWidth - category - gaps) / Double(chipCount)
        return GuidePadLayout(metrics: metrics, categoryWidth: category, chipWidth: max(minChipWidth, chips),
                              visibleDuration: metrics.landscape ? landscapeSpan : portraitSpan)
    }

    /// The grid's height, its time header included (from y 160 to the foot less the margin).
    package var gridHeight: Double { max(0, metrics.height - Self.timeTop - metrics.margin) }
    /// A1: the rows on screen (whole rows; the grid itself pans for the rest).
    package var rowsShown: Int {
        let room = metrics.height - Self.gridTop - metrics.margin
        guard room >= Self.cellHeight else { return 0 }
        return Int(((room + Self.gap) / Self.rowPitch).rounded(.down))
    }
    /// G3: the Category list's top-left: under its button, 8 below the band.
    package var listOrigin: (x: Double, y: Double) { (metrics.margin, Self.bandTop + Self.bandHeight + PadMetrics.gap) }
    /// The list's width (the TV card's 640 does not fit an 11-inch in portrait beside nothing; 420 fits every size).
    package static let listWidth: Double = 420
    package static let listRow: Double = 44
    /// The list's tallest: down to the foot less the margin.
    package var listMaxHeight: Double { max(0, metrics.height - listOrigin.y - metrics.margin) }

    package init(metrics: PadMetrics, categoryWidth: Double, chipWidth: Double, visibleDuration: TimeInterval) {
        self.metrics = metrics
        self.categoryWidth = categoryWidth
        self.chipWidth = chipWidth
        self.visibleDuration = visibleDuration
    }
}

/// G4: the day chips. Four of the TV strip's chips (Now, Tonight until 6 pm, Tomorrow, then the weekdays); the lit one
/// follows what the grid shows: the chip whose span holds the visible start (never earlier than now, so the past is Now).
nonisolated package enum GuidePadDays {
    package static func chips(now: Date, calendar: Calendar = .current) -> [GuideDayChip] {
        Array(GuideDayStrip.chips(now: now, calendar: calendar).prefix(GuidePadLayout.chipCount))
    }

    /// The lit chip for the grid's visible start; nil when the grid shows a later day than the four chips reach.
    package static func lit(_ chips: [GuideDayChip], visibleStart: Date, now: Date) -> GuideDayChip? {
        GuideDayStrip.chosen(chips, viewport: max(visibleStart, now))
    }

    /// 1.11.1 (item 11): the time at the grid's left edge for a mid-scroll offset, to the minute (rounded at the half
    /// second, so a boundary reached exactly counts): what the strip reads while the grid is still moving, so the lit chip
    /// changes exactly as the day boundary (6 pm, midnight) reaches the edge. Not the half-hour snap of the committed viewport.
    package static func edgeStart(offsetX: CGFloat, origin: Date, metrics: GuideGridMetrics) -> Date {
        let t = GuideGridMath.viewport(forOffsetX: offsetX, origin: origin, metrics: metrics).timeIntervalSince1970
        return Date(timeIntervalSince1970: ((t + 0.5) / 60).rounded(.down) * 60)
    }

    /// 1.11.1 (item 11): what the lit chip reads: the live left edge while the grid scrolls, else `committed`, which GuideView
    /// passes as what the grid reports it shows (#393: `GuideMoment.shown`, not a viewport still waiting for its data).
    package static func visibleStart(edge: Date?, committed: Date) -> Date { edge ?? committed }

    /// 1.11.1 (item 11): whether a scroll offset may drive the strip live: a finger's drag or its deceleration, and not while
    /// the grid is moving itself (a chip jump can start over a deceleration still running).
    package static func allowsLiveEdge(dragging: Bool, decelerating: Bool, programmatic: Bool) -> Bool {
        !programmatic && (dragging || decelerating)
    }

    /// 1.11.1 (item 11): only a user's chip jump / category reset, and only where the live edge is on (the iPad), suppresses
    /// it; a rotation or a day-origin change never does (its scroll end must still commit).
    package static func suppressesLiveEdge(userJump: Bool, edgeEnabled: Bool) -> Bool { userJump && edgeEnabled }

    /// Where a chip moves the grid: Now to the present, the others to their chip's time (Tonight and a day: 6 pm).
    package static func target(_ chip: GuideDayChip, now: Date) -> Date { chip.kind == .now ? now : chip.target }
}

/// G1: what a tap on a programme does: on now, it is watched; otherwise (later, or ended) its programme card opens. Touch
/// and hold always opens the card (`GuideTapRule.hold`).
nonisolated package enum GuideTapRule {
    package enum Action: Equatable, Sendable { case watch, card }

    package static func tap(_ programme: GuideProgramme, now: Date) -> Action { programme.isLive(at: now) ? .watch : .card }
    package static func hold(_ programme: GuideProgramme) -> Action { .card }
}

/// G1: the programme card's words. Pure.
nonisolated package enum GuideProgrammeCardText {
    /// The status line after the red "● Live" (shown only while on air): "7:30 – 8:30 pm · 25 min left" on air,
    /// "Tomorrow · 7:30 – 8:30 pm" to come, "Ended · 7:30 – 8:30 pm" once over.
    package static func status(_ programme: GuideProgramme, now: Date, calendar: Calendar = .current) -> String {
        if programme.isLive(at: now) {
            return "\(programme.timeRange) · \(DetailText.duration(programme.end.timeIntervalSince(now).rounded(.up))) left"
        }
        if programme.end <= now { return "Ended · \(programme.timeRange)" }
        return "\(DetailText.day(programme.start, now: now, calendar: calendar)) · \(programme.timeRange)"
    }

    /// The first button: "Watch live" on air, "Watch" for a later programme (it plays once it starts), nil once ended.
    package static func watchTitle(_ programme: GuideProgramme, now: Date) -> String? {
        if programme.isLive(at: now) { return ProgrammeActions.watchLive }
        return programme.end <= now ? nil : "Watch"
    }

    /// "Next on <channel>": the programme after this one on its channel.
    package static func next(after programme: GuideProgramme, in programmes: [GuideProgramme]) -> GuideProgramme? {
        ProgrammeLaterOn.programmes(after: programme, in: programmes).first
    }
}

/// G2: the channel card's list: the programme on now (its own block), then "Later today", then a heading per later day.
nonisolated package struct GuideChannelCardSchedule: Equatable, Sendable {
    nonisolated package struct Section: Equatable, Sendable {
        package let title: String
        package let programmes: [GuideProgramme]

        package init(title: String, programmes: [GuideProgramme]) {
            self.title = title
            self.programmes = programmes
        }
    }

    package let onNow: GuideProgramme?
    package let sections: [Section]

    /// Everything not over yet, one per start, in order: the one on now first, the rest under their day's heading.
    package static func make(_ programmes: [GuideProgramme], now: Date, calendar: Calendar = .current) -> GuideChannelCardSchedule {
        let ordered = GuideNavigation.ordered(programmes).filter { $0.end > now }
        let onNow = ordered.first { $0.isLive(at: now) }
        var sections: [Section] = []
        for programme in ordered where programme.startTime != onNow?.startTime {
            let title = heading(programme.start, now: now, calendar: calendar)
            if sections.last?.title == title {
                let last = sections.removeLast()
                sections.append(Section(title: title, programmes: last.programmes + [programme]))
            } else {
                sections.append(Section(title: title, programmes: [programme]))
            }
        }
        return GuideChannelCardSchedule(onNow: onNow, sections: sections)
    }

    /// "Later today", "Tomorrow", then "Wednesday · Wed 16 Dec" as the TV's chips name a day ("Wednesday", "Wed 16 Dec").
    package static func heading(_ start: Date, now: Date, calendar: Calendar = .current) -> String {
        let day = calendar.startOfDay(for: start)
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day ?? 0
        switch offset {
        case ...0: return "Later today"
        case 1: return "Tomorrow"
        default: return GuideDayStrip.date(day, calendar: calendar)
        }
    }

    /// Every programme in the list's order (the one on now first).
    package var programmes: [GuideProgramme] { (onNow.map { [$0] } ?? []) + sections.flatMap(\.programmes) }

    package init(onNow: GuideProgramme?, sections: [Section]) {
        self.onNow = onNow
        self.sections = sections
    }
}

/// G2: the channel card's height: about 70 % of the screen, never past the screen less the tab line's room (A1).
nonisolated package enum GuideChannelCardMetrics {
    package static let width: Double = 560
    package static let share: Double = 0.7
    package static let row: Double = 44
    /// The programme on now, in the tinted block under the header.
    package static let onNowTitle: Double = 18

    package static func height(screen: Double) -> Double {
        min((screen * share).rounded(), PadCardMetrics.maxHeight(screen: screen))
    }
}

/// G1: the programme card's sizes.
nonisolated package enum GuideProgrammeCardMetrics {
    package static let width: Double = 520
    package static let art = (width: 200.0, height: 112.0)
    package static let titleSize: Double = 22
    package static let lineSize: Double = 13
}
