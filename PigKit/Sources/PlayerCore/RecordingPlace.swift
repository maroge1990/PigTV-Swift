import Foundation

/// PigTV #615: where a recording that stopped mid-play carries on. A seek the player has not reached yet counts: the clock
/// still says the place it was leaving. Pure (`RecordingPlaceTests`).
nonisolated package struct RecordingPlace: Equatable, Sendable {
    /// The seek under way, until the picture plays at it.
    private var aim: Double?
    /// Seconds played since the seek without reaching it: it landed somewhere else, or was dropped.
    private var elsewhere = 0

    package init() {}

    package mutating func sought(_ seconds: Double) {
        guard seconds.isFinite else { return }
        aim = max(0, seconds)
        elsewhere = 0
    }

    /// The clock while the picture plays, about once a second.
    package mutating func played(at seconds: Double) {
        guard let aim else { return }
        elsewhere += 1
        if abs(seconds - aim) < 3 || elsewhere >= 5 { self.aim = nil }
    }

    /// Where to carry on, `clock` being what the player last said (nil: nothing usable).
    package func stopped(at clock: Double?) -> Double { aim ?? clock ?? 0 }
}
