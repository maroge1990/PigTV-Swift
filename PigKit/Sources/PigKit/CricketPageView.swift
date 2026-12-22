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
// picker are the Sport tab's own, on each channel's airing times (#20). The iPhone's only (Mark, 21 Dec 2026).

#if os(iOS)
private enum CricketMetrics {
    static var title: Font { PigPageHeaderMetrics.title } // #226: the tabs' title style
    static let cardTitle: Font = .title3.bold()
    static let team: Font = .headline
    static let score: Font = .title3.bold()
    static let detail: Font = .subheadline
    static let chip: Font = .subheadline
    static let otherDetail: Font = .footnote
    static let spacing: CGFloat = PigSpacing.l
    static let badge: CGFloat = 34
    static let radius: CGFloat = 16
    static let cardPadding = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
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
    @Environment(\.sportHidesSpoilers) private var pageHidesSpoilers
    private enum Control: Hashable { case primary }
    @FocusState private var focus: Control?
    /// Round 50: the skeleton's focus (strip chips, rows) on the Apple TV.
    @FocusState private var skeletonFocus: SportFocusKey?
    @State private var skeletonOpened = false
    /// Validation: a finished tour chip's press that played nothing says so (no recording, or Try again).
    @State private var chipNotice: CricketSkeletonRules.ChipNotice?
    /// D-43: the league the sport page's banner selected (its lead, tour and matches first; the other leagues' below).
    let scope: CricketLeagueScope
    /// What shows when the page has nothing for that league: its C-R games.
    let fallback: AnyView

    init(app: AppModel, browse: BrowseModel, scope: CricketLeagueScope, fallback: AnyView) {
        self.app = app
        self.browse = browse
        self.scope = scope
        self.fallback = fallback
        self.model = browse.cricketPage
        self.preferences = browse.f1Page
        self.appState = app
        self.recordingStore = browse.recordingStore
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible { await model.keepFresh(preferences: preferences) }
        .sportRecordFlow(flow, app: app)
        .accessibilityIdentifier("cricket.page")
    }

    private func content(now: Date) -> some View {
        let spoilerFree = SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: nil, page: pageHidesSpoilers)
        // #280: the page's state; `available: false` is "not available right now" (before, it spun for ever).
        let state = model.state(label: "Cricket")
        return VStack(alignment: .leading, spacing: CricketMetrics.spacing) {
            if state.isStale {
                PigStaleNotice(since: state.staleSince, retry: retry, identifier: "cricket.stale")
            }
            if case .loading = state {
                SportSkeletonPlaceholder()
            } else if let failure = state.failure {
                PigErrorState(failure: failure, retry: retry, identifier: "cricket.error", schedule: model.schedule)
            } else if let raw = model.page, raw.available {
                skeleton(CricketLeagueFilter.apply(CricketPageText.visible(raw, spoilerFree: spoilerFree), scope: scope), now: now,
                         spoilerFree: spoilerFree)
            } else {
                nothingOn
            }
        }
        .padding(PigSpacing.l)
        // A container, so the page's identifier is not copied onto each of its texts (the sport page names it).
        .accessibilityElement(children: .contain)
    }

    // MARK: One league (D-43)

    /// The selected league (#212: never another league's matches): the strip is the Test's days (else the tour's matches),
    /// then the scoreboard with its batters line and actions, the league's other matches today, and the tour; its C-R games
    /// when the page has nothing for it.
    private func skeleton(_ page: CricketLeagueFilter.Scoped, now: Date, spoilerFree: Bool) -> some View {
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
                SportHeadingLine(title: page.lead == nil ? label : "Also today", note: competitions(page.mine),
                                 identifier: "cricket.alsoToday.heading")
                    .padding(.top, page.lead == nil ? 0 : SportSkeletonMetrics.gapAbove)
                otherColumn(page.mine, now: now)
                    .padding(.bottom, SportSkeletonMetrics.gapAbove)
                    .padding(.top, SportSkeletonMetrics.headingGap)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("cricket.alsoToday")
            }
            if page.isEmpty {
                fallback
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
    private func skeletonOtherRow(_ other: CricketOther, now: Date) -> some View {
        let event = CricketPageText.event(other)
        let sides = other.teams.enumerated().map { index, team in
            SportSkeletonSide(name: team.name, logo: team.logo, score: index < other.scores.count ? other.scores[index] : nil,
                              followed: isFollowed(team.name))
        }
        return Button { select(other) } label: {
            SportSkeletonRowLabel(sides: sides, league: "Cricket",
                                  status: CricketSkeletonRules.otherStatus(other, channel: event.best?.name, now: now),
                                  client: browse.client)
        }
        .sportRowButton()
        .contextMenu { if other.status != .done { SportCardMenu(flow: flow, game: nil, event: event, card: other.card) } }
        .focused($skeletonFocus, equals: .row(other.id))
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
                        .frame(width: 62, alignment: .trailing)
                }
            }
            ForEach(Array(lead.teams.enumerated()), id: \.offset) { index, team in
                let list = index < lead.innings.count ? lead.innings[index] : []
                let batting = !spoilerFree && list.contains(where: \.current) && lead.status == .live
                HStack(spacing: PigSpacing.s) {
                    SportBadge(name: team.name, logo: team.logo, league: "Cricket", client: browse.client,
                               size: 28, ground: .raised)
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
                                    .pigFigures().lineLimit(1).frame(width: 62, alignment: .trailing)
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

    // MARK: The lead

    @ViewBuilder
    private func actions(_ lead: CricketLead, now: Date) -> some View {
        let event = CricketPageText.event(lead)
        let offered = CricketPageText.actions(lead, now: now, pendingEventID: appState.pendingWatch?.eventID)
            // 1.12.0 (item 12, Q7 B): no Other channels on Apple TV (the player's Quality list is the choice there).
            .filter { $0 != .otherChannels || (presenter != nil && SportPage.offersChoice) }
        // iPhone: one under the other (the labels would not fit side by side).
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            // #347: a finished match plays its recording (by its `card`), when there is one; never its channels.
            if CricketPageText.playsRecording(card: lead.card, finished: lead.status == .done, recordings: recordingStore.recordings) {
                Button(CricketPageText.playRecording, systemImage: "play.fill") { SportGamePress.playFinished(gameId: lead.card, app: app) }
                    .pigSecondaryButton().focused($focus, equals: .primary).accessibilityIdentifier("cricket.action.playRecording")
            }
            ForEach(Array(offered.enumerated()), id: \.offset) { index, action in
                actionButton(action, lead: lead, event: event, primary: index == 0)
            }
            Text(CricketPageText.channelLine(lead, now: now)).font(CricketMetrics.detail).foregroundStyle(.secondary)
                .lineLimit(1)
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

    private func competitions(_ list: [CricketOther]) -> String {
        var seen: [String] = []
        for name in list.compactMap(\.competition) where !seen.contains(name) { seen.append(name) }
        return seen.joined(separator: " · ")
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
#endif
