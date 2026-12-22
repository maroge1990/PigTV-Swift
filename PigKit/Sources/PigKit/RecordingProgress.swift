import Foundation

// Resume position and watched state of a recording, in one place for the
// Recordings page and its cards: the server's per-login values on the
// recordings list (`position_sec`, `watched`).

nonisolated package struct RecordingProgress: Equatable, Sendable {
    /// 0...1 of a partly watched recording, or nil (not started, finished or live).
    package var fraction: Double?
    package var watched: Bool
    package static let none = RecordingProgress(fraction: nil, watched: false)

    /// 1.6.2 (item 28): what a recording's progress bar draws, which is always there (it appeared and went on Watched /
    /// Unwatched, so the card changed height): full once watched, else how far in, else an empty track.
    package var barFraction: Double { watched ? 1 : fraction ?? 0 }

    package init(fraction: Double? = nil, watched: Bool) {
        self.fraction = fraction
        self.watched = watched
    }
}

nonisolated extension Recording {
    package func progress() -> RecordingProgress {
        guard status == "completed" else { return .none }
        if watched ?? false { return RecordingProgress(fraction: nil, watched: true) }
        return RecordingProgress(fraction: Recording.resumeFraction(position: position_sec ?? 0, duration: duration_sec), watched: false)
    }

    /// 0…1 of a recording already watched (the player's resume point), or nil when nothing useful is remembered.
    package static func resumeFraction(position: Double, duration: Double?) -> Double? {
        guard let duration, duration > 0, position > 10, position < duration - 30 else { return nil }
        return min(1, position / duration)
    }
}

/// What the Recordings page lists, as pure functions (`RecordingsRowsTests`).
nonisolated package enum RecordingsRows {
    /// Review F6: how often the Recordings page refreshes itself while it is on screen (it stops when it isn't).
    /// Often while something is changing (a recording running or due within five minutes, or a file being
    /// prepared, analysed or compressed), rarely otherwise. The TV has no pull-to-refresh.
    package static let busyRefresh: TimeInterval = 15
    package static let idleRefresh: TimeInterval = 60

    package static func refreshInterval(recordings: [Recording], schedules: [ScheduledRecording], now: Date) -> TimeInterval {
        let soon = now.addingTimeInterval(5 * 60)
        let changingSchedule = schedules.contains { item in
            ["recording", "waiting"].contains(item.status)
                || (item.status == "scheduled" && item.start <= soon)
        }
        let changingFile = recordings.contains { item in
            item.status == "recording"
                || ["pending", "preparing"].contains(item.native_status ?? "")
                || ["pending", "running"].contains(item.ad_detect_status ?? "")
                || ["pending", "running"].contains(item.compress_status ?? "")
        }
        return changingSchedule || changingFile ? busyRefresh : idleRefresh
    }

    /// Partly watched, newest first.
    package static func continueWatching(_ recordings: [Recording], progress: (Recording) -> RecordingProgress) -> [Recording] {
        recordings
            .filter { $0.status == "completed" && progress($0).fraction != nil }
            .sorted { ($0.started_at ?? 0, $0.id) > ($1.started_at ?? 0, $1.id) }
    }

    /// Failed recordings that are not the other half of a listed problem
    /// schedule (those are counted once, as the schedule).
    package static func failedRecordings(_ recordings: [Recording], schedules: [ScheduledRecording]) -> [Recording] {
        let covered = Set(problemSchedules(schedules).map(\.id))
        return recordings.filter { $0.status == "failed" && !($0.scheduled_id.map(covered.contains) ?? false) }
    }

    package static func problemSchedules(_ schedules: [ScheduledRecording]) -> [ScheduledRecording] {
        schedules.filter { ["missed", "failed"].contains($0.status) }
    }
}
