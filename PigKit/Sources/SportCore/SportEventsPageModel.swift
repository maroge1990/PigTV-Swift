import Foundation
import Combine
import PigBase

/// C-V (#197, D-43): the events pages (tennis, golf, UFC, IndyCar, NASCAR), one answer per league, kept for the
/// session. Owned by BrowseModel; asked for only with the server's `sportPageEvents`, when a sport page shows the league
/// (golf also its other followed leagues, for Also this week), then every 60 s (30 s while an event is on). The account's preferences (spoiler-free) are the F1 page model's, revalidated
/// before each answer is published (Apple 90's rule: scores stay hidden until the choice is known).
@MainActor
final package class SportEventsPageModel: ObservableObject {
    package static let refreshInterval: Duration = .seconds(60)
    package static let liveRefreshInterval: Duration = .seconds(30)

    @Published private(set) package var pages: [String: SportEventsPage] = [:]
    @Published private(set) package var errors: [String: String] = [:]
    @Published private(set) package var loaded: Set<String> = []
    /// #280: leagues whose last refresh failed (or answered "not ready yet") while a page was on screen, and when each
    /// page shown was received.
    @Published private(set) package var stale: Set<String> = []
    @Published private(set) package var updatedAt: [String: Date] = [:]
    /// #280: the polling's next request, for a failed page's countdown (one retry clock).
    @Published private(set) package var schedules: [String: RefreshSchedule] = [:]
    /// Round 50: each league's chosen strip period (`?period=<key>`: golf r1–r4, tennis rounds); none: the current one.
    @Published private(set) package var periods: [String: String] = [:]
    /// H2: the period of each page shown (nil: the server's current one), committed with the page.
    @Published private(set) package var shownPeriods: [String: String] = [:]
    private var generations: [String: Int] = [:]
    package var isFixture = false
    package let client: APIClient
    private var inFlight: [String: Task<Void, Never>] = [:]

    package init(client: APIClient) { self.client = client }

    package func hasLiveGame(_ league: String) -> Bool {
        pages[league]?.events.contains { SportEventsText.ongoing.contains($0.status) } == true
    }

    private func fetch(_ league: String, period: String?) async -> Result<SportEventsPage, Error>? {
        guard !isFixture else { return nil }
        guard SportEventLeagues.all.contains(league) else { return nil }
        do {
            return .success(try await client.decodedOffMain("sports/pages/events", query: [URLQueryItem(name: "league", value: league)]
                + (period.map { [URLQueryItem(name: "period", value: $0)] } ?? [])))
        } catch { return .failure(error) }
    }

    /// H2: a new request for `league`: the period it asks for and its generation. Only the newest request's answer
    /// publishes, so a late answer for an earlier period (or an earlier poll) never replaces a newer one.
    package func begin(_ league: String) -> SportRequestTicket {
        generations[league, default: 0] += 1
        return SportRequestTicket(generation: generations[league] ?? 0, period: periods[league])
    }

    package func publish(_ result: Result<SportEventsPage, Error>?, league: String, ticket: SportRequestTicket) {
        guard generations[league] == ticket.generation else { return }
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
    /// the honest "not available right now", never a spinner; empty is no events, last winner or next race.
    package func state(_ league: String, label: String) -> PageState {
        if let page = pages[league] {
            if !page.available { return .failed(PageWords.leagueNotAvailable(label)) }
            if page.events.isEmpty && page.lastWinner == nil && page.next == nil {
                return stale.contains(league) ? .emptyStale(since: updatedAt[league]) : .empty
            }
            return stale.contains(league) ? .stale(since: updatedAt[league]) : .content
        }
        return PageState.of(loaded: loaded.contains(league), hasAnswer: false, isEmpty: false, failed: errors[league] != nil,
                            stale: false, since: nil, failure: PageWords.leagueFailed(label))
    }

    package func load(_ league: String) async {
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

    /// Round 50: another strip period for `league`; the page shown stays until it comes.
    package func select(_ league: String, period key: String?, preferences: F1PageModel?) async {
        guard key != periods[league] else { return }
        periods[league] = key
        await refresh(league, preferences: preferences)
    }

    package func refresh(_ league: String, preferences: F1PageModel?) async {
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
    package func keepFresh(_ league: String, preferences: F1PageModel? = nil) async {
        await refresh(league, preferences: preferences)
        while !Task.isCancelled {
            let wait = hasLiveGame(league) ? Self.liveRefreshInterval : Self.refreshInterval
            schedules[league] = RefreshSchedule(after: wait)
            do { try await Task.sleep(for: wait) } catch { return }
            await refresh(league, preferences: preferences)
        }
    }

    #if DEBUG
    /// #280: a fixture that stays loading.
    package var holdsLoading = false

    /// #280 (`PIGTV_UI_TEST_LEAGUE_STATE`): `league` in one of its states for the simulator and UI tests: `loading`,
    /// `failed`, `unavailable` (the server's `available: false`), `stale` (the fixture's page, its refresh failed).
    package func setFixtureState(_ state: String, league: String) {
        isFixture = true
        switch state {
        case "loading": holdsLoading = true; pages[league] = nil; loaded.remove(league)
        case "failed": pages[league] = nil; errors[league] = "fixture"; loaded.insert(league)
        case "unavailable": pages[league] = .init(available: false); loaded.insert(league)
        case "empty": pages[league] = .init(available: true); loaded.insert(league)
        case "stale": stale.insert(league); updatedAt[league] = Date().addingTimeInterval(-25 * 60)
        default: break
        }
    }

    package func setFixture(_ page: SportEventsPage, league: String) {
        isFixture = true
        pages[league] = page
        loaded.insert(league)
    }
    #endif
}
