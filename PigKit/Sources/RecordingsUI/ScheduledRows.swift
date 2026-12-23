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
