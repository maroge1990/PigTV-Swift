import SwiftUI

// Round 53 (TV-TABS-DECISIONS.md, Mark 10 Dec), Apple TV Guide:
// F3 B: a day strip of 212 × 96 chips (Now, Tonight, Tomorrow, then the weekdays, to 7 days), in place of Now / Earlier /
// Later. Play/Pause returns to Now. 1.4.2 (item 15 of TestFlight 1.4.1's list, Mark): no chip shows anything about
// recordings (F3's rose recording dots reversed, Now included); the marks stay on the programme cells.
// F2 A: the focused programme in a display-only 140 pt panel right of the strip (x 1270–1840): no button, no focus stop.

/// One chip of the day strip.
nonisolated package struct GuideDayChip: Equatable, Identifiable, Sendable {
    package enum Kind: Equatable, Sendable { case now, tonight, day }
    package let kind: Kind
    /// "Now", "Tonight", "Tomorrow", "Friday".
    package let title: String
    /// "12:40 pm", "From 6:00 pm", "Thu 10 Dec".
    package let detail: String
    /// The time the grid moves to.
    package let target: Date
    /// The span the chip stands for (whether it is the chosen one).
    package let span: Range<Date>

    /// Stable across the clock's 30 s ticks (Codex round 1, M2): Now is always "now" (its span starts at the clock, so an
    /// id from it removed and reinserted the button at every tick and could drop focus); Tonight and the days start at a
    /// fixed time of their day.
    package var id: String { kind == .now ? "now" : "\(kind)-\(Int(span.lowerBound.timeIntervalSince1970))" }

    package init(kind: Kind, title: String, detail: String, target: Date, span: Range<Date>) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.target = target
        self.span = span
    }
}

nonisolated package enum GuideDayStrip {
    /// Tonight starts at 6 pm, the hour the day chips move to too (README guess: "Tonight / From 6:00 pm").
    package static let eveningHour = 18
    /// The strip reaches seven days (today and six more).
    package static let days = 7

    /// The chips at `now`: Now, Tonight (until 6 pm has passed), Tomorrow, then a chip per weekday up to seven days.
    package static func chips(now: Date, calendar: Calendar = .current) -> [GuideDayChip] {
        let today = calendar.startOfDay(for: now)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        var chips: [GuideDayChip] = []
        let nowEnd = now < evening ? evening : tomorrow
        chips.append(GuideDayChip(kind: .now, title: "Now", detail: time(now, calendar: calendar), target: now,
                                  span: now..<nowEnd))
        if now < evening {
            chips.append(GuideDayChip(kind: .tonight, title: "Tonight", detail: "From \(time(evening, calendar: calendar))",
                                      target: evening, span: evening..<tomorrow))
        }
        for offset in 1..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day),
                  let target = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) else { continue }
            let title = offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
            chips.append(GuideDayChip(kind: .day, title: title, detail: date(day, calendar: calendar), target: target,
                                      span: day..<next))
        }
        return chips
    }

    /// The chip the grid's viewport falls in (the chosen one); the first chip before the strip's start.
    package static func chosen(_ chips: [GuideDayChip], viewport: Date) -> GuideDayChip? {
        chips.first { $0.span.contains(viewport) } ?? (viewport < (chips.first?.span.lowerBound ?? viewport) ? chips.first : nil)
    }

    /// The part of a day a viewport is in, as far as the strip's choice goes (Codex round 1, M3): its evening from 6 pm,
    /// else the start of its day. The chosen chip can only change when this does (or the clock ticks).
    package static func slot(of viewport: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: viewport)
        let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day) ?? day
        return viewport >= evening ? evening : day
    }

    /// Play/Pause on the Guide: back to Now (the Now chip's time).
    package static func playPauseTarget(now: Date) -> Date { now }

    /// The strip's heading: "Today" and the date ("Wed 9 Dec"), or the chosen day's name and date.
    package static func heading(viewport: Date, now: Date, calendar: Calendar = .current) -> (title: String, date: String) {
        let day = calendar.startOfDay(for: viewport)
        let today = calendar.startOfDay(for: now)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let title = offset == 0 ? "Today" : offset == 1 ? "Tomorrow" : weekday(day, calendar: calendar)
        return (title, date(day, calendar: calendar))
    }

    package static func time(_ date: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current,
                                     calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style).lowercased().replacingOccurrences(of: "\u{202F}", with: " ")
    }
    package static func weekday(_ date: Date, calendar: Calendar) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }
    /// "Wed 9 Dec": weekday, day, month, in that order on every device (the mocks; the house date in a chip).
    package static func date(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.weekday, .day, .month], from: date)
        return "\(calendar.shortWeekdaySymbols[(parts.weekday ?? 1) - 1]) \(parts.day ?? 1) \(calendar.shortMonthSymbols[(parts.month ?? 1) - 1])"
    }

    /// F2 A: the panel's description: what the strip's detail carries after the channel and the status word.
    package static func panelDescription(_ text: GuideStripText) -> String? {
        let parts = text.detail.components(separatedBy: " · ")
        guard parts.count > 1 else { return nil }
        let words = ["On now", "Ended", PigScheduleMark.waitingWords] + [PigRecordingState.willRecord, .recording, .recorded].map(\.words)
        let rest = parts.dropFirst().filter { !words.contains($0) }
        return rest.isEmpty ? nil : rest.joined(separator: " · ")
    }
}
