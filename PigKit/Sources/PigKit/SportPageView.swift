import SwiftUI
import Combine

// D-43 (1 Nov) and B2 (8 Dec 2026, Mark's agreed sport pages): a sport's page, reached from the front page's sport chips,
// a live game's sport or a follow. No banner (B2): the sport's title with its followed leagues as pills beside it (C-R
// `sports[]` entries of that `sport`, in the order sent; the selected one tinted, no bar), 48 pt of room, then the
// selected league's D-43 module laid out with more room: Formula 1's weekend (SportMotorViews), a fixture league's round
// in two columns of rows and its table (the NFL and C-T, SportFixtureView), the selected cricket league's scoreboard,
// tour and Also today (CricketPageView with its scope), a C-V league's events (SportEventsViews), MotoGP's and
// Supercars' cards; without a page's server flag the league's games from C-R as cards. A league with nothing in the
// answer says so (off-season) with See all sports. The page opens on the league of the game D-43's hero picked (a follow
// live, a league game live, your next game, the league's next). Data: the front page's own answer (`SportFrontModel`);
// rules `SportPageRules` (tests `SportPageTests`).

/// A sport page in the front page's navigation stack.
package struct SportRoute: Hashable, Sendable {
    package let sport: String
    /// The iPhone's league page (#177): the league's own content, pushed from its sport's page.
    package var league: String? = nil
    /// Round 50 (rule 51): the full-list screen an "All N ›" row opens: the same header, title and pills, one list.
    package var list: SportListRoute? = nil
}

/// #214 (Apple 103): the Sport tab's navigation path, held by the session (`BrowseModel.sportNavigation`) rather than
/// by the view, so the tab bar can return it to the front page: selecting Sport again while on a sport page, or coming
/// back to Sport from another tab, shows the front page (LibraryView's selection binding, `LibraryView.tabSelected`).
@MainActor
final package class SportNavigation: ObservableObject {
    @Published package var path: [SportRoute] = []
    /// Round 50: each sport's chosen league pill (shared by its page and its full-list screen).
    @Published package var leagues: [String: String] = [:]
    /// Round 50: each league's chosen strip period (shared by its page and its full-list screen).
    @Published package var periods: [String: String] = [:]

    /// Back to the front page (publishes nothing when already there).
    package func showFront() { if !path.isEmpty { path = [] } }
}

/// The sport page's choices. Pure.
nonisolated enum SportPageRules {
    enum HeroReason: String, Equatable, Sendable { case followLive, leagueLive, followNext, leagueNext, none }

    struct Hero: Equatable, Sendable {
        let gameId: String?
        let reason: HeroReason
        /// The follow the hero belongs to (its index in `follows`), for the badge behind it.
        var followIndex: Int? = nil
    }

    /// What a league shows below the banner (D-43, "Under the banner, per sport"): Formula 1's weekend; a fixture league's
    /// rounds and standings (the NFL, or a C-T league); the selected cricket league; a C-V league's events; MotoGP's and
    /// Supercars' cards as session tiles; else the league's C-R games as cards.
    enum LeagueContent: Equatable, Sendable { case f1, nfl, league, cricket(String), events, motorCards, games }

    /// MotoGP and Supercars: C-R cards only (no page of their own).
    static let motorCardLeagues: Set<String> = ["MotoGP", "Supercars"]

    /// The sport's followed leagues in the order sent (C-R since 0427: playing now first). Without `sports[]` entries
    /// (an older server), the leagues its rails name.
    static func leagues(_ sport: String, in front: SportFront) -> [SportFront.Sport] {
        let entries = front.sports.filter { $0.sportName == sport }
        if !entries.isEmpty { return entries }
        var seen = Set<String>()
        return front.rails.filter { SportFrontLayout.sport(of: $0.league, railSport: $0.sport, in: front) == sport }
            .filter { seen.insert($0.league).inserted }
            .map { SportFront.Sport(league: $0.league, live: 0, next: nil, line: "quiet", sport: sport) }
    }

    /// The sport's games: its rails' cards in the server's order (live first, then results, then upcoming), each once.
    static func games(_ sport: String, in front: SportFront) -> [SportsGame] {
        var seen = Set<String>()
        return front.rails.filter { SportFrontLayout.sport(of: $0.league, railSport: $0.sport, in: front) == sport }
            .flatMap { front.games(in: $0) }
            .filter { seen.insert($0.id).inserted }
    }

    /// A league's games (its rails), in the server's order.
    /// 1.11.1 (item 7): `topFlightOnly` (the iPad's International cricket pages) leaves out the games the Sport home's row
    /// leaves out (`SportFrontBannerRules.inRow`).
    static func games(league: String, in front: SportFront, topFlightOnly: Bool = false) -> [SportsGame] {
        var seen = Set<String>()
        let all = front.rails.filter { $0.league == league }.flatMap { front.games(in: $0) }.filter { seen.insert($0.id).inserted }
        return topFlightOnly ? all.filter(SportFrontBannerRules.inRow) : all
    }

    /// The hero: a follow of this sport live (the server's own pick when it is one, else the first in the order sent),
    /// else a live game in the sport's leagues, else a follow's next game (the soonest), else the league's next game
    /// (the soonest scheduled one), else none.
    static func hero(_ sport: String, in front: SportFront) -> Hero {
        let follows = front.follows.indices.filter { front.follows[$0].sportName == sport && front.game(front.follows[$0].gameId) != nil }
        let live = follows.filter { front.follows[$0].state == "live" }
        if let index = front.hero.followIndex, live.contains(index) {
            return Hero(gameId: front.follows[index].gameId, reason: .followLive, followIndex: index)
        }
        if let index = live.first { return Hero(gameId: front.follows[index].gameId, reason: .followLive, followIndex: index) }
        let games = games(sport, in: front)
        if let game = games.first(where: { SportFrontText.showsLive($0) }) {
            return Hero(gameId: game.id, reason: .leagueLive)
        }
        let next = follows.filter { front.follows[$0].state == "next" }
        func start(_ index: Int) -> Double { front.follows[index].start ?? front.game(front.follows[index].gameId)?.start ?? .infinity }
        if let index = next.min(by: { start($0) < start($1) }) {
            return Hero(gameId: front.follows[index].gameId, reason: .followNext, followIndex: index)
        }
        if let game = games.filter({ $0.status == "scheduled" }).min(by: { $0.start < $1.start }) {
            return Hero(gameId: game.id, reason: .leagueNext)
        }
        return Hero(gameId: nil, reason: .none)
    }

    /// The league the page opens on: the hero's, when it is one of the sport's, else the first.
    static func openingLeague(_ sport: String, in front: SportFront, hero: Hero) -> String? {
        let leagues = leagues(sport, in: front).map(\.league)
        if let league = front.game(hero.gameId)?.league, leagues.contains(league) { return league }
        return leagues.first
    }

    /// B2: a league pill: its league, the catalogue's label ("Premier League", else the league's code), playing now.
    struct Pill: Equatable, Sendable {
        let league: String
        let title: String
        let live: Bool
    }

    /// The header's pills: the sport's leagues in the order sent.
    static func pills(_ sport: String, in front: SportFront, labels: [String: String] = [:]) -> [Pill] {
        leagues(sport, in: front).map { entry in
            Pill(league: entry.league, title: SportLabels.label(entry.league, in: labels), live: entry.live > 0 || entry.line == "live")
        }
    }

    /// The next start the answer knows for a league (ms), for its off-season words.
    static func nextStart(_ league: String, in front: SportFront) -> Double? {
        front.sports.first { $0.league == league }?.next?.start
    }

    /// Each page only with its server flag (`leagues`: `sportPageLeagues`' list; `events`: `sportPageEvents`); without it
    /// the league shows its C-R games as before. A cricket league keeps its name, so selecting another changes the page.
    static func content(league: String, sport: String, f1: Bool, nfl: Bool, cricket: Bool, leagues: [String] = [],
                        events: Bool = false) -> LeagueContent {
        if league == "F1" && f1 { return .f1 }
        if league == "NFL" && nfl { return .nfl }
        if (league == "Cricket" || sport == "Cricket") && cricket { return .cricket(league) }
        if leagues.contains(league) { return .league }
        if events && SportEventLeagues.all.contains(league) { return .events }
        if sport == "Motorsport" && motorCardLeagues.contains(league) { return .motorCards }
        return .games
    }

}

struct SportPageView: View {
    let app: AppModel
    let browse: BrowseModel
    let sport: String
    /// Round 50 (rule 51): the full-list screen, else the page.
    var list: SportListRoute? = nil
    @ObservedObject private var model: SportFrontModel
    @ObservedObject private var f1: F1PageModel
    @ObservedObject private var navigation: SportNavigation
    @StateObject private var flow = SportRecordFlow()
    /// The league shown under the pills (nil: the opening league); round 50: the session's, so the full-list screen
    /// and the page agree.
    private var league: String? { list?.league ?? navigation.leagues[sport] }
    /// B2: the page opens with focus on the selected league's pill.
    @FocusState private var pillFocus: String?
    /// The opening focus on the selected pill was given (once per opening, never again on a refresh).
    @State private var openedFocus = false
    /// Round 50 phase 3: the skeleton's shape on this screen.
    @Environment(\.sportShape) private var shape

    init(app: AppModel, browse: BrowseModel, sport: String, list: SportListRoute? = nil) {
        self.app = app
        self.browse = browse
        self.sport = sport
        self.list = list
        _navigation = ObservedObject(wrappedValue: browse.sportNavigation)
        _model = ObservedObject(wrappedValue: browse.sportFront)
        _f1 = ObservedObject(wrappedValue: browse.f1Page)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .pigPageBackdrop()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .whileVisible { await model.keepFresh(preferences: f1) }
        .task { await model.loadLabels(enabled: browse.sportFollowsEnabled) }
        .sportRecordFlow(flow, app: app)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(list == nil ? "sport.page.\(sport)" : "sport.list.page.\(sport)")
    }

    /// #192: the account's preference (unknown counts as on) or the answer's own spoiler-free (Apple 143).
    private var hidesSpoilers: Bool { SportSpoilers.hidden(preference: f1.hidesSpoilers, answer: model.front?.spoilerFree, page: false) }

    /// The league shown: the one chosen while it is still the sport's, else the opening league.
    private func shown(in front: SportFront) -> String? {
        let leagues = SportPageRules.leagues(sport, in: front)
        return league.flatMap { l in leagues.contains { $0.league == l } ? l : nil }
            ?? SportPageRules.openingLeague(sport, in: front, hero: SportPageRules.hero(sport, in: front))
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        // Round 50: the Apple TV and the iPad never scroll (the skeleton); the iPhone is one scrolling column (rule 29).
        if shape.scrolls { scrolling(now: now) } else { skeleton(now: now) }
    }

    /// Round 50: the Apple TV's page never scrolls: the title and pills, then the league's skeleton (strip, main area,
    /// side column) filling the rest. Focus opens on the league's live row, else its selected chip (rule 11).
    @ViewBuilder
    private func skeleton(now: Date) -> some View {
        #if os(tvOS)
        // A12: laid over the page's space from its top. A plain stack taller than the screen is centred by its parent: a
        // newly chosen league's placeholders (a 21-row table block) overflowed the screen, so the whole page, title and
        // pills too, moved up while the league loaded and back down when its page (which fits) arrived.
        Color.clear.overlay(alignment: .topLeading) { skeletonStack(now: now) }
        #else
        if PadIdiom.isPad && shape.isPad {
            // 1.8.0 C, A6: the iPad lays its page out in window coordinates from y 80 (below the system tab bar), with
            // the A6 margin; the reader spans the whole window (under the tab bar) to measure it.
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                let pad = SportPadPageLayout(width: Double(geo.size.width), height: Double(frame.maxY),
                                             landscape: shape == .padLandscape)
                skeletonStack(now: now, pad: pad)
                    .padding(.top, max(0, CGFloat(pad.backTop) - frame.minY))
                    .environment(\.sportPadPage, pad)
            }
            .ignoresSafeArea(.container, edges: .vertical)
        } else {
            skeletonStack(now: now)
        }
        #endif
    }

    @ViewBuilder
    private func skeletonStack(now: Date, pad: SportPadPageLayout? = nil) -> some View {
        let shownLeague = model.front.flatMap { shown(in: $0) }
        // 1.8.0 C2: on an iPad the strip starts 12 below the title line.
        let belowHeader = pad == nil ? SportSkeletonMetrics.belowHeader : CGFloat(SportPadPageLayout.stripGap)
        VStack(alignment: .leading, spacing: 0) {
            #if os(iOS)
            // Round 2 M4: the iPad's fixed page has its accessible "‹ Sport" too (the full list keeps its rose chevron).
            // 1.8.0 C1: on its own line, 4 above the title line.
            if list == nil {
                SportPageBack().padding(.bottom, pad == nil ? 0 : CGFloat(SportPadPageLayout.backGap))
            }
            #endif
            switch model.state {
            case .loading:
                header(pills: [], shown: nil)
                SportSkeletonPlaceholder().padding(.top, belowHeader)
            case .failed(let failure):
                header(pills: [], shown: nil)
                PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.page.error", schedule: model.schedule)
                    .frame(maxWidth: .infinity)
                    .padding(.top, belowHeader)
            case .content, .stale, .empty, .emptyStale:
                if let front = model.front {
                    header(pills: SportPageRules.pills(sport, in: front, labels: model.labels), shown: shownLeague)
                    if let shownLeague, skeletonDrawn(shownLeague) {
                        SportLeagueContent(app: app, browse: browse, sport: sport, league: shownLeague, front: front,
                                           labels: model.labels, hidden: hidesSpoilers, now: now, flow: flow, list: list)
                            .padding(.top, belowHeader)
                    } else {
                        // Leagues not yet drawn in the skeleton keep their scrolling content under the real header.
                        ScrollView(.vertical) {
                            Group {
                                if let shownLeague {
                                    SportLeagueContent(app: app, browse: browse, sport: sport, league: shownLeague, front: front,
                                                       labels: model.labels, hidden: hidesSpoilers, now: now, flow: flow, list: list)
                                } else {
                                    SportOffSeason(browse: browse, label: sport, now: now)
                                }
                            }
                            .padding(.top, belowHeader)
                            .padding(.bottom, PigSpacing.section)
                        }
                        .scrollClipDisabled()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if DEBUG
        // Round 2 M5: PIGTV_UI_TEST_SHORT_PAGE=<points>, a short window (Split View, Stage Manager) for the UI tests.
        .frame(maxHeight: Self.testHeight, alignment: .top)
        #endif
        #if os(iOS)
        // 1.8.0 A6: the iPad's margin (24 pt on the 13-inch, 20 on the 11-inch); its top is the window's y 80.
        .padding(.horizontal, pad.map { CGFloat($0.margin) } ?? PigSpacing.xl)
        .padding(.top, pad == nil ? PigSpacing.m : 0)
        #endif
    }

    #if DEBUG
    static let testHeight: CGFloat? = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SHORT_PAGE"].flatMap(Double.init).map { CGFloat($0) }
    #endif

    /// The leagues the skeleton draws without scrolling (round 50, phase 2).
    private func skeletonDrawn(_ league: String) -> Bool {
        switch SportPageRules.content(league: league, sport: sport, f1: browse.sportPagesEnabled, nfl: browse.nflPageEnabled,
                                      cricket: browse.cricketPageEnabled, leagues: browse.leaguePageLeagues,
                                      events: browse.eventPagesEnabled) {
        case .nfl, .league: return true
        case .events: return ["fight", "golf", "tennis"].contains(browse.eventPages.pages[league]?.kind ?? "")
        case .f1, .cricket: return true
        default: return false
        }
    }

    @ViewBuilder
    private func scrolling(now: Date) -> some View {
        let shownLeague = model.front.flatMap { shown(in: $0) }
        ScrollView(.vertical) {
            // #280: the sport's page shares the front page's answer, and so its states (PageState): placeholders, the pig
            // in the retry ring, or the page.
            VStack(alignment: .leading, spacing: 0) {
                #if os(iOS)
                SportPageBack(title: list == nil ? "Sport" : (model.front.map { SportFrontLayout.sportTitle(sport, in: $0, labels: model.labels) } ?? sport))
                #endif
                switch model.state {
                case .loading:
                    SportPagePlaceholder()
                case .failed(let failure):
                    header(pills: [], shown: nil)
                    PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.page.error", schedule: model.schedule)
                        .padding(.top, SportB2Metrics.belowHeader)
                case .content, .stale, .empty, .emptyStale:
                    if let front = model.front {
                        header(pills: SportPageRules.pills(sport, in: front, labels: model.labels), shown: shownLeague)
                        if model.state.isStale {
                            PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.page.stale")
                                .padding(.top, PigSpacing.m)
                        }
                        Group {
                            if let shownLeague {
                                SportLeagueContent(app: app, browse: browse, sport: sport, league: shownLeague, front: front,
                                                   labels: model.labels, hidden: hidesSpoilers, now: now, flow: flow, list: list)
                            } else {
                                // Nothing at all for the sport in the answer.
                                SportOffSeason(browse: browse, label: sport, now: now)
                            }
                        }
                        .padding(.top, SportB2Metrics.belowHeader)
                    }
                }
            }
            .padding(.bottom, PigSpacing.empty)
            #if os(iOS)
            .padding(.horizontal, PigSpacing.xl)
            #endif
        }
        .scrollClipDisabled()
        .defaultFocus($pillFocus, shownLeague, priority: .userInitiated)
        // tvOS does not always honour defaultFocus on a pushed page (the first game card took focus): once the pills are
        // drawn, focus moves to the selected one, once per opening.
        .task(id: shownLeague == nil) {
            guard let shownLeague, !openedFocus else { return }
            try? await Task.sleep(for: .milliseconds(150))
            openedFocus = true
            pillFocus = shownLeague
        }
    }

    private func header(pills: [SportPageRules.Pill], shown: String?) -> some View {
        SportPageHeader(title: model.front.map { SportFrontLayout.sportTitle(sport, in: $0, labels: model.labels) } ?? sport,
                        pills: pills, selected: shown, focus: $pillFocus, onSelect: { chosen in
            navigation.leagues[sport] = chosen
            // The full-list screen's pills: back to the page, on that league.
            if list != nil, !navigation.path.isEmpty { navigation.path.removeLast() }
        }, back: listBack)
    }

    /// Rule 51 on the iPad: the full list's title, with a rose chevron in the margin, goes back to the page (the TV
    /// uses Menu; the iPhone its "‹" line).
    private var listBack: (() -> Void)? {
        #if os(iOS)
        guard list != nil, !shape.scrolls else { return nil }
        return { if !navigation.path.isEmpty { navigation.path.removeLast() } }
        #else
        return nil
        #endif
    }
}

/// What a league shows under the pills (`SportPageRules.content`); on the iPhone, inline on the sport's page (B2).
struct SportLeagueContent: View {
    let app: AppModel
    let browse: BrowseModel
    let sport: String
    let league: String
    let front: SportFront
    let labels: [String: String]
    let hidden: Bool
    let now: Date
    let flow: SportRecordFlow
    /// Round 50 (rule 51): the full-list screen.
    var list: SportListRoute? = nil
    @Environment(\.sportPresenter) private var presenter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let label = SportLabels.label(league, in: labels)
            let leagues = SportPageRules.leagues(sport, in: front).map(\.league)
            switch SportPageRules.content(league: league, sport: sport, f1: browse.sportPagesEnabled,
                                          nfl: browse.nflPageEnabled, cricket: browse.cricketPageEnabled,
                                          leagues: browse.leaguePageLeagues, events: browse.eventPagesEnabled) {
            case .f1: SportF1Content(app: app, browse: browse)
            case .nfl:
                SportFixtureContent(app: app, browse: browse, source: .nfl, front: front, label: label, flow: flow,
                                    sport: sport, fullList: list != nil, listKind: list?.kind, listGroup: list?.group)
            case .league:
                SportFixtureContent(app: app, browse: browse, source: .league(league), front: front, label: label, flow: flow,
                                    sport: sport, fullList: list != nil, listKind: list?.kind, listGroup: list?.group)
            case .cricket(let selected):
                CricketPageView(app: app, browse: browse, embedded: true,
                                scope: CricketLeagueScope(league: selected, leagues: leagues, labels: labels, games: front.games,
                                                          follows: front.follows.map(\.name), topFlightOnly: CricketLeagueFilter.topFlightOnly(league: selected, pad: PadIdiom.isPad)),
                                fallback: AnyView(games(selected)), list: list)
            case .events:
                SportEventsContent(app: app, browse: browse, league: league, leagues: leagues, front: front,
                                   labels: labels, flow: flow, sport: sport, list: list)
            case .motorCards:
                SportMotorCardsContent(app: app, league: league, front: front, hidden: hidden, now: now,
                                       client: browse.client, label: label, flow: flow)
            case .games: games(league)
            }
        }
        .id(league)
        .environment(\.sportHidesSpoilers, hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.page.league.\(league)")
    }

    @ViewBuilder
    private func games(_ league: String) -> some View {
        // 1.11.1 (Codex round 1): the iPad's International and Women's cricket games, whichever route draws them.
        let games = SportPageRules.games(league: league, in: front,
                                         topFlightOnly: CricketLeagueFilter.topFlightOnly(league: league, pad: PadIdiom.isPad))
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            if games.isEmpty {
                // B2 (off-season): what belongs here, when it returns, and See all sports.
                SportOffSeason(browse: browse, label: SportLabels.label(league, in: labels),
                               next: SportPageRules.nextStart(league, in: front), now: now, identifier: "sport.league.empty")
            } else {
                SportModuleTitle(title: SportLabels.label(league, in: labels))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: SportCardMetrics.width, maximum: SportCardMetrics.width),
                                             spacing: SportCardMetrics.spacing, alignment: .topLeading)],
                          alignment: .leading, spacing: SportCardMetrics.spacing) {
                    ForEach(games) { game in
                        SportGameCard(game: game, front: front, hidden: hidden, now: now, client: browse.client,
                                      onSelect: { SportGamePress.select(game, app: app, presenter: presenter) }, flow: flow)
                    }
                }
            }
        }
        .tvFocusSection()
    }
}

#if os(iOS)
/// B2, iPad: "‹ Sport" above the title (the navigation bar is hidden; the Apple TV goes back with Menu).
struct SportPageBack: View {
    /// Where it goes back to: "Sport", or the page above a full list (round 50).
    var title = "Sport"
    @Environment(\.dismiss) private var dismiss
    /// 1.8.0 C1, A5: the iPad page's own line (nil on the iPhone).
    @Environment(\.sportPadPage) private var pad

    var body: some View {
        Button { dismiss() } label: {
            if pad != nil {
                // 1.8.0 C1, A5: rose, 14 pt semibold, a 20 pt line; its touch target still 44 pt (A6), outside the line.
                let outset = CGFloat((PadMetrics.minTarget - SportPadPageLayout.backHeight) / 2)
                let line = CGFloat(SportPadPageLayout.backHeight)
                Text("‹ \(title)").font(.system(size: CGFloat(PadMetrics.backSize), weight: .semibold))
                    .foregroundStyle(Color.pigAccentText).lineLimit(1)
                    .frame(minWidth: CGFloat(PadMetrics.minTarget), minHeight: line, maxHeight: line, alignment: .leading)
                    .padding(.vertical, outset)
                    .contentShape(Rectangle())
                    .padding(.vertical, -outset)
            } else {
                Text("‹ \(title)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.pigAccentText)
                    .pigTouchTarget(alignment: .leading)
            }
        }
        .pigPressable()
        .accessibilityLabel("Back to \(title)")
        .accessibilityIdentifier("sport.page.back")
    }
}
#endif
