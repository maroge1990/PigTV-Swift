import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore

// 1.15.0 (SPEC-sport-home.md › Upcoming (Mock 6), Sessions panel (Mock 7), Q3 A): the one game row Upcoming and Search
// draw (and, 1.18.0, Scheduled), the Upcoming pop-up and its sessions panel. What a row says is `SportScheduleRules`.
// No buttons on a row: the whole row is the target (press acts by its context, hold opens the game menu).

nonisolated enum SportScheduleRowMetrics {
    #if os(tvOS)
    static let height: CGFloat = 86
    static let dateWidth: CGFloat = 170
    static let timeWidth: CGFloat = 150
    static let stackedWhen: CGFloat = 150
    static let artWidth: CGFloat = 112
    static let competitionWidth: CGFloat = 300
    static let markWidth: CGFloat = 36
    static let badge: CGFloat = 44
    static let logoHeight: CGFloat = 34
    static let title: CGFloat = PigType.cardTitle
    static let text: CGFloat = PigType.body
    static let detail: CGFloat = PigType.caption
    static let mark: CGFloat = 22
    static let padding: CGFloat = 24
    /// The Upcoming card (Mock 6: 1680 x 940 on the 1920 x 1080 screen).
    static let cardWidth: CGFloat = 1680
    static let cardHeight: CGFloat = 900
    #else
    static let height: CGFloat = 60
    static let dateWidth: CGFloat = 92
    static let timeWidth: CGFloat = 76
    static let stackedWhen: CGFloat = 84
    static let artWidth: CGFloat = 64
    static let competitionWidth: CGFloat = 150
    static let markWidth: CGFloat = 22
    static let badge: CGFloat = 28
    static let logoHeight: CGFloat = 20
    static let title: CGFloat = PigPadType.rowTitle
    static let text: CGFloat = PigPadType.table
    static let detail: CGFloat = PigPadType.meta
    static let mark: CGFloat = 14
    static let padding: CGFloat = 14
    #endif
}

/// #451 (1.20.1): the rose mark's own column at a row's right end (22 pt iPad, 36 pt TV), there with or without a mark.
/// Before, the mark sat in `Group { if let mark { … } }.frame(width:)`: a `Group` hands its modifiers to its children, so
/// with no mark there was no frame and no spacing, and a booked row's competition sat a column further left.
struct SportScheduleMarkSlot: View {
    let mark: PigRecordingState?

    var body: some View {
        ZStack {
            Color.clear
            if let mark { PigRecordingMark(state: mark, size: SportScheduleRowMetrics.mark) }
        }
        .frame(width: SportScheduleRowMetrics.markWidth, height: SportScheduleRowMetrics.mark)
    }
}

/// Upcoming's columns (Date, Start, Fixture or event, Competition) or Search's stacked day and time (Q3 board).
package enum SportScheduleRowStyle { case columns, stacked }

/// The shared row: when, badges or logo, title with the S4 star and its sub-line, competition, the rose mark.
package struct SportScheduleRowView: View {
    package let row: SportScheduleRules.Row
    package var style: SportScheduleRowStyle = .columns
    /// Search's sub-line (competition · channel) in place of the row's own.
    package var subtitle: String? = nil
    package let client: APIClient?

    private typealias M = SportScheduleRowMetrics

    package var body: some View {
        HStack(spacing: PigSpacing.m) {
            when
            art.frame(width: M.artWidth, alignment: .leading)
            titleBlock.frame(maxWidth: .infinity, alignment: .leading)
            Text(row.competition).font(.system(size: M.text)).foregroundStyle(Color.pigText.opacity(0.85)).lineLimit(1)
                .frame(width: M.competitionWidth, alignment: .leading)
            SportScheduleMarkSlot(mark: row.mark)
        }
        .padding(.horizontal, M.padding)
        .frame(maxWidth: .infinity, minHeight: M.height, maxHeight: M.height, alignment: .leading)
        .background {
            if row.followed {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).fill(Color.pigSelection)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var when: some View {
        switch style {
        case .columns:
            Text(row.day).font(.system(size: M.text)).lineLimit(1).frame(width: M.dateWidth, alignment: .leading)
            Text(row.time).font(.system(size: M.text)).pigFigures().lineLimit(1).frame(width: M.timeWidth, alignment: .leading)
        case .stacked:
            VStack(alignment: .leading, spacing: 0) {
                if row.live {
                    HStack(spacing: PigSpacing.xs) {
                        Circle().fill(Color.pigDanger).frame(width: M.mark * 0.45, height: M.mark * 0.45).accessibilityHidden(true)
                        Text("Live").foregroundStyle(Color.pigLiveText).fontWeight(.semibold)
                    }
                    .font(.system(size: M.detail))
                } else {
                    Text(row.day).font(.system(size: M.detail)).foregroundStyle(Color.pigSecondary)
                }
                Text(row.time).font(.system(size: M.text, weight: .bold)).pigFigures()
            }
            .lineLimit(1)
            .frame(width: M.stackedWhen, alignment: .leading)
        }
    }

    @ViewBuilder
    private var art: some View {
        switch row.art {
        case .badges(let sides):
            HStack(spacing: PigSpacing.s) {
                ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                    SportBadge(name: side.name, logo: side.logo, league: row.league, client: client, size: M.badge,
                               monogram: side.monogram, ground: .surface)
                }
            }
        case .logo(let logo):
            SportCompetitionLogo(logo: logo, client: client, height: M.logoHeight, maxWidth: M.artWidth)
        case .none:
            EmptyView()
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            HStack(spacing: PigSpacing.xs) {
                Text(row.title).font(.system(size: M.title, weight: .bold)).lineLimit(1)
                if row.followed {
                    Image(systemName: "star.fill").font(.system(size: M.title * 0.6)).foregroundStyle(Color.pigAccentText)
                        .accessibilityHidden(true)
                }
            }
            if let line = subtitle ?? row.subtitle {
                Text(line).font(.system(size: M.detail)).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
            }
        }
    }

    package init(
        row: SportScheduleRules.Row,
        style: SportScheduleRowStyle = .columns,
        subtitle: String? = nil,
        client: APIClient?
    ) {
        self.row = row
        self.style = style
        self.subtitle = subtitle
        self.client = client
    }
}

// MARK: Upcoming (Mock 6)

/// The Upcoming pop-up: "Coming up" (#433: the home column's name), the real range and the account's zone, Following /
/// All events and the sport, league and team menus (the shared `SportListFilterPill`, S11: ✓ on the chosen value), the
/// column headings, then the rows, scrolling downwards. Focus arrives on
/// the first row (or the Top Shelf link's). Press: a single airing the Record pop-up (`SportGamePress.select`, which
/// offers Change and Cancel once set), a weekend or a Test the sessions panel; hold: the game menu, over the list (a hold
/// never also presses the row). Every action that opens another pop-up first closes this one (`closeThen`); one from the
/// hold menu brings it back, where it was, once that pop-up has gone (#429, `menuThen`).
struct SportUpcomingCard: View {
    let app: AppModel
    let browse: BrowseModel
    let front: SportFront
    /// When `front` arrived here (`SportFrontModel.receivedAt`).
    let frontAt: Date?
    let labels: [String: String]
    let flow: SportRecordFlow
    /// The game a Top Shelf link asked for (its row, or the weekend holding it).
    var arriveAt: String? = nil
    /// Closes the pop-up, then runs the action once it has gone.
    let closeThen: @MainActor (@escaping @MainActor () -> Void) -> Void
    /// #429 (1.19.0): a hold-menu action that opens another pop-up: closes this one, runs it, and opens this one again at
    /// `Place` once that pop-up has gone. Nil: `closeThen`.
    var menuThen: (@MainActor (SportScheduleRules.Place, @escaping @MainActor () -> Void) -> Void)? = nil
    /// #452 (Codex R1, high): a session's Record that failed after its answer came in: the Record pop-up with the error
    /// runs only while this opening of the list is still up with nothing over it (`SportUpcomingLateFailure`), so a late
    /// answer never closes or replaces a newer pop-up. False (or nil here): not shown, so it is told in a line (#618).
    var failureThen: (@MainActor (@escaping @MainActor () -> Void) -> Bool)? = nil
    @Environment(\.sportPresenter) private var presenter
    /// Lasts while the pop-up is open (a new opening starts on Following, every filter cleared; one coming back after a
    /// hold-menu action where it was).
    @State private var scope: SportScheduleRules.Scope
    @State private var filter: SportScheduleRules.Filter
    /// The row whose sessions panel is open.
    @State private var panel: String?
    /// Sessions whose Record has been sent and not yet answered (a repeat press waits).
    @State private var busy: Set<String> = []
    /// B2: the recording in progress whose Stop is being confirmed.
    @State private var stopping: ScheduledRecording?
    /// #429: the rows' press as their style saw it (a hold never also presses a row).
    @State private var rowPress = SportListPress()
    /// #429 (Codex R1): the iPad has scrolled the arrival row into view (once per opening).
    @State private var scrolledToArrival = false
    /// #540: why a planned row cannot be recorded yet, or what records it already (shown over the list).
    @State private var notice: PlannedNotice?
    @FocusState private var focus: String?
    /// #437 (1.20.0, C-AC): the scope's pages from `sports/upcoming` (to the end of each followed season), and a
    /// followed team's when the team filter names one (`team=`). Without the server's `sportUpcoming` (or on a 404)
    /// both stay `fallback` and the rows come from the front page's cards, as before.
    @StateObject private var pages: SportUpcomingLoader
    @StateObject private var teamPages: SportUpcomingLoader
    @State private var allMemo = SportScheduleMemo()
    @State private var teamMemo = SportScheduleMemo()
    @State private var leagueMemo = SportScheduleMemo()
    /// #544: All events' pages of the competition the league filter names (`league=`): its whole season.
    @StateObject private var leaguePages: SportUpcomingLoader

    init(app: AppModel, browse: BrowseModel, front: SportFront, frontAt: Date?, labels: [String: String], flow: SportRecordFlow,
         arriveAt: String? = nil, resume: SportScheduleRules.Place? = nil,
         menuThen: (@MainActor (SportScheduleRules.Place, @escaping @MainActor () -> Void) -> Void)? = nil,
         failureThen: (@MainActor (@escaping @MainActor () -> Void) -> Bool)? = nil,
         closeThen: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void) {
        self.app = app
        self.browse = browse
        self.front = front
        self.frontAt = frontAt
        self.labels = labels
        self.flow = flow
        self.arriveAt = resume?.row ?? arriveAt
        self.menuThen = menuThen
        self.failureThen = failureThen
        self.closeThen = closeThen
        _scope = State(initialValue: resume?.scope ?? .following)
        #if DEBUG
        // #437 (T3): the UI tests open Upcoming with a team chosen (PIGTV_UI_TEST_UPCOMING_TEAM).
        let opening = resume?.filter
            ?? SportScheduleRules.Filter(team: SportUpcomingFixture.team)
        #else
        let opening = resume?.filter ?? SportScheduleRules.Filter()
        #endif
        _filter = State(initialValue: opening)
        let fetch = SportUpcomingLoader.fetch(for: browse.client)
        _pages = StateObject(wrappedValue: SportUpcomingLoader(fetch: fetch))
        _teamPages = StateObject(wrappedValue: SportUpcomingLoader(fetch: fetch))
        _leaguePages = StateObject(wrappedValue: SportUpcomingLoader(fetch: fetch))
    }

    private var timeZone: TimeZone { SportScheduleRules.timeZone(front.timezone) }

    private func mark(_ game: SportsGame) -> PigRecordingState? {
        SportHomeRules.mark(game, waiting: SportFutureRecord.waiting(game, answered: presenter?.futureAnswer(game)) != nil)
    }

    /// #540: what the rules and schedules held here say of the season's games.
    private var plannedRecord: SportPlannedRecord {
        let store = browse.recordingStore
        return SportPlannedRecord(rules: store.rules, schedules: store.schedules,
                                  hidden: store.pendingRemovals.union(store.tombstones.keys))
    }

    /// PigTV#622: the rows of `loader`'s pages (nil: of the front page's cards), built again only when something they show
    /// has changed: this runs at every redraw, and a season is over a thousand rows.
    private func rows(_ loader: SportUpcomingLoader?, in memo: SportScheduleMemo) -> [SportScheduleRules.Row] {
        let store = browse.recordingStore
        return memo.rows(.init(scope: scope, items: loader?.items, front: front, labels: labels, rules: store.rules,
                               schedules: store.schedules, removing: store.pendingRemovals, removed: Set(store.tombstones.keys),
                               answers: presenter?.futureAnswers ?? [:]))
    }

    /// Every row of the scope (the menus and the header's range come from these): the server's pages once the first
    /// has come, else the front page's.
    private var allRows: [SportScheduleRules.Row] {
        rows(pages.paged ? pages : nil, in: allMemo)
    }

    /// #437: the scope's query (a new scope starts again from the first page).
    private var pagesQuery: SportUpcomingQuery { SportUpcomingQuery(scope: scope) }

    /// #437: the team filter's query when it names a followed team (the server's `team=` takes the follow's name); nil
    /// otherwise (the filter then works on the scope's pages, as before). Codex R1 (medium): resolved within the chosen
    /// sport and league, whose league goes with it (`league=`) when one is chosen.
    private func teamQuery(_ chosen: SportScheduleRules.Filter, all: [SportScheduleRules.Row], paged: Bool) -> SportUpcomingQuery? {
        guard paged else { return nil }
        return SportUpcomingPaging.teamQuery(scope: scope, filter: chosen, rows: all, follows: front.follows)
    }

    /// #544: the followed competitions All events' menus offer before their rows have loaded: whenever the server has the
    /// pages, whether or not the scope's own first page has come (Codex, high: a slow or failed one held them back). Without
    /// the route the front page's cards are all there is.
    private var offered: [SportScheduleRules.Competition] {
        guard scope == .all, pages.phase != .fallback, leaguePages.phase != .fallback else { return [] }
        return SportScheduleRules.competitions(front, labels: labels)
    }

    var body: some View {
        let all = allRows
        let competitions = offered
        // #544: a competition chosen in All events has pages of its own; until they have come, the scope's rows of it.
        let league = SportUpcomingPaging.leagueQuery(scope: scope, filter: SportScheduleRules.normalized(filter, rows: all, offered: competitions),
                                                     offered: competitions)
        let byLeague = league != nil && leaguePages.paged && leaguePages.query == league
        let within = byLeague ? self.rows(leaguePages, in: leagueMemo) : all
        let chosen = SportScheduleRules.normalized(filter, rows: within, offered: competitions)
        let team = teamQuery(chosen, all: within, paged: byLeague || pages.paged)
        // #437: a followed team's own pages once they have come (every remaining game of its season); until then, or
        // when they hold nothing, the scope's rows filtered here.
        let byTeam = team != nil && teamPages.paged && teamPages.query == team && !teamPages.items.isEmpty
        // #544 (Codex): a chosen competition owns the list's paging and its Try again, never the scope's pages under it.
        let owner = league == nil ? pages : leaguePages
        let paging: SportUpcomingLoader? = byTeam ? teamPages : owner.paged && (league == nil || byLeague) ? owner : nil
        let rows = SportScheduleRules.filtered(byTeam ? self.rows(teamPages, in: teamMemo) : within, chosen)
        let open = panel.flatMap { id in rows.first { $0.id == id } }
        content(all: all, within: within, rows: rows, chosen: chosen, open: open, paging: paging,
                waiting: league.map { leaguePages.awaits($0) } ?? false,
                failed: owner.firstPageFailed && (league == nil || owner.query == league) ? owner : nil)
            .task(id: pagesQuery) { await pages.start(pagesQuery) }
            .task(id: league) {
                guard let league else { return }
                await leaguePages.start(league)
            }
            .task(id: team) {
                guard let team else { return }
                await teamPages.start(team)
            }
            .onChange(of: rows.map(\.id)) { old, new in
                #if os(tvOS)
                if let target = SportScheduleRules.focusAfterRefresh(focused: focus, old: old, new: new) { focus = target }
                #endif
                if let panel, !new.contains(panel) { self.panel = nil }
            }
            .task { await SportPresenter.keepReadingRules(presenter, browse: browse) }
            .background {
                if let presenter { SportAnswersReader(presenter: presenter) { Task { await presenter.readRules(browse) } } }
            }
            .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
                   presenting: notice) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0.words) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sport.upcoming")
            .stopRecordingQuestion($stopping, stop: stop)
    }

    /// B2: answered, the recording stops now. A stop that failed (or came after its end) says so here (Codex, medium).
    private func stop(_ item: ScheduledRecording) {
        Task {
            if let error = await browse.cancelCommitted(item) { notice = PlannedNotice(title: ScheduledRules.stopFailedTitle, words: error) }
        }
    }

    @ViewBuilder
    private func content(all: [SportScheduleRules.Row], within: [SportScheduleRules.Row], rows: [SportScheduleRules.Row],
                         chosen: SportScheduleRules.Filter, open: SportScheduleRules.Row?, paging: SportUpcomingLoader?,
                         waiting: Bool, failed: SportUpcomingLoader?) -> some View {
        #if os(tvOS)
        ZStack(alignment: .trailing) {
            list(all: all, within: within, rows: rows, chosen: chosen, paging: paging, waiting: waiting, failed: failed)
                .opacity(open == nil ? 1 : 0.45)
                .disabled(open != nil)
            if let open {
                SportSessionsPanel(row: open, timeZone: timeZone, client: browse.client, mark: { sessionMark($0, $1) }, waits: { sessionWaits($0, $1) },
                                   press: { pressSession($0, in: open) }, close: { closePanel(open.id) })
                    .frame(width: SportScheduleRowMetrics.cardWidth * 0.5)
                    .padding(PigSpacing.l)
                    .pigSlide(from: .trailing)
            }
        }
        .padding(.horizontal, PigSpacing.xl)
        .padding(.vertical, PigSpacing.l)
        .frame(width: SportScheduleRowMetrics.cardWidth, height: SportScheduleRowMetrics.cardHeight, alignment: .topLeading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .pigPopUpCard(width: .wide)
        .focusSection()
        .defaultFocus($focus, arrival(rows))
        .task {
            // Once the card is up, if the default focus lost the race with the cover's own.
            try? await Task.sleep(for: .milliseconds(250))
            if focus == nil { focus = arrival(rows) }
        }
        #else
        if PadIdiom.isPad {
            padContent(list(all: all, within: within, rows: rows, chosen: chosen, paging: paging, waiting: waiting, failed: failed), open: open)
        } else {
            phoneContent(list(all: all, within: within, rows: rows, chosen: chosen, paging: paging, waiting: waiting, failed: failed), open: open)
        }
        #endif
    }

    #if os(iOS)
    private func padContent(_ list: some View, open: SportScheduleRules.Row?) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .trailing) {
                list
                    .opacity(open == nil ? 1 : 0.45)
                    .allowsHitTesting(open == nil)
                if let open {
                    // A tap outside the panel (on the dimmed list) closes it.
                    Color.clear.contentShape(Rectangle()).onTapGesture { closePanel(open.id) }
                        .accessibilityHidden(true)
                    SportSessionsPanel(row: open, timeZone: timeZone, client: browse.client, mark: { sessionMark($0, $1) }, waits: { sessionWaits($0, $1) },
                                       press: { pressSession($0, in: open) }, close: { closePanel(open.id) })
                        .frame(width: max(320, proxy.size.width * 0.55))
                        .pigSlide(from: .trailing)
                }
            }
        }
    }

    /// The iPhone's: the list across the sheet; a weekend's or a Test's sessions come up over it from the bottom.
    private func phoneContent(_ list: some View, open: SportScheduleRules.Row?) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                list
                    .padding(.top, PigSheetMetrics.padding.top)
                    .padding(.horizontal, PigSheetMetrics.padding.leading)
                    .opacity(open == nil ? 1 : 0.45)
                    .allowsHitTesting(open == nil)
                    .accessibilityHidden(open != nil)
                if let open {
                    Color.clear.contentShape(Rectangle()).onTapGesture { closePanel(open.id) }
                        .accessibilityHidden(true)
                    SportSessionsPanel(row: open, timeZone: timeZone, client: browse.client, mark: { sessionMark($0, $1) }, waits: { sessionWaits($0, $1) },
                                       press: { pressSession($0, in: open) }, close: { closePanel(open.id) })
                        .frame(height: proxy.size.height * 0.6)
                        .accessibilityAction(.escape) { closePanel(open.id) }
                        .pigSlide(from: .bottom)
                }
            }
        }
    }
    #endif

    /// `all`: the scope's rows (the sport and league menus); `within`: the chosen competition's own once they have come (the
    /// team menu and the range); `waiting`: those are on their way; `failed`: the pages whose first one failed.
    private func list(all: [SportScheduleRules.Row], within: [SportScheduleRules.Row], rows: [SportScheduleRules.Row],
                      chosen: SportScheduleRules.Filter, paging: SportUpcomingLoader?, waiting: Bool,
                      failed: SportUpcomingLoader?) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            header(all: all, within: within, chosen: chosen)
            if rows.isEmpty, waiting {
                // #544: never "Nothing coming up", nor the scope's later pages, while the competition's own are on their way.
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("sport.upcoming.loading")
            } else if rows.isEmpty, let failed {
                // #437 (Codex R2, high): the first page failed and the near window has nothing to show: the quiet line
                // and Try again (never "Nothing coming up" when nothing is known).
                firstPageRetry(failed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty, let paging, paging.hasMore {
                // #437: nothing passes the filters yet, but later pages may hold some: they load while this shows.
                moreLoader(paging, identifier: "sport.upcoming.loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                // Words only, no hint line (the empty-states standard).
                Text(SportHomeRules.Column.comingUp.emptyWords)
                    .font(.system(size: SportScheduleRowMetrics.title)).foregroundStyle(Color.pigSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("sport.upcoming.empty")
            } else {
                if let failed {
                    // Codex fix check (medium): the season's pages failed while the near window still has rows: say so,
                    // with Try again, above them.
                    firstPageRetry(failed)
                }
                if !SportUpcomingMetrics.phone { columnHeadings }
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: SportUpcomingMetrics.phone ? SportPhoneHomeMetrics.gap : PigSpacing.xs) {
                            ForEach(rows) { row in
                                rowButton(row, last: row.id == rows.last?.id).id(row.id)
                                if !SportUpcomingMetrics.phone, row.id != rows.last?.id { Divider().overlay(Color.pigBorder) }
                            }
                            if let paging {
                                pagingFooter(paging)
                            } else if waiting {
                                // PigTV#544: the scope's rows of the competition show meanwhile; its whole season is on its way.
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, PigSpacing.s)
                                    .accessibilityIdentifier("sport.upcoming.waiting")
                            }
                        }
                        // #422 (1.19.0): the focus room inside the scroll view, so the focused row's ring is never cut.
                        .padding(.horizontal, SportUpcomingMetrics.listInset)
                        .padding(.vertical, max(PigSpacing.xs, SportUpcomingMetrics.listInset))
                        #if os(tvOS)
                        .focusSection()
                        #endif
                    }
                    .scrollIndicators(.hidden)
                    .accessibilityIdentifier("sport.upcoming.scroll")
                    #if os(iOS)
                    .modifier(SportUpcomingPull())
                    // #429 (1.19.0 Codex R1, medium): back after a hold-menu action (or from a Top Shelf link), the iPad
                    // scrolls the held row into view once the list has laid out; its row may come only
                    // with a later page, so a later list scrolls once too.
                    .onAppear { scrollToArrival(rows, proxy: proxy) }
                    .onChange(of: rows.map(\.id)) { _, _ in scrollToArrival(rows, proxy: proxy) }
                    #endif
                }
            }
        }
    }

    // MARK: Header

    private func header(all: [SportScheduleRules.Row], within: [SportScheduleRules.Row], chosen: SportScheduleRules.Filter) -> some View {
        let range = SportScheduleRules.horizon(within, now: Date(), timeZone: timeZone)
        let zone = SportScheduleRules.zoneWords(timeZone)
        let title = HStack(alignment: .firstTextBaseline, spacing: PigSpacing.m) {
            Text(SportScheduleRules.title).font(.system(size: SportUpcomingMetrics.title, weight: .heavy)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text([range, zone].compactMap { $0 }.joined(separator: " · ")).font(.system(size: SportUpcomingMetrics.range))
                .foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                .accessibilityIdentifier("sport.upcoming.range")
        }
        let filters = HStack(spacing: SportUpcomingMetrics.controlGap) {
            filterMenu(.sport, value: chosen.sport, choices: SportScheduleRules.sports(all, offered: offered)) {
                filter = chosen // what is on show: a choice already dropped never comes back with another sport
                filter.sport = $0
            }
            filterMenu(.league, value: chosen.league, choices: SportScheduleRules.leagueChoices(all, chosen, offered: offered)) {
                filter = SportScheduleRules.choosing(league: $0, in: chosen, offered: offered)
            }
            filterMenu(.team, value: chosen.team, choices: SportScheduleRules.teams(within, chosen)) {
                filter.team = $0
            }
        }
        // #451 (1.20.1, G3): 8 pt (iPad) / 14 pt (TV) between the controls.
        let controls = HStack(spacing: SportUpcomingMetrics.controlGap) { scopeSwitch; filters }
        #if os(tvOS)
        // PigTV#672: always the title, then the controls, each filter at its own width (`SportListFilter.tvWidth`): a choice
        // moves nothing.
        let arranged = VStack(alignment: .leading, spacing: PigSpacing.s) {
            title
            controls
        }
        #else
        // Codex 1.15.0 (Mac run, medium): a narrow iPad window, or long chosen names, never push a filter out of the card:
        // the controls go under the title, then the filters under the scope, and last a filter's words are cut.
        let arranged = ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: PigSpacing.m) {
                title
                Spacer(minLength: PigSpacing.m)
                // PigTV#672: their own width (this row is chosen only when that fits). Without it the spacer took half of the
                // room and the filters' words were cut to a letter on an upright iPad.
                controls.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                title
                controls
            }
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                title
                scopeSwitch
                filters
            }
        }
        #endif
        return arranged
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.upcoming.heading")
    }

    /// Following / All events: the app's two-way choice (#405, `PigTwoWayChoice`), the chosen half solid.
    private var scopeSwitch: some View {
        scopeCapsule
            #if os(tvOS)
            .opacity(panel == nil ? 1 : 0)
            #endif
    }

    private var scopeCapsule: some View {
        PigTwoWayChoice(options: SportScheduleRules.Scope.allCases.map {
            PigChoiceOption(value: $0, title: $0.title, identifier: "sport.upcoming.scope.\($0.rawValue)")
        }, selection: $scope)
    }

    /// A filter: the shared Sport list pill and its choices (#433, `SportListFilterPill`): its "All …" first, then each
    /// choice; ✓ on the chosen one (S11). #451: the pill says the filter's name ("Sport") until a value is chosen.
    private func filterMenu(_ kind: SportListFilter.Kind, value: String?, choices: [String],
                            set: @escaping (String?) -> Void) -> some View {
        SportListFilterPill(kind: kind, choices: choices, value: value, identifier: "sport.upcoming.filter.\(kind.rawValue)",
                            set: set)
            #if os(tvOS)
            .opacity(panel == nil ? 1 : 0)
            #endif
    }

    private var columnHeadings: some View {
        typealias M = SportScheduleRowMetrics
        return HStack(spacing: PigSpacing.m) {
            Text("Date").frame(width: M.dateWidth, alignment: .leading)
            Text("Start").frame(width: M.timeWidth, alignment: .leading)
            Text("Fixture or event").frame(maxWidth: .infinity, alignment: .leading)
            Text("Competition").frame(width: M.competitionWidth, alignment: .leading)
            Color.clear.frame(width: M.markWidth, height: 1)
        }
        .font(.system(size: M.detail))
        .foregroundStyle(Color.pigSecondary)
        .lineLimit(1)
        // In line with the rows, which sit inside the list's focus room.
        .padding(.horizontal, M.padding + SportUpcomingMetrics.listInset)
        .accessibilityHidden(true)
    }

    /// #437: the list's end: while a later page is there, a spinner that loads it once it comes near (and again after
    /// each page, while it is still in view); at the last page, the quiet line when some games could not be loaded.
    @ViewBuilder
    private func pagingFooter(_ paging: SportUpcomingLoader) -> some View {
        if paging.hasMore {
            moreLoader(paging, identifier: "sport.upcoming.more")
                .frame(maxWidth: .infinity)
                .padding(.vertical, PigSpacing.s)
        } else if !paging.complete {
            Text(SportUpcomingPaging.incompleteWords)
                .font(.system(size: SportScheduleRowMetrics.detail))
                .foregroundStyle(Color.pigSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SportScheduleRowMetrics.padding)
                .padding(.vertical, PigSpacing.s)
                .accessibilityIdentifier("sport.upcoming.incomplete")
        }
    }

    /// #437 (Codex R1, medium): the next page's spinner, which asks for it while in view, keyed by the query and the
    /// cursor (`moreKey`): a page of cards already listed that moves the cursor on asks again, a repeated cursor has ended
    /// the paging. A later page that failed: the quiet line and Try again in its place.
    @ViewBuilder
    private func moreLoader(_ paging: SportUpcomingLoader, identifier: String) -> some View {
        if paging.moreFailed {
            HStack(spacing: PigSpacing.m) {
                Text(SportUpcomingPaging.incompleteWords)
                    .font(.system(size: SportScheduleRowMetrics.detail))
                    .foregroundStyle(Color.pigSecondary)
                    .lineLimit(1)
                Button(PageWords.tryAgain) { Task { await paging.retryMore() } }
                    .buttonStyle(PigPrimaryButtonStyle())
                    .accessibilityIdentifier("sport.upcoming.retry")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(identifier).failed")
        } else {
            ProgressView()
                .task(id: paging.moreKey) { await paging.loadMore() }
                .accessibilityIdentifier(identifier)
        }
    }

    /// #437 (Codex R2, high): the first page failed with no rows to show: the R1 quiet line and Try again, which asks for
    /// the first page again.
    private func firstPageRetry(_ failed: SportUpcomingLoader) -> some View {
        HStack(spacing: PigSpacing.m) {
            Text(SportUpcomingPaging.incompleteWords)
                .font(.system(size: SportScheduleRowMetrics.detail))
                .foregroundStyle(Color.pigSecondary)
                .lineLimit(1)
            Button(PageWords.tryAgain) { Task { await failed.retryFirstPage() } }
                .buttonStyle(PigPrimaryButtonStyle())
                .accessibilityIdentifier("sport.upcoming.retry")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.upcoming.failed")
    }

    // MARK: Rows

    private func rowButton(_ row: SportScheduleRules.Row, last: Bool) -> some View {
        // #429 (1.19.0): a hold never also presses the row; the menu opens over the list, and an action that opens another
        // pop-up brings the list back here (this scope, these filters, this row) once that has gone.
        let place = SportScheduleRules.Place(scope: scope, filter: filter, row: row.id)
        let closeThen = closeThen, menuThen = menuThen
        return Button {
            if rowPress.take(now: Date()) { press(row) }
        } label: {
            #if os(iOS)
            if PadIdiom.isPad {
                SportScheduleRowView(row: row, client: browse.client)
            } else {
                SportPhoneListRow(upcoming: row, front: front, last: last, client: browse.client)
            }
            #else
            SportScheduleRowView(row: row, client: browse.client)
            #endif
        }
        .buttonStyle(SportGameTileStyle(press: $rowPress))
        #if os(tvOS)
        .focused($focus, equals: row.id)
        #endif
        .pigHoldMenu(row.title, offers: { offersMenu(row) }) {
            if row.planned == nil {
                SportCardMenu(flow: flow, game: row.game, event: row.game == nil ? row.event : nil)
            } else if case .ask(_, let offer) = plannedPress(row) {
                // #540: a planned row's menu is Record alone, and only when the press would record.
                let item: SportHoldMenu.Row = offer == .record ? .record : .changeRecording
                PigHoldButton(item.title) {
                    if let menuThen { menuThen(place) { pressPlanned(row) } } else { closeThen { pressPlanned(row) } }
                }
                .accessibilityIdentifier("menu.\(item.id)")
            }
        }
        .environment(\.sportMenuGate) { action in
            if let menuThen { menuThen(place, action) } else { closeThen(action) }
        }
        .accessibilityLabel(SportScheduleRules.speech(row))
        .accessibilityIdentifier("sport.upcoming.row.\(row.id)")
    }

    /// Whether a hold on `row` has anything to offer (`rowButton`'s menu).
    private func offersMenu(_ row: SportScheduleRules.Row) -> Bool {
        guard row.planned == nil else {
            if case .ask = plannedPress(row) { return true }
            return false
        }
        return SportCardMenu.offers(flow: flow, game: row.game, event: row.game == nil ? row.event : nil, presenter: presenter)
    }

    /// Where focus arrives: the linked game's row (or the weekend holding it), else the first row.
    private func arrival(_ rows: [SportScheduleRules.Row]) -> String? {
        arrivalRow(rows) ?? rows.first?.id
    }

    /// The linked (or held) game's row, or the weekend holding it; nil when the list does not show it.
    private func arrivalRow(_ rows: [SportScheduleRules.Row]) -> String? {
        guard let arriveAt else { return nil }
        let row = rows.first { $0.id == arriveAt || $0.sessions.contains { $0.game?.id == arriveAt } }
        return SportListReturn.scrollTarget(row?.id, in: rows.map(\.id))
    }

    #if os(iOS)
    /// #429 (Codex R1): the arrival row scrolled into view once (after the list's layout: the next turn of the main actor).
    private func scrollToArrival(_ rows: [SportScheduleRules.Row], proxy: ScrollViewProxy) {
        guard !scrolledToArrival, let target = arrivalRow(rows) else { return }
        scrolledToArrival = true
        Task { @MainActor in proxy.scrollTo(target, anchor: .center) }
    }
    #endif

    private func press(_ row: SportScheduleRules.Row) {
        guard row.planned == nil else { return pressPlanned(row) }
        if row.multiSession {
            withAnimation(PigMotion.standard) { panel = row.id }
            return
        }
        let app = app, presenter = presenter
        // #452 (1.20.1): Record opens over the list, which stays where it is under it; a play still closes it first.
        if let game = row.game {
            if SportCardRules.startedUnlisted(game, now: Date()) {
                notice = PlannedNotice(title: game.title, words: SportCardRules.startedUnlistedWords) // over the list, which stays
            } else if SportGamePress.opensPopUp(game, app: app) {
                SportGamePress.select(game, app: app, presenter: presenter)
            } else {
                closeThen { SportGamePress.select(game, app: app, presenter: presenter) }
            }
        } else if let event = row.event {
            if SportCardRules.select(event, now: Date()) == .record {
                SportCardActions.select(card: nil, event: event, app: app, presenter: presenter)
            } else {
                closeThen { SportCardActions.select(card: nil, event: event, app: app, presenter: presenter) }
            }
        }
    }

    private func plannedPress(_ row: SportScheduleRules.Row) -> SportPlannedRecord.Press? {
        guard let planned = row.planned, let game = row.game else { return nil }
        return plannedRecord.press(game, planned: planned, answered: presenter?.futureAnswer(game), now: Date())
    }

    /// #540: a planned row's press, over the list, which stays.
    private func pressPlanned(_ row: SportScheduleRules.Row) {
        switch plannedPress(row) {
        case .ask(let card, _):
            let presenter = presenter
            // A schedule row with no time shown has its day alone (`timeValid`).
            guard let request = browse.recordRequest(listing: card, answered: plannedRecord.current(presenter?.futureAnswer(card)), timeKnown: !row.time.isEmpty,
                                                     timeZone: timeZone,
                                                     note: { [weak presenter] rule in presenter?.noteFuture(card, rule: rule, planned: true) })
            else { return }
            app.presenter.present(.record(request))
        case .booked(let channel):
            notice = PlannedNotice(title: SportPlannedRecord.bookedTitle, words: SportPlannedRecord.bookedWords(channel: channel))
        case .notYet(let words):
            notice = PlannedNotice(title: SportPlannedRecord.notYetTitle, words: words)
        case nil:
            break
        }
    }

    private func closePanel(_ id: String) {
        withAnimation(PigMotion.standard) { panel = nil }
        #if os(tvOS)
        // Focus goes back to the row that opened it.
        Task { focus = id }
        #endif
    }

    // MARK: Sessions

    /// The record request behind a session, its airings at the session's start, and the schedule bound to one of them.
    private func booking(_ session: SportScheduleRules.Session, in row: SportScheduleRules.Row)
        -> (event: SportEvent, game: SportsGame?, request: RecordRequest, airings: [RecordRequest.Airing], schedule: ScheduledRecording?)? {
        let game = session.game ?? row.game
        guard session.channel != nil, let event = game.flatMap(SportFrontText.event) ?? row.event,
              var request = browse.recordRequest(event: event, game: game) else { return nil }
        // Codex 1.15.0 R2 (medium) and fix check: the request is as old as the front page it came from (its cancelling
        // slots are that old), not as new as this redraw: only a scheduled list asked for after that page arrived here
        // (both by this device's clock) decides Cancelling… (`cancellingEarlier`).
        if let frontAt { request.builtAt = min(request.builtAt, frontAt) }
        // Codex 1.15.0 R1 (high): every feed of the session (overlapping alternate feeds that start apart), best first.
        let starts = Set((session.starts.isEmpty ? [session.start] : session.starts).map { Int64($0) })
        let airings = request.airings.filter { starts.contains(Int64($0.programme.startTime)) }
        let schedule = airings.lazy.compactMap { request.airingSchedules?[$0.id] }.first
            ?? (request.airings.count == 1 && !airings.isEmpty ? request.schedule : nil)
        return (event, game, request, airings, schedule)
    }

    /// Codex 1.15.0 R1 (medium): a session one of whose feeds is being cancelled (here, its Undo open or its answer not
    /// in, or on another device) says "Cancelling…" and takes no press until that is settled.
    private func sessionWaits(_ session: SportScheduleRules.Session, _ row: SportScheduleRules.Row) -> Bool {
        guard let found = booking(session, in: row) else { return false }
        return found.airings.contains { browse.cancellingEarlier(found.request, airing: $0) }
    }

    /// A session's mark: its bound schedule's; an F1 session with no listing yet, its own card's (a rule waiting).
    private func sessionMark(_ session: SportScheduleRules.Session, _ row: SportScheduleRules.Row) -> PigRecordingState? {
        if let schedule = booking(session, in: row)?.schedule {
            return PigScheduleMark.state(status: schedule.status) ?? .willRecord
        }
        if let game = session.game, game.id == session.id { return mark(game) }
        return nil
    }

    /// Press: records that session at once; on a set one, cancels it with Undo (act, then Undo). A session with no
    /// listing yet goes the Record pop-up's way (Record when it's listed).
    private func pressSession(_ session: SportScheduleRules.Session, in row: SportScheduleRules.Row) {
        let app = app, presenter = presenter, browse = browse
        // A Record already sent and not yet answered: a repeat press waits for it.
        guard !busy.contains(session.id), !sessionWaits(session, row) else { return }
        guard let found = booking(session, in: row), let airing = found.airings.first else {
            if let game = session.game ?? row.game {
                // #452 (1.20.1): Record (when it's listed) opens over the list, which stays.
                if SportGamePress.opensPopUp(game, app: app) {
                    SportGamePress.select(game, app: app, presenter: presenter)
                } else {
                    closeThen { SportGamePress.select(game, app: app, presenter: presenter) }
                }
            }
            return
        }
        if let schedule = found.schedule {
            guard !schedule.isCancelling else { return }
            if schedule.status == "recording" { stopping = schedule; return } // B2: it asks first
            // Codex 1.15.0 R1 (high): the Undo toast lives on the page under the pop-up, so the pop-up closes first and
            // the cancel (with its 10 s Undo) starts once it has gone: the Undo is always on screen while it can act.
            closeThen { browse.cancelWithUndo(schedule, presenter: app.presenter) }
            return
        }
        let request = found.request, event = found.event, game = found.game, id = session.id
        let failureThen = failureThen, pages = presenter
        busy.insert(id)
        Task {
            let made = await browse.record(request, airing: airing, before: nil, after: nil, keepsBooking: true)
            busy.remove(id)
            guard !made else { return }
            guard !browse.isRetired, app.browse === browse else { return }
            let error = browse.actionError ?? "The recording could not be scheduled."
            // #452 (1.20.1): the Record pop-up with its error opens over the list, which stays.
            // #452 (Codex R1, high): only through this opening of the list, and only with nothing over it: the answer can
            // come after the viewer closed Upcoming and opened another Record card, which it must never close.
            // #618: else it is told in a line, over nothing.
            let shown = failureThen? { app.record(event, game: game, error: error) } ?? false
            if !shown { await SportRecordFlow.tellLate(event.title, error, app: app, browse: browse, pages: pages) }
        }
    }
}

/// #540: what a planned row's press says when there is nothing to open.
private struct PlannedNotice {
    let title: String
    let words: String
}

/// #540: hears this device's Record when it's listed answers (`SportPresenter` is not observed by the list itself).
private struct SportAnswersReader: View {
    @ObservedObject var presenter: SportPresenter
    let changed: () -> Void

    var body: some View {
        Color.clear.accessibilityHidden(true)
            .onChange(of: presenter.futureAnswers) { _, _ in changed() }
    }
}

nonisolated enum SportUpcomingMetrics {
    #if os(tvOS)
    static let phone = false
    static let title: CGFloat = PigType.pageTitle
    static let range: CGFloat = PigType.cardTitle
    /// #451 (1.20.1, G3): between the header controls (the choice and the pills).
    static let controlGap: CGFloat = 14
    /// #422 (1.19.0): the focus room the list keeps round its rows (each side, above the first, below the last), so the
    /// focused row's lift and ring (`SportGameTileStyle`, `.tile`) are never cut by the scroll view: the shared
    /// `PigFocusLift.focusRoom` for a row as wide as the card's inside.
    static let listInset: CGFloat = PigFocusLift.tile.focusRoom(forWidth: SportScheduleRowMetrics.cardWidth - 2 * PigSpacing.xl)
    /// The sessions panel's rows (half the card, less the panel's own padding): narrower, so a bigger lift and more room.
    static let panelInset: CGFloat = PigFocusLift.tile.focusRoom(forWidth: SportScheduleRowMetrics.cardWidth * 0.5 - 2 * PigSpacing.l)
    #else
    static var phone: Bool { !PadIdiom.isPad }
    static var title: CGFloat { phone ? PigSheetRowMetrics.title : PigPadType.title }
    static let range: CGFloat = PigPadType.label
    static let controlGap: CGFloat = 8
    /// Touch draws no focus ring or lift: no room.
    static let listInset: CGFloat = 0
    static let panelInset: CGFloat = 0
    #endif
    /// #451 (1.20.1, Board G3): the filter pills are the two-way choice's height, words and sides (`PigChoiceMetrics`):
    /// iPad 40 high, 17 pt, 16 pt sides; Apple TV 64, 24 pt, 23 pt. Before, iPad 32 / 14 pt beside a 19 pt choice.
    static let pill: CGFloat = PigChoiceMetrics.text
    static let pillHeight: CGFloat = PigChoiceMetrics.height
    static let pillInset: CGFloat = PigChoiceMetrics.halfHorizontal
}

#if os(iOS)
/// The iPhone's list pulled down past its top closes the sheet.
private struct SportUpcomingPull: ViewModifier {
    @Environment(\.pigPopUpDismiss) private var dismiss

    func body(content: Content) -> some View {
        if PadIdiom.isPad { content } else { content.pigSheetPullsToClose { dismiss?() } }
    }
}
#endif

// MARK: Sessions panel (Mock 7)

/// The right-hand panel inside the Upcoming pop-up: the kicker (competition · dates, the zone at the right), the title
/// with the competition's logo, the venue line, "Race weekend" / "Days" / "Coverage", then one row per session or
/// broadcast: its name, channel · quality, time and date, the rose mark when set. No Record words, no Done: Back (TV)
/// or a tap outside (iPad) closes it.
struct SportSessionsPanel: View {
    let row: SportScheduleRules.Row
    let timeZone: TimeZone
    let client: APIClient?
    let mark: (SportScheduleRules.Session, SportScheduleRules.Row) -> PigRecordingState?
    /// Being cancelled (or a Record already sent): "Cancelling…", no mark, and a press does nothing.
    let waits: (SportScheduleRules.Session, SportScheduleRules.Row) -> Bool
    let press: (SportScheduleRules.Session) -> Void
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        let header = SportScheduleRules.panelHeader(row, timeZone: timeZone)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack {
                Text(header.kicker).foregroundStyle(Color.pigText.opacity(0.85)).pigFigures()
                Spacer(minLength: PigSpacing.s)
                Text(SportScheduleRules.zoneWords(timeZone)).foregroundStyle(Color.pigText.opacity(0.85))
            }
            .font(.system(size: SportScheduleRowMetrics.text))
            .lineLimit(1)
            HStack(spacing: PigSpacing.m) {
                if case .logo(let logo) = row.art {
                    SportCompetitionLogo(logo: logo, client: client, height: SportUpcomingMetrics.title * 0.9,
                                         maxWidth: SportScheduleRowMetrics.artWidth * 1.3)
                }
                Text(header.title).font(.system(size: SportUpcomingMetrics.title * 0.85, weight: .heavy)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            if let venue = header.venue {
                Text(venue).font(.system(size: SportScheduleRowMetrics.text)).foregroundStyle(Color.pigSecondary).lineLimit(1)
            }
            Text(header.heading).font(.system(size: SportScheduleRowMetrics.title, weight: .bold))
                .padding(.top, PigSpacing.s)
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: PigSpacing.xs) {
                    ForEach(row.sessions) { session in
                        sessionButton(session)
                        if session.id != row.sessions.last?.id { Divider().overlay(Color.pigBorder) }
                    }
                }
                // #422 (1.19.0): the panel's rows keep their focus room inside its scroll view too.
                .padding(.horizontal, SportUpcomingMetrics.panelInset)
                .padding(.vertical, max(PigSpacing.xs, SportUpcomingMetrics.panelInset))
            }
            .scrollIndicators(.hidden)
        }
        .padding(PigSpacing.l)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .focusSection()
        .defaultFocus($focus, row.sessions.first?.id)
        .onExitCommand(perform: close)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            if focus == nil { focus = row.sessions.first?.id }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.upcoming.sessions")
    }

    private func sessionButton(_ session: SportScheduleRules.Session) -> some View {
        let waiting = waits(session, row)
        let state = waiting ? nil : mark(session, row)
        let quality = session.channel.flatMap { QualityChip.make(measured: $0.measured, quality: $0.quality)?.text }
        let line = waiting ? PageWords.cancelling : SportScheduleRules.channelLine(session, quality: quality)
        let when = SportHomeRules.when(session.start, calendar: calendar)
        return Button { press(session) } label: {
            HStack(spacing: PigSpacing.m) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(session.name).font(.system(size: SportScheduleRowMetrics.title, weight: .bold)).lineLimit(1)
                    Text(line).font(.system(size: SportScheduleRowMetrics.detail)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: PigSpacing.s)
                VStack(alignment: .trailing, spacing: PigSpacing.xxs) {
                    Text(when.time).font(.system(size: SportScheduleRowMetrics.text)).pigFigures()
                    Text(when.day).font(.system(size: SportScheduleRowMetrics.detail)).foregroundStyle(Color.pigSecondary)
                }
                .lineLimit(1)
                SportScheduleMarkSlot(mark: state)
            }
            .padding(.horizontal, SportScheduleRowMetrics.padding * 0.75)
            .frame(maxWidth: .infinity, minHeight: SportScheduleRowMetrics.height, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SportGameTileStyle())
        #if os(tvOS)
        .focused($focus, equals: session.id)
        #endif
        .accessibilityLabel([session.name, line, "\(when.day), \(when.time)", state?.words].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("sport.upcoming.session.\(session.id)")
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

// MARK: Search (Q3 A)

/// Search's game results on the Apple TV and the iPad: the Upcoming row, drawn from the front page's card for the game
/// when there is one (badges, logo, star, mark), else from the guide's event (words only). Programme and channel
/// results are unchanged; the player's Live games switcher keeps its own rows.
@MainActor
package enum SportSearchGameRow {
    package static func row(_ event: SportEvent, browse: BrowseModel, now: Date) -> SportScheduleRules.Row {
        let front = browse.sportFront.front
        let card = front.flatMap { SportScheduleRules.card(for: event, in: $0.games) }
        let context = SportScheduleRules.Context(labels: browse.sportFront.labels,
                                                 timeZone: SportScheduleRules.timeZone(front?.timezone), now: now,
                                                 sport: { league in front.map { SportFrontLayout.sport(of: league, in: $0) } ?? league })
        // Q1 A: the card's mark (a rule waiting for a channel counts), else a schedule bound to the event's airing.
        let scheduled = browse.recordRequest(event: event, game: card)?.schedule
            .map { PigScheduleMark.state(status: $0.status) ?? .willRecord }
        let mark = card.flatMap { SportHomeRules.mark($0, waiting: $0.recordWhenListed?.ruleId != nil) } ?? scheduled
        return SportScheduleRules.row(event, card: card, context: context, mark: mark)
    }
}
