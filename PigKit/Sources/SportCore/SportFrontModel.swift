import Foundation
import Observation
import PigBase

/// C-R (#21, D-39): the Sport front page's data and its hero (the Sport tab). One per signed-in session, owned by
/// BrowseModel. Loaded when the page opens, then every 20 s while a game is under way or
/// within an hour of its start (#261) and every 60 s otherwise, while the page is on screen.
@MainActor @Observable
final package class SportFrontModel {
    package static let refreshInterval: Duration = .seconds(60)
    package static let liveRefreshInterval: Duration = .seconds(20)

    private(set) package var front: SportFront?
    private(set) package var loaded = false
    private(set) package var error: String?
    /// The last refresh failed: what is shown is an older answer (`updatedAt`).
    private(set) package var stale = false
    /// When the answer shown was received.
    private(set) package var updatedAt: Date?
    /// 1.15.0 (Codex fix check, medium): when that answer arrived from the server, before the preferences it was
    /// published with: a scheduled list asked for after this is newer than its recording marks (Upcoming's
    /// Cancelling…). Nil for a fixture.
    private(set) package var receivedAt: Date?
    /// #280: the polling's next request, for a failed page's countdown (one retry clock).
    private(set) package var schedule: RefreshSchedule?
    /// The game the hero band shows (`SportFrontHero`).
    private(set) package var heroID: String?
    /// The follow the viewer flipped the hero to, by key (league and name), so a list reordered on another device keeps
    /// it (nil: the server's hero, kept while it is on).
    private(set) package var selectedFollowKey: String?
    /// Its index in the current answer.
    package var selectedFollow: Int? {
        guard let selectedFollowKey else { return nil }
        return front?.follows.firstIndex { $0.key == selectedFollowKey }
    }
    /// Codex round 1 (medium): the game the Top Shelf asked for (`requestHero`), once the answer on screen has it for the
    /// Sport home to show. The page clears it once shown (`revealed()`).
    private(set) package var reveal: SportsGame.ID?
    /// A game asked for that the answer on screen did not have: looked for again in the next answer, then dropped.
    @ObservationIgnored private var revealPending: SportsGame.ID?
    /// A card the viewer made the hero with a long press; it wins while it is on the page.
    private(set) package var pinned: SportsGame.ID?
    /// D-43: the catalogue's league labels ("EPL" → "Premier League"), read once per session with `sportFollows`.
    private(set) package var labels: [String: String] = [:]
    @ObservationIgnored private var labelsLoaded = false
    @ObservationIgnored package var isFixture = false
    package let client: APIClient
    @ObservationIgnored private var inFlight: Task<Void, Never>?

    package init(client: APIClient) { self.client = client }

    package var heroGame: SportsGame? { front?.game(heroID) }

    /// #280: what the front page and the sport pages show (they share this answer). A failed refresh keeps the answer
    /// on screen (`stale`); a first load that failed shows the error, with its automatic retry.
    package var state: PageState {
        PageState.of(loaded: loaded, hasAnswer: front != nil, isEmpty: front?.isEmpty == true, failed: error != nil,
                     stale: stale, since: updatedAt, failure: PageWords.sportFailed)
    }
    /// The follow the hero belongs to, for the list's highlight.
    package var heroFollowIndex: Int? {
        guard let front, let heroID else { return nil }
        if let selectedFollow, front.follows.indices.contains(selectedFollow), front.follows[selectedFollow].gameId == heroID {
            return selectedFollow
        }
        if let index = front.hero.followIndex, front.follows.indices.contains(index), front.follows[index].gameId == heroID {
            return index
        }
        return front.follows.firstIndex { $0.gameId == heroID }
    }

    package var interval: Duration { interval(at: Date()) }
    package func interval(at now: Date) -> Duration {
        front?.wantsFastRefresh(at: now) == true ? Self.liveRefreshInterval : Self.refreshInterval
    }

    /// Takes a new answer: a follow that has gone live replaces a flip; a pinned card that left the page or finished is
    /// let go, and so is a flip whose game is no longer under way (a finished game does not stay the hero all day).
    package func apply(_ answer: SportFront) {
        let wentLive = SportFrontHero.followsGoneLive(previous: front, front: answer)
        if !wentLive.isEmpty { selectedFollowKey = nil }
        // #232: a game the Top Shelf asked for is pinned once an answer has it (as a long press would).
        if let requested = requestedHero {
            requestedHero = nil
            if answer.game(requested) != nil { pinned = requested; selectedFollowKey = nil }
        }
        if let pinned, answer.game(pinned).map({ $0.terminal }) ?? true { self.pinned = nil }
        if let key = selectedFollowKey {
            let index = answer.follows.firstIndex { $0.key == key }
            let wasOn = front?.game(heroID).map(SportFrontHero.holds) ?? false
            let isOn = answer.game(heroID).map(SportFrontHero.holds) ?? false
            let finished = index.flatMap { answer.game(answer.follows[$0].gameId) }?.terminal ?? false
            if index == nil || (wasOn && !isOn) || finished { selectedFollowKey = nil }
        }
        let selected = selectedFollowKey.flatMap { key in answer.follows.firstIndex { $0.key == key } }
        let hero = SportFrontHero.resolve(current: heroID, front: answer, wentLive: wentLive,
                                          selectedFollow: selected, pinned: pinned)
        if answer != front { front = answer }
        if hero != heroID { heroID = hero }
        resolveReveal(final: true)
    }

    /// The viewer flipped the hero to a follow (its live or next game).
    package func select(follow index: Int) {
        guard let front, front.follows.indices.contains(index) else { return }
        pinned = nil
        selectedFollowKey = front.follows[index].key
        heroID = SportFrontHero.resolve(current: heroID, front: front, wentLive: [], selectedFollow: index, pinned: nil)
    }

    /// #232: a game asked for from outside the page (the Top Shelf's game button) before the answer that has it.
    @ObservationIgnored private(set) package var requestedHero: SportsGame.ID?

    /// #232: makes `id` the hero, as a long press would: now when the answer has it, else when the next answer does (an
    /// answer without it drops the request).
    package func requestHero(_ id: SportsGame.ID) {
        if front?.game(id) != nil {
            requestedHero = nil
            pin(id)
        } else {
            requestedHero = id
        }
        revealPending = id
        resolveReveal(final: false)
    }

    /// The page shows the game asked for once the answer on screen has it: a followed name's game, or one that is live or
    /// starting soon. `final`: a new answer came; a game it does not have either is dropped.
    private func resolveReveal(final: Bool) {
        guard let id = revealPending, let front else { return }
        let found = SportFrontBannerRules.shows(id, front: front)
        if found || final { revealPending = nil }
        if found { reveal = id }
    }

    /// The page showed the game asked for.
    package func revealed() {
        if reveal != nil { reveal = nil }
    }

    /// Long press "Make this the hero".
    package func pin(_ id: SportsGame.ID) {
        guard let front, front.game(id) != nil else { return }
        selectedFollowKey = nil
        pinned = id
        heroID = id
    }

    package func load() async { await load(after: nil) }

    /// 1.5.0 (R3): after a write the page shows (Watched / Unwatched): a load that begins after it, never one in flight
    /// from before (it may have been read before the write).
    package func loadAfterWrite() async {
        if let earlier = inFlight {
            await earlier.value
            // Codex round 1 (medium): the caller that began it clears the slot only once it resumes; never rejoin it.
            for _ in 0..<100 where inFlight == earlier { await Task.yield() }
        }
        await load()
    }

    /// One load at a time, which every caller joins (`load`, `refresh`, the Top Shelf's freshness pass). #55 (Apple 403):
    /// `preferences`, when given, are asked at the same time as the answer, which is published only once they have
    /// answered. The load is registered (`inFlight`) before either request is sent, so a caller arriving while the
    /// preferences are pending joins it and sends nothing of its own (Codex review of 403).
    private func load(after preferences: HideScoresModel?) async {
        if let inFlight { await inFlight.value; return }
        #if DEBUG
        if holdsLoading { await preferences?.revalidatePreferences(); return }
        #endif
        guard !isFixture else { await preferences?.revalidatePreferences(); loaded = true; return }
        let client = client
        let task = Task { [weak self] in
            // 1.15.0 (Codex fix check, medium): when the answer arrived (before the preferences it waits for).
            let asked = Task { () async throws -> (SportFront, Date) in
                let answer: SportFront = try await client.decodedOffMain("sports/front")
                return (answer, Date())
            }
            await preferences?.revalidatePreferences()
            guard let self else { asked.cancel(); return }
            do {
                let (answer, arrived) = try await asked.value
                self.apply(answer)
                self.error = nil
                self.stale = false
                self.updatedAt = Date()
                self.receivedAt = arrived
            } catch {
                // #280 (review of 204, M4): a cancelled request (the page went away; URLError's "cancelled" too) is not
                // a failure: what was on screen is as it was, and a page with nothing yet is still loading.
                if UserMessage.isCancellation(error) { return }
                if self.front == nil { self.error = UserMessage.text(for: error) ?? UserMessage.somethingFailed } else { self.stale = true }
            }
            self.loaded = true
        }
        inFlight = task
        await task.value
        // 1.4.2: only its own load (a reload after a change may have started the next one meanwhile)
        if inFlight == task { inFlight = nil }
    }

    /// 1.4.2 (TestFlight 1.4.1 item 14): the reloads asked for by a change to the schedules or rules (tests read it).
    @ObservationIgnored private(set) package var changeReloads = 0

    /// A schedule or recording rule was made, changed or cancelled (the Record page, the Guide, Recordings, a card):
    /// the cards' record marks come from this answer, which was reloaded only on appearing and on its
    /// 60 s timer, so the mark showed only after leaving Sport and coming back. A page loaded this session reloads now,
    /// and so does one whose first load is in flight (Codex round 1: that load may have read the state before the
    /// change); one never loaded loads when it opens.
    package func recordingsChanged() {
        guard !isFixture, front != nil || inFlight != nil else { return }
        changeReloads += 1
        Task { await reloadAfterChange() }
    }

    /// A fresh load, never one that began before the change: a load in flight is waited for, then a new one is made.
    package func reloadAfterChange() async {
        while let running = inFlight {
            await running.value
            if inFlight == running { inFlight = nil }
        }
        await load()
    }

    /// Loads now, then on the interval until the calling task is cancelled (the page went away).
    /// The household's spoiler-free switch as the sport pages hold it (`preferences`) is revalidated before each load, so
    /// a change made elsewhere hides scores before the next answer arrives. Apple 90 (Codex round 2, high): the page
    /// (re)appearing forgets the choice first, so cached scores stay hidden until it is confirmed again.
    package func keepFresh(preferences: HideScoresModel? = nil) async {
        preferences?.invalidatePreferences()
        await refresh(preferences: preferences)
        while !Task.isCancelled {
            let wait = interval
            schedule = RefreshSchedule(after: wait)
            do { try await Task.sleep(for: wait) } catch { return }
            await refresh(preferences: preferences)
        }
    }

    /// The preferences, then the answer (published only after them); a failed preferences read leaves the choice
    /// unknown, and the scores hidden (Apple 90, Codex round 2, high). #55 (Apple 403): the answer is asked at the same
    /// time as the preferences, not after them (the first refresh is what the launch splash waits for on Sport), in the
    /// one shared load (`load(after:)`); it is still published only once they have answered, and a failure of either is
    /// handled as before.
    package func refresh(preferences: HideScoresModel?) async {
        guard let preferences else { await load(); return }
        // A load already running: as before 403, the preferences are asked again, then that load is joined.
        if inFlight != nil {
            await preferences.revalidatePreferences()
            await load()
            return
        }
        await load(after: preferences)
    }

    /// The catalogue's labels, once per session (only when the server has per-account follows, C-U); a failed read is
    /// tried again the next time a page appears, and the codes show meanwhile.
    package func loadLabels(enabled: Bool) async {
        guard enabled, !labelsLoaded, !isFixture else { return }
        labelsLoaded = true
        do {
            let catalog: SportCatalog = try await client.decodedOffMain("sports/catalog")
            let answer = SportLabels.labels(catalog)
            if answer != labels { labels = answer }
        } catch {
            labelsLoaded = false
        }
    }

    #if DEBUG
    /// #280: a fixture that stays loading (`PIGTV_UI_TEST_SPORT_STATE=loading`).
    @ObservationIgnored private var holdsLoading = false

    package func setLabels(_ labels: [String: String]) { self.labels = labels }

    /// #280 (`PIGTV_UI_TEST_SPORT_STATE`): the page in one of its states for the simulator and UI tests: `loading` (no
    /// answer, and none comes), `failed` (the first load failed), `empty` (nothing followed), `stale` (`front` on screen,
    /// its last refresh failed 25 minutes after it came).
    package func setFixtureState(_ state: String, front: SportFront?) {
        isFixture = true
        switch state {
        case "loading":
            holdsLoading = true
            self.front = nil
            loaded = false
        case "failed":
            self.front = nil
            error = "fixture"
            loaded = true
        case "empty":
            if let empty = try? JSONDecoder().decode(SportFront.self, from: Data("{}".utf8)) { setFixture(empty) }
        case "stale":
            if let front { setFixture(front) }
            stale = true
            updatedAt = Date().addingTimeInterval(-25 * 60)
        default:
            if let front { setFixture(front) }
        }
    }

    /// `answeredAt`: when the answer came (#232 tests: the Top Shelf shows only a recent answer's games).
    package func setFixture(_ front: SportFront, answeredAt: Date? = nil) {
        isFixture = true
        apply(front)
        loaded = true
        if let answeredAt { updatedAt = answeredAt }
    }
    #endif
}
