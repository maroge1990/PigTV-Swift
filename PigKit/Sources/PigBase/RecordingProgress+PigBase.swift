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
