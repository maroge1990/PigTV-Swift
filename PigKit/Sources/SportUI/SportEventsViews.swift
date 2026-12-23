import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// D-43 (1 Nov): the C-V leagues under their sport page's banner (rules: SportEventsModels.swift). UFC (V2-UFC-1): the
// main card and the prelims as two lists, each finished bout with its winner, round and clock. Tennis (V2-Tennis-4,
// V3-Tennis-4-none): rails, Your players (only when someone followed plays this week), Live now, Tonight, Results today,
// then the draws. Golf (V3-Golf-final, -none): the leaderboard's top 11 on the left; on the right the followed players'
// cards with Also this week below as slim rows (Also this week only with nobody followed). IndyCar and NASCAR: the race
// (SportRaceContent). Spoiler-free hides set scores, winners, results and the leaderboard. Each event's C-R card sits
// above it: Watch and Record go through it (C-V has no channels).

#if os(iOS)

struct SportEventsContent: View {
    let app: AppModel
    let browse: BrowseModel
    let league: String
    /// The sport page's leagues (golf's Also this week reads the other followed golf leagues).
    let leagues: [String]
    let front: SportFront
    let labels: [String: String]
    let flow: SportRecordFlow
    @ObservedObject private var model: SportEventsPageModel
    @ObservedObject private var preferences: F1PageModel
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers

    init(app: AppModel, browse: BrowseModel, league: String, leagues: [String], front: SportFront, labels: [String: String],
         flow: SportRecordFlow) {
        self.app = app
        self.browse = browse
        self.league = league
        self.leagues = leagues
        self.front = front
        self.labels = labels
        self.flow = flow
        _model = ObservedObject(wrappedValue: browse.eventPages)
        _preferences = ObservedObject(wrappedValue: browse.f1Page)
    }

    private var label: String { SportLabels.label(league, in: labels) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible { await model.keepFresh(league, preferences: preferences) }
        .task(id: model.pages[league]?.kind ?? "") {
            // Golf's Also this week: the sport's other followed leagues, once each.
            guard model.pages[league]?.kind == "golf" else { return }
            for other in leagues where other != league && SportEventLeagues.all.contains(other) && model.pages[other] == nil {
                await model.load(other)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.events.\(league)")
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let hidden = SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: front.spoilerFree, page: pageHidesSpoilers)
        // #280: the league page's state; `available: false` is "not available right now" (before, it spun for ever). An
        // empty week is drawn by each kind (golf's other tours, a race's last winner and next race still show).
        let state = model.state(league, label: label)
        switch state {
        case .loading:
            SportSkeletonPlaceholder()
        case .failed(let failure):
            PigErrorState(failure: failure, retry: retry, identifier: "sport.events.error",
                           schedule: model.schedules[league])
        case .content, .stale, .empty, .emptyStale:
            if let answer = model.pages[league] {
                // H1: one sanitised page (C-AA masking) for the main view and the full list.
                let page = SportEventsSkeletonRules.sanitised(answer, hidden: hidden)
                VStack(alignment: .leading, spacing: SportPageMetrics.spacing) {
                    if state.isStale {
                        PigStaleNotice(since: state.staleSince, retry: retry, identifier: "sport.events.stale")
                    }
                    // H3: the event's Watch / Record beside its title, from its C-R card.
                    skeleton(page, now: now, hidden: hidden)
                        .environment(\.sportEventAction, SportEventAction(card: { front.game($0) },
                                                                          select: { SportGamePress.select($0, app: app, presenter: presenter) },
                                                                          flow: flow,
                                                                          recordings: { app.browse?.recordings ?? [] },
                                                                          playRecording: { SportGamePress.playFinished(gameId: $0, app: app) }))
                }
            }
        }
    }

    /// Round 50: the skeletons (fight, tennis, golf) on every screen; a race keeps its content.
    @ViewBuilder
    private func skeleton(_ page: SportEventsPage, now: Date, hidden: Bool) -> some View {
        let navigation = browse.sportNavigation
        let select: (SportPeriod) -> Void = { period in
            guard page.skeleton.periods?.isEmpty == false else { return }
            Task { await model.select(league, period: period.key, preferences: preferences) }
        }
        switch page.kind {
        case "race":
            SportRaceContent(app: app, page: page, label: label, front: front, hidden: hidden)
        case "fight":
            SportFightSkeleton(page: page, league: league, label: label, hidden: hidden, now: now,
                               client: browse.client, navigation: navigation)
        case "golf":
            let focus = SportEventsSkeletonRules.event(page)?.id
            let others = page.events.filter { $0.id != focus } + leagues.filter { $0 != league }
                .compactMap { model.pages[$0] }.filter { $0.kind == "golf" }.flatMap(\.events)
            SportGolfSkeleton(page: page, league: league, label: label, hidden: hidden, now: now, others: others,
                              select: select, navigation: navigation)
        default:
            SportTennisSkeleton(page: page, league: league, label: label, hidden: hidden, now: now,
                                select: select, navigation: navigation)
        }
    }

    /// Asks again (the preferences first, as every refresh).
    private func retry() async { await model.refresh(league, preferences: preferences) }

    // MARK: The event's card (Watch, Record)

    // MARK: UFC

    // MARK: Tennis

    // MARK: Golf

    // MARK: Also this week
}
#endif
