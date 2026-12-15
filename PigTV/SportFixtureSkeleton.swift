            // 1.12.0 (item 7, T9): the same on the TV (a split table's head row is enough).
            let heading = shape.showsTableHeading(groups: tables.count, hasNote: note(choice) != nil, plain: choice == .shown(note: nil))
import SwiftUI

// Round 50 (9 Dec 2026, boards R50TvFootball, R52bTvNFL, R52bTvNFLAll): a fixture league (any C-T league, the NFL) in the
// sport skeleton. The strip: the rounds or weeks (the server's `periods`, else the answer's own rounds), the selected
// one tinted. The main area: the round's games as 116 pt rows in two columns of five; past ten, nine of them (followed,
// live, next, latest; kick-off order) and "All 16 games ›", which opens the full-list screen (6 + 6 + 4 across the
// main and side columns). The side: the league's table, or the NFL's conference by playoff seed with the other
// conference one row away. States in the same skeleton (§3): loading blocks, the pig in the retry ring, off-season,
// scores missing. Rules: SportFixtureSkeletonRules (tests `SportSkeletonTests`).

/// The full-list screen a "All N ›" row opens (rule 51).
nonisolated struct SportListRoute: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable { case games, players, drivers, grid, matches, bouts, table }
    let league: String
    let kind: Kind
    /// M9, M10: the table's group (a league's group, the NFL's conference) the list was opened from; M6: a tennis
    /// round's key.
    var group: String? = nil
    /// M6: the event the list was opened from (tennis).
    var event: String? = nil
}

/// The fixture skeleton's choices. Pure.
nonisolated enum SportFixtureSkeletonRules {
    static func phase(_ game: FixtureLeague.Game) -> SportSkeletonText.Phase {
        if game.ongoing { return .live }
        return ["done", "postponed", "cancelled"].contains(game.status) ? .finished : .upcoming
    }

    /// The strip: the server's periods (the chosen one selected), else the answer's rounds.
    static func periods(_ fixture: FixtureLeague, chosen: String?) -> [SportPeriod] {
        if let server = fixture.skeleton.periods, !server.isEmpty {
            guard let chosen, server.contains(where: { $0.key == chosen }) else { return Array(server.prefix(SportSkeletonMetrics.chips)) }
            return Array(server.prefix(SportSkeletonMetrics.chips)).map { var p = $0; p.selected = p.key == chosen; return p }
        }
        let sources = fixture.rounds.map { round in
            SportSkeletonText.PeriodSource(key: round.key, label: round.label, phases: round.games.map(phase),
                                           starts: round.games.map(\.start), current: round.current, recs: round.games.map(\.rec))
        }
        return SportSkeletonText.periods(from: sources, selected: chosen)
    }

    /// Round 2 M1: what the main area shows for the selected period. The selection is the committed answer's period
    /// (never a chip still being asked for). A selected period the answer has no round for (not yet asked, or left out
    /// by an upstream timeout) is loading while a request is in flight, else a retry; never another round's games under
    /// its chip. "No games in this round" is only a round the answer sent empty (`games` with none).
    enum RoundView: Equatable, Sendable { case games(FixtureLeague.Round), loading, retry }

    static func roundView(_ fixture: FixtureLeague, periods: [SportPeriod], inFlight: Bool) -> RoundView {
        let missing: RoundView = inFlight ? .loading : .retry
        if let selected = SportSkeletonText.selected(periods) {
            return fixture.rounds.first { $0.key == selected.key || $0.label == selected.label }.map(RoundView.games) ?? missing
        }
        return FixtureText.round(nil, in: fixture).map(RoundView.games) ?? missing
    }

    /// Round 2 M1 (validation): off-season or the page. An answer that selects a server period it has no round for
    /// (zero rounds, or the selected one left out by an upstream timeout) is the page with the round's loading or
    /// Try again, never off-season; a round sent with no games is the page's "No games in this round"; an empty answer
    /// with nothing selected, or one marked off-season with every round empty, is off-season.
    enum Main: Equatable, Sendable { case offSeason, page }

    static func main(_ fixture: FixtureLeague, committed: String?, empty: Bool) -> Main {
        if fixture.skeleton.periods?.isEmpty == false {
            let shown = periods(fixture, chosen: chosen(fixture, committed: committed, local: nil))
            // The answer's (or the committed) selection only: not the strip's fallback to its first period.
            if let selected = shown.first(where: \.selected),
               !fixture.rounds.contains(where: { $0.key == selected.key || $0.label == selected.label }) { return .page }
        }
        if empty { return .offSeason }
        return fixture.skeleton.offSeason != nil && fixture.rounds.allSatisfy({ $0.games.isEmpty }) ? .offSeason : .page
    }

    /// Round 2 M1: the strip's chosen period: with the server's periods, the one the shown answer was asked for
    /// (committed with it); without them, the answer's own round chosen on the device.
    static func chosen(_ fixture: FixtureLeague, committed: String?, local: String?) -> String? {
        fixture.skeleton.periods?.isEmpty == false ? committed : local
    }

    /// The round shown: the selected period's (by key, else by name), else the answer's current one.
    static func round(_ fixture: FixtureLeague, periods: [SportPeriod]) -> FixtureLeague.Round? {
        if let selected = SportSkeletonText.selected(periods) {
            if let round = fixture.rounds.first(where: { $0.key == selected.key || $0.label == selected.label }) { return round }
        }
        return FixtureText.round(nil, in: fixture)
    }

    /// The selected round's counts: the server's when it sent them for this period, else from its games.
    static func counts(_ fixture: FixtureLeague, round: FixtureLeague.Round, periods: [SportPeriod]) -> SportCounts {
        if let counts = fixture.skeleton.counts, periods.first(where: \.selected)?.key == round.key || fixture.rounds.count == 1 {
            return counts
        }
        return SportSkeletonText.counts(round.games.map(phase))
    }

    /// Nine and "All N" (rule 47) for a round's games in `slots`.
    static func trim(_ games: [FixtureLeague.Game], slots: Int) -> SportSkeletonText.Trimmed<FixtureLeague.Game> {
        SportSkeletonText.pick(games, slots: slots) { SportSkeletonText.PickKey(start: $0.start, followed: $0.followed, phase: phase($0)) }
    }

    /// "after week 14": the last round whose games are all over (standings freeze there, rule 12), when it is not the
    /// one shown.

    /// A C-T league's table as the side draws it: played, difference and points (or the last three), every row.
    /// M1: one decision for every table the page draws (the side, the full table, the off-season's last season): the
    /// account's hiding and the server's spoiler hide it, a frozen table shows with its label, no scores feed says so.
    enum SideTable: Equatable, Sendable { case hidden, missing, shown(note: String?) }

    static func sideTable(_ skeleton: SportSkeletonFields, accountHidden: Bool, scoresMissing: Bool, note: String?,
                          now: Date = Date()) -> SideTable {
        switch skeleton.tableState(accountHidden: accountHidden, now: now) {
        case .hidden: return .hidden
        case .frozen(let label): return scoresMissing ? .missing : .shown(note: label)
        case .shown: return scoresMissing ? .missing : .shown(note: note)
        }
    }

    /// M10: the table shown: the chosen group's, else the followed team's, else the first.
    static func group(_ tables: [FixtureLeague.Table], chosen: String?) -> FixtureLeague.Table? {
        tables.first { $0.title != nil && $0.title == chosen } ?? tables.first { $0.rows.contains(where: \.followed) } ?? tables.first
    }

    /// M10: every row (a 24-team table keeps its 24).
    static func table(_ table: FixtureLeague.Table, limit: Int? = nil) -> (columns: [String], rows: [SportTableLine]) {
        let limit = limit ?? table.rows.count
        let picked = SportSkeletonText.tableColumns(table.columns, labels: table.columns)
        let rows = SportPageLayout.topRows(table.rows, limit: limit).map { line in
            SportTableLine(id: line.row.id, place: String(line.place), name: line.row.name, logo: line.row.logo,
                           disc: line.row.abbr,
                           values: picked.map { index in
                               let value = index < line.row.values.count ? line.row.values[index] : nil
                               return (SportSkeletonText.isDifference(key: table.columns[index], label: table.columns[index])
                                   ? SportSkeletonText.difference(value ?? nil) : SportSkeletonText.signed(value ?? nil)) ?? "–"
                           },
                           followed: line.row.followed)
        }
        return (picked.map { table.columns[$0] }, rows)
    }

    /// The NFL's conferences by playoff seed (the server's, else from the divisions: by seed, then by win percentage).
    struct Conference: Equatable, Sendable {
        var name: String
        var rows: [SportTableLine]
    }

    static func conferences(_ page: NFLPage, following: [String]) -> [Conference] {
        func pct(_ wins: Int?, _ losses: Int?, _ ties: Int?) -> Double? {
            let w = Double(wins ?? 0), l = Double(losses ?? 0), t = Double(ties ?? 0)
            return w + l + t > 0 ? (w + t / 2) / (w + l + t) : nil
        }
        func pctText(_ value: Double?) -> String {
            guard let value else { return "–" }
            let text = String(format: "%.3f", value)
            return text.hasPrefix("0") ? String(text.dropFirst()) : text
        }
        func followed(_ abbr: String, flag: Bool?) -> Bool {
            if flag == true { return true }
            let team = page.teams[abbr]
            return FixtureText.follows(following, name: team?.name, full: team?.full, abbr: abbr)
        }
        func line(_ index: Int, abbr: String, name: String?, wins: Int?, losses: Int?, ties: Int?, pct value: Double?, flag: Bool?) -> SportTableLine {
            let team = page.teams[abbr]
            return SportTableLine(id: abbr, place: String(index + 1), name: name ?? team?.name ?? abbr, logo: FixtureText.cached(team?.logo),
                                  disc: abbr, color: NFLPageText.discColor(abbr, in: page),
                                  values: [wins.map(String.init) ?? "–", losses.map(String.init) ?? "–", pctText(value ?? pct(wins, losses, ties))],
                                  followed: followed(abbr, flag: flag))
        }
        if !page.conferences.isEmpty {
            return page.conferences.map { conference in
                Conference(name: conference.name, rows: conference.teams.enumerated().map { index, team in
                    line(index, abbr: team.abbr, name: team.name, wins: team.wins, losses: team.losses, ties: team.ties,
                         pct: team.pct, flag: team.followed)
                })
            }
        }
        let names = page.standings.compactMap(\.conference).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return names.map { name in
            let teams = page.standings.filter { $0.conference == name }.flatMap(\.teams).sorted { a, b in
                switch (a.seed, b.seed) {
                case let (x?, y?): return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                default: return (pct(a.wins, a.losses, a.ties) ?? 0) > (pct(b.wins, b.losses, b.ties) ?? 0)
                }
            }
            return Conference(name: name, rows: teams.enumerated().map { index, team in
                line(index, abbr: team.abbr, name: nil, wins: team.wins, losses: team.losses, ties: team.ties, pct: nil, flag: nil)
            })
        }
    }

    /// The conference shown first: the chosen one, else the server's focus, else the followed team's, else NFC.
    static func conference(_ all: [Conference], chosen: String?, focus: String?) -> Conference? {
        if let chosen, let hit = all.first(where: { $0.name == chosen }) { return hit }
        if let focus, let hit = all.first(where: { $0.name == focus }) { return hit }
        if let hit = all.first(where: { $0.rows.contains(where: \.followed) }) { return hit }
        return all.first { $0.name == "NFC" } ?? all.first
    }

    /// "Season starts Thu 12 Mar" (off-season, §3), else nil.
    static func seasonStarts(_ ms: Double?, calendar: Calendar = .current) -> String? {
        guard let ms else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return "Season starts " + formatter.string(from: Date(timeIntervalSince1970: ms / 1000)).replacingOccurrences(of: ",", with: "")
    }

    static let scoresMissing = "No scores right now. Games still play and record."
    static let tableHidden = "Hidden until you’ve watched"
}

/// The fixture league in the skeleton (tvOS today; iPad and iPhone in phase 3).
struct SportFixtureSkeleton: View {
    let app: AppModel
    let browse: BrowseModel
    let sport: String
    /// "NFL", or the C-T league.
    let league: String
    let label: String
    let state: PageState
    let fixture: FixtureLeague?
    let nflPage: NFLPage?
    let following: [String]
    let front: SportFront?
    let hidden: Bool
    let now: Date
    let flow: SportRecordFlow
    let fullList: Bool
    let schedule: RefreshSchedule?
    let retry: () async -> Void
    /// The strip's chosen period: on the server (its periods), or among the answer's rounds.
    let selectPeriod: (SportPeriod, Bool) -> Void
    @ObservedObject var navigation: SportNavigation
    @Environment(\.sportPresenter) private var presenter
    /// Round 50 phase 3: the full list asked for (games, or the iPhone's whole table).
    var listKind: SportListRoute.Kind? = nil
    @FocusState private var focus: SportFocusKey?
    @State private var opened = false
    @State private var conference: String?
    /// M10: the league table's chosen group.
    @State private var group: String?
    /// M9, M10: the group (or conference) the full table was opened on.
    var listGroup: String? = nil
    /// Round 2 M1: the period of the answer shown (committed with it), and the last request's own state.
    var committedPeriod: String? = nil
    var periodRequest = SportPeriodRequest()
    /// Another period is being asked for (in flight now, not failed).
    private var asking: Bool { periodRequest.inFlight && periodRequest.key != committedPeriod }
    @Environment(\.sportShape) private var shape
    /// 1.8.0 C: the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var padPage
    /// 1.8.0 C8: the round's full list as a card (iPad), and the game pressed in it (acted on once the card has gone).
    @State private var padList = false
    @State private var padPending: FixtureLeague.Game?

    private var scoresMissing: Bool { front?.scoresUnavailable == true }

    var body: some View {
        Group {
            switch state {
            case .loading:
                SportSkeletonPlaceholder()
            case .failed(let failure):
                PigErrorState(failure: failure, retry: retry, identifier: "sport.fixture.error", schedule: schedule)
                    .frame(maxWidth: .infinity)
            case .empty, .emptyStale:
                VStack(alignment: .leading, spacing: 0) {
                    // Round 2 M6 (validation): a failed refresh after an empty answer has its age and Try again too.
                    if case .emptyStale(let since) = state {
                        PigStaleNotice(since: since, retry: retry, identifier: "sport.fixture.stale")
                            .padding(.bottom, PigSpacing.s)
                    }
                    if let fixture, SportFixtureSkeletonRules.main(fixture, committed: committedPeriod, empty: true) == .page {
                        page(fixture)
                    } else {
                        offSeason(fixture)
                    }
                }
            case .content, .stale:
                VStack(alignment: .leading, spacing: 0) {
                    // Round 2 M6: a failed refresh keeps the page with its age and Try again (never silently stale).
                    if case .stale(let since) = state {
                        PigStaleNotice(since: since, retry: retry, identifier: "sport.fixture.stale")
                            .padding(.bottom, PigSpacing.s)
                    }
                    if let fixture {
                        if SportFixtureSkeletonRules.main(fixture, committed: committedPeriod, empty: false) == .offSeason {
                            offSeason(fixture)
                        } else if fullList && listKind == .table {
                            fullTable(fixture)
                        } else if fullList {
                            list(fixture)
                        } else {
                            page(fixture)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: The page

    private func page(_ fixture: FixtureLeague) -> some View {
        let periods = SportFixtureSkeletonRules.periods(fixture, chosen: SportFixtureSkeletonRules.chosen(
            fixture, committed: committedPeriod, local: navigation.periods[league]))
        let server = fixture.skeleton.periods?.isEmpty == false
        let shown = SportFixtureSkeletonRules.roundView(fixture, periods: periods, inFlight: server && periodRequest.inFlight)
        let round: FixtureLeague.Round? = { if case .games(let round) = shown { return round }; return nil }()
        let selected = periods.first(where: \.selected)?.key ?? round?.key
        // 1.8.0 C3, C8: on the iPad ten games fill the ten slots and "All N games ›" is a link below them (never a slot).
        let trimmed = padPage == nil ? SportFixtureSkeletonRules.trim(round?.games ?? [], slots: shape.slots)
            : SportPadPageLayout.trim(round?.games ?? [], slots: shape.slots) {
                SportSkeletonText.PickKey(start: $0.start, followed: $0.followed, phase: SportFixtureSkeletonRules.phase($0))
            }
        let link = padPage != nil && trimmed.trimmed
        let rows: [Row] = trimmed.shown.map { .game($0) } + (trimmed.trimmed && padPage == nil ? [.more(trimmed.total)] : [])
        let columns = SportSkeletonText.columns(rows, per: shape.rowsPerColumn)
        return SportSkeletonLayout {
            SportStrip(title: stripTitle, detail: stripDetail(round), periods: periods, selected: selected, now: now,
                       focus: $focus) { period in
                navigation.periods[league] = period.key
                selectPeriod(period, fixture.skeleton.periods?.isEmpty == false)
            }
            // 1.8.0 C3: the iPad's games sit 8 below the strip with no heading (the strip names the round).
            if padPage == nil {
                SportHeadingLine(title: round?.label ?? label, identifier: "sport.fixture.heading")
                    .padding(.top, SportSkeletonMetrics.gapAbove)
            }
            Group {
                if shown == .loading {
                    SportSkeletonNote(text: "Loading…", identifier: "sport.fixture.round.loading")
                } else if shown == .retry {
                    HStack(spacing: PigSpacing.m) {
                        SportSkeletonNote(text: "This round didn’t load.", identifier: "sport.fixture.round.failed")
                        Button("Try again") { Task { await retry() } }
                            .buttonStyle(PigPrimaryButtonStyle())
                            .accessibilityIdentifier("sport.fixture.round.retry")
                    }
                } else if let round, !round.games.isEmpty {
                    if let padPage {
                        padGrid(columns, pad: padPage, link: link ? trimmed.total : nil, fixture: fixture)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("sport.fixture.grid.\(round.key)")
                    } else {
                        SportTwoColumns {
                            column(columns.first ?? [], fixture: fixture)
                        } right: {
                            column(columns.count > 1 ? columns[1] : [], fixture: fixture)
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("sport.fixture.grid.\(round.key)")
                    }
                } else {
                    SportSkeletonNote(text: "No games in this round.")
                }
            }
            .padding(.top, padPage == nil ? SportSkeletonMetrics.headingGap : CGFloat(SportPadPageLayout.gap))
        } side: {
            side(fixture, link: link)
        }
        .task(id: league) { await openFocus(fixture: fixture, games: trimmed.shown, chip: selected) }
        .sportPadListCover(isPresented: $padList, onDismiss: {
            guard let game = padPending else { return }
            padPending = nil
            press(game, fixture: fixture)
        }) {
            #if os(tvOS)
            // 1.12.0 (item 9, Q3 A): the TV's "All N games" opens the round as a card in columns (live first, across).
            SportTVListCard(kicker: label, title: SportSkeletonText.moreLabel(round?.games.count ?? 0, noun: "games"),
                            items: (round?.games ?? []).sorted { $0.start < $1.start },
                            live: { SportFixtureSkeletonRules.phase($0) == .live },
                            upcoming: { SportFixtureSkeletonRules.phase($0) == .upcoming }, start: { $0.start }) { game in
                gameRow(game, fixture: fixture, onPress: { padPending = game; padList = false })
            }
            .environment(\.sportShape, shape)
            #else
            SportPadListCard(title: round?.label ?? label, items: (round?.games ?? []).sorted { $0.start < $1.start },
                             rowHeight: CGFloat(SportPadPageLayout.gameRow), close: { padList = false }) { game in
                gameRow(game, fixture: fixture, onPress: { padPending = game; padList = false })
            }
            .environment(\.sportPadPage, padPage)
            .environment(\.sportShape, shape)
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
            // Codex round 2: playback started elsewhere (Watch when it starts) drops a row press still waiting on the card.
            padPending = nil
        }
    }

    /// 1.8.0 C3: the iPad's games, two columns of five 72 pt tiles with 8 between them, the five rows' height whatever
    /// the round holds (C6: the rest stays empty); C8: "All N games ›" right-aligned 8 below them.
    private func padGrid(_ columns: [[Row]], pad: SportPadPageLayout, link total: Int?, fixture: FixtureLeague) -> some View {
        VStack(alignment: .trailing, spacing: CGFloat(SportPadPageLayout.gap)) {
            HStack(alignment: .top, spacing: CGFloat(SportPadPageLayout.gap)) {
                ForEach(0..<2, id: \.self) { index in
                    VStack(spacing: CGFloat(SportPadPageLayout.gap)) {
                        ForEach(index < columns.count ? columns[index] : []) { row in
                            if case .game(let game) = row {
                                gameRow(game, fixture: fixture)
                                    .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .frame(height: CGFloat(pad.gamesHeight), alignment: .top)
            if let total {
                SportPadAllLink(text: SportSkeletonText.moreLabel(total, noun: "games"), identifier: "sport.fixture.all") {
                    padList = true
                }
            }
        }
    }

    private enum Row: Identifiable {
        case game(FixtureLeague.Game)
        case more(Int)
        var id: String {
            switch self {
            case .game(let game): return game.id
            case .more: return "more"
            }
        }
    }

    private func column(_ rows: [Row], fixture: FixtureLeague) -> some View {
        Group {
            if !rows.isEmpty {
                SportSkeletonCard {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { offset, row in
                        if offset > 0 { SportRowLine() }
                        switch row {
                        case .game(let game): gameRow(game, fixture: fixture)
                        case .more(let total): moreRow(total)
                        }
                    }
                }
            }
        }
    }

    private func moreRow(_ total: Int) -> some View {
        Button {
            // 1.12.0 (item 9, Q3 A): on the TV the row slot stays and opens the full list as a card; over ~45 a page.
            if SportListCardRules.opensOnTV(total) { padList = true; return }
            navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .games)))
        } label: {
            SportMoreRowLabel(text: SportSkeletonText.moreLabel(total, noun: "games"))
        }
        .sportRowButton()
        .focused($focus, equals: .more(league))
        .accessibilityIdentifier("sport.fixture.all")
    }

    /// A game's press: its card's Watch or Record, its event, or its recording once over.
    private func press(_ game: FixtureLeague.Game, fixture: FixtureLeague) {
        SportCardActions.select(card: FixtureText.card(for: game, league: fixture.league, in: front),
                                event: FixtureText.event(game, league: fixture.league), app: app, presenter: presenter,
                                cardID: game.card, finished: game.status == "done")
    }

    /// `onPress`: 1.8.0 C8, a row in the full list's card (closes the card first; `press` runs once it has gone).
    private func gameRow(_ game: FixtureLeague.Game, fixture: FixtureLeague, onPress: (() -> Void)? = nil) -> some View {
        let card = FixtureText.card(for: game, league: fixture.league, in: front)
        let event = FixtureText.event(game, league: fixture.league)
        // M3: the row's own visibility (the account, the spoiler's reason, the game's recording, the scores feed).
        let rowHidden = SportSkeletonRowText.hidden(game, accountHidden: hidden, spoiler: fixture.skeleton.spoiler)
        let scores = SportSkeletonRowText.scores(game, hidden: rowHidden, missing: scoresMissing)
        let loser = SportSkeletonRowText.loser(game, hidden: rowHidden || scoresMissing)
        let ordered = fixture.awayFirst ? [(game.away, scores.1, 1), (game.home, scores.0, 0)]
            : [(game.home, scores.0, 0), (game.away, scores.1, 1)]
        let sides = ordered.map { side, score, index in
            SportSkeletonSide(name: side.name, logo: side.logo, disc: (text: side.abbr, color: side.color),
                              score: score, followed: side.followed, dimmed: loser == index)
        }
        let channel = card?.channels.first?.name ?? game.channels.first?.name
        return Button {
            if let onPress { onPress(); return }
            SportCardActions.select(card: card, event: event, app: app, presenter: presenter, cardID: game.card,
                                    finished: game.status == "done")
        } label: {
            SportSkeletonRowLabel(sides: sides, league: fixture.league,
                                  status: SportSkeletonRowText.status(game, now: now, channel: channel, hidden: rowHidden, missing: scoresMissing),
                                  rec: game.rec, client: browse.client)
                .accessibilityLabel(SportSkeletonRowText.spoken(game, awayFirst: fixture.awayFirst, hidden: rowHidden,
                                                                missing: scoresMissing, now: now, channel: channel))
        }
        .sportRowButton()
        .contextMenu {
            if game.status == "done" { EmptyView() }
            else if let card { SportCardMenu(flow: flow, game: card, event: event) }
            else { SportCardMenu(flow: flow, game: nil, event: event, card: game.card) }
        }
        // 1.12.0 (item 9): a row in the list's card has its own key, so the page's row under the card never claims it.
        .focused($focus, equals: onPress == nil ? .row(game.id) : .row(SportListCardRules.cardKey(game.id)))
        .accessibilityIdentifier("sport.fixture.game.\(game.id)")
    }

    private var stripTitle: String {
        league == "NFL" ? (nflPage?.seasonLabel.map { $0.components(separatedBy: " ").dropLast().joined(separator: " ") } ?? label) : label
    }

    private func stripDetail(_ round: FixtureLeague.Round?) -> String? {
        let season: String?
        if league == "NFL" { season = nflPage?.seasonLabel?.components(separatedBy: " ").last }
        else { season = browse.leaguePages.pages[league]?.seasonLabel }
        return [season, round?.label.lowercased()].compactMap { $0 }.joined(separator: " · ")
    }

    /// N4 (replaces rule 11): the live row, else the followed team's next game, else the first row; never a chip. Once
    /// per opening.
    private func openFocus(fixture: FixtureLeague, games: [FixtureLeague.Game], chip: String?) async {
        guard !opened else { return }
        try? await Task.sleep(for: .milliseconds(250))
        opened = true
        let ordered = games.sorted { $0.start < $1.start }
        if let id = SportSkeletonText.arrival(ordered, id: \.id, key: {
            SportSkeletonText.PickKey(start: $0.start, followed: $0.followed, phase: SportFixtureSkeletonRules.phase($0))
        }) { focus = .row(id) }
    }

    // MARK: The side column

    @ViewBuilder
    private func side(_ fixture: FixtureLeague, link: Bool = false) -> some View {
        if league == "NFL", let nflPage {
            nflSide(nflPage, link: link)
        } else {
            let tables = FixtureText.view(nil, in: fixture).map(FixtureText.tables) ?? []
            let table = SportFixtureSkeletonRules.group(tables, chosen: group)
            let choice = SportFixtureSkeletonRules.sideTable(fixture.skeleton, accountHidden: hidden, scoresMissing: scoresMissing,
                                                             note: nil, now: now)
            // 1.8.0 C4, C5: the iPad's (and now the TV's) one table has no "Table" heading (its head row is enough); a group's name, a frozen
            // table's label and a hidden table's words keep theirs.
            // 1.12.0 (item 7, T9): the TV's split table too: no Table heading, the head row is enough.
            let heading = shape.showsTableHeading(groups: tables.count, hasNote: note(choice) != nil, plain: choice == .shown(note: nil))
            if heading {
                SportHeadingLine(title: tables.count > 1 ? table?.title ?? "Table" : "Table", note: note(choice),
                                 identifier: "sport.fixture.table.heading")
            }
            Group {
                if choice == .hidden {
                    SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.fixture.standings.hidden")
                } else if choice == .missing {
                    SportSkeletonNote(text: SportFixtureSkeletonRules.scoresMissing, identifier: "sport.fixture.scoresMissing")
                } else if let table {
                    let drawn = SportFixtureSkeletonRules.table(table)
                    let shown = shape.splitsSide ? drawn.rows : Array(drawn.rows.prefix(shape.tableRows))
                    VStack(spacing: 0) {
                        if tables.count > 1 {
                            // M10: the next group one row away; round 2 M5: above the table, so a long one never strands it.
                            let next = tables[((tables.firstIndex(of: table) ?? 0) + 1) % tables.count]
                            Button { group = next.title } label: {
                                SportMoreRowLabel(text: next.title ?? "Table", height: SportSkeletonMetrics.listRow)
                            }
                            .sportRowButton()
                            .focused($focus, equals: .side("group"))
                            .accessibilityIdentifier("sport.fixture.group.\(next.title ?? "table")")
                            .padding(.bottom, PigSpacing.xs)
                        }
                        if let padPage {
                            // 1.8.0 C4 (landscape: to the games' foot, every row), C5 (portrait: two columns of ten), C7
                            // (more columns before it would scroll): fitted, never scrolling.
                            let fit = padPage.table(rows: shown.count,
                                                    above: SportPadPageLayout.above(heading: heading, button: tables.count > 1),
                                                    link: link)
                            SportSideTable(columns: drawn.columns, rows: shown, league: fixture.league, client: browse.client,
                                           pad: fit)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("sport.fixture.table.\(table.title ?? "all")")
                        } else {
                            SportBounded(identifier: "sport.table.scroll") { scrolling in
                                SportSideTable(columns: drawn.columns, rows: shown, league: fixture.league, client: browse.client,
                                               focusableRows: scrolling)
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("sport.fixture.table.\(table.title ?? "all")")
                            }
                        }
                        if shown.count < drawn.rows.count {
                            // The iPhone: the top ten, then "All 20 teams ›" (R50PhoneFootball).
                            Button {
                                navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .table,
                                                                                                     group: table.title)))
                            } label: {
                                SportMoreRowLabel(text: SportSkeletonText.moreLabel(drawn.rows.count, noun: "teams"),
                                                  height: SportSkeletonMetrics.listRow)
                            }
                            .sportRowButton()
                            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                            .padding(.top, PigSpacing.xs)
                            .accessibilityIdentifier("sport.fixture.table.all")
                        }
                    }
                }
            }
            .padding(.top, heading ? SportSkeletonMetrics.stripGap : 0)
        }
    }

    @ViewBuilder
    private func nflSide(_ page: NFLPage, link: Bool = false) -> some View {
        let all = SportFixtureSkeletonRules.conferences(page, following: following)
        let shown = SportFixtureSkeletonRules.conference(all, chosen: conference, focus: page.focus)
        let other = all.first { $0.name != shown?.name }
        let choice = nflChoice(page)
        SportHeadingLine(title: shown?.name ?? "Standings", note: note(choice), identifier: "sport.fixture.table.heading")
        Group {
            if choice == .hidden {
                SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.fixture.standings.hidden")
            } else if choice == .missing {
                SportSkeletonNote(text: SportFixtureSkeletonRules.scoresMissing, identifier: "sport.fixture.scoresMissing")
            } else if let shown {
                let rows = Array(shown.rows.prefix(shape.splitsSide ? 16 : min(16, shape.tableRows)))
                VStack(spacing: 0) {
                    if let other {
                        // Round 2 M5: the other conference above the table, always reachable.
                        Button { conference = other.name } label: {
                            SportMoreRowLabel(text: other.name, height: SportSkeletonMetrics.listRow)
                        }
                        .sportRowButton()
                        .focused($focus, equals: .side("conference"))
                        .accessibilityIdentifier("sport.fixture.group.\(other.name)")
                        .padding(.bottom, PigSpacing.xs)
                    }
                    if let padPage {
                        // 1.8.0 C4, C5, C7 (#387: Pct no longer cut): the conference fitted under its heading and the
                        // other conference's button, never scrolling; Pct as wide as "1.000".
                        let fit = padPage.table(rows: rows.count,
                                                above: SportPadPageLayout.above(heading: true, button: other != nil), link: link)
                        SportSideTable(columns: ["W", "L", "Pct"], rows: rows, league: "NFL", client: browse.client, pad: fit)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("sport.fixture.conference.\(shown.name)")
                    } else {
                        SportBounded(identifier: "sport.table.scroll") { scrolling in
                            SportSideTable(columns: ["W", "L", "Pct"], rows: rows, league: "NFL", client: browse.client,
                                           valueWidth: SportSkeletonMetrics.valueWidth * 7 / 8, focusableRows: scrolling)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("sport.fixture.conference.\(shown.name)")
                        }
                    }
                    if rows.count < min(16, shown.rows.count) {
                        // The iPhone: the top ten, then "All 16 teams ›" (R52bPhoneNFL).
                        Button {
                            navigation.path.append(SportRoute(sport: sport, list: SportListRoute(league: league, kind: .table,
                                                                                                 group: shown.name)))
                        } label: {
                            SportMoreRowLabel(text: SportSkeletonText.moreLabel(min(16, shown.rows.count), noun: "teams"),
                                              height: SportSkeletonMetrics.listRow)
                        }
                        .sportRowButton()
                        .accessibilityIdentifier("sport.fixture.table.all")
                    }
                }
            }
        }
        .padding(.top, SportSkeletonMetrics.stripGap)
    }

    /// The heading's note: the table's (or a frozen table's label, C-AA, above the table as the web); none when hidden.
    private func note(_ choice: SportFixtureSkeletonRules.SideTable) -> String? {
        if case .shown(let note) = choice { return note }
        return nil
    }

    private func nflChoice(_ page: NFLPage) -> SportFixtureSkeletonRules.SideTable {
        SportFixtureSkeletonRules.sideTable(page.skeleton, accountHidden: hidden, scoresMissing: scoresMissing,
                                            note: nil, now: now)
    }

    // MARK: Off-season (§3)

    @ViewBuilder
    private func offSeason(_ fixture: FixtureLeague?) -> some View {
        let periods = fixture?.skeleton.periods ?? []
        let starts = fixture?.skeleton.offSeason?.startsAt ?? front.flatMap { SportPageRules.nextStart(league, in: $0) }
        SportSkeletonLayout {
            if !periods.isEmpty {
                SportStrip(title: label, detail: fixture?.skeleton.offSeason?.label, periods: periods, selected: nil, now: now,
                           focus: $focus) { period in
                    navigation.periods[league] = period.key
                    selectPeriod(period, true)
                }
                .padding(.bottom, SportSkeletonMetrics.gapAbove)
            }
            SportHeadingLine(title: SportFixtureSkeletonRules.seasonStarts(starts) ?? PageWords.offSeasonTitle(label),
                             identifier: "sport.fixture.empty")
        } side: {
            if let fixture, let table = FixtureText.view(nil, in: fixture)?.tables.first,
               case .shown(let note) = SportFixtureSkeletonRules.sideTable(fixture.skeleton, accountHidden: hidden,
                                                                           scoresMissing: scoresMissing, note: "last season", now: now) {
                let drawn = SportFixtureSkeletonRules.table(table)
                SportHeadingLine(title: "Table", note: note)
                SportBounded(identifier: "sport.table.scroll") { scrolling in
                    SportSideTable(columns: drawn.columns, rows: drawn.rows, league: league, client: browse.client,
                                   focusableRows: scrolling)
                }
                .padding(.top, SportSkeletonMetrics.stripGap)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.league.empty")
    }

    // MARK: The full-list screen (rule 51)

    private func list(_ fixture: FixtureLeague) -> some View {
        let periods = SportFixtureSkeletonRules.periods(fixture, chosen: SportFixtureSkeletonRules.chosen(
            fixture, committed: committedPeriod, local: navigation.periods[league]))
        let round = SportFixtureSkeletonRules.round(fixture, periods: periods)
        let games = (round?.games ?? []).sorted { $0.start < $1.start }
        let columns = shape.fullList(games)
        return VStack(alignment: .leading, spacing: 0) {
            SportHeadingLine(title: round?.label ?? label, identifier: "sport.list.heading")
            // Round 2 M5: past the height it is given, a bounded scroll (its game rows take focus as they are).
            SportBounded(identifier: "sport.list.scroll") { _ in
            Group {
                switch shape {
                case .tv, .padLandscape:
                    // TestFlight 504 (the iPad) and 1.3.1 (the TV, before 551 | 24 | 551 | 64 | 570): three columns of
                    // one width with one gap (the side column's narrower width made the rows' columns disagree).
                    SportThreeColumns(width: shape == .tv ? SportSkeletonMetrics.fullListWidth : nil) {
                        listColumn(columns.first ?? [], fixture: fixture)
                    } second: {
                        listColumn(columns.count > 1 ? columns[1] : [], fixture: fixture)
                    } third: {
                        listColumn(columns.count > 2 ? Array(columns[2...].joined()) : [], fixture: fixture)
                    }
                case .padPortrait:
                    // R52bIPadPNFLAll: 8 + 8, of one width.
                    HStack(alignment: .top, spacing: SportSkeletonMetrics.columnGap) {
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                            listColumn(column, fixture: fixture).frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                case .phone:
                    listColumn(columns.first ?? [], fixture: fixture)
                }
            }
            }
            .padding(.top, SportSkeletonMetrics.stripGap)
            .tvFocusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.\(league)")
        .task(id: league) { await openFocus(fixture: fixture, games: games, chip: nil) }
    }

    /// The iPhone's whole table ("All 20 teams ›"), or the NFL's conference ("All 16 teams ›").
    private func fullTable(_ fixture: FixtureLeague) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if league == "NFL", let nflPage {
                let all = SportFixtureSkeletonRules.conferences(nflPage, following: following)
                let shown = SportFixtureSkeletonRules.conference(all, chosen: listGroup ?? conference, focus: nflPage.focus)
                let choice = nflChoice(nflPage)
                SportHeadingLine(title: shown?.name ?? "Standings", note: note(choice), identifier: "sport.list.heading")
                if let shown, case .shown = choice {
                    SportBounded(identifier: "sport.table.scroll") { scrolling in
                        SportSideTable(columns: ["W", "L", "Pct"], rows: Array(shown.rows.prefix(16)), league: "NFL", client: browse.client,
                                       valueWidth: SportSkeletonMetrics.valueWidth * 7 / 8, focusableRows: scrolling)
                    }
                        .padding(.top, SportSkeletonMetrics.stripGap)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("sport.list.table")
                } else {
                    SportSkeletonNote(text: choice == .missing ? SportFixtureSkeletonRules.scoresMissing : SportFixtureSkeletonRules.tableHidden,
                                      identifier: "sport.list.hidden")
                }
            } else {
            let tables = FixtureText.view(nil, in: fixture).map(FixtureText.tables) ?? []
            let picked = SportFixtureSkeletonRules.group(tables, chosen: listGroup ?? group)
            let choice = SportFixtureSkeletonRules.sideTable(fixture.skeleton, accountHidden: hidden, scoresMissing: scoresMissing,
                                                             note: nil, now: now)
            SportHeadingLine(title: tables.count > 1 ? picked?.title ?? "Table" : "Table", note: note(choice), identifier: "sport.list.heading")
            if let table = picked, case .shown = choice {
                let drawn = SportFixtureSkeletonRules.table(table)
                SportBounded(identifier: "sport.table.scroll") { scrolling in
                    SportSideTable(columns: drawn.columns, rows: drawn.rows, league: fixture.league, client: browse.client,
                                   focusableRows: scrolling)
                }
                    .padding(.top, SportSkeletonMetrics.stripGap)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("sport.list.table")
            } else {
                SportSkeletonNote(text: choice == .missing ? SportFixtureSkeletonRules.scoresMissing : SportFixtureSkeletonRules.tableHidden,
                                  identifier: "sport.list.hidden")
            }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.\(league)")
    }

    private func listColumn(_ games: [FixtureLeague.Game], fixture: FixtureLeague) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !games.isEmpty {
                SportSkeletonCard {
                    ForEach(Array(games.enumerated()), id: \.element.id) { offset, game in
                        if offset > 0 { SportRowLine() }
                        gameRow(game, fixture: fixture)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
