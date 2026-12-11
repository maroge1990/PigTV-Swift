import SwiftUI

// Round 53 (TV-TABS-DECISIONS.md, Mark 10 Dec), Apple TV Guide:
// F3 B: a day strip of 212 × 96 chips (Now, Tonight, Tomorrow, then the weekdays, to 7 days) with rose recording dots, in
// place of Now / Earlier / Later / Jump to…. Play/Pause returns to Now.
// F2 A: the focused programme in a display-only 140 pt panel right of the strip (x 1270–1840): no button, no focus stop.

/// One chip of the day strip.
nonisolated struct GuideDayChip: Equatable, Identifiable, Sendable {
    enum Kind: Equatable, Sendable { case now, tonight, day }
    let kind: Kind
    /// "Now", "Tonight", "Tomorrow", "Friday".
    let title: String
    /// "12:40 pm", "From 6:00 pm", "Thu 10 Dec".
    let detail: String
    /// The time the grid moves to.
    let target: Date
    /// The span the chip stands for (its recording dot and whether it is the chosen one).
    let span: Range<Date>
    /// D-85 rule 41: a recording in the span: filled while one records now (Now only), a ring when one is set.
    var mark: PigRecordingState?

    /// Stable across the clock's 30 s ticks (Codex round 1, M2): Now is always "now" (its span starts at the clock, so an
    /// id from it removed and reinserted the button at every tick and could drop focus); Tonight and the days start at a
    /// fixed time of their day.
    var id: String { kind == .now ? "now" : "\(kind)-\(Int(span.lowerBound.timeIntervalSince1970))" }
}

nonisolated enum GuideDayStrip {
    /// Tonight starts at 6 pm, the hour the day chips move to too (README guess: "Tonight / From 6:00 pm").
    static let eveningHour = 18
    /// The strip reaches seven days (today and six more).
    static let days = 7

    /// The chips at `now`: Now, Tonight (until 6 pm has passed), Tomorrow, then a chip per weekday up to seven days.
    /// `scheduled`: the start times of the active schedules; `recordingNow`: something records now.
    static func chips(now: Date, scheduled: [Date] = [], recordingNow: Bool = false,
                      calendar: Calendar = .current) -> [GuideDayChip] {
        let today = calendar.startOfDay(for: now)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        func mark(_ span: Range<Date>, live: Bool) -> PigRecordingState? {
            if live && recordingNow { return .recording }
            return scheduled.contains { span.contains($0) } ? .willRecord : nil
        }
        var chips: [GuideDayChip] = []
        let nowEnd = now < evening ? evening : tomorrow
        chips.append(GuideDayChip(kind: .now, title: "Now", detail: time(now, calendar: calendar), target: now,
                                  span: now..<nowEnd, mark: mark(now..<nowEnd, live: true)))
        if now < evening {
            chips.append(GuideDayChip(kind: .tonight, title: "Tonight", detail: "From \(time(evening, calendar: calendar))",
                                      target: evening, span: evening..<tomorrow, mark: mark(evening..<tomorrow, live: false)))
        }
        for offset in 1..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day),
                  let target = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) else { continue }
            let title = offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
            chips.append(GuideDayChip(kind: .day, title: title, detail: date(day, calendar: calendar), target: target,
                                      span: day..<next, mark: mark(day..<next, live: false)))
        }
        return chips
    }

    /// The chip the grid's viewport falls in (the chosen one); the first chip before the strip's start.
    static func chosen(_ chips: [GuideDayChip], viewport: Date) -> GuideDayChip? {
        chips.first { $0.span.contains(viewport) } ?? (viewport < (chips.first?.span.lowerBound ?? viewport) ? chips.first : nil)
    }

    /// The part of a day a viewport is in, as far as the strip's choice goes (Codex round 1, M3): its evening from 6 pm,
    /// else the start of its day. The chosen chip can only change when this does (or the clock ticks).
    static func slot(of viewport: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: viewport)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) ?? day
        return viewport >= evening ? evening : day
    }

    /// Play/Pause on the Guide: back to Now (the Now chip's time).
    static func playPauseTarget(now: Date) -> Date { now }

    /// The strip's heading: "Today" and the date ("Wed 9 Dec"), or the chosen day's name and date.
    static func heading(viewport: Date, now: Date, calendar: Calendar = .current) -> (title: String, date: String) {
        let day = calendar.startOfDay(for: viewport)
        let today = calendar.startOfDay(for: now)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let title = offset == 0 ? "Today" : offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
        return (title, date(day, calendar: calendar))
    }

    static func time(_ date: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current,
                                     calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style).lowercased().replacingOccurrences(of: "\u{202F}", with: " ")
    }
    static func weekday(_ date: Date, calendar: Calendar) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }
    /// "Wed 9 Dec": weekday, day, month, in that order on every device (the mocks; the house date in a chip).
    static func date(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.weekday, .day, .month], from: date)
        return "\(calendar.shortWeekdaySymbols[(parts.weekday ?? 1) - 1]) \(parts.day ?? 1) \(calendar.shortMonthSymbols[(parts.month ?? 1) - 1])"
    }

    /// F2 A: the panel's description: what the strip's detail carries after the channel and the status word.
    static func panelDescription(_ text: GuideStripText) -> String? {
        let parts = text.detail.components(separatedBy: " · ")
        guard parts.count > 1 else { return nil }
        let words = ["On now", "Ended", PigScheduleMark.waitingWords] + [PigRecordingState.willRecord, .recording, .recorded].map(\.words)
        let rest = parts.dropFirst().filter { !words.contains($0) }
        return rest.isEmpty ? nil : rest.joined(separator: " · ")
    }
}

nonisolated enum GuideDayStripMetrics {
    /// Five chips and their four gaps.
    static var stripWidth: CGFloat { 5 * chipWidth + 4 * chipSpacing }
    static let chipWidth: CGFloat = 212
    static let chipHeight: CGFloat = 96
    static let chipSpacing: CGFloat = 16
    /// F2 A: the focused programme's panel, right of the strip (x 1270–1840) and 140 high.
    static let panelWidth: CGFloat = 570
    static let panelHeight: CGFloat = 140
}

#if os(tvOS)
/// F3 B: the day strip with its heading. Selecting a chip moves the grid there.
struct GuideDayStripView: View {
    let chips: [GuideDayChip]
    let chosen: GuideDayChip?
    let heading: (title: String, date: String)
    let choose: (GuideDayChip) -> Void
    var nowFocus: FocusState<Bool>.Binding
    /// Build 2 (Codex): the Guide's Search and Jump to page (an exact day and hour), the strip's last chip, and the focus
    /// the Guide's return from it (Show guide) waits for.
    var jump: (() -> Void)? = nil
    var jumpFocus: FocusState<Bool>.Binding? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: PigSpacing.m) {
                Text(heading.title).font(.system(size: PigType.sectionTitle, weight: .heavy))
                Text(heading.date).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("guide.days.heading")
            ScrollView(.horizontal) {
                HStack(spacing: GuideDayStripMetrics.chipSpacing) {
                    ForEach(chips) { chip in
                        let button = Button { choose(chip) } label: { GuideDayChipLabel(chip: chip) }
                            .buttonStyle(GuideDayChipStyle(selected: chip.id == chosen?.id))
                            .accessibilityLabel(chip.title)
                            .accessibilityValue([chip.detail, chip.mark?.words].compactMap { $0 }.joined(separator: ", "))
                            .accessibilityIdentifier("guide.day.\(chip.title)")
                        if chip.kind == .now { button.focused(nowFocus) } else { button }
                    }
                    if let jump { jumpChip(jump) }
                }
                .padding(PigFocus.clearance)
            }
            .scrollIndicators(.hidden)
            // Five chips wide (R53: x 80-1204), clipped there so later days scroll in rather than run under the panel.
            .frame(width: GuideDayStripMetrics.stripWidth + 2 * PigFocus.clearance, alignment: .leading)
            .padding(-PigFocus.clearance)
            .focusSection()
        }
    }

    @ViewBuilder
    private func jumpChip(_ jump: @escaping () -> Void) -> some View {
        let button = Button(action: jump) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Label("Jump to", systemImage: "calendar").font(.system(size: PigType.cardTitle, weight: .bold))
                Text("A day and hour").font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary)
            }
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.l)
            .frame(width: GuideDayStripMetrics.chipWidth, height: GuideDayStripMetrics.chipHeight, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(GuideDayChipStyle(selected: false))
        .accessibilityLabel("Jump to")
        .accessibilityIdentifier("guide.jump")
        if let jumpFocus { button.focused(jumpFocus) } else { button }
    }
}

private struct GuideDayChipLabel: View {
    let chip: GuideDayChip
    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(chip.title).font(.system(size: PigType.cardTitle, weight: .bold))
            Text(chip.detail).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary).pigFigures()
        }
        .lineLimit(1)
        .padding(.horizontal, PigSpacing.l)
        .frame(width: GuideDayStripMetrics.chipWidth, height: GuideDayStripMetrics.chipHeight, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let mark = chip.mark { PigRecordingMark(state: mark).padding(PigSpacing.m) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A day chip: the chosen one on the rose selection tint, the rest on the translucent fill; focus the shared treatment.
struct GuideDayChipStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.pigText)
            .pigTarget()
            .background(focused ? PigFocus.fill : selected ? Color.pigSelection : Color.pigFillSecondary,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// F2 A: the focused programme, display only (no button, never focused): the title, the line (the live dot when on
/// air, the times, the channel), the description in two lines. The rose mark top-right when it records or is set to.
struct GuideFocusPanel: View {
    let text: GuideStripText
    let live: Bool
    let channel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(text.title).font(.system(size: PigType.cardTitle, weight: .bold)).lineLimit(1)
                .padding(.trailing, text.mark == nil ? 0 : PigSpacing.l)
            HStack(spacing: PigSpacing.s) {
                if live { PigLiveLabel(text: "Live", identifier: "guide.panel.live") }
                if let times = text.times { Text(times).pigFigures() }
                if let channel { Text("·"); Text(channel) }
            }
            .font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary).lineLimit(1)
            if let description = GuideDayStrip.panelDescription(text) {
                Text(description).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
        .frame(width: GuideDayStripMetrics.panelWidth, height: GuideDayStripMetrics.panelHeight, alignment: .topLeading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let mark = text.mark { PigRecordingMark(state: mark).padding(PigSpacing.m) }
        }
        // Display only (F2 A): never a focus stop.
        .focusable(false)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.title)
        .accessibilityValue([live ? "Live" : nil, text.mark?.words, text.times, text.detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("guide.panel")
    }

}
#endif
