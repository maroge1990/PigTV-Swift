import SwiftUI

// The tvOS focus section, shared by the Sport cards and Recordings (they were Home's until Home was
// retired, #216). Cards take focus through the shared treatment (PigFocus.swift).

extension View {
    /// A tvOS focus section (Up/Down enter it as a whole); nothing on iOS.
    @ViewBuilder
    package func tvFocusSection() -> some View {
        #if os(tvOS)
        focusSection()
        #else
        self
        #endif
    }
}

/// "in 12 min" (rounded up, so a programme 30 s away reads "in 1 min").
nonisolated package enum Countdown {
    package static func text(to start: Date, now: Date) -> String {
        let seconds = start.timeIntervalSince(now)
        guard seconds > 0 else { return "starting now" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "in \(hours) h" : "in \(hours) h \(rest) min"
    }
}
