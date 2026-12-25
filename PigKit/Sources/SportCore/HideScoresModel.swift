import Foundation
import Observation
import PigBase

/// The account's Hide scores choice, with the sport preferences it comes in (`sports/pages/preferences`), read only (#278:
/// Hide scores is written only by Settings › Sport's model). One per signed-in session, owned by BrowseModel; read by the
/// Sport home, the players, Search and the Top Shelf.
@MainActor @Observable
final package class HideScoresModel {
    private(set) package var preferences = SportPagePreferences()
    /// #162: false until the account's choice is known (a read answered).
    private(set) package var preferencesKnown = false
    /// What the screens hide: spoiler-free, or not knowing yet whether it is on.
    package var hidesSpoilers: Bool { !preferencesKnown || preferences.spoilerFree }
    @ObservationIgnored package var isFixture = false
    package let client: APIClient
    /// Apple 90 (Codex round 2, high): moves on every preferences read and every invalidation; only the latest read applies.
    @ObservationIgnored private var readGeneration = 0
    /// #278 (F5): the preferences read in flight. Two askers (the Sport home's poller and a player's) may ask at once;
    /// the later asker awaits this read instead of sending its own, while it is still fresh for it: no invalidation or
    /// newer read since it began (`read`). Otherwise a new read is sent, and this one's answer is superseded. `waiters`
    /// counts askers not cancelled: when the last one is, so is the read.
    private struct SharedRead {
        let read: Int
        let task: Task<PreferencesRead, Never>
        var waiters = 0
    }
    @ObservationIgnored private var sharedRead: SharedRead?

    package init(client: APIClient) {
        self.client = client
    }

    /// Apple 90 (Codex round 1, high): the household's choice is forgotten (spoilers hidden) until a load answers it
    /// again: a sport page reappearing may have been switched to spoiler-free on another device meanwhile.
    package func invalidatePreferences() {
        guard !isFixture else { return }
        readGeneration += 1
        preferencesKnown = false
    }

    /// Apple 90 (Codex round 1, high): the preferences again, for a page that publishes scores only after them; a request
    /// that fails leaves the choice unknown, so the scores stay hidden.
    package func revalidatePreferences() async {
        guard !isFixture else { return }
        if await loadPreferences() == .failed { preferencesKnown = false }
    }

    package enum PreferencesRead: Equatable { case answered, failed, superseded }

    /// Whether the server answered. Apple 90 (Codex round 2, high): only the latest read counts; one that began before a
    /// newer read or an `invalidatePreferences()` changes nothing when it answers (`superseded`), so a slow old answer
    /// cannot undo a newer one.
    @discardableResult
    private func loadPreferences() async -> PreferencesRead {
        let shared: SharedRead
        if let current = sharedRead, current.read == readGeneration {
            shared = current
        } else {
            readGeneration += 1
            let read = readGeneration
            let task = Task { [weak self] () -> PreferencesRead in
                guard let self else { return .superseded }
                let outcome = await self.readPreferences(read: read)
                // Before any asker resumes: a later tick sends its own request.
                if self.sharedRead?.read == read { self.sharedRead = nil }
                return outcome
            }
            shared = SharedRead(read: read, task: task)
            sharedRead = shared
        }
        let read = shared.read
        sharedRead?.waiters += 1
        return await withTaskCancellationHandler {
            await shared.task.value
        } onCancel: {
            Task { @MainActor [weak self] in self?.leaveRead(read) }
        }
    }

    /// An asker of `read` was cancelled (its page went away); the last one cancels the request, as before it was shared.
    private func leaveRead(_ read: Int) {
        guard var current = sharedRead, current.read == read else { return }
        current.waiters -= 1
        if current.waiters > 0 { sharedRead = current; return }
        sharedRead = nil
        current.task.cancel()
    }

    private func readPreferences(read: Int) async -> PreferencesRead {
        do {
            let answer: SportPagePreferences = try await client.request("sports/pages/preferences")
            // A read overtaken by an invalidation (a Hide scores change saved in Settings › Sport) changes nothing.
            guard read == readGeneration else { return .superseded }
            if answer != preferences { preferences = answer }
            preferencesKnown = true
            return .answered
        } catch {
            guard read == readGeneration else { return .superseded }
            // Anything else keeps what is on screen, and an unknown choice stays unknown (#162).
            return .failed
        }
    }

    #if DEBUG
    package func setFixture(_ preferences: SportPagePreferences = SportPagePreferences()) {
        isFixture = true
        self.preferences = preferences
        preferencesKnown = true
    }
    #endif
}
