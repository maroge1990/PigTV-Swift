import Foundation
import PigBase

// D-44 batch 5 (Apple 119, R5-Recordings-*): what the Recordings tab draws, as pure functions (RecordingsHomeTests).
// No library: one featured recording across the top, the rest as large cards, and Coming up as a strip whose "All ›"
// opens Scheduled. Only what the feeds supply: no league, no UHD, no rule name on a recording.

nonisolated package enum RecordingsHome {
    /// D-85: the words beside the rose mark on a recording being made (sentence case; it was "REC · NOW").
    package static let recordingWord = "Recording"

    /// The recordings the tab shows: everything but the failed ones (Scheduled › Needs attention owns those) and the
    /// ones waiting on their Undo (`hidden`, keys from `RecordingsHome.key`). Recording now first, then newest first.
    package static func shelf(_ recordings: [Recording], hidden: Set<String> = []) -> [Recording] {
        recordings
            .filter { $0.status != "failed" && !hidden.contains(key($0)) }
            .sorted { lhs, rhs in
                let l = lhs.status == "recording", r = rhs.status == "recording"
                if l != r { return l }
                return (lhs.started_at ?? 0, lhs.id) > (rhs.started_at ?? 0, rhs.id)
            }
    }

    /// The featured recording: the newest partly watched one (Continue), else the newest finished one not yet watched,
    /// else the first of the shelf.
    package static func featured(_ shelf: [Recording], progress: (Recording) -> RecordingProgress) -> Recording? {
        if let resume = RecordingsRows.continueWatching(shelf, progress: progress).first { return resume }
        if let fresh = shelf.first(where: { $0.status == "completed" && !progress($0).watched }) { return fresh }
        return shelf.first
    }

    /// The cards under the featured one, in the shelf's order.
    package static func cards(_ shelf: [Recording], featured: Recording?) -> [Recording] {
        shelf.filter { $0.id != featured?.id }
    }

    /// Coming up: the schedules still to start (scheduled or waiting), and (1.4.2) the games waiting for their channel
    /// (`PendingGames.rows`), soonest first, without the ones waiting on their Undo. One recording now is already a card.
    package static func comingUp(_ schedules: [ScheduledRecording], hidden: Set<String> = [],
                         pending: [ScheduledRecording] = []) -> [ScheduledRecording] {
        (schedules.filter { ["scheduled", "waiting"].contains($0.status) && !hidden.contains(key($0)) } + pending)
            .sorted { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
    }

    /// It clashes (#12): it loses its clash, or another schedule needs its connection.
    package static func clashes(_ item: ScheduledRecording) -> Bool {
        item.isBeaten || !(item.conflictsWith ?? []).isEmpty
    }

    /// "Today 10:20 pm", "Tomorrow 9:30 pm", "Tue 9:30 pm" within the week, else "Sat 8 Nov 11:30 pm".
    package static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
        return "\(day(date, now: now, calendar: calendar)) \(time)"
    }

    /// "Today", "Tomorrow", "Tue" within the week, else "Sat 8 Nov".
    package static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated)
        let startOfToday = calendar.startOfDay(for: now)
        if let week = calendar.date(byAdding: .day, value: 7, to: startOfToday), date >= startOfToday, date < week {
            return date.formatted(style)
        }
        // 1.4.3 (item 23): the house date ("Mon 21 Dec", as GuideDayStrip). The system format gave "Mon, 21 Dec" (en_AU)
        // or "Mon, Dec 21" (en_US) on Coming up's rows.
        return GuideDayStrip.date(date, calendar: calendar)
    }

    /// The strip's chip text: "Today 10:20 pm", or "Clash · Sat 8 Nov 11:30 pm".
    package static func chip(_ item: ScheduledRecording, now: Date) -> String {
        (clashes(item) ? "Clash · " : "") + when(item.start, now: now)
    }

    /// "Channel · 2 h 05 min", "Channel · from 9:30 pm" while it records, "Channel · 14 min left" when partly watched.
    package static func meta(_ item: Recording, progress: RecordingProgress) -> String {
        var parts = [item.channel_name ?? "Channel unavailable"]
        if item.status == "recording", let started = item.started {
            parts.append("from \(started.formatted(date: .omitted, time: .shortened))")
        } else if let fraction = progress.fraction, let duration = item.duration_sec, duration > 0 {
            parts.append("\(DetailText.duration(duration * (1 - fraction))) left")
        } else if let duration = item.duration_sec, duration > 0 {
            parts.append(DetailText.duration(duration))
        }
        return parts.joined(separator: " · ")
    }

    /// The key a recording, schedule or rule is hidden by while its removal waits on the Undo.
    package static func key(_ item: Recording) -> String { "recording:\(item.id)" }
    package static func key(_ item: ScheduledRecording) -> String { "schedule:\(item.id)" }
    package static func key(_ item: RecordingRule) -> String { "rule:\(item.id)" }
}

/// The two teams of a game recording, for its art (D-44: "team logos for sport"). Recordings carry no game id, so the
/// "A v B" title is matched against the Sport data already loaded (C-R cards' competitors; only their cached
/// `/api/logo/` logos); a title naming two sides with no card found draws monogram discs. Pure (RecordingsHomeTests).
nonisolated package enum RecordingTeams {
    private static let separators = [" v ", " vs. ", " vs ", " @ "]

    /// The two sides of "AFL: Collingwood v Carlton · Round 3" ("Collingwood", "Carlton"); nil for any other title.
    package static func sides(_ title: String) -> (String, String)? {
        var text = title
        if let dot = text.range(of: " · ") { text = String(text[..<dot.lowerBound]) }
        if let colon = text.range(of: ": ") { text = String(text[colon.upperBound...]) }
        for separator in separators {
            let parts = text.components(separatedBy: separator)
            guard parts.count == 2 else { continue }
            let a = parts[0].trimmingCharacters(in: .whitespaces), b = parts[1].trimmingCharacters(in: .whitespaces)
            guard !a.isEmpty, !b.isEmpty, a.count <= 40, b.count <= 40 else { return nil }
            return (a, b)
        }
        return nil
    }

    /// The teams in the title's order, with the logos of the first loaded game whose two competitors are the title's
    /// two sides; without one, the two sides' names (monogram discs). Nil when the title is not "A v B".
    /// A18: `gameId` (#345, the game the recording was made for) is looked up first, so a linked game gives its logos
    /// even when the title names the sides differently; and without a whole game (the front page's answer only holds
    /// recent and coming games, so a game recorded days ago has gone from it), each side takes the logo of a team the
    /// loaded Sport data knows by that name (`known`: the follows and every loaded game's sides). Before, a recording
    /// whose game had left the front page always drew monograms.
    /// 1.3.1: the server's `teams` (the linked game's two sides with their logo-cache paths) come before all of that,
    /// so a game the loaded Sport data does not hold (recording 214, Arsenal v Real Madrid, drew no Real Madrid logo)
    /// still draws both logos; a side the server has no logo for takes a known team's. Codex 1.3.1 (medium): whatever
    /// the title says ("Saturday Footy"): in the title's order when it names the sides, else the server's.
    package static func match(title: String, games: [SportsGame], gameId: String? = nil, teams: RecordingSides? = nil,
                      known: [RecordTeam] = []) -> [RecordTeam]? {
        let named = sides(title)
        if let served = teams?.sides, served.count == 2,
           served.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let two = served.map { RecordTeam(name: $0.name, logo: $0.cachedLogo ?? logo(for: $0.name, in: known)) }
            guard let (a, b) = named else { return two }
            return ordered(two, a: a, b: b)
        }
        guard let (a, b) = named else { return nil }
        if let gameId, let game = games.first(where: { $0.id == gameId }), game.competitors.count == 2 {
            return ordered(game.competitors.map { RecordTeam(name: $0.name, logo: $0.cachedLogo) }, a: a, b: b)
        }
        for game in games where game.competitors.count == 2 {
            let names = game.competitors
            if let first = names.first(where: { same($0.name, a) }), let second = names.first(where: { same($0.name, b) }),
               first.id != second.id {
                return [RecordTeam(name: first.name, logo: first.cachedLogo), RecordTeam(name: second.name, logo: second.cachedLogo)]
            }
        }
        return [RecordTeam(name: a, logo: logo(for: a, in: known)), RecordTeam(name: b, logo: logo(for: b, in: known))]
    }

    /// A recording's teams (`match`), with the server's sides and its linked game.
    package static func match(_ item: Recording, games: [SportsGame], known: [RecordTeam] = []) -> [RecordTeam]? {
        match(title: item.title, games: games, gameId: item.gameId, teams: item.teams, known: known)
    }

    /// A game's two sides in the title's order: the one the title names first leads, else as given.
    private static func ordered(_ two: [RecordTeam], a: String, b: String) -> [RecordTeam] {
        let firstIndex = two.firstIndex { same($0.name, a) } ?? (two.firstIndex { same($0.name, b) }.map { 1 - $0 } ?? 0)
        return [two[firstIndex], two[1 - firstIndex]]
    }

    /// A18: every team the loaded Sport data has a cached logo for: the follows, then each loaded game's two sides.
    package static func known(games: [SportsGame], follows: [SportFront.Follow]) -> [RecordTeam] {
        var seen = Set<String>()
        let all = follows.map { RecordTeam(name: $0.name, logo: $0.cachedLogo) }
            + games.flatMap { game in game.competitors.map { RecordTeam(name: $0.name, logo: $0.cachedLogo) } }
        // Codex fix check of 508: one entry per name and logo, so a name two teams share (two sports) keeps both logos and
        // `logo(for:in:)` sees the conflict.
        return all.filter { $0.logo != nil && seen.insert(fold($0.name) + "\u{0}" + ($0.logo ?? "")).inserted }
    }

    /// A side's logo from the teams known by name: the team named exactly, else the one team a whole-word match finds
    /// ("Arizona" in "Arizona Cardinals", never "Melbourne City" for "Manchester City"), as one team's logo must never
    /// stand for another. Codex round 1 (medium): when the whole words fit teams with different logos ("Giants": New
    /// York's and San Francisco's), none is chosen (the monogram), so the badge never depends on which loaded first.
    package static func logo(for side: String, in known: [RecordTeam]) -> String? {
        let s = words(side)
        guard !s.isEmpty else { return nil }
        let exact = Set(known.filter { words($0.name) == s }.compactMap(\.logo))
        if !exact.isEmpty { return exact.count == 1 ? exact.first : nil }
        let logos = Set(known.filter { team in
            let t = words(team.name)
            return !t.isEmpty && (t.contains(s) || s.contains(t))
        }.compactMap(\.logo))
        return logos.count == 1 ? logos.first : nil
    }

    /// " arizona cardinals ": the folded words with a space each side, so a whole-word match is a substring match.
    private static func words(_ text: String) -> String {
        let parts = fold(text).split { !$0.isLetter && !$0.isNumber }
        return parts.isEmpty ? "" : " " + parts.joined(separator: " ") + " "
    }

    /// "Man City" is "Manchester City" when one holds the other, or they share their last word ("Kansas City Chiefs" /
    /// "Chiefs"); case and accents are ignored.
    package static func same(_ competitor: String, _ side: String) -> Bool {
        let c = fold(competitor), s = fold(side)
        guard !c.isEmpty, !s.isEmpty else { return false }
        if c == s || c.contains(s) || s.contains(c) { return true }
        guard let cl = c.split(separator: " ").last, let sl = s.split(separator: " ").last, cl.count > 3 else { return false }
        return cl == sl
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }
}

/// What a cancel sent after its Undo (or at the next launch) asks of the server (C-M, the cancel's optional body; an older
/// server ignores it): the booking has not started, and is still on the channel and at the time the viewer saw. The guide can
/// move a booking earlier meanwhile, and it would be recording by then: it is kept (409), never stopped without a question.
nonisolated package struct CancelCondition: Codable, Equatable, Sendable {
    package struct Place: Codable, Equatable, Sendable {
        package let sourceId: Int
        package let channelItemId: String
        package var stableId: String?
        package let programStart: Double
    }
    package let notStarted: Bool
    /// Nil for a row an older server gave no channel identity.
    package var expect: Place?

    /// For one logged by an earlier version, which kept no more than the id.
    package static let notStartedYet = CancelCondition()
    private init() { notStarted = true }

    /// Nil once it records: stopping it was asked about.
    package init?(_ item: ScheduledRecording) {
        guard item.status != "recording" else { return nil }
        notStarted = true
        if let source = item.source_id, let channel = item.channel_item_id, !channel.isEmpty {
            expect = Place(sourceId: source, channelItemId: channel, stableId: item.channel_stable_id, programStart: item.program_start)
        }
    }
}

/// A removal committed after its Undo (Apple 124): what to send, for which server and account (`CacheScope.digest`).
nonisolated package struct PendingRemoval: Codable, Equatable, Sendable {
    package enum Kind: String, Codable, Sendable { case recording, cancelSchedule, deleteSchedule, rule }
    package let kind: Kind
    package let id: Int
    package let scope: String
    /// Only while the server still lists it as failed or missed, asked again just before it is sent (nil: an operation
    /// logged by an earlier version, or one that needs no such check).
    package var onlyFailed: Bool?
    /// A delete or cancel that was asked about while it was being recorded, so it may stop it. nil: not (or an older version's).
    package var stops: Bool? = nil
    /// A cancel of a booking that had not started: only while that is still so, and it is still where the viewer saw it
    /// (nil: a stop that was asked about, `stops`, another kind, or an earlier version's).
    package var condition: CancelCondition? = nil

    /// What it is sent with when it is replayed: an earlier version's cancel says neither what was seen nor that it may stop a
    /// recording, so it never stops one (Codex, round 2's check, high): the booking is back, and stopping it is asked again.
    package var replayCondition: CancelCondition? {
        kind == .cancelSchedule && condition == nil && stops != true ? .notStartedYet : condition
    }

    /// The key the lists hide it by (`RecordingsHome.key`).
    package var key: String { Self.key(kind, id) }
    package var flightKey: String { "\(scope)|\(kind.rawValue)|\(id)" }

    package static func key(_ kind: Kind, _ id: Int) -> String {
        switch kind {
        case .recording: "recording:\(id)"
        case .cancelSchedule, .deleteSchedule: "schedule:\(id)"
        case .rule: "rule:\(id)"
        }
    }

    package init(kind: Kind, id: Int, scope: String, onlyFailed: Bool? = nil, stops: Bool = false,
                 condition: CancelCondition? = nil) {
        self.condition = condition
        self.stops = stops ? true : nil
        self.kind = kind
        self.id = id
        self.scope = scope
        self.onlyFailed = onlyFailed
    }
}
