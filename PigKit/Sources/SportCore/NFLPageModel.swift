import Foundation
import Combine
import PigBase

/// C-Q (#21): the NFL page's data. One per signed-in session, owned by BrowseModel; used only when the server
/// advertises `sportPageNfl`. The household's preferences (spoiler-free, the followed team) are the F1 page model's,
/// shared by every sport page. Loaded when the page opens and every 60 s while it is on screen (30 s while a game is
/// on: the server keeps ESPN's answer 2 min then, so a reload moves the score and clock).
@MainActor
final package class NFLPageModel: ObservableObject {
    package static let refreshInterval: Duration = .seconds(60)
    package static let liveRefreshInterval: Duration = .seconds(30)

    @Published private(set) package var page: NFLPage?
    @Published private(set) package var loaded = false
    @Published private(set) package var error: String?
    /// #280: the last refresh failed (or answered "not ready yet") while a page was on screen; when the page shown came.
    @Published private(set) package var stale = false
    @Published private(set) package var updatedAt: Date?
    /// #280: the polling's next request, for a failed page's countdown (one retry clock).
    @Published private(set) package var schedule: RefreshSchedule?
    /// Round 50: the strip's chosen period (`?period=<key>`); nil: the server's current one.
    @Published private(set) package var period: String?
    /// H2: the period of the page shown (nil: the server's current one), committed with the page.
    @Published private(set) package var shownPeriod: String?
    /// Round 2 M1: the last request (in flight, failed), apart from the committed period.
    @Published private(set) package var request = SportPeriodRequest()
    private var generation = 0
    package var isFixture = false
    package let client: APIClient
    private var inFlight: Task<Void, Never>?

    package init(client: APIClient) { self.client = client }

    package var hasLiveGame: Bool { page?.weeks.contains { $0.games.contains { $0.status == .live } } == true }

    /// #280: what the page shows (`label`: its name on screen). `available: false` with nothing on screen is the honest
    /// "not available right now", never a spinner; empty is no weeks.
    package func state(label: String) -> PageState {
        if let page {
            if !page.available { return .failed(PageWords.leagueNotAvailable(label)) }
            if page.weeks.isEmpty { return stale ? .emptyStale(since: updatedAt) : .empty }
            return stale ? .stale(since: updatedAt) : .content
        }
        return PageState.of(loaded: loaded, hasAnswer: false, isEmpty: false, failed: error != nil, stale: false, since: nil,
                            failure: PageWords.leagueFailed(label))
    }

    package func load() async {
        if let inFlight { await inFlight.value; return }
        #if DEBUG
        if holdsLoading { return }
        #endif
        guard !isFixture else { loaded = true; return }
        let task = Task { [weak self] in
            guard let self else { return }
            let ticket = self.begin()
            self.publish(await self.fetch(period: ticket.period), ticket: ticket)
        }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func fetch(period: String?) async -> Result<NFLPage, Error>? {
        guard !isFixture else { return nil }
        let query = period.map { [URLQueryItem(name: "period", value: $0)] } ?? []
        do { return .success(try await client.decodedOffMain("sports/pages/nfl", query: query)) } catch { return .failure(error) }
    }

    /// Round 50: another strip period (the server answers that one period only); the page shown stays until it comes.
    package func select(period key: String?, preferences: F1PageModel?) async {
        guard key != period else { return }
        period = key
        // A fixture answers at once with the page it holds (all its weeks): the period is committed with it.
        if isFixture { shownPeriod = key; return }
        await refresh(preferences: preferences)
    }

    /// H2: a new request: the period it asks for and its generation. Only the newest request's answer publishes, so a
    /// late answer for an earlier week (or an earlier poll) never replaces a newer one.
    package func begin() -> SportRequestTicket {
        generation += 1
        request = .asked(period)
        return SportRequestTicket(generation: generation, period: period)
    }

    package func publish(_ result: Result<NFLPage, Error>?, ticket: SportRequestTicket) {
        guard generation == ticket.generation else { return }
        request = request.answered(ok: SportPeriodRequest.outcome(result) { $0.available })
        switch result {
        case .success(let answer):
            // "Not ready yet" keeps what is on screen; a later load has it. #280: what is kept is then out of date.
            let kept = !answer.available && page?.available == true
            if answer.available || page == nil {
                if answer != page { page = answer }
                shownPeriod = ticket.period  // the period goes with its payload
            }
            stale = kept
            if !kept { updatedAt = Date() }
            error = nil
        case .failure(let failure):
            // #280 (review of 204, M4): a cancelled request (the page went away; URLError's "cancelled" too) is not a
            // failure: what was on screen is as it was, and a page with nothing yet is still loading.
            if UserMessage.isCancellation(failure) { return }
            if page == nil { error = UserMessage.text(for: failure) ?? UserMessage.somethingFailed } else { stale = true }
        case nil:
            break
        }
        loaded = true
    }

    /// The page and the household's preferences (#185: spoiler-free switched on elsewhere reaches an open page). Apple 90
    /// (Codex round 1, high): the answer is fetched alongside the preferences but published only once they have
    /// answered; a failed preferences request leaves the choice unknown, and the scores hidden.
    package func refresh(preferences: F1PageModel?) async {
        #if DEBUG
        if holdsLoading { return }
        #endif
        guard let preferences else { await load(); return }
        let ticket = begin()
        async let answer = fetch(period: ticket.period)
        await preferences.revalidatePreferences()
        publish(await answer, ticket: ticket)
    }

    /// Refreshes now, then again on the interval until the calling task is cancelled (the page went away). The page
    /// (re)appearing forgets the household's spoiler choice until it is answered again.
    package func keepFresh(preferences: F1PageModel? = nil) async {
        preferences?.invalidatePreferences()
        await refresh(preferences: preferences)
        while !Task.isCancelled {
            let wait = hasLiveGame ? Self.liveRefreshInterval : Self.refreshInterval
            schedule = RefreshSchedule(after: wait)
            do { try await Task.sleep(for: wait) } catch { return }
            await refresh(preferences: preferences)
        }
    }

    #if DEBUG
    /// #280: a fixture that stays loading.
    package var holdsLoading = false

    /// #280 (`PIGTV_UI_TEST_LEAGUE_STATE`): the page in one of its states for the simulator and UI tests: `loading`,
    /// `failed`, `unavailable` (the server's `available: false`), `empty`, `stale` (the fixture's page, its refresh failed).
    package func setFixtureState(_ state: String) {
        isFixture = true
        switch state {
        case "loading": holdsLoading = true; page = nil; loaded = false
        case "failed": page = nil; error = "fixture"; loaded = true
        case "unavailable": page = NFLPage(available: false); loaded = true
        case "empty": page = NFLPage(available: true); loaded = true
        case "stale": stale = true; updatedAt = Date().addingTimeInterval(-25 * 60)
        default: break
        }
    }

    package func setFixture(_ page: NFLPage) {
        isFixture = true
        self.page = page
        loaded = true
    }
    #endif
}
