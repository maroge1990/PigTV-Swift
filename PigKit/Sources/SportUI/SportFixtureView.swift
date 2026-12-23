import SwiftUI
import PigBase
import PigState
import PlayerUI
import RecordingsCore
import SportCore

// D-43 (1 Nov) and B2 (8 Dec 2026): a fixture league under its sport page's pills, the NFL (C-Q) and any C-T league: it
// loads the league, then hands it to `SportFixtureSkeleton`. Spoiler-free hides scores, records, the live situation and the
// standings (rules: SportFixtureModels.swift).

#if os(iOS)
struct SportFixtureContent: View {
    enum Source: Equatable { case nfl, league(String) }

    let app: AppModel
    let browse: BrowseModel
    let source: Source
    /// nil on the legacy Sport tab (no front page to match games against).
    let front: SportFront?
    let label: String
    let flow: SportRecordFlow
    /// Round 50: the sport (for the full-list route) and the full-list screen (rule 51).
    var sport = ""
    var fullList = false
    var listGroup: String? = nil
    @ObservedObject private var nfl: NFLPageModel
    @ObservedObject private var leagues: LeaguePageModel
    @ObservedObject private var preferences: F1PageModel
    @ObservedObject private var navigation: SportNavigation
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers
    private var hidesSpoilers: Bool { SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: front?.spoilerFree, page: pageHidesSpoilers) }
    #if os(iOS)
    #endif

    init(app: AppModel, browse: BrowseModel, source: Source, front: SportFront?, label: String, flow: SportRecordFlow,
         sport: String = "", fullList: Bool = false, listGroup: String? = nil) {
        self.app = app
        self.browse = browse
        self.source = source
        self.front = front
        self.label = label
        self.flow = flow
        self.sport = sport
        self.fullList = fullList
        self.listGroup = listGroup
        _navigation = ObservedObject(wrappedValue: browse.sportNavigation)
        _nfl = ObservedObject(wrappedValue: browse.nflPage)
        _leagues = ObservedObject(wrappedValue: browse.leaguePages)
        _preferences = ObservedObject(wrappedValue: browse.f1Page)
    }

    private var leagueName: String {
        switch source {
        case .nfl: return "NFL"
        case .league(let league): return league
        }
    }

    /// The account's followed names in this league's sport (C-U), the older NFL follow too.
    private var following: [String] {
        var names = preferences.preferences.teams[leagueName] ?? []
        if source == .nfl, let one = preferences.preferences.nflFollowing { names.append(one) }
        return names
    }

    private var fixture: FixtureLeague? {
        let hidden = hidesSpoilers
        switch source {
        case .nfl:
            guard let page = nfl.page, page.available else { return nil }
            return FixtureText.nfl(page, following: following, spoilerFree: hidden)
        case .league(let league):
            guard let page = leagues.pages[league], page.available else { return nil }
            return FixtureText.league(page, league: league, following: following, spoilerFree: hidden)
        }
    }

    /// #280: the league page's state; `available: false` is "not available right now" (before, it spun for ever).
    private var state: PageState {
        switch source {
        case .nfl: return nfl.state(label: label)
        case .league(let league): return leagues.state(league, label: label)
        }
    }

    /// The polling's next request (one retry clock).
    private var schedule: RefreshSchedule? {
        switch source {
        case .nfl: return nfl.schedule
        case .league(let league): return leagues.schedules[league]
        }
    }

    /// Round 2 M1: the period of the answer shown and the one asked for last.
    private var periods: (committed: String?, request: SportPeriodRequest) {
        switch source {
        case .nfl: return (nfl.shownPeriod, nfl.request)
        case .league(let league): return (leagues.shownPeriods[league], leagues.requests[league] ?? SportPeriodRequest())
        }
    }

    /// Asks again (the preferences first, as every refresh).
    private func retry() async {
        switch source {
        case .nfl: await nfl.refresh(preferences: preferences)
        case .league(let league): await leagues.refresh(league, preferences: preferences)
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible {
            switch source {
            case .nfl: await nfl.keepFresh(preferences: preferences)
            case .league(let league): await leagues.keepFresh(league, preferences: preferences)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.fixture.\(leagueName)")
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        // Round 50: the sport skeleton on every screen (SportFixtureSkeleton; phase 3: the iPad and iPhone too).
        SportFixtureSkeleton(app: app, browse: browse, sport: sport, league: leagueName, label: label, state: state,
                             fixture: fixture, nflPage: source == .nfl ? nfl.page : nil, following: following, front: front,
                             hidden: hidesSpoilers, now: now, flow: flow, fullList: fullList, schedule: schedule,
                             retry: retry, selectPeriod: selectPeriod, navigation: navigation, listGroup: listGroup,
                             committedPeriod: periods.committed, periodRequest: periods.request)
    }

    /// Round 50: a strip period chosen. With the server's periods, that period is asked for (`?period=`); without
    /// them the answer's own round is shown (the skeleton reads the choice from `SportNavigation`).
    private func selectPeriod(_ period: SportPeriod, server: Bool) {
        guard server else { return }
        Task {
            switch source {
            case .nfl: await nfl.select(period: period.key, preferences: preferences)
            case .league(let league): await leagues.select(league, period: period.key, preferences: preferences)
            }
        }
    }
}
#endif
