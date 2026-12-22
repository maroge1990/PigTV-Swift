import SwiftUI
import PigBase
import PigState
import PlayerUI
import RecordingsCore
import SportCore

// D-43 (1 Nov, mock-up V2-League-1) laid out as B2 (8 Dec 2026): a fixture league under its sport page's pills, the NFL
// (C-Q) and any C-T league: the round's title with the other rounds to switch to beside it ("Matchweek 15  ‹ Matchweek
// 14"; the last and the current, the next once C-T sends it), the round's games as two-line rows in two columns (one on
// the iPhone), and the table on the right (Division / Conference / Overall where the league has them, else one table;
// the top ten, and a followed team further down after them). A followed team's row has the light tint and the star.
// Spoiler-free hides scores, records, the live situation and the standings (rules: SportFixtureModels.swift).

nonisolated enum SportFixtureMetrics {
    /// A standings table's sizes on one platform.
    struct Table: Equatable, Sendable {
        var width: CGFloat
        var valueWidth: CGFloat
        var rankWidth: CGFloat
        var badge: CGFloat
        var spacing: CGFloat
        /// A followed row's star.
        var star: CGFloat = 14
        /// The list card's and a followed row's padding, both sides.
        var inset: CGFloat
    }

    static let tvTable = Table(width: 570, valueWidth: 42, rankWidth: 28, badge: 24, spacing: PigSpacing.m, inset: 2 * 22 + 2 * 8)
    // #228 (Mark, 4 Nov 2026: "a lot of dead space in the standings table"): on iPad the values were held 44 pt wide with
    // 10 pt gaps, wider together than the 380 pt table, so a row overflowed onto the games' scores and the team name was
    // cut to a few letters. The values now take what two or three digits need (a wider one, "137.2", is still drawn
    // whole), the table is 80 pt wider and the game cards give that up.
    static let touchTable = Table(width: 460, valueWidth: 28, rankWidth: 22, badge: 24, spacing: PigSpacing.xs, inset: 2 * 16 + 2 * 8)

    #if os(tvOS)
    static let table = tvTable
    #else
    static let table = touchTable
    #endif
    /// B2: the round's games in two columns of rows (one on the iPhone, `SportFixtureContent.gameColumns`).
    static let columns = 2
    static var standingsWidth: CGFloat { table.width }
}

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
    /// Round 50 phase 3: which full list (games, or the iPhone's whole table).
    var listKind: SportListRoute.Kind? = nil
    var listGroup: String? = nil
    @ObservedObject private var nfl: NFLPageModel
    @ObservedObject private var leagues: LeaguePageModel
    @ObservedObject private var preferences: F1PageModel
    @ObservedObject private var navigation: SportNavigation
    @Environment(\.sportPresenter) private var presenter
    @Environment(\.sportNarrow) private var narrow
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers
    private var hidesSpoilers: Bool { SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: front?.spoilerFree, page: pageHidesSpoilers) }
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var round: String?
    @State private var view: String?
    @State private var tableGroup: String?

    init(app: AppModel, browse: BrowseModel, source: Source, front: SportFront?, label: String, flow: SportRecordFlow,
         sport: String = "", fullList: Bool = false, listKind: SportListRoute.Kind? = nil, listGroup: String? = nil) {
        self.app = app
        self.browse = browse
        self.source = source
        self.front = front
        self.label = label
        self.flow = flow
        self.sport = sport
        self.fullList = fullList
        self.listKind = listKind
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
        #if true
        // Round 50: the sport skeleton on every screen (SportFixtureSkeleton; phase 3: the iPad and iPhone too).
        SportFixtureSkeleton(app: app, browse: browse, sport: sport, league: leagueName, label: label, state: state,
                             fixture: fixture, nflPage: source == .nfl ? nfl.page : nil, following: following, front: front,
                             hidden: hidesSpoilers, now: now, flow: flow, fullList: fullList, schedule: schedule,
                             retry: retry, selectPeriod: selectPeriod, navigation: navigation, listKind: listKind, listGroup: listGroup,
                             committedPeriod: periods.committed, periodRequest: periods.request)
        #else
        legacyContent(now: now)
        #endif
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

    @ViewBuilder
    private func legacyContent(now: Date) -> some View {
        switch state {
        case .loading:
            SportLeaguePlaceholder(kind: .fixture)
        case .failed(let failure):
            PigErrorState(failure: failure, retry: retry, identifier: "sport.fixture.error", schedule: schedule)
        case .empty, .emptyStale:
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                if state.isStale {
                    PigStaleNotice(since: state.staleSince, retry: retry, identifier: "sport.fixture.stale")
                }
                // B2 (off-season, e.g. the AFL in December): what belongs here, when it returns, See all sports.
                SportOffSeason(browse: browse, label: label, next: front.flatMap { SportPageRules.nextStart(leagueName, in: $0) },
                               now: now, identifier: "sport.fixture.empty")
            }
        case .content, .stale:
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                if case .stale(let since) = state {
                    PigStaleNotice(since: since, retry: retry, identifier: "sport.fixture.stale")
                }
                if let fixture { page(fixture, now: now) }
            }
        }
    }

    /// B2: the iPhone lists the round in one column; the Apple TV and the iPad in two.
    private var gameColumns: Int {
        #if os(iOS)
        sizeClass == .compact ? 1 : SportFixtureMetrics.columns
        #else
        SportFixtureMetrics.columns
        #endif
    }

    private func page(_ fixture: FixtureLeague, now: Date) -> some View {
        SportColumns.layout(narrow: narrow, spacing: SportPageMetrics.gap).callAsFunction {
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                roundHeader(fixture)
                if let shown = FixtureText.round(round, in: fixture) {
                    grid(shown, fixture: fixture, now: now)
                } else {
                    Text("No games in this round.").font(SportPageMetrics.rowDetail).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if !fixture.views.isEmpty || hidesSpoilers {
                standings(fixture).sportSideWidth(SportFixtureMetrics.standingsWidth, narrow: narrow)
            }
        }
    }

    // MARK: Rounds

    /// "Matchweek 15  ‹ Matchweek 14": the round shown, then the others to switch to (an earlier one with ‹, a later
    /// one with ›), then the round's note (NFL byes).
    private func roundHeader(_ fixture: FixtureLeague) -> some View {
        let shown = FixtureText.round(round, in: fixture)
        let shownIndex = shown.flatMap { s in fixture.rounds.firstIndex { $0.key == s.key } }
        return ScrollView(.horizontal) {
            HStack(alignment: .center, spacing: PigSpacing.s) {
                if let shown {
                    Text(shown.label).font(SportB2Metrics.moduleTitle).lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("sport.fixture.shown.\(shown.key)")
                }
                ForEach(Array(fixture.rounds.enumerated()), id: \.element.key) { offset, item in
                    if item.key != shown?.key {
                        let earlier = shownIndex.map { offset < $0 } ?? true
                        Button { round = item.key } label: {
                            Text(earlier ? "‹ \(item.label)" : "\(item.label) ›").font(SportB2Metrics.moduleNote)
                                .foregroundStyle(.secondary).lineLimit(1)
                                .padding(.horizontal, PigSpacing.s)
                        }
                        .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.compact, lift: .control))
                        .accessibilityLabel(item.label)
                        .accessibilityIdentifier("sport.fixture.round.\(item.key)")
                    }
                }
                if let note = shown?.note {
                    Text(note).font(SportB2Metrics.moduleNote).foregroundStyle(.secondary).lineLimit(1).padding(.leading, PigSpacing.s)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .tvFocusSection()
    }

    /// The round's games as rows, in `gameColumns` cards side by side.
    private func grid(_ round: FixtureLeague.Round, fixture: FixtureLeague, now: Date) -> some View {
        let columns = SportPageLayout.split(round.games, columns: gameColumns)
        return HStack(alignment: .top, spacing: SportB2Metrics.rowGap) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, games in
                SportRowsCard {
                    ForEach(Array(games.enumerated()), id: \.element.id) { offset, game in
                        if offset > 0 { Divider().overlay(Color.pigBorder) }
                        gameRow(game, fixture: fixture, now: now)
                    }
                }
            }
        }
        .tvFocusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.fixture.grid.\(round.key)")
    }

    private func gameRow(_ game: FixtureLeague.Game, fixture: FixtureLeague, now: Date) -> some View {
        let card = FixtureText.card(for: game, league: fixture.league, in: front)
        let event = FixtureText.event(game, league: fixture.league)
        let sides = (fixture.awayFirst ? [game.away, game.home] : [game.home, game.away]).map { side in
            SportRowSide(name: side.name, logo: side.logo, score: side.score, followed: side.followed, record: side.record,
                         disc: side.logo == nil ? (text: side.abbr, color: side.color) : nil)
        }
        let channel = card?.channels.first?.name ?? game.channels.first?.name
        return Button {
            SportCardActions.select(card: card, event: event, app: app, presenter: presenter, cardID: game.card,
                                    finished: game.status == "done")
        } label: {
            SportGameRowLabel(sides: sides, league: fixture.league,
                              status: SportFixtureRowText.status(game, now: now, channel: channel), client: browse.client)
        }
        .sportRowButton()
        .contextMenu {
            // #345: the cards' hold menu: its C-R card's, with the fixture's own event when the card has no channel yet
            // (review: the Record section stays, as before #345), else its own event's while it is not over.
            // #347 (Codex review of 320): a finished game has no hold menu, whatever a stale front card says (its
            // channels may now show the result).
            if game.status == "done" { EmptyView() }
            else if let card { SportCardMenu(flow: flow, game: card, event: event) }
            else { SportCardMenu(flow: flow, game: nil, event: event, card: game.card) }
        }
        .accessibilityIdentifier("sport.fixture.game.\(game.id)")
    }

    // MARK: Standings

    @ViewBuilder
    private func standings(_ fixture: FixtureLeague) -> some View {
        let shown = FixtureText.view(view, in: fixture)
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            if fixture.views.count > 1 {
                HStack(spacing: PigSpacing.s) {
                    SportModuleTitle(title: "Standings")
                    Spacer(minLength: PigSpacing.s)
                    ForEach(fixture.views, id: \.name) { item in
                        Button { view = item.name } label: { Text(item.name).font(SportPageMetrics.rowDetail).lineLimit(1) }
                            .buttonStyle(GuideFilterStyle(selected: shown?.name == item.name))
                            .accessibilityIdentifier("sport.fixture.standings.\(item.name)")
                    }
                }
            }
            if hidesSpoilers {
                SportListCard(title: "Standings hidden", identifier: "sport.fixture.standings.hidden") {
                    SportHiddenNote(title: "Scores hidden", minHeight: 160)
                }
            } else if let shown {
                let groups = FixtureText.groups(shown)
                let group = groups.first { $0.name == tableGroup } ?? groups[0]
                if groups.count > 1 {
                    HStack(spacing: PigSpacing.s) {
                        ForEach(groups, id: \.name) { item in
                            Button { tableGroup = item.name } label: { Text(item.name).font(SportPageMetrics.rowDetail).lineLimit(1) }
                                .buttonStyle(GuideFilterStyle(selected: group.name == item.name))
                                .accessibilityIdentifier("sport.fixture.group.\(item.name)")
                        }
                    }
                }
                ForEach(Array(group.tables.enumerated()), id: \.offset) { _, table in
                    SportTableCard(title: table.title ?? "\(label) table", identifier: "sport.fixture.table.\(table.title ?? "all")") {
                        tableRows(table)
                    }
                }
            }
        }
        .tvFocusSection()
    }

    /// B2: the column heads, then the top ten (and a followed team further down), 48 pt rows on the television.
    private func tableRows(_ table: FixtureLeague.Table) -> some View {
        let spacing = narrow ? PigSpacing.xs : SportFixtureMetrics.table.spacing
        let rankWidth = narrow ? SportFixtureMetrics.touchTable.rankWidth : SportFixtureMetrics.table.rankWidth
        let valueWidth = narrow ? SportFixtureMetrics.touchTable.valueWidth : SportFixtureMetrics.table.valueWidth
        let badge = narrow ? SportFixtureMetrics.touchTable.badge : SportFixtureMetrics.table.badge
        return VStack(spacing: 0) {
            HStack(spacing: spacing) {
                Text("#").frame(minWidth: rankWidth, alignment: .trailing)
                Text("Team").padding(.leading, PigSpacing.xs)
                Spacer(minLength: PigSpacing.xs)
                ForEach(Array(table.columns.enumerated()), id: \.offset) { _, column in
                    Text(column).lineLimit(1).fixedSize().frame(minWidth: valueWidth, alignment: .trailing)
                }
            }
            .font(SportB2Metrics.tableHead).foregroundStyle(.secondary)
            .padding(.horizontal, PigSpacing.s)
            .frame(minHeight: SportB2Metrics.tableRow)
            .accessibilityHidden(true)
            ForEach(Array(SportPageLayout.topRows(table.rows).enumerated()), id: \.offset) { _, line in
                let row = line.row
                HStack(spacing: spacing) {
                    Text(String(line.place)).font(SportPageMetrics.rowPos).foregroundStyle(.secondary).pigFigures()
                        .frame(minWidth: rankWidth, alignment: .trailing)
                    SportBadge(name: row.name, logo: row.logo, league: leagueName, client: browse.client, size: badge)
                        .fixedSize()
                    Text(row.name).font(SportPageMetrics.rowName).lineLimit(1).pigMinimumScale(0.8, size: PigType.secondary).layoutPriority(1)
                    SportFollowStar(followed: row.followed)
                    Spacer(minLength: PigSpacing.xs)
                    ForEach(Array(row.values.enumerated()), id: \.offset) { index, value in
                        // #211: a value is drawn whole ("4-2-1", "137.2"); the team's name gives way. The last (points) bold.
                        Text(value ?? "–").font(index == row.values.count - 1 ? SportPageMetrics.rowPos : SportPageMetrics.rowDetail)
                            .pigFigures().lineLimit(1).fixedSize()
                            .frame(minWidth: valueWidth, alignment: .trailing)
                    }
                }
                .frame(minHeight: SportB2Metrics.tableRow)
                .sportFollowedRow(row.followed)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// B2: a fixture game's short status. Pure (tests `SportFixtureTests`).
nonisolated enum SportFixtureRowText {
    /// Live: its clock ("62′", "Q3 4:12") with the situation or channel under it; over: "FT"/"Final"; postponed or
    /// cancelled: the word and its day; before: its time ("11:30 pm", "Wed 6:30 am") with the channel under it.
    static func status(_ game: FixtureLeague.Game, now: Date, channel: String?, calendar: Calendar = .current) -> SportRowStatus {
        if game.ongoing { return SportRowStatus(text: game.detail ?? "Live", live: true, detail: game.situation ?? channel) }
        if game.status == "done" { return SportRowStatus(text: game.detail ?? "Final", dim: true) }
        if game.status != "scheduled", let detail = game.detail {
            return SportRowStatus(text: detail, dim: true, detail: CricketPageText.dayDate(game.start, calendar: calendar))
        }
        return SportRowStatus(text: SportFrontText.when(SportFrontText.date(game.start), now: now, calendar: calendar),
                              detail: channel ?? "Not in guide yet")
    }
}
