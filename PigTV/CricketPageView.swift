import SwiftUI

// C-S (#21, Apple 90): the Cricket page, opened from the Sport front page's Cricket tile and the Sport pages list when
// the server advertises `sportPageCricket`. Mark's mock-up ("Cricket · Apple TV"): a header with Following (the
// household's first followed cricket team) and the spoiler-free chip; the lead match on the left (kicker and LIVE pill
// or the next day's countdown, the title, venue and series line, a scores card per team with the batting note, the
// summary and who is at the crease, the day chips, then Watch live / Other channels / Record or Remind me / Record day
// N with the channel beside); the series on the right (every match with its date and result, the current one marked
// with its state); below, "Your other competitions · today and next" as cards (a live one plays on select).
// Spoiler-free draws `CricketPageText.visible`: no innings, summary, crease, series line, results, other scores or lines.
//
// The lead is a C-I event (`CricketPageText.event`): Watch, Remind me ("Watch when it starts"), Record and the channel
// picker are the Sport tab's own, on each channel's airing times (#20). iPad and iPhone stack it in one column.

private enum CricketMetrics {
    #if os(tvOS)
    static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
    static let matchTitle: Font = .system(size: PigType.pageTitle, weight: .heavy)
    static let kicker: Font = .system(size: PigType.secondary, weight: .bold)
    static let cardTitle: Font = .system(size: PigType.cardTitle, weight: .bold)
    static let team: Font = .system(size: PigType.cardTitle, weight: .semibold)
    static let score: Font = .system(size: PigType.sectionTitle, weight: .heavy)
    static let detail: Font = .system(size: PigType.secondary)
    static let meta: Font = .system(size: PigType.body)
    static let chip: Font = .system(size: PigType.body, weight: .medium)
    static let dayLabel: Font = .system(size: PigType.caption, weight: .bold)
    static let daySub: Font = .system(size: PigType.caption)
    static let otherTeam: Font = .system(size: PigType.secondary, weight: .semibold)
    static let otherScore: Font = .system(size: PigType.secondary, weight: .heavy)
    static let otherDetail: Font = .system(size: PigType.caption)
    static let spacing: CGFloat = PigSpacing.l
    static let columnGap: CGFloat = 44
    static let sideWidth: CGFloat = SportCricketMetrics.sideWidth
    static let otherWidth: CGFloat = 380
    static let badge: CGFloat = 48
    static let radius: CGFloat = 20
    static let dayWidth: CGFloat = 132
    static let cardPadding = EdgeInsets(top: 18, leading: 24, bottom: 18, trailing: 24)
    #else
    static var title: Font { PigPageHeaderMetrics.title } // #226: the tabs' title style
    static let matchTitle: Font = .title.bold()
    static let kicker: Font = .caption.weight(.bold)
    static let cardTitle: Font = .title3.bold()
    static let team: Font = .headline
    static let score: Font = .title3.bold()
    static let detail: Font = .subheadline
    static let meta: Font = .subheadline
    static let chip: Font = .subheadline
    static let dayLabel: Font = .caption.weight(.bold)
    static let daySub: Font = .caption2
    static let otherTeam: Font = .callout.weight(.semibold)
    static let otherScore: Font = .callout.weight(.heavy)
    static let otherDetail: Font = .footnote
    static let spacing: CGFloat = PigSpacing.l
    static let columnGap: CGFloat = 24
    static let sideWidth: CGFloat = SportCricketMetrics.sideWidth
    static let otherWidth: CGFloat = 300
    static let badge: CGFloat = 34
    static let radius: CGFloat = 16
    static let dayWidth: CGFloat = 92
    static let cardPadding = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
    #endif
}

struct CricketPageView: View {
    let app: AppModel
    let browse: BrowseModel
    @ObservedObject var model: CricketPageModel
    /// The household's preferences (spoiler-free, the followed teams), shared by every sport page.
    @ObservedObject var preferences: F1PageModel
    /// Observed for the bells (a pending "watch when it starts").
    private let appState: AppModel
    /// #347: the recordings, for a finished match's Play recording (found by its `card`).
    private let recordingStore: RecordingsStore
    @Environment(\.sportPresenter) private var presenter
    /// #345: the other competitions' cards' hold menu (RECORD).
    @StateObject private var flow = SportRecordFlow()
    @Environment(\.sportNarrow) private var narrow
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    private enum Control: Hashable { case primary }
    @FocusState private var focus: Control?
    /// Round 50: the skeleton's focus (strip chips, rows) on the Apple TV.
    @FocusState private var skeletonFocus: SportFocusKey?
    @State private var skeletonOpened = false
    /// Validation: a finished tour chip's press that played nothing says so (no recording, or Try again).
    @State private var chipNotice: CricketSkeletonRules.ChipNotice?
    /// D-43: under a sport page's banner: no header, no scroll view of its own.
    let embedded: Bool
    /// D-43: the league the sport page's banner selected (its lead, tour and matches first; the other leagues' below).
    let scope: CricketLeagueScope?
    /// What shows when the page has nothing for that league: its C-R games.
    let fallback: AnyView?
    /// M5: the full list asked for ("All N matches ›").
    var list: SportListRoute? = nil
    @Environment(\.sportShape) private var shape
    /// 1.8.0 C: the iPad page's layout (nil on the Apple TV and the iPhone).
    @Environment(\.sportPadPage) private var padPage
    /// 1.8.0 C8: Also today's full list as a card (iPad), and the match pressed in it (opened once the card has gone).
    @State private var padList = false
    @State private var padPending: CricketOther?

    init(app: AppModel, browse: BrowseModel, embedded: Bool = false, scope: CricketLeagueScope? = nil, fallback: AnyView? = nil,
         list: SportListRoute? = nil) {
        self.list = list
        self.app = app
        self.browse = browse
        self.embedded = embedded
        self.scope = scope
        self.fallback = fallback
        self.model = browse.cricketPage
        self.preferences = browse.f1Page
        self.appState = app
        self.recordingStore = browse.recordingStore
    }

    private var wide: Bool {
        #if os(tvOS)
        !narrow
        #else
        sizeClass == .regular && !narrow
        #endif
    }

    /// The iPhone: the scoreboard's columns and the actions fit its width.
    private var compact: Bool {
        #if os(tvOS)
        false
        #else
        sizeClass == .compact
        #endif
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .pigPageBackdrop(unless: embedded)
        #if os(iOS)
        .navigationTitle("Cricket")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .whileVisible { await model.keepFresh(preferences: preferences) }
        .sportRecordFlow(flow, app: app)
        .accessibilityIdentifier("cricket.page")
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if embedded {
            // A container, so the page's identifier is not copied onto each of its texts (the sport page names it).
            stack(now: now).accessibilityElement(children: .contain)
        } else {
            ScrollView(.vertical) { stack(now: now) }
                .scrollClipDisabled()
                .defaultFocus($focus, .primary)
        }
    }

    @ViewBuilder
    private func stack(now: Date) -> some View {
        let spoilerFree = SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: nil, page: pageHidesSpoilers)
        // #280: the page's state; `available: false` is "not available right now" (before, it spun for ever).
        let state = model.state(label: "Cricket")
        VStack(alignment: .leading, spacing: CricketMetrics.spacing) {
            if !embedded { header }
            if state.isStale {
                PigStaleNotice(since: state.staleSince, retry: retry, identifier: "cricket.stale")
            }
            if case .loading = state {
                if scope != nil { SportSkeletonPlaceholder() } else { SportLeaguePlaceholder(kind: .cricket) }
            } else if let failure = state.failure {
                PigErrorState(failure: failure, retry: retry, identifier: "cricket.error", schedule: model.schedule)
            } else if let scope, let raw = model.page, raw.available {
                scoped(CricketLeagueFilter.apply(CricketPageText.visible(raw, spoilerFree: spoilerFree), scope: scope),
                       scope: scope, now: now, spoilerFree: spoilerFree)
            } else if let raw = model.page, raw.available, raw.lead != nil || !raw.others.isEmpty {
                let page = CricketPageText.visible(raw, spoilerFree: spoilerFree)
                if wide {
                    HStack(alignment: .top, spacing: CricketMetrics.columnGap) {
                        leadBlock(page, now: now, spoilerFree: spoilerFree).frame(maxWidth: .infinity, alignment: .topLeading)
                        if let series = page.series, !series.matches.isEmpty {
                            seriesPanel(series, lead: page.lead, now: now, spoilerFree: spoilerFree).frame(width: CricketMetrics.sideWidth)
                        }
                    }
                } else {
                    leadBlock(page, now: now, spoilerFree: spoilerFree)
                    if let series = page.series, !series.matches.isEmpty {
                        seriesPanel(series, lead: page.lead, now: now, spoilerFree: spoilerFree)
                    }
                }
                if !page.others.isEmpty { others(page.others, now: now) }
            } else {
                nothingOn
            }
        }
        #if os(iOS)
        .padding(wide ? PigSpacing.section : PigSpacing.l)
        #endif
    }

    // MARK: One league (D-43)

    /// The selected league: its lead's scoreboard (innings by column) and days beside its tour, then its other matches; its
    /// C-R games when the page has nothing for it. Never another league's matches (#212).
    @ViewBuilder
    private func scoped(_ page: CricketLeagueFilter.Scoped, scope: CricketLeagueScope, now: Date, spoilerFree: Bool) -> some View {
        // Round 50: the skeleton on every screen (phase 3); M5: the full list of the league's matches.
        if list?.kind == .matches {
            allMatches(page, scope: scope, now: now)
        } else {
            skeleton(page, scope: scope, now: now, spoilerFree: spoilerFree)
        }
    }

    /// Round 50 (board R50TvCricket): the strip is the Test's days (else the tour's matches), the main area the scoreboard
    /// with its batters line and actions, then the league's other matches today (two columns of two); the side the tour.
    @ViewBuilder
    private func skeleton(_ page: CricketLeagueFilter.Scoped, scope: CricketLeagueScope, now: Date, spoilerFree: Bool) -> some View {
        let label = SportLabels.label(scope.league, in: scope.labels)
        let periods = page.lead.map { CricketSkeletonRules.periods($0, series: page.series, server: page.periods,
                                                                     chosen: browse.sportNavigation.periods[scope.league]) } ?? []
        SportSkeletonLayout {
            if let lead = page.lead {
                SportStrip(title: lead.label ?? lead.competition ?? label, detail: [lead.venue, lead.city].compactMap { $0 }.first,
                           chipsAct: CricketSkeletonRules.chipsAct(periods),
                           acting: CricketSkeletonRules.actingChips(periods, series: page.series, front: browse.sportFront.front,
                                                                    now: now),
                           periods: periods, selected: periods.first(where: \.selected)?.key, now: now, focus: $skeletonFocus) { period in
                    choose(period, series: page.series, league: scope.league)
                }
                if let notice = chipNotice, let period = periods.first(where: { $0.key == notice.key }) {
                    HStack(spacing: PigSpacing.m) {
                        SportSkeletonNote(text: notice.text, identifier: "cricket.chip.notice")
                        if notice.retry {
                            Button("Try again") { choose(period, series: page.series, league: scope.league) }
                                .buttonStyle(PigPrimaryButtonStyle())
                                .accessibilityIdentifier("cricket.chip.retry")
                        }
                    }
                }
                SportHeadingLine(title: [lead.label ?? lead.competition ?? label, lead.day].compactMap { $0 }.joined(separator: " · "),
                                 note: spoilerFree ? nil : lead.seriesLine, identifier: "cricket.lead.title")
                    .padding(.top, SportSkeletonMetrics.gapAbove)
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    scoreboard(lead, spoilerFree: spoilerFree)
                    actions(lead, now: now)
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("cricket.lead.\(lead.id)")
            }
            if !page.mine.isEmpty {
                let picked = CricketSkeletonRules.others(page.mine, phone: shape == .phone)
                let shown = picked.shown
                SportHeadingLine(title: page.lead == nil ? label : "Also today", note: competitions(page.mine),
                                 identifier: "cricket.alsoToday.heading")
                    .padding(.top, page.lead == nil ? 0 : SportSkeletonMetrics.gapAbove)
                SportTwoColumns {
                    otherColumn(shape == .phone ? shown : Array(shown.prefix(2)), now: now)
                } right: {
                    otherColumn(shape == .phone ? [] : Array(shown.dropFirst(2)), now: now)
                }
                .padding(.top, SportSkeletonMetrics.headingGap)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("cricket.alsoToday")
                if let total = picked.more, padPage != nil {
                    // 1.8.0 C8: on the iPad a rose link right-aligned below Also today (never a row); its card holds them all.
                    SportPadAllLink(text: SportSkeletonText.moreLabel(total, noun: "matches"), identifier: "cricket.alsoToday.all") {
                        padList = true
                    }
                    .padding(.top, CGFloat(SportPadPageLayout.gap))
                } else if let total = picked.more {
                    Button {
                        // 1.12.0 (item 9, Q3 A): on the TV the row opens Also today as a card; over ~45 a page.
                        if SportListCardRules.opensOnTV(page.mine.count) { padList = true; return }
                        browse.sportNavigation.path.append(SportRoute(sport: "Cricket", list: SportListRoute(league: scope.league, kind: .matches)))
                    } label: {
                        SportMoreRowLabel(text: SportSkeletonText.moreLabel(total, noun: "matches"), height: SportSkeletonMetrics.listRow)
                    }
                    .sportRowButton()
                    .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                    .padding(.top, PigSpacing.xs)
                    .accessibilityIdentifier("cricket.alsoToday.all")
                }
            }
            if page.isEmpty {
                if let fallback { fallback } else { nothingOn }
            }
        } side: {
            if let series = page.series, !series.matches.isEmpty {
                // M2: the server's `series.hidden` hides the results with the account's switch off, and says why.
                SportHeadingLine(title: "Tour", note: series.hidden && !spoilerFree ? SportSkeletonFields.hiddenText(page.spoiler?.reason)
                                    : series.season?.replacingOccurrences(of: "/", with: "–"), identifier: "cricket.tour.heading")
                seriesPanel(series, lead: page.lead, now: now, spoilerFree: spoilerFree || series.hidden)
                    .padding(.top, SportSkeletonMetrics.stripGap)
            }
        }
        .task(id: scope.league) {
            guard !skeletonOpened else { return }
            try? await Task.sleep(for: .milliseconds(250))
            skeletonOpened = true
            // N4: the live other match, else a followed team's next, else the first row; never a chip.
            if let id = SportSkeletonText.arrival(page.mine, id: \.id, key: { other in
                SportSkeletonText.PickKey(start: other.nextStart ?? other.start ?? 0, followed: other.teams.contains { isFollowed($0.name) },
                                          phase: other.status == .live ? .live : other.status == .done ? .finished : .upcoming)
            }) { skeletonFocus = .row(id) }
            _ = periods
        }
        .sportPadListCover(isPresented: $padList, onDismiss: {
            guard let other = padPending else { return }
            padPending = nil
            select(other)
        }) {
            #if os(tvOS)
            // 1.12.0 (item 9, Q3 A): the TV's Also today as a card in columns (live first, across).
            SportTVListCard(kicker: SportLabels.label(scope.league, in: scope.labels),
                            title: SportSkeletonText.moreLabel(page.mine.count, noun: "matches"), items: page.mine,
                            live: { $0.status == .live }, upcoming: { $0.status != .live && $0.status != .done },
                            start: { $0.nextStart ?? $0.start ?? 0 }) { other in
                skeletonOtherRow(other, now: now, onPress: { padPending = other; padList = false })
            }
            .environment(\.sportShape, shape)
            #else
            SportPadListCard(title: SportLabels.label(scope.league, in: scope.labels), items: page.mine,
                             rowHeight: CGFloat(SportPadPageLayout.gameRow), close: { padList = false }) { other in
                skeletonOtherRow(other, now: now, onPress: { padPending = other; padList = false })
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

    /// Round 2 M2: a series match's chip opens its match as its row would: its front card (Watch, Record), its
    /// recording once over. (A Test's day chips are status only: the scoreboard is the lead's day.)
    private func choose(_ period: SportPeriod, series: CricketSeries?, league: String) {
        guard let press = CricketSkeletonRules.seriesPress(period, series: series, front: browse.sportFront.front,
                                                           now: Date()) else { return }
        chipNotice = nil
        guard press.finished else {
            SportCardActions.select(card: press.card, event: nil, app: app, presenter: presenter, cardID: press.cardID,
                                    finished: false)
            return
        }
        // Validation: looked up fresh at the press (never a snapshot); what played nothing is said, shown and spoken.
        Task {
            guard let result = await SportGamePress.playFinishedReporting(gameId: press.cardID, app: app),
                  let notice = CricketSkeletonRules.chipNotice(result, key: period.key) else { return }
            chipNotice = notice
            AccessibilityNotification.Announcement(notice.text).post()
        }
    }

    /// M5: the league's every other match today ("All N matches ›"), in the full list's columns.
    private func allMatches(_ page: CricketLeagueFilter.Scoped, scope: CricketLeagueScope, now: Date) -> some View {
        let columns = shape.fullList(page.mine)
        return VStack(alignment: .leading, spacing: SportSkeletonMetrics.stripGap) {
            SportHeadingLine(title: SportLabels.label(scope.league, in: scope.labels), identifier: "sport.list.heading")
            // Round 2 M5: past the height it is given, a bounded scroll (its match rows take focus as they are).
            SportBounded(identifier: "sport.list.scroll") { _ in
                HStack(alignment: .top, spacing: SportSkeletonMetrics.columnGap) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        otherColumn(column, now: now).frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            .tvFocusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.list.cricket")
    }

    private func otherColumn(_ list: [CricketOther], now: Date) -> some View {
        Group {
            if !list.isEmpty {
                SportSkeletonCard {
                    ForEach(Array(list.enumerated()), id: \.element.id) { offset, other in
                        if offset > 0 { SportRowLine() }
                        skeletonOtherRow(other, now: now)
                    }
                }
            }
        }
    }

    /// Round 50: an "Also today" match as a skeleton row; its status in two short lines ("Resumes" / "Sat 10:30 am"),
    /// never cut (CricketSkeletonRules.otherStatus).
    /// `onPress`: 1.8.0 C8, a row in the full list's card (closes the card first; the match opens once it has gone).
    private func skeletonOtherRow(_ other: CricketOther, now: Date, onPress: (() -> Void)? = nil) -> some View {
        let event = CricketPageText.event(other)
        let sides = other.teams.enumerated().map { index, team in
            SportSkeletonSide(name: team.name, logo: team.logo, score: index < other.scores.count ? other.scores[index] : nil,
                              followed: isFollowed(team.name))
        }
        return Button { if let onPress { onPress() } else { select(other) } } label: {
            SportSkeletonRowLabel(sides: sides, league: "Cricket",
                                  status: CricketSkeletonRules.otherStatus(other, channel: event.best?.name, now: now),
                                  client: browse.client)
        }
        .sportRowButton()
        .contextMenu { if other.status != .done { SportCardMenu(flow: flow, game: nil, event: event, card: other.card) } }
        // 1.12.0 (item 9): a row in the list's card has its own key, so the page's row under the card never claims it.
        .focused($skeletonFocus, equals: .row(onPress == nil ? other.id : SportListCardRules.cardKey(other.id)))
        .accessibilityIdentifier("cricket.other.\(other.id)")
    }

    @ViewBuilder
    private func legacyScoped(_ page: CricketLeagueFilter.Scoped, scope: CricketLeagueScope, now: Date, spoilerFree: Bool) -> some View {
        let label = SportLabels.label(scope.league, in: scope.labels)
        if let lead = page.lead {
            SportColumns.layout(narrow: !wide, spacing: CricketMetrics.columnGap).callAsFunction {
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    // B2: "1st Test · Perth" with the series line quieter after it ("NZ lead by 31 · 7 wickets left").
                    // #211: the whole line (it wraps to a second line rather than cutting the series words).
                    HStack(alignment: .firstTextBaseline, spacing: PigSpacing.m) {
                        Text([lead.label ?? lead.competition ?? label, lead.venue].compactMap { $0 }.joined(separator: " · "))
                            .font(SportB2Metrics.moduleTitle).lineLimit(1).layoutPriority(1)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("cricket.lead.title")
                        if !spoilerFree, let series = lead.seriesLine {
                            Text(series).font(SportB2Metrics.moduleNote).foregroundStyle(.secondary)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        pill(lead, now: now).fixedSize()
                    }
                    scoreboard(lead, spoilerFree: spoilerFree)
                    days(lead, now: now)
                    actions(lead, now: now)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                if let series = page.series, !series.matches.isEmpty {
                    seriesPanel(series, lead: lead, now: now, spoilerFree: spoilerFree)
                        .sportSideWidth(CricketMetrics.sideWidth, narrow: !wide)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("cricket.lead.\(lead.id)")
        }
        if !page.mine.isEmpty {
            // B2: the league's other matches as rows, 52 pt below the scoreboard and tour.
            alsoToday(page.lead == nil ? label : "Also today", page.mine, now: now)
                .padding(.top, page.lead == nil ? 0 : SportB2Metrics.sectionGap - CricketMetrics.spacing)
        }
        if page.isEmpty {
            if let fallback { fallback } else { nothingOn }
        }
    }

    /// B2: the matches as two-line rows (teams and scores, then the status and channel), three cards across on the
    /// television, two on an iPad, one on the iPhone.
    private func alsoToday(_ title: String, _ list: [CricketOther], now: Date) -> some View {
        let columns = SportPageLayout.split(list, columns: compact ? 1 : wide ? 3 : 2)
        return VStack(alignment: .leading, spacing: PigSpacing.m) {
            SportModuleTitle(title: title, note: competitions(list))
            HStack(alignment: .top, spacing: SportB2Metrics.rowGap) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    SportRowsCard {
                        ForEach(Array(column.enumerated()), id: \.element.id) { offset, other in
                            if offset > 0 { Divider().overlay(Color.pigBorder) }
                            otherRow(other, now: now)
                        }
                    }
                }
                // Fewer matches than columns: the cards keep their width.
                ForEach(0..<max(0, (compact ? 1 : wide ? 3 : 2) - columns.count), id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true)
                }
            }
            .tvFocusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cricket.alsoToday")
    }

    private func otherRow(_ other: CricketOther, now: Date) -> some View {
        let event = CricketPageText.event(other)
        let live = other.status == .live
        let sides = other.teams.enumerated().map { index, team in
            SportRowSide(name: team.name, logo: team.logo, score: index < other.scores.count ? other.scores[index] : nil,
                         followed: isFollowed(team.name))
        }
        let status = SportRowStatus(text: live ? (other.line ?? CricketPageText.otherStatus(other, now: now))
                                        : CricketPageText.otherStatus(other, now: now),
                                    live: live, dim: other.status == .done,
                                    detail: event.best?.name ?? (other.status == .done ? nil : "Not in guide yet"))
        return Button { select(other) } label: {
            SportGameRowLabel(sides: sides, league: "Cricket", status: status, client: browse.client)
        }
        .sportRowButton()
        // #345: the game cards' hold menu (Watch another channel, RECORD, Remind me), while it is not over.
        .contextMenu { if other.status != .done { SportCardMenu(flow: flow, game: nil, event: event, card: other.card) } }
        .accessibilityIdentifier("cricket.other.\(other.id)")
    }

    /// The lead's teams with their innings in columns and the open innings' overs (V2-Cricket-1); spoiler-free: the teams.
    private func scoreboard(_ lead: CricketLead, spoilerFree: Bool) -> some View {
        let board = CricketPageText.scoreboard(lead)
        return VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ForEach(Array(board.headers.enumerated()), id: \.offset) { _, header in
                    Text(header).font(CricketMetrics.otherDetail.weight(.bold)).tracking(1.2).foregroundStyle(.secondary)
                        .frame(width: compact ? 62 : 150, alignment: .trailing)
                }
            }
            ForEach(Array(lead.teams.enumerated()), id: \.offset) { index, team in
                let list = index < lead.innings.count ? lead.innings[index] : []
                let batting = !spoilerFree && list.contains(where: \.current) && lead.status == .live
                HStack(spacing: compact ? PigSpacing.s : PigSpacing.m) {
                    SportBadge(name: team.name, logo: team.logo, league: "Cricket", client: browse.client,
                               size: compact ? 28 : CricketMetrics.badge, ground: .raised)
                    if isFollowed(team.name) {
                        Image(systemName: "star.fill").foregroundStyle(Color.pigAccentText).accessibilityLabel("Your team")
                    }
                    Text(team.name).font(CricketMetrics.team.weight(batting ? .heavy : .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    if !spoilerFree, index < board.rows.count {
                        HStack(spacing: 0) {
                            ForEach(Array(board.rows[index].enumerated()), id: \.offset) { column, text in
                                Text(text ?? "").font(column == board.rows[index].count - 1 ? CricketMetrics.detail : CricketMetrics.score)
                                    .foregroundStyle(column == board.rows[index].count - 1 ? Color.secondary : Color.primary)
                                    .pigFigures().lineLimit(1).frame(width: compact ? 62 : 150, alignment: .trailing)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("cricket.lead.score.\(index)")
                    }
                }
                .padding(.horizontal, PigSpacing.s)
                .frame(minHeight: CricketMetrics.badge + 6)
                .background(isFollowed(team.name) ? Color.pigAccent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .contain)
            }
            Divider().overlay(Color.pigBorder)
            if spoilerFree {
                Label("Scores hidden", systemImage: "eye.slash").font(CricketMetrics.detail)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("cricket.lead.hidden")
            } else if lead.summary != nil || lead.crease != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let summary = lead.summary { Text(summary).font(CricketMetrics.detail.weight(.bold)) }
                    Spacer(minLength: 12)
                    if let crease = CricketPageText.crease(lead.crease) {
                        Text(crease).font(CricketMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(CricketMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: CricketMetrics.radius, style: .continuous))
    }

    /// The account's followed cricket names (any of its leagues), exactly as the page spells them.
    private func isFollowed(_ name: String) -> Bool {
        let names = Set(preferences.preferences.teams.filter { scope?.leagues.contains($0.key) ?? ($0.key == "Cricket") }.flatMap(\.value)
            .map { $0.lowercased() })
        return names.contains(name.lowercased())
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            #if os(tvOS)
            Text("Cricket").font(CricketMetrics.title).accessibilityAddTraits(.isHeader)
            #else
            if wide { Text("Cricket").font(CricketMetrics.title).accessibilityAddTraits(.isHeader) }
            #endif
            Spacer(minLength: 0)
            if let team = preferences.preferences.teams["Cricket"]?.first {
                Label("Following \(team)", systemImage: "star.fill").font(CricketMetrics.chip).lineLimit(1)
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                    .background(Color.pigRaised, in: Capsule())
                    .accessibilityIdentifier("cricket.following")
            }
        }
        .tvFocusSection()
    }

    // MARK: The lead

    @ViewBuilder
    private func leadBlock(_ page: CricketPage, now: Date, spoilerFree: Bool) -> some View {
        if let lead = page.lead {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                HStack(spacing: PigSpacing.m) {
                    Text(CricketPageText.kicker(lead)).font(CricketMetrics.kicker).tracking(2).foregroundStyle(.secondary)
                    pill(lead, now: now)
                }
                Text(CricketPageText.title(lead.teams)).font(CricketMetrics.matchTitle).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("cricket.lead.title")
                Text(CricketPageText.venueLine(lead)).font(CricketMetrics.meta).foregroundStyle(.secondary)
                scores(lead, spoilerFree: spoilerFree).padding(.top, PigSpacing.s)
                days(lead, now: now).padding(.top, PigSpacing.xs)
                actions(lead, now: now).padding(.top, PigSpacing.s)
            }
        } else {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                Text("No match to lead with").font(CricketMetrics.cardTitle)
                Text("Nothing is live or coming up for the teams you follow.").font(CricketMetrics.meta).foregroundStyle(.secondary)
            }
        }
    }

    private func pill(_ lead: CricketLead, now: Date) -> some View {
        let text = CricketPageText.pill(lead, now: now)
        let live = lead.status == .live
        return Text(text).font(CricketMetrics.kicker).tracking(1)
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
            .foregroundStyle(live ? Color.pigOnStatus : lead.status == .done ? Color.secondary : Color.pigAccentText)
            .background {
                if live { Capsule().fill(Color.pigDanger) }
                else if lead.status == .done { Capsule().fill(Color.pigRaised) }
                else { Capsule().fill(Color.pigSelection) } // S7: a tint, never an outline
            }
            .accessibilityIdentifier("cricket.lead.pill")
    }

    private func scores(_ lead: CricketLead, spoilerFree: Bool) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            ForEach(Array(lead.teams.enumerated()), id: \.offset) { index, team in
                let list = index < lead.innings.count ? lead.innings[index] : []
                let batting = list.contains(where: \.current)
                HStack(spacing: compact ? PigSpacing.s : PigSpacing.m) {
                    SportBadge(name: team.name, logo: team.logo, league: "Cricket", client: browse.client,
                               size: compact ? 28 : CricketMetrics.badge, ground: .raised)
                    Text(team.name).font(CricketMetrics.team.weight(batting && !spoilerFree ? .heavy : .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    if !spoilerFree {
                        if let note = CricketPageText.battingNote(list, status: lead.status) {
                            Text(note).font(CricketMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if let score = CricketPageText.innings(list) {
                            Text(score).font(CricketMetrics.score).pigFigures().lineLimit(1)
                                .accessibilityIdentifier("cricket.lead.score.\(index)")
                        }
                    }
                }
                .frame(minHeight: CricketMetrics.badge)
                .accessibilityElement(children: .combine)
            }
            Divider().overlay(Color.pigBorder)
            if spoilerFree {
                Label("Scores hidden", systemImage: "eye.slash").font(CricketMetrics.detail)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("cricket.lead.hidden")
            } else if lead.summary != nil || lead.crease != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let summary = lead.summary { Text(summary).font(CricketMetrics.detail.weight(.bold)) }
                    Spacer(minLength: 12)
                    if let crease = CricketPageText.crease(lead.crease) {
                        Text(crease).font(CricketMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(CricketMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: CricketMetrics.radius, style: .continuous))
    }

    @ViewBuilder
    private func days(_ lead: CricketLead, now: Date) -> some View {
        if lead.days.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: PigSpacing.s) {
                    ForEach(lead.days) { day in
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            Text("Day \(day.number)").font(CricketMetrics.dayLabel).pigFigures()
                            Text(CricketPageText.daySub(day, lead: lead, now: now)).font(CricketMetrics.daySub)
                                .foregroundStyle(day.state == .live ? Color.pigOnStatus : Color.secondary).lineLimit(1)
                        }
                        .foregroundStyle(day.state == .live ? Color.pigOnStatus : Color.pigText)
                        .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                        .frame(minWidth: CricketMetrics.dayWidth, alignment: .leading)
                        .background { dayBackground(day.state) }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("cricket.day.\(day.number).\(day.state.rawValue)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityLabel("Match days")
        }
    }

    @ViewBuilder
    private func dayBackground(_ state: CricketDay.State) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        switch state {
        case .live: shape.fill(Color.pigDanger)
        case .next: shape.fill(Color.pigSelection) // S7: a tint, never an outline
        case .done: shape.fill(Color.pigRaised)
        case .later: shape.fill(Color.pigSurface)
        }
    }

    @ViewBuilder
    private func actions(_ lead: CricketLead, now: Date) -> some View {
        let event = CricketPageText.event(lead)
        let offered = CricketPageText.actions(lead, now: now, pendingEventID: appState.pendingWatch?.eventID)
            // 1.12.0 (item 12, Q7 B): no Other channels on Apple TV (the player's Quality list is the choice there).
            .filter { $0 != .otherChannels || (presenter != nil && SportPage.offersChoice) }
        // iPhone: one under the other (the labels would not fit side by side).
        let layout = !compact ? AnyLayout(HStackLayout(spacing: PigSpacing.m)) : AnyLayout(VStackLayout(alignment: .leading, spacing: PigSpacing.s))
        layout {
            // #347: a finished match plays its recording (by its `card`), when there is one; never its channels.
            if CricketPageText.playsRecording(card: lead.card, finished: lead.status == .done, recordings: recordingStore.recordings) {
                let recording = Button(CricketPageText.playRecording, systemImage: "play.fill") { SportGamePress.playFinished(gameId: lead.card, app: app) }
                if embedded { recording.pigSecondaryButton().focused($focus, equals: .primary).accessibilityIdentifier("cricket.action.playRecording") }
                else { recording.pigPrimaryButton().focused($focus, equals: .primary).accessibilityIdentifier("cricket.action.playRecording") }
            }
            ForEach(Array(offered.enumerated()), id: \.offset) { index, action in
                actionButton(action, lead: lead, event: event, primary: index == 0)
            }
            Text(CricketPageText.channelLine(lead, now: now)).font(CricketMetrics.detail).foregroundStyle(.secondary)
                .lineLimit(1).padding(.leading, compact ? 0 : PigSpacing.s)
        }
        .tvFocusSection()
    }

    @ViewBuilder
    private func actionButton(_ action: CricketPageText.Action, lead: CricketLead, event: SportEvent, primary: Bool) -> some View {
        let button = Button(CricketPageText.label(action), systemImage: icon(action)) {
            switch action {
            case .watchLive:
                // Decided again at the press: the page may have been open since before the airing ended.
                if let current = model.page?.lead, CricketPageText.actions(current, now: Date(), pendingEventID: nil).contains(.watchLive) {
                    play(CricketPageText.event(current))
                }
            case .otherChannels: presenter?.open(event, .channels, gameID: lead.card)
            case .cancelRemind: app.cancelPendingWatch()
            // #347: with the match's front card id (every day of a Test carries the same one).
            case .record: app.record(event, card: lead.card)
            }
        }
        // #345 (Codex review): the lead match's hold menu, on its action buttons in both layouts (they are its focusable
        // surface): Watch another channel, RECORD and Remind me, as every game card's.
        .contextMenu { SportCardMenu(flow: flow, game: nil, event: event, card: lead.card) }
        .accessibilityIdentifier("cricket.action.\(identifier(action))")
        if primary && !embedded {
            button.pigPrimaryButton().focused($focus, equals: .primary)
        } else if primary {
            // B2: no rose primary on a sport page (Mark, 8 Dec: fine for now); the first action keeps the focus.
            button.pigSecondaryButton().focused($focus, equals: .primary)
        } else {
            button
        }
    }

    private func icon(_ action: CricketPageText.Action) -> String {
        switch action {
        case .watchLive: return "play.fill"
        case .otherChannels: return "list.bullet"
        case .cancelRemind: return "bell.slash"
        case .record: return "record.circle"
        }
    }

    private func identifier(_ action: CricketPageText.Action) -> String {
        switch action {
        case .watchLive: return "watch"
        case .otherChannels: return "channels"
        case .cancelRemind: return "cancelRemind"
        case .record: return "record"
        }
    }

    private func play(_ event: SportEvent) {
        if let presenter { presenter.play(event) } else { app.playSportEvent(event) }
    }

    // MARK: The series

    private func seriesPanel(_ series: CricketSeries, lead: CricketLead?, now: Date, spoilerFree: Bool) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(series.name ?? "Series").font(CricketMetrics.cardTitle).lineLimit(1)
                Spacer(minLength: 8)
                if let season = series.season {
                    Text(season.replacingOccurrences(of: "/", with: "–")).font(CricketMetrics.detail).foregroundStyle(.secondary)
                }
            }
            ForEach(series.matches) { match in
                seriesRow(match, lead: lead, now: now, spoilerFree: spoilerFree)
            }
        }
        .padding(CricketMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: CricketMetrics.radius + 4, style: .continuous))
    }

    /// A series match's row. #347: a finished one with a recording (by its `card`) is pressed to play it.
    @ViewBuilder
    private func seriesRow(_ match: CricketSeries.Match, lead: CricketLead?, now: Date, spoilerFree: Bool) -> some View {
        if CricketPageText.playsRecording(card: match.card, finished: match.status == .done, recordings: recordingStore.recordings) {
            Button { SportGamePress.playFinished(gameId: match.card, app: app) } label: {
                seriesRowContent(match, lead: lead, now: now, spoilerFree: spoilerFree)
            }
            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: CricketMetrics.radius))
            .accessibilityHint(CricketPageText.playRecording)
            .accessibilityIdentifier("cricket.series.\(match.id)")
        } else {
            seriesRowContent(match, lead: lead, now: now, spoilerFree: spoilerFree)
                .accessibilityIdentifier("cricket.series.\(match.id)")
        }
    }

    private func seriesRowContent(_ match: CricketSeries.Match, lead: CricketLead?, now: Date, spoilerFree: Bool) -> some View {
                let text = CricketPageText.seriesResult(match, lead: lead, spoilerFree: spoilerFree, now: now)
                return HStack(spacing: PigSpacing.m) {
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(match.label ?? "Match").font(CricketMetrics.detail.weight(.bold)).lineLimit(1)
                        if let when = CricketPageText.span(start: match.start, end: match.end) {
                            Text(when).font(CricketMetrics.otherDetail).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if match.current && lead?.status == .live {
                        // S1 (round 50): live is a red dot and red words, never a red badge.
                        HStack(spacing: PigSpacing.xs) {
                            SportLiveDot()
                            Text(text).font(CricketMetrics.otherDetail.weight(.heavy)).foregroundStyle(Color.pigDanger)
                                .lineLimit(1).fixedSize()
                        }
                    } else if match.current {
                        Text(text).font(CricketMetrics.otherDetail.weight(.heavy))
                            .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                            .foregroundStyle(lead?.status == .live ? Color.pigOnStatus : Color.pigAccentText)
                            .background {
                                if lead?.status == .live { Capsule().fill(Color.pigDanger) }
                                else { Capsule().fill(Color.pigSelection) } // S7: a tint, never an outline
                            }
                    } else {
                        Text(text).font(CricketMetrics.otherDetail.weight(.semibold)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing).lineLimit(2)
                    }
                }
                .padding(.vertical, PigSpacing.xs).padding(.horizontal, PigSpacing.xs)
                .frame(minHeight: SportB2Metrics.tourRow) // B2: 60 pt tour rows on the television
                .background(match.current ? Color.pigDanger.opacity(0.08) : .clear)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.pigBorder).frame(height: 1) }
                .accessibilityElement(children: .combine)
    }

    // MARK: Other competitions

    private func others(_ list: [CricketOther], now: Date) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your other competitions · today and next").font(CricketMetrics.cardTitle).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if wide {
                    Text(competitions(list)).font(CricketMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: CricketMetrics.otherWidth), spacing: PigSpacing.m, alignment: .top)], alignment: .leading, spacing: PigSpacing.m) {
                ForEach(list) { other in otherCard(other, now: now) }
            }
            .tvFocusSection()
        }
    }

    private func competitions(_ list: [CricketOther]) -> String {
        var seen: [String] = []
        for name in list.compactMap(\.competition) where !seen.contains(name) { seen.append(name) }
        return seen.joined(separator: " · ")
    }

    private func otherCard(_ other: CricketOther, now: Date) -> some View {
        let event = CricketPageText.event(other)
        let live = other.status == .live
        return Button { select(other) } label: {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text((other.competition ?? "Cricket").uppercased()).font(CricketMetrics.otherDetail.weight(.bold)).tracking(1.2)
                    .foregroundStyle(.secondary).lineLimit(1)
                ForEach(Array(other.teams.enumerated()), id: \.offset) { index, team in
                    HStack(spacing: PigSpacing.s) {
                        Text(team.name).font(CricketMetrics.otherTeam).lineLimit(1)
                        Spacer(minLength: 6)
                        if index < other.scores.count, let score = other.scores[index] {
                            Text(score).font(CricketMetrics.otherScore).pigFigures().lineLimit(1)
                        }
                    }
                }
                if let line = other.line {
                    Text(line).font(CricketMetrics.otherDetail).lineLimit(1)
                }
                HStack(spacing: PigSpacing.s) {
                    Text(CricketPageText.otherStatus(other, now: now)).font(CricketMetrics.otherDetail.weight(live ? .heavy : .semibold))
                        .foregroundStyle(live ? Color.pigDanger : other.status == .scheduled ? Color.pigAccentText : Color.secondary)
                    Spacer(minLength: 6)
                    Text(event.best?.name ?? (other.status == .done ? "" : "Not in guide yet")).font(CricketMetrics.otherDetail)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(CricketMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // S1/S7 (D-85): live is the red status words, no red outline round the card.
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: CricketMetrics.radius))
        // #345: the game cards' hold menu (Watch another channel, RECORD, Remind me), while it is not over.
        .contextMenu { if other.status != .done { SportCardMenu(flow: flow, game: nil, event: CricketPageText.event(other), card: other.card) } }
        .accessibilityIdentifier("cricket.other.\(other.id)")
    }

    /// #345: the game cards' one rule (`SportCardRules`, decided at the press): live plays the best of its channels on
    /// air, before it the record page, once over nothing.
    private func select(_ other: CricketOther) {
        // #347: once over, its recording (by its `card`), else nothing.
        guard other.status != .done else { SportGamePress.playFinished(gameId: other.card, app: app); return }
        let event = CricketPageText.event(other)
        switch SportCardRules.select(event, now: Date()) {
        case .watch: if let live = SportCardRules.playable(event, now: Date()) { play(live) }
        case .record: app.record(event, card: other.card)
        case .recordWhenListed, .playRecording, .playRecordingFromStart, .none: break
        }
    }

    // MARK: States

    /// #280 (E1): the league's one action, Open the TV Guide (SportLeagueEmpty).
    private var nothingOn: some View {
        SportLeagueEmpty(app: app, title: PageWords.noCricketTitle, text: PageWords.noCricketText, identifier: "cricket.empty")
    }

    /// Asks again (the preferences first, as every refresh).
    private func retry() async { await model.refresh(preferences: preferences) }
}
