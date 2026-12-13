import Foundation

// Where a recording resumes: the server's per-login position; when that
// request fails, this device's saved position (build 47: keyed by server, account and
// recording - Recording.localResumeKey; never the old `pigtv.resume.<id>`). Before
// playback the viewer is asked: "Resume from H:MM:SS" or "Start over".

/// `GET recordings/{id}/position`. `updated_at` is not needed.
nonisolated struct RecordingPosition: Decodable, Equatable, Sendable {
    let position_sec: Double?
    let watched: Bool?
}

nonisolated enum RecordingResume {
    /// The position and watched flag to consider: the server's answer when it
    /// answered, else the local key (never watched).
    /// #374 (Codex review of 412, M6): a position saved by an offline play of a download (`pending`) has not reached the
    /// server: it wins over the server's answer on the next signed-in play, which then sends it.
    static func source(server: RecordingPosition?, local: Double, pending: Double?) -> (position: Double, watched: Bool) {
        if let pending, pending > 0 { return (pending, false) }
        return source(server: server, local: local)
    }

    /// An offline play's position, kept apart from the ordinary local key until the server takes it (Codex final check of
    /// 419, M6: an online play's own saves overwrite that key, so a failed send must not lose the offline one). Each
    /// offline save is a new revision; a send clears it only while it is still the revision sent.
    struct OfflinePending: Equatable, Sendable {
        let position: Double
        let revision: String
    }

    static func offlineKey(_ resumeKey: String) -> String { "\(resumeKey).offline" }

    static func pending(_ resumeKey: String, defaults: UserDefaults = .standard) -> OfflinePending? {
        guard let saved = defaults.dictionary(forKey: offlineKey(resumeKey)),
              let position = saved["position"] as? Double, let revision = saved["revision"] as? String else { return nil }
        return OfflinePending(position: position, revision: revision)
    }

    static func setPending(_ seconds: Double, resumeKey: String, defaults: UserDefaults = .standard) {
        defaults.set(["position": seconds, "revision": UUID().uuidString], forKey: offlineKey(resumeKey))
    }

    /// `lookup`'s answer, or nil once `budget` has passed (no budget: however long it takes). Codex round 10 of #374: the
    /// deadline never waits for the lookup to stop (a task group would: a lookup queued behind a stalled send does not
    /// end when cancelled). The lookup goes on in its own task, cancelled, and its late answer is dropped.
    static func within(_ budget: Duration?, _ lookup: @escaping @Sendable () async -> RecordingPosition?) async -> RecordingPosition? {
        guard let budget else { return await lookup() }
        let once = FirstAnswer()
        return await withCheckedContinuation { (done: CheckedContinuation<RecordingPosition?, Never>) in
            let work = Task { let answer = await lookup(); if once.claim() { done.resume(returning: answer) } }
            Task {
                try? await Task.sleep(for: budget)
                // The answer first: a cancellation handler can run inside cancel() and must not hold the play (Codex sign-off).
                if once.claim() { done.resume(returning: nil); work.cancel() }
            }
        }
    }

    /// The first of two callers to claim it wins (`within`'s answer or its deadline).
    private final class FirstAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        func claim() -> Bool { lock.withLock { defer { claimed = true }; return !claimed } }
    }

    /// Sends an offline position that was queued behind other sends (Codex round 4 of #374): only if it is still the one
    /// waiting (a newer save may have settled it meanwhile), and clears it once the server takes it.
    static func replay(_ pending: OfflinePending, resumeKey: String, defaults: UserDefaults = .standard,
                       send: (Double) async -> Bool) async {
        guard Self.pending(resumeKey, defaults: defaults)?.revision == pending.revision, await send(pending.position) else { return }
        clearPending(resumeKey, revision: pending.revision, defaults: defaults)
    }

    /// A position send of a downloaded recording's play (Codex round 6 of #374): its own revision, made when the send is
    /// queued (`keep`: a download, whose position waits for the server), else the offline one waiting then. The send
    /// clears only that revision, so an older send can never settle a newer position.
    static func beginSend(_ seconds: Double, resumeKey: String, keep: Bool, defaults: UserDefaults = .standard) -> String? {
        if keep { setPending(seconds, resumeKey: resumeKey, defaults: defaults) }
        return pending(resumeKey, defaults: defaults)?.revision
    }

    /// The server took `revision` (or a newer position saved after it was read): it goes, unless an offline play has
    /// saved a newer one since.
    static func clearPending(_ resumeKey: String, revision: String, defaults: UserDefaults = .standard) {
        guard pending(resumeKey, defaults: defaults)?.revision == revision else { return }
        defaults.removeObject(forKey: offlineKey(resumeKey))
    }

    static func source(server: RecordingPosition?, local: Double) -> (position: Double, watched: Bool) {
        if let server { return (server.position_sec ?? 0, server.watched ?? false) }
        return (local, false)
    }

    /// Seconds to offer "Resume from", or nil to just play from the start.
    /// Needs more than 10 s in and not watched.
    /// Whether a start asks the server for the saved position (#345, Codex sign-off): only the ordinary Play can use it;
    /// from the start or the live edge (C-L, #17, and their finished-file fallback, which carries on from 0 or where the
    /// live playlist left off) and from the beginning (a Sport card) never do.
    static func asksPosition(fromStart: Bool, fromLive: Bool, fromBeginning: Bool) -> Bool {
        !fromStart && !fromLive && !fromBeginning
    }

    /// `fromBeginning` (#345): opened from a finished game's Sport card: always from the start, never asked.
    static func prompt(position: Double, watched: Bool, fromBeginning: Bool = false) -> Double? {
        guard !fromBeginning, position.isFinite, position > 10, !watched else { return nil }
        return position
    }

    /// "1:05:09" / "12:03".
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// Whether a position is worth saving: never 0 or junk from a teardown.
    static func shouldSave(_ seconds: Double) -> Bool { seconds.isFinite && seconds > 0 }

    /// Periodic saves: every 10 s of playback (a rewind earlier than the last
    /// save counts too).
    static func dueForPeriodicSave(now: Double, lastSaved: Double?) -> Bool {
        guard shouldSave(now) else { return false }
        guard let lastSaved else { return true }
        return now - lastSaved >= 10 || now < lastSaved
    }
}

private nonisolated struct PositionBody: Encodable { let position_sec: Double }

extension APIClient {
    func recordingPosition(id: Int) async -> RecordingPosition? {
        guard let reply = try? await response("recordings/\(id)/position", timeout: 5) else { return nil }
        return try? JSONDecoder().decode(RecordingPosition.self, from: reply.data)
    }

    /// #374 (Codex sign-off of 412, M6): the same save, saying whether the server took it (2xx).
    func sendRecordingPosition(id: Int, seconds: Double) async -> Bool {
        guard RecordingResume.shouldSave(seconds),
              let reply = try? await response("recordings/\(id)/position", method: "PUT", body: PositionBody(position_sec: seconds), timeout: 8)
        else { return false }
        return (200..<300).contains(reply.status)
    }

    /// Fire-and-forget by design: failures are ignored, the server decides `watched`.
    func saveRecordingPosition(id: Int, seconds: Double) async {
        guard RecordingResume.shouldSave(seconds) else { return }
        _ = try? await response("recordings/\(id)/position", method: "PUT", body: PositionBody(position_sec: seconds), timeout: 8)
    }
}

/// #17: "Play from live" on a recording being made: where it joins its playlist. The last seekable range's end, less the
/// live player's hold (`PlayerSeekWindow.liveOffset`), never before that range's start; nil when nothing is seekable yet.
nonisolated enum RecordingLiveEdge {
    /// 1.5.0: the verb is Watch everywhere.
    static let title = "Watch from live"
    static func target(_ ranges: [(start: Double, end: Double)]) -> Double? {
        guard let last = ranges.last, last.start.isFinite, last.end.isFinite, last.end > last.start else { return nil }
        return PlayerSeekWindow.liveTarget(start: last.start, end: last.end, live: true)
    }
}

/// #335 (D-67): "Go to live" on a recording still being made, played from its live playlist: offered only while the
/// playhead is more than `behind` seconds short of the live point (`RecordingLiveEdge.target`), and it jumps there.
/// For 8 s after the jump "Back to 1:02:03" returns to exactly where the viewer was. Pure (tests `RecordingGoLiveTests`).
nonisolated enum RecordingGoLive {
    static let label = "Go to live"
    /// Its own symbol, apart from Skip break's "forward.end.fill".
    static let icon = "forward.end.circle"
    static let notice = "Jumped to live"
    static let behind: Double = 30
    static let undoSeconds: TimeInterval = 8

    /// Where the viewer was, and until when they can go back there.
    struct Undo: Equatable, Sendable {
        let position: Double
        let until: Date
    }

    /// `watchingLive`: playing the recording's live playlist (it is still being made); `current`: the playhead; `ranges`:
    /// the playlist's seekable ranges.
    /// `noLive` (#345): opened from a finished game's Sport card, where the live edge is the coverage after the game.
    static func available(watchingLive: Bool, current: Double, ranges: [(start: Double, end: Double)], noLive: Bool = false) -> Bool {
        guard !noLive, watchingLive, current.isFinite, let target = RecordingLiveEdge.target(ranges) else { return false }
        return target - current > behind
    }

    /// The jump's target, when it is offered.
    static func target(watchingLive: Bool, current: Double, ranges: [(start: Double, end: Double)], noLive: Bool = false) -> Double? {
        available(watchingLive: watchingLive, current: current, ranges: ranges, noLive: noLive) ? RecordingLiveEdge.target(ranges) : nil
    }

    static func undo(from position: Double, at now: Date) -> Undo {
        Undo(position: position, until: now.addingTimeInterval(undoSeconds))
    }

    /// The position "Back to" returns to, while it is offered (nil after the 8 s).
    static func back(_ undo: Undo?, at now: Date) -> Double? {
        guard let undo, now < undo.until else { return nil }
        return undo.position
    }

    /// "Back to 1:02:03".
    static func backLabel(_ undo: Undo) -> String { "Back to \(RecordingResume.clock(undo.position))" }
}
