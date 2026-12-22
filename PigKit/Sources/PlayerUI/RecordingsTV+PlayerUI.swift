import SwiftUI
import UIKit
import PigBase
import SportCore

// Round 53, F4 B (TV-TABS-DECISIONS.md, R53TvRecordings, R53TvRecEmpty): the Apple TV Recordings tab. Under the root
// header (All / Sport / Shows pills, Search) a banner hero (Continue, else the newest), then "Latest" as Sport's 116 pt
// two-line rows in two columns (the 196 pt status column, the mark top-right) ending on "All N recordings ›", and
// "Coming up" as a side column of 84 pt rows ending on "All N scheduled ›", a clash on the warning tint. The iPad keeps
// its own layout (RecordingsView). What it lists is `RecordingsTV` (pure, RecordingsTVTests).

nonisolated package enum RecordingsTV {
    /// The header's pills.
    package enum Filter: String, CaseIterable, Identifiable, Sendable {
        case all, sport, shows
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .all: "All"
            case .sport: "Sport"
            case .shows: "Shows"
            }
        }
    }

    /// Latest shows five recordings (three and two), the sixth cell is "All N recordings ›".
    package static let latestCount = 5

    /// Latest's rows: the whole shelf, the hero's recording included (1.4.2, TestFlight 1.4.1 item 12: the hero is a
    /// shortcut, not a replacement). Latest used to leave the hero's recording out, so three recordings showed two rows
    /// under "All 3 recordings".
    package static func latest(_ shelf: [Recording]) -> [Recording] { shelf }
    /// Coming up shows four schedules, then "All N scheduled ›".
    package static let comingUpCount = 4

    /// Latest's last row, "All N recordings ›"; 1.4.3 (item 22): none with nothing in the pill (Shows with no
    /// recordings was a blank Latest over "All 0 recordings ›"), where the pill's empty state stands instead.
    package static func allRecordingsTitle(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "All 1 recording" : "All \(count) recordings"
    }

    /// Coming up's last row, "All N scheduled ›"; 1.4.3 (item 22): none at 0, where the empty words are the row.
    package static func allScheduledTitle(_ count: Int) -> String? { count <= 0 ? nil : "All \(count) scheduled" }

    /// 1.4.3 (item 22): the words in the hero's place when the pill has no recording (as `PageWords.noRecordingsTitle`
    /// and its text); nil for All, whose empty page is the tab's own.
    package static func emptyTitle(_ filter: Filter) -> String? {
        switch filter {
        case .all: nil
        case .sport: "No sport recorded"
        case .shows: "No shows recorded"
        }
    }

    package static func emptyText(_ filter: Filter) -> String? {
        switch filter {
        case .all: nil
        case .sport: "Record a game from Sport. It shows here as soon as it starts."
        case .shows: "Record a programme from the TV Guide. It shows here as soon as it starts."
        }
    }

    /// The Sport game a recording is of: the one it links to (#345 `gameId`), else a loaded game whose two competitors
    /// are the title's two sides.
    package static func game(for item: Recording, in games: [SportsGame]) -> SportsGame? {
        if let id = item.gameId, let linked = games.first(where: { $0.id == id }) { return linked }
        guard let (a, b) = RecordingTeams.sides(item.title) else { return nil }
        return games.first { game in
            guard game.competitors.count == 2,
                  let first = game.competitors.first(where: { RecordingTeams.same($0.name, a) }),
                  let second = game.competitors.first(where: { RecordingTeams.same($0.name, b) }) else { return false }
            return first.id != second.id
        }
    }

    /// The league the row names (R53: "Premier League"), when the recording's game is known.
    package static func league(_ item: Recording, games: [SportsGame]) -> String? { game(for: item, in: games)?.league }

    /// Sport or a show: the server's sport metadata first (a game link, or a loaded game it is of); "A v B" in the
    /// title only as the fallback.
    package static func isSport(_ item: Recording, games: [SportsGame] = []) -> Bool {
        item.gameId != nil || game(for: item, in: games) != nil || RecordingTeams.sides(item.title) != nil
    }

    package static func filtered(_ items: [Recording], _ filter: Filter, games: [SportsGame] = []) -> [Recording] {
        switch filter {
        case .all: items
        case .sport: items.filter { isSport($0, games: games) }
        case .shows: items.filter { !isSport($0, games: games) }
        }
    }

    /// The tab with nothing recorded yet: whether the pills show, the pill in force, and Coming up through it.
    package struct EmptyPage: Equatable, Sendable {
        package let showsPills: Bool
        package let filter: Filter
        package let comingUp: [ScheduledRecording]
    }

    /// Codex round 1 (1.4.3 items 21, 22): with nothing recorded the tab dropped its pills and listed every schedule, so
    /// sport and shows scheduled could not be told apart, and removing the last recording brought a mixed Coming up back
    /// under Sport or Shows. With anything scheduled the pills stay and Coming up goes through the pill; with nothing,
    /// no pills and All.
    package static func emptyPage(comingUp items: [ScheduledRecording], filter: Filter, rules: [RecordingRule] = []) -> EmptyPage {
        guard !items.isEmpty else { return EmptyPage(showsPills: false, filter: .all, comingUp: []) }
        return EmptyPage(showsPills: true, filter: filter, comingUp: comingUp(items, filter, rules: rules))
    }

    /// The recording rules whose schedules are sport: one game (C-M `game`), every game of a team, a sport's.
    package static let sportRuleKinds: Set<String> = ["game", "team", "sport"]

    /// 1.4.3 (item 21): a Coming up schedule is sport by the same rule as a recording: the server's sport metadata first
    /// (a game link, a game waiting for its channel, or a sport rule that made it), "A v B" in the title only as the
    /// fallback.
    package static func isSport(_ item: ScheduledRecording, rules: [RecordingRule] = []) -> Bool {
        if item.game != nil || item.isWaitingForChannel { return true }
        if let id = item.rule_id, rules.contains(where: { $0.id == id && sportRuleKinds.contains($0.kind) }) { return true }
        return RecordingTeams.sides(item.title) != nil
    }

    /// 1.4.3 (item 21): Coming up through the same All / Sport / Shows pill as Latest. Before, Shows still listed the
    /// games (Arsenal v Bournemouth, Bulls v Rockets), and "All N scheduled" counted them.
    package static func comingUp(_ items: [ScheduledRecording], _ filter: Filter, rules: [RecordingRule] = []) -> [ScheduledRecording] {
        switch filter {
        case .all: items
        case .sport: items.filter { isSport($0, rules: rules) }
        case .shows: items.filter { !isSport($0, rules: rules) }
        }
    }

    /// The row's status column: its first line (strong) and its second (grey): the league when known (R53), else the
    /// channel.
    package static func status(_ item: Recording, progress: RecordingProgress, league: String? = nil, now: Date,
                       calendar: Calendar = .current) -> (String, String?) {
        let channel = league ?? item.channel_name
        let day = item.started.map { date(of: $0, now: now, calendar: calendar) }
        if item.status == "recording" { return (RecordingsHome.recordingWord, channel) }
        if item.isPreparingForPlayback { return ("Preparing", channel) }
        if progress.watched { return ("Watched", day) }
        return (day ?? channel ?? "Recorded", day == nil ? nil : channel)
    }

    /// "Today", "Yesterday", else "Fri 4 Dec".
    package static func date(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return GuideDayStrip.date(date, calendar: calendar)
    }

    /// The row's mark (N9: top-right): filled while it records and when not yet watched, half when partly watched,
    /// none once watched.
    package static func mark(_ item: Recording, progress: RecordingProgress) -> PigRecordingState? {
        if item.status == "recording" { return .recording }
        if progress.watched { return nil }
        return progress.fraction == nil ? .recorded : .partlyWatched
    }

    /// Latest's heading words: "1 recording now · 3 not watched".
    package static func latestSummary(_ items: [Recording], progress: (Recording) -> RecordingProgress) -> String? {
        let now = items.filter { $0.status == "recording" }.count
        let fresh = items.filter { $0.status != "recording" && !progress($0).watched }.count
        let parts = [now > 0 ? "\(now) recording now" : nil, fresh > 0 ? "\(fresh) not watched" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Coming up's heading words: "1 clash", "2 clashes".
    package static func clashSummary(_ items: [ScheduledRecording]) -> String? {
        let clashes = items.filter(RecordingsHome.clashes).count
        return clashes == 0 ? nil : clashes == 1 ? "1 clash" : "\(clashes) clashes"
    }

    /// A Coming up row's time: "7:30 pm" today, "Thu 7:30 pm" within the week, else "Sat 8 Nov 11:30 pm".
    package static func time(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone))
            .replacingOccurrences(of: "\u{202F}", with: " ")
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let day = RecordingsHome.day(date, now: now, calendar: calendar)
        // R53: the weekday for tomorrow too ("Thu 7:30 pm"), as every other day of the week.
        let weekday = calendar.shortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
        return "\(day == "Tomorrow" ? weekday : day) \(time)"
    }

    /// The banner's kicker, in sentence case: "Continue · Sun 6 Dec".
    package static func kicker(_ item: Recording, progress: RecordingProgress, now: Date, calendar: Calendar = .current) -> String {
        let lead = item.status == "recording" ? "Recording now" : progress.fraction != nil ? "Continue" : "Recorded"
        guard let started = item.started else { return lead }
        return "\(lead) · \(date(of: started, now: now, calendar: calendar))"
    }

    /// A team's monogram disc: its first three letters.
    package static func monogram(_ name: String) -> String {
        String(name.filter { $0.isLetter }.prefix(3)).uppercased()
    }
}
