import Foundation

// D-44 batch 5 (Apple 119, R5-Recordings-*): what the Recordings tab draws, as pure functions (RecordingsHomeTests).
// No library: one featured recording across the top, the rest as large cards, and Coming up as a strip whose "All ›"
// opens Scheduled. Only what the feeds supply: no league, no UHD, no rule name on a recording.

nonisolated package enum RecordingsHome {
    /// D-85: the words beside the rose mark on a recording being made (sentence case; it was "REC · NOW").
    package static let recordingWord = "Recording"

    /// S2 (D-85; Codex review of 465, finding 8): a rail card's opacity: the hint's (45%) only while the rail's trailing
    /// end cuts it (it starts inside the rail and runs past its end) and it is not focused; else full.
    package static func hintOpacity(minX: CGFloat, maxX: CGFloat, railWidth: CGFloat, focused: Bool) -> Double {
        guard !focused, railWidth > 0, minX < railWidth, maxX > railWidth + 0.5 else { return 1 }
        return RecordingsMetrics.hintOpacity
    }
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

    /// The featured kicker: "CONTINUE · SAT 1 NOV", "RECORDING NOW · …", else "RECORDED · …".
    package static func kicker(_ item: Recording, progress: RecordingProgress, now: Date) -> String {
        let lead = item.status == "recording" ? "Recording now" : progress.fraction != nil ? "Continue" : "Recorded"
        guard let started = item.started else { return lead.uppercased() }
        let day = DetailText.day(started, now: now)
        let date = ["Today", "Yesterday", "Tomorrow"].contains(day) ? day : started.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return "\(lead) · \(date)".uppercased()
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

/// A removal committed after its Undo (Apple 124): what to send, for which server and account (`CacheScope.digest`).
nonisolated package struct PendingRemoval: Codable, Equatable, Sendable {
    package enum Kind: String, Codable, Sendable { case recording, cancelSchedule, deleteSchedule, rule }
    package let kind: Kind
    package let id: Int
    package let scope: String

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

    package init(kind: Kind, id: Int, scope: String) {
        self.kind = kind
        self.id = id
        self.scope = scope
    }
}

/// The removals committed and not yet confirmed by the server, kept in UserDefaults so a process killed in the
/// background replays them (Codex 5b round 1, high). `inFlight` is this process's sends, so a replay never sends one twice.
@MainActor
final package class PendingRemovalLog {
    package static let shared = PendingRemovalLog(defaults: .standard)
    package static let storageKey = "pigtv.pendingRemovals.v1"
    private let defaults: UserDefaults
    package var inFlight: Set<String> = []

    package init(defaults: UserDefaults) { self.defaults = defaults }

    package func all() -> [PendingRemoval] {
        defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode([PendingRemoval].self, from: $0) } ?? []
    }
    package func pending(scope: String) -> [PendingRemoval] { all().filter { $0.scope == scope } }
    package func contains(_ op: PendingRemoval) -> Bool { all().contains(op) }
    /// At most one operation per server, account and item (Apple 126): a new one replaces any other for that key.
    package func add(_ op: PendingRemoval) { save(all().filter { !($0.scope == op.scope && $0.key == op.key) } + [op]) }
    package func remove(_ op: PendingRemoval) { save(all().filter { $0 != op }) }
    /// Every operation for an item (Undo).
    package func remove(scope: String, key: String) { save(all().filter { !($0.scope == scope && $0.key == key) }) }
    private func save(_ ops: [PendingRemoval]) {
        if ops.isEmpty { defaults.removeObject(forKey: Self.storageKey) }
        else if let data = try? JSONEncoder().encode(ops) { defaults.set(data, forKey: Self.storageKey) }
    }
}

/// 1.4.2 (TestFlight 1.4.1 item 9): a game set to record when it is listed (a C-M `game` rule, #234: "No TV listing found",
/// Record makes the rule, not a schedule, until an airing appears) was missing from Coming up, which listed schedules
/// only (Arsenal v AFC Bournemouth, Cardinals v Jets). Each such game is a Coming up row, "Waiting for a channel" at the
/// game's time (server 1042's `gameStart`), until its schedule exists and the ordinary row takes over. Pure.
nonisolated package enum PendingGames {
    /// The row's status: no schedule has it (`ScheduledRecording.isWaitingForChannel`).
    package static let status = ScheduledRecording.waitingForChannelStatus
    package static let words = ScheduledRecording.waitingForChannelWords

    /// 1.4.2 (Codex round 2): Coming up with nothing in it, when the rules could not be read: the games waiting for a
    /// channel are unknown, so never "Nothing scheduled".
    package static func emptyWords(rulesFailed: Bool) -> String {
        rulesFailed ? "Games waiting for a channel couldn't be checked" : "Nothing scheduled"
    }

    /// 1.4.2 (Codex round 1): Coming up's count, the waiting games apart: "2 scheduled", "2 scheduled, 1 waiting for a
    /// channel", "1 waiting for a channel".
    package static func counts(_ items: [ScheduledRecording]) -> String {
        let waiting = items.filter(\.isWaitingForChannel).count
        let scheduled = items.count - waiting
        return [scheduled > 0 || waiting == 0 ? "\(scheduled) scheduled" : nil,
                waiting > 0 ? "\(waiting) \(words.lowercased())" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// The rows: each game rule the server says is `waiting` (server 1043, Codex round 1: never a cancelled game or a
    /// schedule the viewer cancelled), that is on, has nothing scheduled (`upcoming` 0 and no active schedule for its
    /// game), and whose game is still to start; not one waiting on its Undo. A rule from an older server has none.
    package static func rows(_ rules: [RecordingRule], schedules: [ScheduledRecording], hidden: Set<String> = [],
                     now: Date) -> [ScheduledRecording] {
        let scheduled = Set(schedules.filter { $0.isActive || $0.isCancelling }.compactMap(\.game))
        return rules.compactMap { rule -> ScheduledRecording? in
            guard rule.kind == "game", rule.waiting == true, rule.isOn, (rule.upcoming ?? 0) == 0,
                  !hidden.contains(RecordingsHome.key(rule)),
                  let start = rule.gameStart, start > now.timeIntervalSince1970 * 1000 else { return nil }
            if let game = rule.gameId, scheduled.contains(game) { return nil }
            return row(rule, start: start)
        }
    }

    /// One rule as a Coming up row: the rule's id negated (never a schedule's), the game's title and time, no channel.
    package static func row(_ rule: RecordingRule, start: Double) -> ScheduledRecording? {
        var json: [String: Any] = ["id": -rule.id, "title": rule.match, "program_start": start,
                                   "program_end": rule.gameEnd.flatMap { $0 > start ? $0 : nil } ?? start + 3 * 3_600_000,
                                   "status": status, "rule_id": rule.id]
        if let game = rule.gameId { json["gameId"] = game }
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(ScheduledRecording.self, from: data)
    }

    /// The rule a row stands for, from the rules listed.
    package static func rule(of item: ScheduledRecording, in rules: [RecordingRule]) -> RecordingRule? {
        guard item.isWaitingForChannel, let id = item.rule_id else { return nil }
        return rules.first { $0.id == id }
    }
}
