import SwiftUI

// Build 2 D5/D8 (#57): Search is its own tab on the Apple TV (Sport · TV Guide · Recordings · Search · Settings). The
// system search field and keyboard (`.searchable`, so dictation and the Remote app work), then filter pills (All · Teams ·
// Games · Recordings · Channels, each with its count), then one ranked list of 84-high rows: name, a grey detail line,
// and the action Select does (Follow / Following, Watch, Record, Play). Long press: the row's other choices. Before
// typing: this device's recent searches. The search is the same as the header's (GuideSearchPage's runner: the server's
// index, or the loaded guide on an older server); a result's page is pushed on the tab's own stack, as AppSearchHost does.

// MARK: Pure (tested: SearchTabListTests)

/// The tab's filter pills, in the order drawn. Programmes have no pill: they show under All only.
nonisolated enum SearchTabFilter: String, CaseIterable, Identifiable, Sendable {
    case all, teams, games, recordings, channels
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .teams: "Teams"
        case .games: "Games"
        case .recordings: "Recordings"
        case .channels: "Channels"
        }
    }

    /// The one kind the pill shows; nil: every kind (All).
    var section: LibrarySearchSection? {
        switch self {
        case .all: nil
        case .teams: .teams
        case .games: .games
        case .recordings: .recordings
        case .channels: .channels
        }
    }
}

/// One row of the tab's list.
nonisolated enum SearchTabItem: Identifiable, Sendable {
    case team(LibrarySearchTeam)
    case game(SportEvent)
    case recording(Recording)
    case channel(GuideChannel)
    case programme(GuideSearchHit)

    var id: String { "\(section.rawValue).\(ownID)" }

    /// The item's id within its kind.
    var ownID: String {
        switch self {
        // Codex on build 2: a team is keyed by its league too (the same team id can come back from two competitions).
        case .team(let team): "\(team.league)|\(team.id)"
        case .game(let event): event.id
        case .recording(let recording): String(recording.id)
        case .channel(let channel): channel.id
        case .programme(let hit): hit.id
        }
    }

    var section: LibrarySearchSection {
        switch self {
        case .team: .teams
        case .game: .games
        case .recording: .recordings
        case .channel: .channels
        case .programme: .programmes
        }
    }

    /// The row's title.
    var name: String {
        switch self {
        case .team(let team): team.name
        case .game(let event): event.title
        case .recording(let recording): recording.title
        case .channel(let channel): channel.name
        case .programme(let hit): hit.programme.title
        }
    }
}

/// What Select does on a row: its word at the row's trailing edge.
nonisolated enum SearchTabAction: String, Equatable, Sendable {
    case follow, following, watch, record, play

    var word: String {
        switch self {
        case .follow: "Follow"
        case .following: "Following"
        case .watch: "Watch"
        case .record: "Record"
        case .play: "Play"
        }
    }
}

/// The pills' counts, the filter, the ranking of All and each row's action.
nonisolated enum SearchTabList {
    /// The kinds' order in the list (ties after the match and live tiers).
    static let kindOrder: [LibrarySearchSection] = [.teams, .games, .recordings, .channels, .programmes]

    /// The pill's count: its kind's results; All counts every kind, programmes included.
    static func count(_ filter: SearchTabFilter, in results: LibrarySearchResults?) -> Int {
        guard let results else { return 0 }
        if let section = filter.section { return results.count(section) }
        return LibrarySearchSection.allCases.reduce(0) { $0 + results.count($1) }
    }

    /// "Teams · 3", "Channels · 0".
    static func pillTitle(_ filter: SearchTabFilter, count: Int) -> String { "\(filter.title) · \(count)" }

    /// A kind with no results stays as a pill but cannot be focused; All always can.
    static func isFocusable(_ filter: SearchTabFilter, count: Int) -> Bool { filter == .all || count > 0 }

    /// The filter shown: the chosen one, or All when the chosen kind has nothing for this query.
    static func effective(_ filter: SearchTabFilter, in results: LibrarySearchResults?) -> SearchTabFilter {
        isFocusable(filter, count: count(filter, in: results)) ? filter : .all
    }

    /// Every result, kind by kind in `kindOrder`, each kind in the server's order.
    static func items(_ results: LibrarySearchResults) -> [SearchTabItem] {
        kindOrder.flatMap { section -> [SearchTabItem] in
            switch section {
            case .teams: results.teams.map(SearchTabItem.team)
            case .games: results.games.map(SearchTabItem.game)
            case .recordings: results.recordings.map(SearchTabItem.recording)
            case .channels: results.channels.map(SearchTabItem.channel)
            case .programmes: results.programmes.map(SearchTabItem.programme)
            }
        }
    }

    /// The list for a filter, ranked: a name equal to the query first, then names starting with it, then live games,
    /// then the rest; within a tier by `kindOrder`, and within a kind in the server's order.
    static func rows(_ results: LibrarySearchResults, filter: SearchTabFilter, now: Date) -> [SearchTabItem] {
        let wanted = filter.section
        let query = folded(results.query)
        let ranked = items(results).enumerated()
            .filter { wanted == nil || $0.element.section == wanted }
            .map { (tier: tier($0.element, query: query, now: now),
                    kind: kindOrder.firstIndex(of: $0.element.section) ?? kindOrder.count,
                    index: $0.offset, item: $0.element) }
            .sorted { ($0.tier, $0.kind, $0.index) < ($1.tier, $1.kind, $1.index) }
        return ranked.map(\.item)
    }

    /// 0: the name is the query; 1: it starts with it; 2: a live game; 3: the rest. `query` is folded.
    static func tier(_ item: SearchTabItem, query: String, now: Date) -> Int {
        let name = folded(item.name)
        if !query.isEmpty && name == query { return 0 }
        if !query.isEmpty && name.hasPrefix(query) { return 1 }
        if case .game(let event) = item, isLive(event, now: now) { return 2 }
        return 3
    }

    /// A game is live (Watch) while it is on and has a channel to watch it on.
    /// Codex on build 2: live means a channel airing it now (each channel's own airing, `SportCardRules.playable`).
    static func isLive(_ event: SportEvent, now: Date) -> Bool { SportCardRules.playable(event, now: now) != nil }

    /// What Select does. `followed`: the team is followed (Select unfollows); `canFollow`: its sport is known (Follow is offered);
    /// `scheduled`: the programme is already set to record. nil: the row only opens (a programme) or does nothing.
    static func action(for item: SearchTabItem, now: Date, followed: Bool = false, canFollow: Bool = false,
                       scheduled: Bool = false) -> SearchTabAction? {
        switch item {
        case .team:
            if followed { return .following }
            return canFollow ? .follow : nil
        case .game(let event):
            if isLive(event, now: now) { return .watch }
            return event.end > now ? .record : nil
        case .programme(let hit):
            if hit.programme.isLive(at: now) { return .watch }
            return hit.programme.end > now && !scheduled ? .record : nil
        case .channel:
            return .watch
        case .recording:
            return .play
        }
    }

    /// Case and accents aside, trimmed.
    static func folded(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

nonisolated enum SearchTabMetrics {
    /// A result row (N3).
    static let row: CGFloat = 84
    /// A recent search.
    static let recentRow: CGFloat = 64
}

#if os(tvOS)
// MARK: The tab

/// The Apple TV's Search tab (D5, D8), with its own stack for the pages a result opens.
struct SearchTabPage: View {
    let app: AppModel
    let browse: BrowseModel

    @State private var path: [GuideRoute] = []
    @State private var found = SearchFound()
    @State private var query = ""
    @State private var filter: SearchTabFilter = .all
    /// The server's search (debounced, stale answers dropped), or the loaded guide's on an older server.
    @StateObject private var runner: LibrarySearchRunner
    @State private var recent: [String] = []
    @State private var followBusy: Set<String> = []
    /// What the account follows (Settings › Sport's model, kept in step with it): a team row's star, and what Select does.
    /// nil without the server's `sportFollows`.
    @State private var follows: SportFollows?
    /// The catalogue: the sport of a team whose league the account does not follow yet.
    @State private var catalog = SportCatalog()
    /// Unfollowing a team with "Record every game" on asks whether to keep it (as Settings › Sport does).
    @StateObject private var questions = SportQuestionPresenter()
    /// Why the last Follow or Unfollow pressed here was not saved (shown over the list until the next press).
    @State private var followFailure: String?

    init(app: AppModel, browse: BrowseModel) {
        self.app = app
        self.browse = browse
        _runner = StateObject(wrappedValue: GuideSearchPage.runner(for: browse))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    page
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, PigSpacing.m)
            }
            .scrollClipDisabled()
            .searchable(text: $query, prompt: Text(runner.usesGuide ? "Channel or programme"
                                                                    : "Team, game, programme, channel or recording"))
            .onSubmit(of: .search) { remember() }
            .navigationDestination(for: GuideRoute.self) { destination($0) }
        }
        .onAppear {
            recent = RecentSearches().all
            // Arrival focus: the system search field and keyboard lead the page (N4 exception), so Down from the tab bar lands there.
            // Back from a result's page (or another tab): a search that leaving interrupted runs again.
            runner.resume(query)
        }
        .task {
            guard browse.sportFollowsEnabled else { return }
            // Codex (1.3.1): also a copy that cannot be changed (offline after a failed read or save) is read again.
            if browse.sportFollows.follows == nil || !browse.sportFollows.canEdit { await browse.sportFollows.load() }
            follows = browse.sportFollows.follows
            catalog = browse.sportFollows.catalog
        }
        // 1.3.1: every change to the follows (a save from here or Settings, a load) redraws the stars at once.
        .onReceive(browse.sportFollows.$follows) { if browse.sportFollowsEnabled { follows = $0 } }
        .onReceive(browse.sportFollows.$catalog) { if browse.sportFollowsEnabled { catalog = $0 } }
        .sportQuestions(questions)
        .onChange(of: query) {
            if trimmed.count < LibrarySearchRunner.minimumLength { filter = .all }
            runner.update(query)
        }
        // A guide that was still loading (or failed) is searched as soon as it has channels (the guide's search).
        .onChange(of: browse.guideState.showsContent) { _, ready in if ready && runner.usesGuide { runner.refresh(query) } }
        .onDisappear { runner.cancel() }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var actions: SearchActions { .app(app, browse: browse) }

    // MARK: Page

    @ViewBuilder
    private var page: some View {
        // Only the answer for the query on screen: an earlier query's rows are never shown under a newer one.
        let results = runner.results(for: query)
        let state = PageState.search(query: query, searched: results?.query, found: results.map { !$0.isEmpty } ?? false,
                                     guide: runner.usesGuide ? browse.guideState : .content)
        if trimmed.count < LibrarySearchRunner.minimumLength {
            recentSearches
        } else if state == .loading {
            SearchResultsPlaceholder()
        } else if let failure = state.failure {
            PigErrorState(failure: failure, retry: { await browse.retryGuide() }, identifier: "search.error",
                          schedule: browse.guideStore.schedule)
        } else if state == .empty {
            PigEmptyState(title: PageWords.searchNothingTitle(runner.searched ?? trimmed),
                          text: results?.source == .server ? PageWords.searchNothingAnywhereText : PageWords.searchNothingText,
                          action: PigStateAction(label: PageWords.clearSearch, prominent: false) {
                              query = ""
                          },
                          identifier: "search.empty")
        } else if let results {
            let shown = SearchTabList.effective(filter, in: results)
            pills(results, shown: shown)
            if let followFailure {
                Text(followFailure).font(DetailType.meta).foregroundStyle(Color.pigSecondary)
                    .accessibilityIdentifier("search.followFailure")
            }
            if results.serverFailed {
                Text(PageWords.searchGuideOnly).font(DetailType.meta).foregroundStyle(Color.pigSecondary)
                    .accessibilityIdentifier("search.guideOnly")
            }
            let now = Date()
            LazyVStack(alignment: .leading, spacing: PigSpacing.s) {
                ForEach(SearchTabList.rows(results, filter: shown, now: now)) { item in
                    row(item, now: now)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.list")
            .focusSection()
        }
    }

    /// All · Teams · Games · Recordings · Channels, each with its count; a kind with none cannot be focused.
    private func pills(_ results: LibrarySearchResults, shown: SearchTabFilter) -> some View {
        HStack(spacing: PigSpacing.s) {
            ForEach(SearchTabFilter.allCases) { kind in
                let count = SearchTabList.count(kind, in: results)
                let enabled = SearchTabList.isFocusable(kind, count: count)
                Button(SearchTabList.pillTitle(kind, count: count)) { filter = kind }
                    .buttonStyle(GuideFilterStyle(selected: shown == kind))
                    .pigFigures()
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.55)
                    .accessibilityIdentifier("search.pill.\(kind.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.pills")
        .focusSection()
    }

    // MARK: Recent searches

    /// Before typing (D-66): this device's last searches, newest first; a hint when there are none.
    @ViewBuilder
    private var recentSearches: some View {
        if recent.isEmpty {
            Text(LibrarySearchSection.hint(guideOnly: runner.usesGuide))
                .font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary)
        } else {
            HStack(spacing: PigSpacing.m) {
                Text("Recent searches").font(DetailType.rowDetail.weight(.bold)).foregroundStyle(Color.pigSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Clear") {
                    RecentSearches().clear()
                    recent = []
                }
                .pigSecondaryButton()
                .accessibilityIdentifier("search.recent.clear")
            }
            .focusSection()
            LazyVStack(alignment: .leading, spacing: PigSpacing.s) {
                ForEach(recent, id: \.self) { text in
                    Button { query = text } label: {
                        HStack(spacing: PigSpacing.m) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.pigSecondary)
                            Text(text).font(DetailType.rowTitle).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, PigSpacing.l)
                        .frame(maxWidth: .infinity, minHeight: SearchTabMetrics.recentRow,
                               maxHeight: SearchTabMetrics.recentRow, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row))
                    .accessibilityLabel("Search again for \(text)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.recent")
            .focusSection()
        }
    }

    /// Keeps the query among the recent searches (a submit, or acting on a result).
    private func remember() {
        let text = runner.searched ?? trimmed
        guard text.count >= LibrarySearchRunner.minimumLength else { return }
        recent = RecentSearches().add(text)
    }

    // MARK: Rows

    /// 1.3.1: from the account's follows once they are known (the server's `followed` is from before the search, so an
    /// unfollow made here would never clear it); the search's own flag until then.
    private func isFollowed(_ item: SearchTabItem) -> Bool {
        guard case .team(let team) = item else { return false }
        return LibrarySearchFollow.isFollowed(name: team.name, league: team.league, in: follows, catalog: catalog)
            ?? team.followed
    }

    /// What Select does on a team row: follow (adding its league and sport when not followed) or unfollow.
    private func followToggle(_ item: SearchTabItem) -> LibrarySearchFollow.FollowChange? {
        guard case .team(let team) = item else { return nil }
        return LibrarySearchFollow.toggle(name: team.name, league: team.league, followed: isFollowed(item), follows: follows,
                                          catalog: catalog)
    }

    private func isScheduled(_ item: SearchTabItem) -> Bool {
        guard case .programme(let hit) = item else { return false }
        return browse.activeSchedule(channel: hit.channel, programme: hit.programme) != nil
    }

    private func rowAction(_ item: SearchTabItem, now: Date) -> SearchTabAction? {
        SearchTabList.action(for: item, now: now, followed: isFollowed(item), canFollow: followToggle(item) != nil,
                             scheduled: isScheduled(item))
    }

    /// The grey line: kind, time, league, channel.
    private func detail(_ item: SearchTabItem, now: Date) -> String {
        let parts: [String?]
        switch item {
        case .team(let team):
            parts = ["Team", team.league]
        case .game(let event):
            let when = SearchTabList.isLive(event, now: now)
                ? "Live now"
                : "\(DetailText.day(event.start, now: now)) \(event.start.formatted(date: .omitted, time: .shortened))"
            parts = [when, event.league, event.best?.name]
        case .recording(let recording):
            parts = ["Recording", recording.started.map { DetailText.day($0, now: now) }, recording.channel_name,
                     recording.status == "recording" ? "Recording now" : nil]
        case .channel(let channel):
            // The loaded guide's copy has the schedule (the search's row may not).
            let programmes = browse.guideChannel(id: channel.id)?.programmes ?? channel.programmes
            let current = OnNowRow.make(programmes: programmes, now: now).current
            parts = ["Channel", current.map { "On now: \($0.title)" }]
        case .programme(let hit):
            let when = hit.programme.isLive(at: now)
                ? "On now"
                : "\(DetailText.day(hit.programme.start, now: now)) \(hit.programme.start.formatted(date: .omitted, time: .shortened))"
            parts = ["Programme", when, hit.channel.name]
        }
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// One 84-high row: name (★ and the follow tint for a followed team), the grey line, the action word. Select does
    /// the action (a programme with none opens its page); long press offers the row's other choices.
    private func row(_ item: SearchTabItem, now: Date) -> some View {
        let followed = isFollowed(item)
        let action = rowAction(item, now: now)
        let line = detail(item, now: now)
        return Button { perform(item, action) } label: {
            HStack(spacing: PigSpacing.m) {
                HStack(spacing: PigSpacing.xs) {
                    Text(item.name).font(DetailType.rowTitle).lineLimit(1)
                    if followed {
                        Text("★").font(DetailType.rowTitle).foregroundStyle(Color.pigAccent).accessibilityHidden(true)
                    }
                }
                .layoutPriority(1)
                Text(line).font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                Spacer(minLength: PigSpacing.m)
                if let action {
                    Text(action.word).font(DetailType.rowDetail.weight(.semibold)).foregroundStyle(Color.pigSecondary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: SearchTabMetrics.row, maxHeight: SearchTabMetrics.row, alignment: .leading)
            .background {
                if followed {
                    RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
                        .fill(Color.pigAccent.opacity(SportSkeletonMetrics.followTint))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row))
        .contextMenu { menu(item, now: now) }
        .accessibilityLabel([item.name, followed ? "followed" : nil, line, action?.word]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("search.row.\(item.id)")
    }

    /// Long press: what the row can do besides its action.
    @ViewBuilder
    private func menu(_ item: SearchTabItem, now: Date) -> some View {
        switch item {
        case .team(let team):
            switch followToggle(item) {
            case .follow?:
                Button("Follow \(team.name)", systemImage: "plus") { toggleFollow(team) }
            case .unfollow?:
                Button("Unfollow \(team.name)", systemImage: "minus") { toggleFollow(team) }
            case nil:
                EmptyView()
            }
        case .game(let event):
            if SearchTabList.isLive(event, now: now) {
                Button("Watch", systemImage: "play.fill") {
                    // Only the channels airing it at the press, best first (never one whose airing has ended).
                    guard let onAir = SportCardRules.playable(event, now: Date()) else { return }
                    remember(); actions.watchGame(onAir)
                }
            }
            if event.end > now {
                Button("Record", systemImage: "record.circle") { remember(); actions.recordGame(event) }
            }
        case .programme(let hit):
            Button("Programme details", systemImage: "info.circle") { remember(); open(hit.channel, hit.programme) }
            if hit.programme.isLive(at: now) {
                Button("Watch", systemImage: "play.fill") {
                    guard hit.programme.isLive(at: Date()) else { return }
                    remember(); actions.watchChannel(hit.channel)
                }
            }
            if hit.programme.end > now && !isScheduled(item) {
                Button("Record", systemImage: "record.circle") { remember(); actions.recordProgramme(hit.channel, hit.programme) }
            }
            Button("Channel schedule", systemImage: "list.bullet") { remember(); open(hit.channel) }
        case .channel(let channel):
            Button("Watch", systemImage: "play.fill") { remember(); actions.watchChannel(channel) }
            Button("Channel schedule", systemImage: "list.bullet") { remember(); open(channel) }
        case .recording(let recording):
            Button("Play", systemImage: "play.fill") { remember(); actions.playRecording(recording) }
        }
    }

    private func perform(_ item: SearchTabItem, _ action: SearchTabAction?) {
        switch (item, action) {
        // 1.3.1: Select toggles a team (Following: unfollow; Follow: follow). Before, a followed team's Select did nothing.
        case (.team(let team), .follow?), (.team(let team), .following?):
            toggleFollow(team)
        case (.team, _):
            break
        case (.game(let event), .watch?):
            // Codex on build 2: checked again at the press: a row drawn while the game was on never tunes after it ends.
            guard let onAir = SportCardRules.playable(event, now: Date()) else { return }
            remember()
            actions.watchGame(onAir)
        case (.game(let event), .record?):
            remember()
            actions.recordGame(event)
        case (.game, _):
            break
        case (.programme(let hit), .watch?):
            guard hit.programme.isLive(at: Date()) else { return }
            remember()
            actions.watchChannel(hit.channel)
        case (.programme(let hit), .record?):
            remember()
            actions.recordProgramme(hit.channel, hit.programme)
        case (.programme(let hit), _):
            remember()
            open(hit.channel, hit.programme)
        case (.channel(let channel), _):
            remember()
            actions.watchChannel(channel)
        case (.recording(let recording), _):
            remember()
            actions.playRecording(recording)
        }
    }

    /// Follows or unfollows the team through Settings › Sport's model (its one queued whole-list save); the stars follow
    /// its `follows` (`onReceive`). Decided from the row as shown at the press.
    private func toggleFollow(_ team: LibrarySearchTeam) {
        let item = SearchTabItem.team(team)
        let key = item.ownID
        guard !followBusy.contains(key), let toggle = followToggle(item) else { return }
        remember()
        followBusy.insert(key)
        followFailure = nil
        let model = browse.sportFollows
        Task {
            var change = toggle
            // Codex (1.3.1): a copy that cannot be changed (offline, after a failed read or save) is read again first, and
            // the press is decided again from what the server holds; nothing is sent while it still cannot be changed.
            if !model.canEdit {
                await model.load()
                follows = model.follows
                catalog = model.catalog
                let followed = LibrarySearchFollow.isFollowed(name: team.name, league: team.league, in: model.follows,
                                                              catalog: model.catalog) ?? team.followed
                change = LibrarySearchFollow.toggle(name: team.name, league: team.league, followed: followed,
                                                    follows: model.follows, catalog: model.catalog) ?? toggle
            }
            let done: Bool
            switch change {
            case .follow(let sport, let league):
                done = await model.followTeam(team.name, sport: sport, league: league)
            case .unfollow(let sport, let name):
                done = await model.unfollowTeam(sport, name, ask: questions.ask)
            }
            follows = model.follows
            if !done { followFailure = model.message.isEmpty ? SportFollowSettingsModel.cannotChange : model.message }
            followBusy.remove(key)
        }
    }

    // MARK: Pages (as AppSearchHost)

    private func open(_ channel: GuideChannel) {
        found.keep(channel)
        path.append(.channel(channel.id))
    }

    private func open(_ channel: GuideChannel, _ programme: GuideProgramme) {
        found.keep(channel, programme)
        path.append(.programme(channel: channel.id, start: programme.startTime))
    }

    /// A page's Watch: the pages close, then the player opens (it cannot present over a page).
    private func watch(_ channel: GuideChannel) {
        app.playAfterClosingPages { app.beginPlayback(browse.asChannel(channel), origin: "Search") }
    }

    @ViewBuilder
    private func destination(_ route: GuideRoute) -> some View {
        switch route {
        case .programme(let id, let start):
            if case let (channel, programme)? = found.programme(id: id, start: start, in: browse) {
                ProgrammeDetails(model: browse, presenter: app.presenter, channel: channel, programme: programme,
                                 watch: { watch(channel) }, openSchedule: { open(channel) },
                                 openProgramme: { open(channel, $0) }, pushedFrom: "Search")
            } else {
                missingPage
            }
        case .channel(let id):
            if let channel = found.channel(id: id, in: browse) {
                ChannelPageView(model: browse, presenter: app.presenter, channel: channel, watch: { watch(channel) },
                                openProgramme: { open(channel, $0) }, pushedFrom: "Search")
            } else {
                missingPage
            }
        case .search:
            EmptyView()
        }
    }

    private var missingPage: some View {
        DetailPage(pushedFrom: "Search") {
            Text("This is no longer in the guide.").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
        }
    }
}
#endif
