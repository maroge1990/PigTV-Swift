import Foundation
import Combine

/// C-T (#21, D-43): the team leagues' pages, one answer per league, kept for the session. Owned by BrowseModel; asked
/// for only for a league the server's `sportPageLeagues` lists, when its sport page shows it, then every 60 s (30 s while
/// a game is on) while it is on screen. The account's preferences (spoiler-free) are the F1 page model's, revalidated
/// before each answer is published (Apple 90's rule: scores stay hidden until the choice is known).
/// H2: one page request: the period it asked for and its generation (league, NFL and events pages).
nonisolated struct SportRequestTicket: Equatable, Sendable {
    let generation: Int
    let period: String?
}

/// Codex round 2 M1 (validation): the last page request's own state, apart from the committed period: in flight, or
/// failed (an error, or "not ready yet"); a cancelled one is neither.
nonisolated struct SportPeriodRequest: Equatable, Sendable {
    var key: String? = nil
    var inFlight = false
    var failed = false

    static func asked(_ key: String?) -> SportPeriodRequest { SportPeriodRequest(key: key, inFlight: true) }

    /// Its answer came: `ok` true (a page published for it), false (failed or not ready), nil (cancelled, or none).
    func answered(ok: Bool?) -> SportPeriodRequest { SportPeriodRequest(key: key, inFlight: false, failed: ok == false) }

    static func outcome<T>(_ result: Result<T, Error>?, available: (T) -> Bool) -> Bool? {
        switch result {
        case .success(let answer): return available(answer)
        case .failure(let failure): return UserMessage.isCancellation(failure) ? nil : false
        case nil: return nil
        }
    }
}

@MainActor
final class LeaguePageModel: ObservableObject {
    static let refreshInterval: Duration = .seconds(60)
    static let liveRefreshInterval: Duration = .seconds(30)

    @Published private(set) var pages: [String: LeaguePage] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var loaded: Set<String> = []
    /// #280: leagues whose last refresh failed (or answered "not ready yet") while a page was on screen, and when each
    /// page shown was received.
    @Published private(set) var stale: Set<String> = []
    @Published private(set) var updatedAt: [String: Date] = [:]
    /// #280: the polling's next request, for a failed page's countdown (one retry clock).
    @Published private(set) var schedules: [String: RefreshSchedule] = [:]
    /// Round 50: each league's chosen strip period (`?period=<key>`); none: the server's current one.
    @Published private(set) var periods: [String: String] = [:]
    /// H2: the period of each page shown (nil: the server's current one), committed with the page.
    @Published private(set) var shownPeriods: [String: String] = [:]
    /// Round 2 M1: each league's last request (in flight, failed), apart from the committed period.
    @Published private(set) var requests: [String: SportPeriodRequest] = [:]
    private var generations: [String: Int] = [:]
    var isFixture = false
    let client: APIClient
    private var inFlight: [String: Task<Void, Never>] = [:]

    init(client: APIClient) { self.client = client }

    func hasLiveGame(_ league: String) -> Bool {
        pages[league]?.rounds.contains { $0.games.contains { SportStatus.underWay($0.status) } } == true
    }

    /// How long to wait before the next refresh of `league`: the live interval while a game is under way.
    func pollInterval(_ league: String) -> Duration { hasLiveGame(league) ? Self.liveRefreshInterval : Self.refreshInterval }

    private func fetch(_ league: String, period: String?) async -> Result<LeaguePage, Error>? {
        guard !isFixture else { return nil }
        // One path component (the URL encodes it: "Super Rugby" → Super%20Rugby); a name with a slash is not a league.
        guard !league.contains("/") else { return nil }
        let query = period.map { [URLQueryItem(name: "period", value: $0)] } ?? []
        do { return .success(try await client.decodedOffMain("sports/pages/league/\(league)", query: query)) } catch { return .failure(error) }
    }

    /// Round 50: another strip period for `league` (the server answers that one period only); the page shown stays
    /// until it comes.
    func select(_ league: String, period key: String?, preferences: F1PageModel?) async {
        guard key != periods[league] else { return }
        periods[league] = key
        // A fixture answers at once with the page it holds (all its rounds): the period is committed with it.
        if isFixture { shownPeriods[league] = key; return }
        await refresh(league, preferences: preferences)
    }

    /// H2: a new request for `league`: the period it asks for and its generation. Only the newest request's answer
    /// publishes, so a late answer for an earlier period (or an earlier poll) never replaces a newer one.
    func begin(_ league: String) -> SportRequestTicket {
        generations[league, default: 0] += 1
        requests[league] = .asked(periods[league])
        return SportRequestTicket(generation: generations[league] ?? 0, period: periods[league])
    }

    func publish(_ result: Result<LeaguePage, Error>?, league: String, ticket: SportRequestTicket) {
        guard generations[league] == ticket.generation else { return }
        requests[league] = (requests[league] ?? .asked(ticket.period)).answered(ok: SportPeriodRequest.outcome(result) { $0.available })
        switch result {
        case .success(let answer):
            // #280: "not ready yet" keeps a page already on screen, which is then out of date (the notice says so).
            let kept = !answer.available && pages[league]?.available == true
            if answer.available || pages[league] == nil {
                if answer != pages[league] { pages[league] = answer }
                shownPeriods[league] = ticket.period  // the period goes with its payload
            }
            if kept { stale.insert(league) } else { stale.remove(league); updatedAt[league] = Date() }
            errors[league] = nil
        case .failure(let failure):
            // #280 (review of 204, M4): a cancelled request (the page went away; URLError's "cancelled" too) is not a
            // failure: what was on screen is as it was, and a page with nothing yet is still loading.
            if UserMessage.isCancellation(failure) { return }
            if pages[league] == nil {
                errors[league] = UserMessage.text(for: failure) ?? UserMessage.somethingFailed
            } else { stale.insert(league) }
        case nil:
            break
        }
        loaded.insert(league)
    }

    /// #280: what the league's page shows (`label`: its name on screen). `available: false` with nothing on screen is
    /// the honest "not available right now", never a spinner; empty is no rounds.
    func state(_ league: String, label: String) -> PageState {
        if let page = pages[league] {
            if !page.available { return .failed(PageWords.leagueNotAvailable(label)) }
            if page.rounds.isEmpty { return stale.contains(league) ? .emptyStale(since: updatedAt[league]) : .empty }
            return stale.contains(league) ? .stale(since: updatedAt[league]) : .content
        }
        return PageState.of(loaded: loaded.contains(league), hasAnswer: false, isEmpty: false, failed: errors[league] != nil,
                            stale: false, since: nil, failure: PageWords.leagueFailed(label))
    }

    func load(_ league: String) async {
        if let running = inFlight[league] { await running.value; return }
        #if DEBUG
        if holdsLoading { return }
        #endif
        guard !isFixture else { loaded.insert(league); return }
        let task = Task { [weak self] in
            guard let self else { return }
            let ticket = self.begin(league)
            self.publish(await self.fetch(league, period: ticket.period), league: league, ticket: ticket)
        }
        inFlight[league] = task
        await task.value
        inFlight[league] = nil
    }

    func refresh(_ league: String, preferences: F1PageModel?) async {
        #if DEBUG
        if holdsLoading { return }
        #endif
        guard let preferences else { await load(league); return }
        let ticket = begin(league)
        async let answer = fetch(league, period: ticket.period)
        await preferences.revalidatePreferences()
        publish(await answer, league: league, ticket: ticket)
    }

    /// Refreshes now, then on the interval until the calling task is cancelled (the league went off screen).
    func keepFresh(_ league: String, preferences: F1PageModel? = nil) async {
        await refresh(league, preferences: preferences)
        while !Task.isCancelled {
            let wait = pollInterval(league)
            schedules[league] = RefreshSchedule(after: wait)
            do { try await Task.sleep(for: wait) } catch { return }
            await refresh(league, preferences: preferences)
        }
    }

    #if DEBUG
    /// #280: a fixture that stays loading.
    var holdsLoading = false

    /// #280 (`PIGTV_UI_TEST_LEAGUE_STATE`): `league` in one of its states for the simulator and UI tests: `loading`,
    /// `failed`, `unavailable` (the server's `available: false`), `stale` (the fixture's page, its refresh failed).
    func setFixtureState(_ state: String, league: String) {
        isFixture = true
        switch state {
        case "loading": holdsLoading = true; pages[league] = nil; loaded.remove(league)
        case "failed": pages[league] = nil; errors[league] = "fixture"; loaded.insert(league)
        case "unavailable": pages[league] = .init(available: false); loaded.insert(league)
        case "empty": pages[league] = .init(available: true); loaded.insert(league)
        case "stale": stale.insert(league); updatedAt[league] = Date().addingTimeInterval(-25 * 60)
        case "emptyStale":
            pages[league] = .init(available: true); loaded.insert(league)
            stale.insert(league); updatedAt[league] = Date().addingTimeInterval(-25 * 60)
        default: break
        }
    }

    func setFixture(_ page: LeaguePage, league: String) {
        isFixture = true
        pages[league] = page
        loaded.insert(league)
    }
    #endif
}
