import Foundation
import PigBase
import SportCore

// 1.18.0 (BRIEF-1.18.0, Mocks 20-22): Recordings › Scheduled and Recurring as pure rules
// (ScheduledRulesTests). Scheduled: the bookings under date headings (Today, Tomorrow, "Saturday 6 March"), each with its
// start, what it is, its channel and what scheduled it ("Series · New episodes", "One-off", "Team · Arsenal"); a press
// opens its one action (Skip this game, Cancel recording, Stop recording; a clash's "Record this one instead" beside it).
// Recurring: the rules in two groups (Sports teams, TV series), each with its coverage and next recording; a press opens
// "Stop recording Arsenal games" / "Stop recording this series". Every action acts at once with the 10 s Undo. The views
// are ScheduledSection.swift, on every device.

nonisolated package enum ScheduledRules {
    /// Item 4: the empty sections, words only.
    package static let nothingScheduled = "Nothing scheduled"
    package static let noRecurring = "No recurring recordings"

    /// The key a schedule or rule is hidden by while its removal waits on the Undo (as `RecordingsHome.key`).
    package static func key(schedule id: Int) -> String { "schedule:\(id)" }
    package static func key(rule id: Int) -> String { "rule:\(id)" }

    /// The bookings Scheduled lists while a rule's Stop waits on its Undo: that rule's bookings still to start go with it
    /// (the server cancels them when the rule is deleted, C-M), so Scheduled N drops at once; one recording now stays.
    /// 1.18.0 (Codex R1, medium): a stopped rule's bookings, hidden from its confirmed removal until a schedules read
    /// that began after it (`BrowseModel.sendRemoval`); never "rule:" (that one settles with the rules).
    package static func key(stoppedRule id: Int) -> String { "rule-bookings:\(id)" }

    package static func withoutStoppedRules(_ items: [ScheduledRecording], hidden: Set<String>) -> [ScheduledRecording] {
        items.filter { item in
            guard let rule = item.rule_id,
                  hidden.contains(key(rule: rule)) || hidden.contains(key(stoppedRule: rule)) else { return true }
            return item.status == "recording"
        }
    }

    // MARK: Scheduled: the days (item 1)

    /// One date heading and its bookings, in start order.
    package struct Day: Equatable, Sendable, Identifiable {
        /// "2026-12-19": the day's own key (the heading's words can repeat across years).
        package let id: String
        package let title: String
        package let items: [ScheduledRecording]

        package init(id: String, title: String, items: [ScheduledRecording]) {
            self.id = id
            self.title = title
            self.items = items
        }
    }

    /// The bookings under their date headings, each day in start order (then id). A booking already under way (recording
    /// now, or its slot begun and waiting) started before today goes under Today, where it is happening.
    package static func days(_ items: [ScheduledRecording], now: Date, calendar: Calendar = .current) -> [Day] {
        let sorted = items.sorted { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
        let today = calendar.startOfDay(for: now)
        var out: [Day] = []
        for item in sorted {
            let day = max(calendar.startOfDay(for: item.start), today)
            let id = dayKey(day, calendar: calendar)
            if let last = out.last, last.id == id {
                out[out.count - 1] = Day(id: id, title: last.title, items: last.items + [item])
            } else {
                out.append(Day(id: id, title: dayTitle(day, now: now, calendar: calendar), items: [item]))
            }
        }
        return out
    }

    /// "Today", "Tomorrow", else the weekday, day and month in full ("Saturday 6 March"), in that order on every device.
    package static func dayTitle(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        let parts = calendar.dateComponents([.weekday, .day, .month], from: date)
        return "\(calendar.weekdaySymbols[(parts.weekday ?? 1) - 1]) \(parts.day ?? 1) \(calendar.monthSymbols[(parts.month ?? 1) - 1])"
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The Start column: "3:00 pm" (the day is the heading).
    package static func startTime(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current, calendar: calendar,
                                        timeZone: calendar.timeZone))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    // MARK: Scheduled: what a row says (item 1)

    /// The Scheduled by column: a series rule's "Series · New episodes" (or "Series · Every episode"), a team rule's
    /// "Team · Arsenal", a Sport follow rule's "Sport · AFL"; a booking of its own, or one game's rule (a game set to record
    /// once it is listed), "One-off"; a rule not loaded (yet), "From a rule".
    package static func scheduledBy(_ item: ScheduledRecording, rules: [RecordingRule]) -> String {
        guard let id = item.rule_id else { return "One-off" }
        guard let rule = rules.first(where: { $0.id == id }) else { return "From a rule" }
        switch rule.kind {
        case "series": return rule.newOnly == true ? "Series · New episodes" : "Series · Every episode"
        case "team": return "Team · \(rule.match)"
        case "game": return "One-off"
        default: return "Sport · \(rule.match)"
        }
    }

    /// The state the row keeps visible (today's words and marks), under its title: recording now, waiting for its
    /// channel, waiting for the slot or a viewer, the cancel under way, the clash it loses (why it waits) or wins; nil for a
    /// booking that will simply record (its ring says so).
    package static func statusLine(_ item: ScheduledRecording, all: [ScheduledRecording]) -> String? {
        if item.isCancelling { return item.statusLabel }
        if item.status == "recording" { return recordingNow }
        if item.isWaitingForChannel { return ScheduledRecording.waitingForChannelWords }
        if let clash = item.clashText(in: all) { return clash }
        if item.status == "waiting" { return item.statusLabel }
        return nil
    }

    package static let recordingNow = "Recording now"

    /// It clashes (#12): it loses its clash, or another schedule needs its connection (the row's warning tint).
    package static func clashes(_ item: ScheduledRecording) -> Bool {
        item.isBeaten || !(item.conflictsWith ?? []).isEmpty
    }

    // MARK: Booking options (item 2)

    /// The one action a booking's pop-up offers, Change recording (#681), and (a clash it loses, still to start) "Record
    /// this one instead".
    package enum Action: String, Equatable, Sendable, Identifiable {
        case skip, cancel, stop, change, chooseInstead
        package var id: String { rawValue }
    }

    /// A booking a rule made (and will not make again once skipped): any rule but one game's.
    package static func isRuleBooking(_ item: ScheduledRecording, rules: [RecordingRule]) -> Bool {
        guard let id = item.rule_id, !item.isWaitingForChannel else { return false }
        return rules.first(where: { $0.id == id })?.kind != "game"
    }

    /// The pop-up's actions, its one action first (focused): Stop recording while it records (brief default), Skip for a
    /// rule's booking, Cancel recording for a one-off (and a game waiting for its channel); then Change recording where
    /// there is a booking to change (#681); a clash it loses adds "Record this one instead" (today's choice, which still
    /// asks). Nothing while it is being cancelled.
    package static func actions(_ item: ScheduledRecording, rules: [RecordingRule]) -> [Action] {
        if item.isCancelling { return [] }
        let change: [Action] = item.canChangeRecording ? [.change] : []
        if item.status == "recording" { return [.stop] + change }
        var out: [Action] = [isRuleBooking(item, rules: rules) ? .skip : .cancel] + change
        if item.canChoose { out.append(.chooseInstead) }
        return out
    }

    /// The open pop-up still says what is true of the booking: its times, its channel, and what choosing it can cost. One
    /// that no longer does is shown again before anything is sent (Codex round 1).
    package static func isAsShown(_ shown: ScheduledRecording, loss: String?, now: ScheduledRecording, in all: [ScheduledRecording]) -> Bool {
        shown.program_start == now.program_start && shown.guideEnd == now.guideEnd && shown.channel_name == now.channel_name
            && (!now.canChoose || loss == now.chooseLossText(in: all))
    }

    package static func actionTitle(_ action: Action, _ item: ScheduledRecording, rules: [RecordingRule]) -> String {
        switch action {
        case .skip:
            switch rules.first(where: { $0.id == item.rule_id })?.kind {
            case "series": return "Skip this episode"
            case "team", "sport": return "Skip this game"
            default: return "Skip this recording"
            }
        case .cancel: return "Cancel recording"
        case .stop: return "Stop recording"
        case .change: return "Change recording"
        case .chooseInstead: return "Record this one instead"
        }
    }

    /// The Undo toast's words ("Arsenal v Liverpool skipped"). Stop has none: it asks first, then stops (`asksFirst`).
    package static func undoWords(_ action: Action, _ item: ScheduledRecording) -> String {
        switch action {
        case .skip: return "\(item.title) skipped"
        case .cancel: return "\(item.title) cancelled"
        case .stop, .change, .chooseInstead: return ""
        }
    }

    // MARK: Stop on a recording in progress (Mark, SPEC Q4, 18 Dec)

    /// Stopping a recording in progress cannot be put back, so it asks first (as Sign out does); once answered it stops
    /// at once, with no Undo. Skip and Cancel (nothing started yet) act at once with Undo.
    package static func asksFirst(_ action: Action) -> Bool { action == .stop }

    /// What a press on the booking pop-up's action does (the view does exactly this, `RecordingsScheduledSection.picked`):
    /// Stop asks, then (answered) stops now, with no Undo and not waiting for the pop-up to close; Skip and Cancel go with
    /// Undo; the clash choice asks its own question.
    package enum PickOutcome: Equatable, Sendable { case ask, stopNow, withUndo(String), change, chooseInstead }
    package static func outcome(_ action: Action, _ item: ScheduledRecording, confirming: Bool) -> PickOutcome {
        switch action {
        case .stop: return confirming ? .stopNow : .ask
        case .skip, .cancel: return .withUndo(undoWords(action, item))
        case .change: return .change
        case .chooseInstead: return .chooseInstead
        }
    }
    package static func stopQuestion(_ item: ScheduledRecording) -> String { "Stop recording \(item.title)?" }
    package static let stopMessage = "What it has recorded so far is kept."
    package static let stopConfirm = "Stop recording"
    package static let stopKeep = "Keep recording"
    package static let stopFailedTitle = "Not stopped"

    // MARK: Recurring (item 3)

    package enum Group: String, CaseIterable, Equatable, Sendable, Identifiable {
        case teams, series
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .teams: "Sports teams"
            case .series: "TV series"
            }
        }
    }

    /// One group's heading and its rules.
    package struct RuleGroup: Equatable, Sendable, Identifiable {
        package let group: Group
        package let rules: [RecordingRule]
        package var id: String { group.rawValue }
    }

    /// A rule's group: a team's (or a Sport follow's) games, or a series; nil for one game's rule (Scheduled lists it).
    package static func group(_ rule: RecordingRule) -> Group? {
        switch rule.kind {
        case "series": .series
        case "team", "sport": .teams
        default: nil
        }
    }

    /// The rules Recurring lists, by group (Sports teams, then TV series; a group with none is left out), each by name: only
    /// rules that record (on, and not dormant: server 1099's rule of a maker following none of its sport's competitions is
    /// shown as no rule), and none waiting on its Undo.
    package static func recurring(_ rules: [RecordingRule], hidden: Set<String> = []) -> [RuleGroup] {
        let shown = rules.filter { $0.isOn && $0.dormant != true && !hidden.contains(key(rule: $0.id)) && group($0) != nil }
        return Group.allCases.compactMap { group in
            let rows = shown.filter { Self.group($0) == group }.sorted { a, b in
                let order = a.match.localizedCaseInsensitiveCompare(b.match)
                return order == .orderedSame ? a.id < b.id : order == .orderedAscending
            }
            return rows.isEmpty ? nil : RuleGroup(group: group, rules: rows)
        }
    }

    /// Recurring N in the section strip.
    package static func recurringCount(_ rules: [RecordingRule], hidden: Set<String> = []) -> Int {
        recurring(rules, hidden: hidden).reduce(0) { $0 + $1.rules.count }
    }

    /// The Recording rule column's second line: a team's sport, a series' channel.
    package static func ruleDetail(_ rule: RecordingRule) -> String? {
        let text: String?
        switch rule.kind {
        case "team": text = rule.sport
        case "series": text = rule.channelName
        default: text = nil
        }
        guard let value = text?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        return value
    }

    /// The Coverage column: a team rule covers the followed competitions of its sport ("Your football competitions",
    /// never "All competitions"); a series its new episodes ("New episodes") or every episode; a Sport follow every game.
    package static func coverage(_ rule: RecordingRule) -> String {
        switch rule.kind {
        case "team": RecordingRule.coverage(sport: rule.sport)
        case "series": rule.newOnly == true ? "New episodes" : "Every episode"
        default: "Every game"
        }
    }

    /// The rule's next recording: its soonest booking still to come or under way (not one waiting on its Undo).
    package static func next(_ rule: RecordingRule, schedules: [ScheduledRecording], hidden: Set<String> = []) -> ScheduledRecording? {
        schedules
            .filter { $0.rule_id == rule.id && $0.isActive && !hidden.contains(key(schedule: $0.id)) }
            .min { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
    }

    /// The Next recording column: "Recording now", "Today 3:00 pm", "Tomorrow 7:30 pm", "Sat 6 Mar 3:00 pm"; with none,
    /// "No upcoming games" (a team's) or "No new episodes" (a series'). #450 (1.20.1): a team rule with no booking of its
    /// own shows its team's next game from the server (`nextGame`, 3.15.0) when known: its day and time, the same words
    /// (whether it is booked is the ring, `nextMark`).
    package static func nextWords(_ rule: RecordingRule, next: ScheduledRecording?, now: Date, calendar: Calendar = .current) -> String {
        guard let next else {
            if let game = nextGame(rule) { return when(game.start, now: now, calendar: calendar) }
            return rule.kind == "series" ? "No new episodes" : "No upcoming games"
        }
        if next.status == "recording" { return recordingNow }
        return when(next.start, now: now, calendar: calendar)
    }

    /// "Today 3:00 pm", "Tomorrow 7:30 pm", "Sat 6 Mar 3:00 pm".
    private static func when(_ start: Date, now: Date, calendar: Calendar) -> String {
        let day: String
        if calendar.isDate(start, inSameDayAs: now) {
            day = "Today"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(start, inSameDayAs: tomorrow) {
            day = "Tomorrow"
        } else {
            let parts = calendar.dateComponents([.weekday, .day, .month], from: start)
            day = "\(calendar.shortWeekdaySymbols[(parts.weekday ?? 1) - 1]) \(parts.day ?? 1) \(calendar.shortMonthSymbols[(parts.month ?? 1) - 1])"
        }
        return "\(day) \(startTime(start, calendar: calendar))"
    }

    /// #450 (1.20.1): a team rule's next game from the server (3.15.0's `nextGame`, its start known), and whether any
    /// active schedule records it (another rule's booking, such as a one-game rule made from Record on that game, or a
    /// viewer's); nil for another kind, an older server or no game known.
    package static func nextGame(_ rule: RecordingRule) -> (start: Date, booked: Bool)? {
        guard rule.kind == "team", let game = rule.nextGame, let start = game.start, start.isFinite else { return nil }
        return (Date(timeIntervalSince1970: start / 1000), game.booked)
    }

    /// #450 (1.20.1): the Next column's mark (nil: none). The rule's own booking as before: the dot while it records, else
    /// none. With no booking of its own, the team's next game: the rose ring when a schedule records it (ring = booked),
    /// no ring while nothing has booked it yet (a visual cue, not words).
    /// #450 (Codex R1, medium): booked as `nextGameBooked` decides it (`schedules`: the scheduled list this app holds, nil
    /// while none has been read).
    package static func nextMark(_ rule: RecordingRule, next: ScheduledRecording?, schedules: [ScheduledRecording]? = nil,
                         hidden: Set<String> = []) -> PigRecordingState? {
        if let next { return next.status == "recording" ? .recording : nil }
        guard nextGame(rule) != nil else { return nil }
        return nextGameBooked(rule, schedules: schedules, hidden: hidden) ? .willRecord : nil
    }

    /// #450 (Codex R1, medium): whether the team's next game is booked. The server's `booked` comes with the rules, which
    /// a cancel does not reload (it reloads the schedules), so a cancelled game kept its ring, and during the Undo of a
    /// booking the ring came back. With a scheduled list read (`schedules`), this app decides: booked only while an active
    /// schedule (scheduled, waiting or recording; never one cancelling) records that game and is not being removed here
    /// (`hidden`: a cancel's Undo, a removal not yet settled, a stopped rule's bookings). Only with no list read yet, the
    /// server's `booked`.
    package static func nextGameBooked(_ rule: RecordingRule, schedules: [ScheduledRecording]?, hidden: Set<String> = []) -> Bool {
        guard let game = rule.nextGame else { return false }
        guard let schedules else { return game.booked }
        guard let id = game.gameId, !id.isEmpty else { return false }
        return withoutStoppedRules(schedules, hidden: hidden).contains {
            $0.game == id && $0.isActive && !hidden.contains(key(schedule: $0.id))
        }
    }

    /// #450: the column has a time to show (a booking of the rule's own, or the team's next game), not its "none" words.
    package static func hasNext(_ rule: RecordingRule, next: ScheduledRecording?) -> Bool {
        next != nil || nextGame(rule) != nil
    }

    /// The rule's pop-up action ("Stop recording Arsenal games", "Stop recording this series").
    package static func stopTitle(_ rule: RecordingRule) -> String {
        rule.kind == "series" ? "Stop recording this series" : "Stop recording \(rule.match) games"
    }

    /// Its Undo toast ("Stopped recording Arsenal games", as Settings › Sport's Record all games off says it).
    package static func stoppedWords(_ rule: RecordingRule) -> String {
        rule.kind == "series" ? "Stopped recording \(rule.match)" : "Stopped recording \(rule.match) games"
    }

    // MARK: Focus after a removal (items 2, 3)

    /// The row focus moves to once `removed` have gone: the focused one if it stays, else the next, else the previous.
    package static func focusAfterRemoval(order: [String], removed: Set<String>, focused: String?) -> String? {
        guard let focused, let index = order.firstIndex(of: focused) else { return order.first { !removed.contains($0) } }
        if !removed.contains(focused) { return focused }
        if let next = order[(index + 1)...].first(where: { !removed.contains($0) }) { return next }
        return order[..<index].last { !removed.contains($0) }
    }
}
