import Foundation
import PigBase
import SportCore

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
