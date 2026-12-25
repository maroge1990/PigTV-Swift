import Foundation

// Where a recording resumes: the server's per-login position; when that
// request fails, this device's saved position (build 47: keyed by server, account and
// recording - Recording.localResumeKey; never the old `pigtv.resume.<id>`). Before
// playback the viewer is asked: "Resume" or "Start again".

/// `GET recordings/{id}/position`. `updated_at` is not needed.
nonisolated package struct RecordingPosition: Decodable, Equatable, Sendable {
    package let position_sec: Double?
    package let watched: Bool?
}

nonisolated package enum RecordingResume {
    /// The position and watched flag to consider: the server's answer when it
    /// answered, else the local key (never watched).
    /// #374 (Codex review of 412, M6): a position saved by an offline play of a download (`pending`) has not reached the
    /// server: it wins over the server's answer on the next signed-in play, which then sends it.
    package static func source(server: RecordingPosition?, local: Double, pending: Double?) -> (position: Double, watched: Bool) {
        if let pending, pending > 0 { return (pending, false) }
        return source(server: server, local: local)
    }

    /// An offline play's position, kept apart from the ordinary local key until the server takes it (Codex final check of
    /// 419, M6: an online play's own saves overwrite that key, so a failed send must not lose the offline one). Each
    /// offline save is a new revision; a send clears it only while it is still the revision sent.
    package struct OfflinePending: Equatable, Sendable {
        package let position: Double
        package let revision: String
    }

    package static func offlineKey(_ resumeKey: String) -> String { "\(resumeKey).offline" }

    package static func pending(_ resumeKey: String, defaults: UserDefaults = .standard) -> OfflinePending? {
        guard let saved = defaults.dictionary(forKey: offlineKey(resumeKey)),
              let position = saved["position"] as? Double, let revision = saved["revision"] as? String else { return nil }
        return OfflinePending(position: position, revision: revision)
    }

    package static func setPending(_ seconds: Double, resumeKey: String, defaults: UserDefaults = .standard) {
        defaults.set(["position": seconds, "revision": UUID().uuidString], forKey: offlineKey(resumeKey))
    }

    /// `lookup`'s answer, or nil once `budget` has passed (no budget: however long it takes). Codex round 10 of #374: the
    /// deadline never waits for the lookup to stop (a task group would: a lookup queued behind a stalled send does not
    /// end when cancelled). The lookup goes on in its own task, cancelled, and its late answer is dropped.
    package static func within(_ budget: Duration?, _ lookup: @escaping @Sendable () async -> RecordingPosition?) async -> RecordingPosition? {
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
    package static func replay(_ pending: OfflinePending, resumeKey: String, defaults: UserDefaults = .standard,
                       send: (Double) async -> Bool) async {
        guard Self.pending(resumeKey, defaults: defaults)?.revision == pending.revision, await send(pending.position) else { return }
        clearPending(resumeKey, revision: pending.revision, defaults: defaults)
    }

    /// A position send of a downloaded recording's play (Codex round 6 of #374): its own revision, made when the send is
    /// queued (`keep`: a download, whose position waits for the server), else the offline one waiting then. The send
    /// clears only that revision, so an older send can never settle a newer position.
    package static func beginSend(_ seconds: Double, resumeKey: String, keep: Bool, defaults: UserDefaults = .standard) -> String? {
        if keep { setPending(seconds, resumeKey: resumeKey, defaults: defaults) }
        return pending(resumeKey, defaults: defaults)?.revision
    }

    /// The server took `revision` (or a newer position saved after it was read): it goes, unless an offline play has
    /// saved a newer one since.
    package static func clearPending(_ resumeKey: String, revision: String, defaults: UserDefaults = .standard) {
        guard pending(resumeKey, defaults: defaults)?.revision == revision else { return }
        defaults.removeObject(forKey: offlineKey(resumeKey))
    }

    /// #650: this device's saved positions of recordings that are gone (`kept`: those listed, and the downloads' own) are
    /// cleared out; they only ever grew. Only this account's on this server (`anyKey`: one of its keys), and never a
    /// position still waiting to be sent.
    package static func clearOld(like anyKey: String, kept: Set<Int>, defaults: UserDefaults = .standard) {
        guard let end = anyKey.lastIndex(of: ".") else { return }
        let scope = anyKey[...end]
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(scope) {
            guard let id = Int(key.dropFirst(scope.count)), !kept.contains(id) else { continue }
            defaults.removeObject(forKey: key)
        }
    }

    package static func source(server: RecordingPosition?, local: Double) -> (position: Double, watched: Bool) {
        if let server { return (server.position_sec ?? 0, server.watched ?? false) }
        return (local, false)
    }

    /// Seconds to offer "Resume from", or nil to just play from the start.
    /// Needs more than 10 s in and not watched.
    /// Whether a start asks the server for the saved position (#345, Codex sign-off): only the ordinary Play can use it;
    /// from the start or the live edge (C-L, #17, and their finished-file fallback, which carries on from 0 or where the
    /// live playlist left off) and from the beginning (a Sport card) never do.
    package static func asksPosition(fromStart: Bool, fromLive: Bool, fromBeginning: Bool) -> Bool {
        !fromStart && !fromLive && !fromBeginning
    }

    /// `fromBeginning` (#345): opened from a finished game's Sport card: always from the start, never asked.
    package static func prompt(position: Double, watched: Bool, fromBeginning: Bool = false) -> Double? {
        guard !fromBeginning, position.isFinite, position > 10, !watched else { return nil }
        return position
    }

    /// Whether a saved position is the recording's end (its last 30 s): nothing is left to resume.
    package static func atEnd(position: Double, of duration: Double?) -> Bool {
        guard let duration, duration > 0 else { return false }
        return position >= duration - 30
    }

    /// PigTV #628: whether a play that says it reached its end did, or broke off short of the file's own length.
    package static func reachedEnd(clock: Double, duration: Double) -> Bool {
        guard duration.isFinite, clock.isFinite else { return true }
        return clock >= duration - 5
    }

    /// "1:05:09" / "12:03".
    package static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// Whether a position is worth saving: never 0 or junk from a teardown.
    package static func shouldSave(_ seconds: Double) -> Bool { seconds.isFinite && seconds > 0 }

    /// Periodic saves: every 10 s of playback (a rewind earlier than the last
    /// save counts too).
    package static func dueForPeriodicSave(now: Double, lastSaved: Double?) -> Bool {
        guard shouldSave(now) else { return false }
        guard let lastSaved else { return true }
        return now - lastSaved >= 10 || now < lastSaved
    }
}

extension APIClient {
    package func recordingPosition(id: Int) async -> RecordingPosition? {
        guard let reply = try? await response("recordings/\(id)/position", timeout: 5) else { return nil }
        return try? JSONDecoder().decode(RecordingPosition.self, from: reply.data)
    }
}
