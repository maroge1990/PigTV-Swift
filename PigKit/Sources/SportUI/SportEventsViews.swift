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

enum SportEventsMetrics {
    #if os(tvOS)
    static let matchWidth: CGFloat = 420
    #else
    static let matchWidth: CGFloat = 300
    #endif
}

struct SportEventsContent: View {
    let app: AppModel
    let browse: BrowseModel
    let league: String
    /// The sport page's leagues (golf's Also this week reads the other followed golf leagues).
    let leagues: [String]
    let front: SportFront
    let labels: [String: String]
    let flow: SportRecordFlow
    /// Round 50: the sport (for the full-list route) and the full-list screen shown (rule 51).
    var sport = ""
    var list: SportListRoute? = nil
    @ObservedObject private var model: SportEventsPageModel
    @ObservedObject private var preferences: F1PageModel
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportNarrow) private var narrow
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The iPhone (R5-Golf-iPhone): the leaderboard's position, player and to par, without the rounds.
    private var compact: Bool { sizeClass == .compact }
    #else
    private var compact: Bool { false }
    #endif

    init(app: AppModel, browse: BrowseModel, league: String, leagues: [String], front: SportFront, labels: [String: String],
         flow: SportRecordFlow, sport: String = "", list: SportListRoute? = nil) {
        self.sport = sport
        self.list = list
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
                    if let list {
                        SportEventsFullList(page: page, kind: list.kind, hidden: hidden, now: now, league: league,
                                            round: list.group, eventID: list.event)
                    } else {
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
            SportFightSkeleton(page: page, sport: sport, league: league, label: label, hidden: hidden, now: now,
                               client: browse.client, navigation: navigation)
        case "golf":
            let focus = SportEventsSkeletonRules.event(page)?.id
            let others = page.events.filter { $0.id != focus } + leagues.filter { $0 != league }
                .compactMap { model.pages[$0] }.filter { $0.kind == "golf" }.flatMap(\.events)
            SportGolfSkeleton(page: page, sport: sport, league: league, label: label, hidden: hidden, now: now, others: others,
                              select: select, navigation: navigation)
        default:
            SportTennisSkeleton(page: page, sport: sport, league: league, label: label, hidden: hidden, now: now,
                                select: select, navigation: navigation)
        }
    }

    /// Asks again (the preferences first, as every refresh).
    private func retry() async { await model.refresh(league, preferences: preferences) }

    // MARK: The event's card (Watch, Record)

    // MARK: UFC

    // MARK: Tennis

    @ViewBuilder
    private func draws(_ events: [SportEventsEvent], now: Date, hidden: Bool) -> some View {
        let draws = events.flatMap { event in event.draws.map { (event, $0) } }
        if !draws.isEmpty {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                Text("Draws").font(SportSectionMetrics.sectionTitle).accessibilityAddTraits(.isHeader)
                ForEach(Array(draws.enumerated()), id: \.offset) { _, pair in
                    let (event, draw) = pair
                    Text("\(event.name) · \(draw.name)").font(SportPageMetrics.kicker).tracking(1.2)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: PigSpacing.m) {
                            ForEach(Array(draw.rounds.enumerated()), id: \.offset) { _, round in
                                SportListCard(title: round.name, identifier: "sport.tennis.draw.\(draw.name).\(round.name)") {
                                    VStack(alignment: .leading, spacing: PigSpacing.xs) {
                                        ForEach(round.matchIds, id: \.self) { id in
                                            if let match = event.matches.first(where: { $0.id == id }) {
                                                drawLine(match, event: event, hidden: hidden)
                                            }
                                        }
                                    }
                                }
                                .frame(width: SportEventsMetrics.matchWidth)
                            }
                        }
                        .padding(.vertical, PigSpacing.xs)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                }
            }
            .tvFocusSection()
        }
    }

    private func drawLine(_ match: TennisMatch, event: SportEventsEvent, hidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(match.players.enumerated()), id: \.offset) { index, player in
                let followed = SportEventsText.followed(player.name, in: event)
                HStack(spacing: PigSpacing.xs) {
                    SportFollowStar(followed: followed)
                    Text(SportEventsText.playerName(player))
                        .font(SportPageMetrics.rowDetail.weight(!hidden && player.winner == true ? .heavy : .regular)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(SportEventsText.sets(match, player: index, spoilerFree: hidden).joined(separator: " "))
                        .font(SportPageMetrics.rowDetail).pigFigures().foregroundStyle(.secondary)
                }
                .sportFollowedRow(followed)
            }
        }
        .padding(.vertical, PigSpacing.xs)
    }

    // MARK: Golf

    private func leaderboard(_ layout: SportEventsText.GolfLayout, event: SportEventsEvent, hidden: Bool) -> some View {
        SportListCard(title: "Leaderboard", note: hidden ? nil : "Top 11", identifier: "sport.golf.leaderboard") {
            if hidden {
                SportHiddenNote(title: "Scores hidden")
            } else {
                VStack(spacing: PigSpacing.xxs) {
                    HStack(spacing: PigSpacing.s) {
                        Text("Pos").frame(width: 50, alignment: .leading)
                        Text("Player")
                        Spacer(minLength: 6)
                        Text("To par").frame(width: 80, alignment: .trailing)
                        // The iPhone (R5-Golf-iPhone): position, player and to par; the rounds stay on wider pages.
                        if !compact { ForEach(1...3, id: \.self) { Text("R\($0)").frame(width: 56, alignment: .trailing) } }
                    }
                    .font(SportPageMetrics.kicker).tracking(1).foregroundStyle(.secondary)
                    ForEach(Array(layout.leaderboard.enumerated()), id: \.offset) { _, row in
                        let followed = SportEventsText.followed(row.name, in: event)
                        HStack(spacing: PigSpacing.s) {
                            Text(row.pos ?? row.status?.uppercased() ?? "–").font(SportPageMetrics.rowPos).foregroundStyle(.secondary)
                                .frame(width: 50, alignment: .leading)
                            SportFollowStar(followed: followed)
                            Text(row.name).font(SportPageMetrics.rowName).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(row.toPar ?? "–").font(SportPageMetrics.rowPos).pigFigures().frame(width: 80, alignment: .trailing)
                            if !compact {
                                ForEach(Array(SportEventsText.firstRounds(row).enumerated()), id: \.offset) { _, strokes in
                                    Text(strokes.map(String.init) ?? "–").font(SportPageMetrics.rowDetail).pigFigures()
                                        .foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                                }
                            }
                        }
                        .frame(minHeight: SportPageMetrics.row)
                        .sportFollowedRow(followed)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: Also this week
}
