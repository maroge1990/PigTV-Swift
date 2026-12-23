import SwiftUI
import PigBase
import PigState
import RecordingsCore
import SportCore

/// A failed library recording or a failed/missed schedule, for Needs attention.
nonisolated enum AttentionItem: Identifiable {
    case schedule(ScheduledRecording)
    case recording(Recording)
    var id: String {
        switch self {
        case .schedule(let item): "schedule-\(item.id)"
        case .recording(let item): "recording-\(item.id)"
        }
    }
}

/// What Scheduled lists, as pure functions (RecordingsHomeTests).
nonisolated enum ScheduledRows {
    /// Coming up: every active schedule (recording now, scheduled, waiting) and (1.4.2) every game waiting for its
    /// channel (`PendingGames.rows`), soonest first.
    static func upcoming(_ schedules: [ScheduledRecording], hidden: Set<String> = [],
                         pending: [ScheduledRecording] = []) -> [ScheduledRecording] {
        (schedules.filter { $0.isActive && !hidden.contains(RecordingsHome.key($0)) } + pending)
            .sorted { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
    }

    /// Needs attention: missed and failed schedules, then failed recordings not already counted as their schedule.
    static func attention(recordings: [Recording], schedules: [ScheduledRecording], hidden: Set<String> = []) -> [AttentionItem] {
        let items = RecordingsRows.problemSchedules(schedules).map(AttentionItem.schedule)
            + RecordingsRows.failedRecordings(recordings, schedules: schedules).map(AttentionItem.recording)
        return items.filter { item in
            switch item {
            case .schedule(let value): !hidden.contains(RecordingsHome.key(value))
            case .recording(let value): !hidden.contains(RecordingsHome.key(value))
            }
        }
    }

    /// The chip naming the rule a schedule came from: "Series", "Every Collingwood game"; "From a rule" when the rule is
    /// not loaded; nil for a one-off.
    static func ruleChip(_ item: ScheduledRecording, rules: [RecordingRule]) -> String? {
        guard let id = item.rule_id else { return nil }
        guard let rule = rules.first(where: { $0.id == id }) else { return "From a rule" }
        switch rule.kind {
        case "series": return "Series"
        case "game": return nil // 1.4.2: one game ("Arsenal v AFC Bournemouth"), never "Every … game"
        default: return "Every \(rule.match) game"
        }
    }

    /// "4 on · 1 off", the iPhone's rules tile.
    static func rulesSummary(_ rules: [RecordingRule]) -> String {
        let on = rules.filter(\.isOn).count, off = rules.count - on
        if rules.isEmpty { return "None yet" }
        return off == 0 ? "\(on) on" : "\(on) on · \(off) off"
    }

    /// "1 missed · 1 failed", the iPhone's Needs attention tile.
    static func attentionSummary(_ items: [AttentionItem]) -> String {
        let missed = items.filter { if case .schedule(let s) = $0 { s.status == "missed" } else { false } }.count
        let failed = items.count - missed
        var parts: [String] = []
        if missed > 0 { parts.append("\(missed) missed") }
        if failed > 0 { parts.append("\(failed) failed") }
        return parts.isEmpty ? "Nothing" : parts.joined(separator: " · ")
    }
}

extension ScheduledRows {
    /// The rules without the ones waiting on their Undo.
    nonisolated static func rules(_ rules: [RecordingRule], hidden: Set<String>) -> [RecordingRule] {
        rules.filter { !hidden.contains(RecordingsHome.key($0)) }
    }

    /// Needs attention's Delete: at once, with Undo (a failed or missed schedule, or a failed recording).
    @MainActor static func delete(_ item: AttentionItem, model: BrowseModel, presenter: AppPresenter) {
        switch item {
        case .schedule(let value): model.deleteScheduleWithUndo(value, presenter: presenter)
        case .recording(let value): model.recordingsData.deleteFailedWithUndo(value, presenter: presenter)
        }
    }
}
