import SwiftUI
import PigBase

nonisolated package struct PlayerSeekWindow: Equatable, Sendable {
    package var start: Double
    package var end: Double
    package var current: Double
    /// A live playlist (no end): only then is a play held back from the end (build 57, Codex review of 56).
    package var live: Bool = true
    /// How far behind the live edge a live play is held (build 56). Some providers deliver in bursts with pauses of up
    /// to ~16 s, and a healthy one fell 18.3 s behind (server FINDINGS FR-8); AVPlayer's default start, about three
    /// target durations (~12 s), runs dry in one. The server calls a feed lost at 24 s, before this runs out.
    /// Since build 72 (#7, D-36) a play builds this hold at `LiveCatchUp.slowRate` instead of starting with it.
    package static let liveOffset: Double = 30
    /// Within this many seconds of the end reads as live (as on the TV): the held offset plus slack.
    package static let liveMargin: Double = liveOffset + 10

    /// The furthest a seek goes: for a live playlist the held offset from the end, never before the window's
    /// start; for one that ends (a finite source), the end itself.
    package static func liveTarget(start: Double, end: Double, live: Bool) -> Double { live ? max(start, end - liveOffset) : end }

    /// Nil when there is nothing meaningful to scrub (under 5 s, or not finite).
    package init?(start: Double, end: Double, current: Double, live: Bool = true) {
        guard start.isFinite, end.isFinite, current.isFinite, end - start > 5 else { return nil }
        self.start = start; self.end = end; self.current = current; self.live = live
    }

    package var duration: Double { end - start }
    /// Where the picture is, 0…1 through the window.
    package var fraction: Double { Self.clamp((current - start) / duration) }
    package func time(at fraction: Double) -> Double { start + Self.clamp(fraction) * duration }
    package func behindLive(at fraction: Double) -> Double { max(0, end - time(at: fraction)) }
    package func isLive(at fraction: Double) -> Bool { behindLive(at: fraction) <= Self.liveMargin }
    /// The target of a ±seconds skip, clamped to the window and never nearer the edge than the held offset. A play still
    /// building its hold (nearer the edge than the offset, build 72) is never moved back by a forward skip.
    package func skipTarget(_ seconds: Double) -> Double {
        min(max(current + seconds, start), max(current, Self.liveTarget(start: start, end: end, live: live)))
    }
    /// Where a scrub released at `fraction` lands: never nearer the edge than the held offset, and, for a play still
    /// building its hold, never further forward than where it is (#159).
    package func scrubTarget(at fraction: Double) -> Double {
        min(time(at: fraction), max(current, Self.liveTarget(start: start, end: end, live: live)))
    }

    /// A drag's x position on a track `width` wide → fraction.
    package static func fraction(forX x: Double, width: Double) -> Double {
        guard width > 0 else { return 0 }
        return clamp(x / width)
    }

    /// "Live", or "2:15 behind live" / "1 h 05 min behind live" (S1, N2: sentence case).
    package func readout(at fraction: Double) -> String {
        isLive(at: fraction) ? "Live" : "\(PlayerTimeMath.behindText(behindLive(at: fraction))) behind live"
    }

    private static func clamp(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}
