import Foundation
import PigBase
import SportCore

private nonisolated struct PositionBody: Encodable { let position_sec: Double }

extension APIClient {
    package func recordingPosition(id: Int) async -> RecordingPosition? {
        guard let reply = try? await response("recordings/\(id)/position", timeout: 5) else { return nil }
        return try? JSONDecoder().decode(RecordingPosition.self, from: reply.data)
    }

    /// #374 (Codex sign-off of 412, M6): the same save, saying whether the server took it (2xx).
    package func sendRecordingPosition(id: Int, seconds: Double) async -> Bool {
        guard RecordingResume.shouldSave(seconds),
              let reply = try? await response("recordings/\(id)/position", method: "PUT", body: PositionBody(position_sec: seconds), timeout: 8)
        else { return false }
        return (200..<300).contains(reply.status)
    }
}

/// #335 (D-67): "Go to live" on a recording still being made, played from its live playlist: offered only while the
/// playhead is more than `behind` seconds short of the live point (`RecordingLiveEdge.target`), and it jumps there.
/// For 8 s after the jump "Back to 1:02:03" returns to exactly where the viewer was. Pure (tests `RecordingGoLiveTests`).
nonisolated package enum RecordingGoLive {
    package static let label = "Go to live"
    /// Its own symbol, apart from Skip break's "forward.end.fill".
    package static let icon = "forward.end.circle"
    package static let notice = "Jumped to live"
    package static let behind: Double = 30
    package static let undoSeconds: TimeInterval = 8

    /// Where the viewer was, and until when they can go back there.
    package struct Undo: Equatable, Sendable {
        package let position: Double
        package let until: Date
    }

    /// `watchingLive`: playing the recording's live playlist (it is still being made); `current`: the playhead; `ranges`:
    /// the playlist's seekable ranges.
    /// `noLive` (#345): opened from a finished game's Sport card, where the live edge is the coverage after the game.
    package static func available(watchingLive: Bool, current: Double, ranges: [(start: Double, end: Double)], noLive: Bool = false) -> Bool {
        guard !noLive, watchingLive, current.isFinite, let target = RecordingLiveEdge.target(ranges) else { return false }
        return target - current > behind
    }

    /// The jump's target, when it is offered.
    package static func target(watchingLive: Bool, current: Double, ranges: [(start: Double, end: Double)], noLive: Bool = false) -> Double? {
        available(watchingLive: watchingLive, current: current, ranges: ranges, noLive: noLive) ? RecordingLiveEdge.target(ranges) : nil
    }

    package static func undo(from position: Double, at now: Date) -> Undo {
        Undo(position: position, until: now.addingTimeInterval(undoSeconds))
    }

    /// The position "Back to" returns to, while it is offered (nil after the 8 s).
    package static func back(_ undo: Undo?, at now: Date) -> Double? {
        guard let undo, now < undo.until else { return nil }
        return undo.position
    }

    /// "Back to 1:02:03".
    package static func backLabel(_ undo: Undo) -> String { "Back to \(RecordingResume.clock(undo.position))" }
}
