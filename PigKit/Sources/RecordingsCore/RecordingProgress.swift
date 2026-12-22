import Foundation
import PigBase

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
