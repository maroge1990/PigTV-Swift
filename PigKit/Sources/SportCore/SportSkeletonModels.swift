import Foundation
import PigBase

/// Round 50 (9 Dec 2026, the sport build spec): the look its lists share.
nonisolated package enum SportSkeletonMetrics {
    /// The light tint on a followed row (rule 9).
    package static let followTint: Double = 0.12
}

/// A row's status column: the status (white; red with the dot live; grey "Finished") and a grey detail.
nonisolated package struct SportSkeletonStatus: Equatable, Sendable {
    package enum Tone: Equatable, Sendable { case live, finished, upcoming }
    package var text: String
    package var tone: Tone
    package var detail: String? = nil

    package init(text: String, tone: Tone, detail: String? = nil) {
        self.text = text
        self.tone = tone
        self.detail = detail
    }
}
