import Foundation

/// PigTV #627 (Mark's choice, 24 Dec 2026): after a phone call or Siri, what was playing carries on by itself; what the
/// viewer had paused stays paused. Only when the system says that it may resume, and only on screen (or in Picture in
/// Picture): a call that took the whole screen may end while the app is still behind another. Pure
/// (`PlaybackInterruptionTests`).
nonisolated package struct PlaybackInterruption: Equatable, Sendable {
    /// The interruption stopped it, and nothing has started or paused it since.
    private var stoppedIt = false
    /// The interruption is over and it may play: it waits for the app to be on screen.
    private var waiting = false

    package init() {}

    /// An interruption began; `playing`: it had not been stopped yet (else `stopped` says so).
    package mutating func began(playing: Bool) {
        if playing { stoppedIt = true }
        waiting = false
    }

    /// The player says that the interruption stopped it.
    package mutating func stopped() {
        stoppedIt = true
        waiting = false
    }

    /// Anything else started or stopped it (the viewer, the end of the play): theirs to decide from then on.
    package mutating func changed() { self = PlaybackInterruption() }

    /// The interruption ended. -> true: play now.
    package mutating func ended(mayResume: Bool, onScreen: Bool) -> Bool {
        guard stoppedIt, mayResume else { changed(); return false }
        guard onScreen else { waiting = true; return false }
        changed()
        return true
    }

    /// The app is on screen again. -> true: play now.
    package mutating func cameOnScreen() -> Bool {
        guard waiting else { return false }
        changed()
        return true
    }
}
