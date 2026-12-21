import SwiftUI

// D-44 (R5-League/Cricket/Motor/Golf/Tennis/UFC-iPhone, #177, #186) laid out as B2 (8 Dec 2026): a sport's page on the
// iPhone: "‹ Sport", the sport's title (large) and whether scores show; the sport's leagues as chips; then the selected
// league's own page inline (rounds and table, Formula 1's weekend, the cricket scoreboard, a leaderboard or fight card),
// or, for a league without one, its games as fixture rows (short status and competition) under Live, Later today, Coming
// up and Earlier. No carousel (B2 has no hero). Words: `SportPhonePageLayout` (pure). The Apple TV and the iPad draw
// `SportPageView`.

#if os(iOS)

/// The iPhone page's header: "‹ Sport" (back), the title and whether scores show.
struct SportPhonePageHeader: View {
    let back: String
    let title: String
    let hidden: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Button { dismiss() } label: {
                Text("‹ \(back)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.pigAccentText)
                    .pigTouchTarget(alignment: .leading) // #280: was about 20 pt high
            }
            .pigPressable()
            .accessibilityLabel("Back to \(back)")
            .accessibilityIdentifier("sport.page.back")
            HStack(spacing: PigSpacing.m) {
                // #226: the tabs' title style (PigPageHeaderMetrics), under the back line
                Text(title).font(PigPageHeaderMetrics.title).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("page.header.title")
                Spacer(minLength: 8)
                Text(SportPhoneLayout.scoresChip(hidden: hidden)).font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                    .background(Color.pigRaised, in: Capsule())
                    .accessibilityIdentifier("sport.page.scores")
            }
        }
        .padding(.horizontal, SportPhoneMetrics.edge)
    }
}

/// A league's own page on the iPhone (#177): what the Apple TV shows under its pills, on a page of its own. B2 shows it
/// inline on the sport's page; this page stays for a pushed `SportRoute` with a league (the UI tests' PIGTV_UI_TEST_OPEN_LEAGUE).
struct SportPhoneLeaguePage: View {
    let app: AppModel
    let browse: BrowseModel
    let sport: String
    let league: String
    @ObservedObject private var model: SportFrontModel
    @ObservedObject private var f1: F1PageModel
    @StateObject private var flow = SportRecordFlow()

    init(app: AppModel, browse: BrowseModel, sport: String, league: String) {
        self.app = app
        self.browse = browse
        self.sport = sport
        self.league = league
        _model = ObservedObject(wrappedValue: browse.sportFront)
        _f1 = ObservedObject(wrappedValue: browse.f1Page)
    }

    private var hidden: Bool { SportSpoilers.hidden(preference: f1.hidesSpoilers, answer: model.front?.spoilerFree, page: false) }

    /// The league's page type, for its placeholder.
    private var placeholderKind: SportLeaguePlaceholder.Kind {
        .of(SportPageRules.content(league: league, sport: sport, f1: browse.sportPagesEnabled, nfl: browse.nflPageEnabled,
                                   cricket: browse.cricketPageEnabled, leagues: browse.leaguePageLeagues,
                                   events: browse.eventPagesEnabled))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    SportPhonePageHeader(back: sport, title: SportLabels.label(league, in: model.labels), hidden: hidden)
                    // #280: the front page's states first (before, a loading or failed answer drew the header alone), then
                    // the league's own (SportLeagueContent).
                    Group {
                        switch model.state {
                        case .loading:
                            SportLeaguePlaceholder(kind: placeholderKind)
                        case .failed(let failure):
                            PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.page.error", schedule: model.schedule)
                                .pigStateFillsPage()
                        case .content, .stale, .empty, .emptyStale:
                            if let front = model.front {
                                if model.state.isStale {
                                    PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.page.stale")
                                }
                                SportLeagueContent(app: app, browse: browse, sport: sport, league: league, front: front,
                                                   labels: model.labels, hidden: hidden, now: context.date, flow: flow)
                            }
                        }
                    }
                    .environment(\.sportNarrow, true)
                    .padding(.horizontal, SportPhoneMetrics.edge)
                }
                .padding(.bottom, PigSpacing.section)
            }
        }
        .pigPageBackdrop()
        .toolbar(.hidden, for: .navigationBar)
        .whileVisible { await model.keepFresh(preferences: f1) }
        .sportRecordFlow(flow, app: app)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.page.more.\(league)")
    }
}
#endif
