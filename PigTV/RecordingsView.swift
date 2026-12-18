import Combine
import SwiftUI

// D-44 batch 5 (Apple 119, R5-Recordings-*): the Recordings tab. No library: the featured recording across the top
// (Continue, else the newest), the rest as large cards, and Coming up as a slim strip at the bottom whose "All ›" opens
// Scheduled. The iPhone draws the same recordings as a swipeable card stack, with Coming up as a fixed card at the
// bottom that opens Scheduled. What it lists is `RecordingsHome` (pure, tested).

/// Sizes for the Recordings tab.
enum RecordingsMetrics {
    /// S2 (D-85): the strength of the card the rail end cuts (RailHint).
    nonisolated static let hintOpacity: Double = 0.45
    /// S7 (D-85): a clash's warning tint.
    nonisolated static let clashTint: Double = 0.14
    #if os(tvOS)
    static let pagePadding: CGFloat = 40
    static let gap: CGFloat = 28
    static let featuredArtWidth: CGFloat = 760
    static let featuredArtHeight: CGFloat = 428
    static let featuredBadge: CGFloat = 170
    static let cardWidth: CGFloat = 330
    static let cardBadge: CGFloat = 70
    static let spacing: CGFloat = PigSpacing.l
    static let kicker: Font = .system(size: PigType.secondary, weight: .bold)
    static let featuredTitle: Font = .system(size: PigType.hero, weight: .heavy)
    static let featuredMeta: Font = .system(size: PigType.body)
    static let title: Font = .system(size: PigType.body, weight: .semibold)
    static let detail: Font = .system(size: PigType.caption)
    static let strip: Font = .system(size: PigType.caption)
    static let stripLabel: Font = .system(size: PigType.caption, weight: .heavy)
    #else
    static let pagePadding: CGFloat = 20
    /// Codex review of 478 (finding G): the Ready to watch rail's clip reaches this far above and below the rail, so a
    /// lifted (pointer-hovered or pressed) card is never cut at its top or bottom; it is cut at the rail's ends.
    static let railLiftRoom: CGFloat = 40
    static let gap: CGFloat = 18
    static let featuredArtWidth: CGFloat = 500
    static let featuredArtHeight: CGFloat = 282
    static let featuredBadge: CGFloat = 120
    static let cardWidth: CGFloat = 250
    static let cardBadge: CGFloat = 46
    static let spacing: CGFloat = PigSpacing.l
    static let kicker: Font = .caption.weight(.bold)
    static let featuredTitle: Font = .largeTitle.weight(.heavy)
    static let featuredMeta: Font = .callout
    static let title: Font = .subheadline.weight(.semibold)
    static let detail: Font = .caption
    static let strip: Font = .subheadline
    static let stripLabel: Font = .caption.weight(.bold)
    #endif
    static let radius = PigRadius.card
    static let artRatio: CGFloat = 16 / 9
    /// #229 (Mark, 4 Nov 2026): the iPhone's recording card, empty card and Coming up card share one edge, the page
    /// header's (PigPageHeaderMetrics.edge). Before Apple 149 they sat 28, 20 and 12 pt in: three widths.
    static let phoneEdge: CGFloat = 16
    /// The iPhone recording card's height while the first answer loads (a placeholder of the card's size, no jump).
    static let phoneCardHeight: CGFloat = 420
    /// #280: the Coming up strip's and the iPhone's Coming up card's heights, for their placeholders while loading.
    #if os(tvOS)
    static let comingUpStripHeight: CGFloat = 78
    #else
    static let comingUpStripHeight: CGFloat = 52
    #endif
    static let comingUpCardHeight: CGFloat = 84
}

/// Where the Recordings tab's stack goes: Scheduled, or a recording (by id, so a refreshed list keeps the page).
enum RecordingsRoute: Hashable {
    case scheduled
    /// The iPhone's pages under Scheduled's tiles.
    case rules
    case attention
    case recording(Int)
    /// iPad and iPhone: the recordings downloaded to this device.
    case downloads
    /// Round 53 (Apple TV): "All N recordings ›".
    case all
}

/// A recording to play: resumed (the player asks), or the one being made from its start (C-L).
struct RecordingPlay: Identifiable {
    let recording: Recording
    var fromStart = false
    /// #17: near the live edge of the one being made.
    var fromLive = false
    /// 1.5.0 (R1, R4): a finished recording from its start, never asked (Watch on one not started or watched; Start again).
    var fromBeginning = false
    /// 1.5.0 (R4): Resume chosen on the Watch card: from there, never asked again.
    var resumeAt: Double? = nil
    var id: String { "\(recording.id)|\(fromStart)|\(fromLive)|\(fromBeginning)|\(resumeAt ?? -1)" }

    /// R4: the Watch card's choice (nil: Start again, from the beginning).
    static func chosen(_ recording: Recording, resumeAt: Double?) -> RecordingPlay {
        resumeAt.map { RecordingPlay(recording: recording, resumeAt: $0) } ?? RecordingPlay(recording: recording, fromBeginning: true)
    }
}

extension View {
    /// The recording player for a page's own plays (Recordings, a recording's page).
    func recordingPlayerCover(_ playing: Binding<RecordingPlay?>, model: BrowseModel) -> some View {
        fullScreenCover(item: playing) { play in
            RecordingPlayerScreen(recording: play.recording, client: model.client, fromStart: play.fromStart, fromLive: play.fromLive,
                                  fromBeginning: play.fromBeginning, resumeAt: play.resumeAt,
                                  download: play.fromStart || play.fromLive ? nil : RecordingDownloads.shared.media(for: play.recording, client: model.client)) {
                Task { await model.loadRecordings() }
            }
        }
        .closesForOutsidePlay { playing.wrappedValue = nil } // #179
    }
}

/// 1.12.0 (fix 4): the Recordings tab's way back to its home page, as `SportNavigation.showFront()` is Sport's. The page's path and
/// filter are its own @State (they survived a tab switch), so the tab bar (`LibraryView.tabSelected`) bumps a counter and
/// the page, which observes it, resets itself. A counter, not a flag: a second request while on the home page still fires.
@MainActor
final class RecordingsNavigation: ObservableObject {
    @Published private(set) var homeRequests = 0
    func showHome() { homeRequests += 1 }
    /// 1.17.0 (Mock 16, brief default): Recorded's filter lasts for the app's session (a relaunch resets it); the tab's
    /// home request keeps it.
    @Published var recordedFilter = RecordedRules.Filter()
}

struct RecordingsView: View {
    /// Not observed (audit R05): it draws the recordings store and the action state, and nothing else BrowseModel holds.
    let model: BrowseModel
    /// The app's presentation layer: its Undo toast (Apple 122).
    let presenter: AppPresenter
    /// #280: the empty pages' one action, Open the TV Guide (the tab bar's Guide tab).
    var openGuide: () -> Void = {}
    private let store: RecordingsStore
    private let actions: ActionState
    /// 1.12.0 (fix 4): the tab bar's request to show the home page.
    @ObservedObject private var navigation: RecordingsNavigation
    @State private var path: [RecordingsRoute] = RecordingsView.initialPath
    @State private var playing: RecordingPlay?
    /// 1.5.0 (R4): the Watch card on a recording partly watched.
    @State private var asking: WatchAsk?
    /// The Watch press waiting on the server's position; a newer press, or leaving the page, drops it.
    @State private var watchPress: UUID?
    /// S2: the Ready to watch rail's width and its focused card (RailHint).
    @State private var railWidth: CGFloat = 0
    @FocusState private var railFocus: String?
    /// The iPhone's card stack: the recording shown.
    @State private var page: Int?
    /// Round 53, F4 B: the All / Sport / Shows filter (Apple TV); build 2 (D2): its pills are a line under the hero.
    @State private var filter: RecordingsTV.Filter = .all
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// 1.11.0 (iPad, A2): the centred card up (cards never stack: a second replaces the first), and what runs once it
    /// has gone (Watch opens the player or the Resume card only after the card has closed).
    @State private var padCard: RecordingsPadCard?
    @State private var padAfter: (@MainActor () -> Void)?
    #endif

    init(model: BrowseModel, presenter: AppPresenter, openGuide: @escaping () -> Void = {}) {
        self.model = model
        self.presenter = presenter
        self.openGuide = openGuide
        self.store = model.recordingStore
        self.actions = model.actions
        _navigation = ObservedObject(wrappedValue: model.recordingsNavigation)
    }

    /// The offline fixture can open on Scheduled (PIGTV_UI_TEST_RECORDINGS_SECTION=scheduled, DEBUG only).
    private static var initialPath: [RecordingsRoute] {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_SECTION"] == "scheduled" { return [.scheduled] }
        #endif
        return []
    }

    private var shelf: [Recording] { RecordingsHome.shelf(model.recordings, hidden: store.pendingRemovals) }
    private var featured: Recording? { RecordingsHome.featured(shelf) { model.progress(for: $0) } }
    private var cards: [Recording] { RecordingsHome.cards(shelf, featured: featured) }
    private var comingUpEmpty: String { PendingGames.emptyWords(rulesFailed: store.rulesError != nil) }
    private var comingUp: [ScheduledRecording] {
        RecordingsHome.comingUp(model.schedules, hidden: store.pendingRemovals,
                                pending: PendingGames.rows(store.rules, schedules: model.schedules, hidden: store.pendingRemovals, now: Date()))
    }
    /// The game recordings' teams come from the Sport data already loaded (C-R cards).
    private var games: [SportsGame] { model.sportFront.front?.games ?? [] }
    /// A18: the teams the Sport data has logos for, for a recording whose game has left the front page's answer.
    private var knownTeams: [RecordTeam] { RecordingTeams.known(games: games, follows: model.sportFront.front?.follows ?? []) }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                #if os(iOS)
                // 1.11.0 (iPad parity R1-R4): the iPad's own page in both orientations; a compact window keeps the stack.
                // 1.17.0: Recordings › Recorded on the iPad (the iPhone keeps its stack; a Mac-width window its page).
                if compact { stack } else if PadIdiom.isPad { recordedPad } else { wide }
                #else
                if compact { stack } else { recorded }
                #endif
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .pigTabRootBackdrop() // A19: the canvas is pinned behind the tabs on the TV
            .navigationDestination(for: RecordingsRoute.self) { route in
                switch route {
                case .scheduled: ScheduledPage(model: model, presenter: presenter, openGuide: openGuide)
                case .rules, .attention: ScheduledSubpage(model: model, presenter: presenter, route: route)
                case .recording(let id):
                    if let item = model.recordings.first(where: { $0.id == id }) { RecordingView(model: model, presenter: presenter, original: item) }
                case .downloads:
                    #if os(iOS)
                    RecordingDownloadsPage(client: model.client)
                    #else
                    EmptyView()
                    #endif
                case .all:
                    #if os(tvOS)
                    RecordingsTVAllPage(items: tvShelf, progress: { model.progress(for: $0) },
                                        teams: { RecordingTeams.match($0, games: games, known: knownTeams) },
                                        league: { RecordingsTV.league($0, games: games) }, client: model.client, open: open)
                    #else
                    EmptyView()
                    #endif
                }
            }
            // Build 31: only when older than a minute. The tvOS remote has no pull-to-refresh, so there it reloads on
            // every appearance (anything older than 10 s).
            #if os(tvOS)
            .task { await model.loadRecordingsIfStale(maxAge: 10) }
            #else
            .task { await model.loadRecordingsIfStale() }
            #endif
            // 1.4.2 (item 9): the rules, for the games waiting for their channel in Coming up.
            .task { await model.reloadRules() }
            // Review F6: while the page is on screen it keeps itself current, quietly; it stops when it is not visible.
            .whileVisible {
                while !Task.isCancelled {
                    let wait = RecordingsRows.refreshInterval(recordings: model.recordings, schedules: model.schedules, now: Date())
                    model.notePolls(recordingsAfter: .seconds(wait), guideAfter: nil) // #280: a failed page's countdown
                    do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    // #239: through the shared staleness check (AppFreshness may have just loaded them)
                    await model.loadRecordingsIfStale(maxAge: max(1, wait - 1), quietly: true)
                    // 1.4.2 (Codex round 1): the rules too, so a game rule made or removed elsewhere shows in Coming up
                    await model.reloadRules()
                }
            }
            #if os(iOS)
            // 1.11.0 (A3): no header row on the iPad; the pig sits on the tab line, top-left.
            .overlay(alignment: .topLeading) { if PadIdiom.isPad && !compact && path.isEmpty { SportPadPig() } }
            #endif
            .recordingPlayerCover($playing, model: model)
            .watchAskPopUp($asking) { recording, resumeAt in playing = RecordingPlay.chosen(recording, resumeAt: resumeAt) }
            .onDisappear { watchPress = nil }
            // 1.12.0 (fix 4): selecting the tab (coming back, or again while on it) shows the home page: no pushed page, the
            // All filter, the iPhone's first card, no Watch card open.
            .onChange(of: navigation.homeRequests) {
                path = []
                filter = .all
                page = nil
                asking = nil
            }
        }
    }

    /// iPad and iPhone: Downloads in the header once anything is downloaded (or downloading) on this device.
    @ViewBuilder
    private var downloadsButton: some View {
        #if os(iOS)
        // Also when the downloads list could not be read (Codex round 8 of #374): its page says why.
        if let scope = RecordingDownloads.scope(model.client),
           RecordingDownloads.shared.manifestUnreadable || !RecordingDownloads.shared.list(scope: scope).isEmpty {
            Button { path.append(.downloads) } label: { Label("Downloads", systemImage: "arrow.down.circle") }
                .accessibilityIdentifier("recordings.downloads")
        }
        #endif
    }

    /// Apple 121: View recording is a page on the tab's stack.
    private func open(_ item: Recording) { path.append(.recording(item.id)) }

    /// 1.5.0 (R1, R4): Watch: partly watched asks first (the card), else from the start at once.
    private func watch(_ item: Recording) {
        let press = UUID()
        watchPress = press
        let deletes = model.deletesBegun(for: item.id)
        Task {
            let start = await model.watchStart(item)
            // Codex validate of round 2 (medium): nothing opens for one deleted (or left) meanwhile.
            guard watchPress == press, model.deletesBegun(for: item.id) == deletes, !model.isBeingRemoved(item),
                  model.recordings.contains(where: { $0.id == item.id }) else { return }
            watchPress = nil
            switch start {
            case .fromStart: playing = RecordingPlay(recording: item, fromBeginning: true)
            case .ask(let position): asking = WatchAsk(recording: item, position: position)
            }
        }
    }

    /// #280: what the page shows (the model's answer, not worked out here): the list is empty when nothing is recorded.
    private var state: PageState { model.recordingsState(isEmpty: shelf.isEmpty) }

    private var isEmptyState: Bool {
        switch state {
        case .empty, .emptyStale: true
        default: false
        }
    }

    @ViewBuilder
    private var status: some View {
        if state.isStale {
            PigStaleNotice(since: state.staleSince, retry: { await model.loadRecordings() }, identifier: "recordings.stale")
                .padding(.horizontal, compact ? RecordingsMetrics.phoneEdge : RecordingsMetrics.pagePadding)
        }
        if let message = model.actionMessage {
            Text(message).font(.callout).foregroundStyle(.secondary).padding(.horizontal, RecordingsMetrics.pagePadding)
        }
        if let error = model.actionError {
            Text(error).foregroundStyle(.secondary).padding(.horizontal, RecordingsMetrics.pagePadding)
        }
    }

    // MARK: Recorded (1.17.0, Apple TV and iPad)

    private var hasContent: Bool {
        switch state {
        case .content, .stale: true
        default: false
        }
    }

    private var recurringCount: Int { ScheduledRows.rules(store.rules, hidden: store.pendingRemovals).count }

    /// Under the header when there is no library: the placeholder, the error, or the empty page (item 9: no hint line).
    @ViewBuilder
    private var recordedOther: some View {
        switch state {
        case .loading:
            RecordingsPlaceholder()
        case .failed(let failure):
            PigErrorState(failure: failure, retry: { await model.loadRecordings() }, identifier: "recordings.error",
                          schedule: store.schedule)
                .pigStateFillsPage()
        case .empty, .emptyStale:
            RecordingsEmpty(openGuide: openGuide).pigStateFillsPage()
        case .content, .stale:
            EmptyView()
        }
    }

    /// The stale notice under the library, once there is one.
    @ViewBuilder
    private var recordedNotice: some View {
        if state.isStale {
            PigStaleNotice(since: state.staleSince, retry: { await model.loadRecordings() }, identifier: "recordings.stale")
                .padding(.horizontal, RecordingsMetrics.pagePadding).padding(.bottom, PigSpacing.s)
        }
    }

    private func recordedPage(openSection: @escaping (RecordedRules.Section) -> Void,
                              openDetails: @escaping (Recording) -> Void) -> some View {
        RecordedPage(model: model, presenter: presenter, shelf: shelf, hasContent: hasContent,
                     scheduledCount: comingUp.count, recurringCount: recurringCount,
                     openSection: openSection, openDetails: openDetails, play: { playing = $0 },
                     showsDownloads: recordedShowsDownloads, openDownloads: { path.append(.downloads) }) {
            recordedOther
        }
        .safeAreaInset(edge: .bottom) { recordedNotice }
    }

    private var recordedShowsDownloads: Bool {
        #if os(iOS)
        showsDownloads
        #else
        false
        #endif
    }

    /// The Apple TV: Scheduled and Recurring open today's pages; a recording with nothing to play yet, its page.
    private var recorded: some View {
        recordedPage(openSection: { section in
            switch section {
            case .recorded: break
            case .scheduled: path.append(.scheduled)
            case .recurring: path.append(.rules)
            }
        }, openDetails: { open($0) })
        .pigTabRootTop("recordings")
    }

    #if os(iOS)
    /// The iPad: Scheduled is today's card, Recurring the rules page; a recording's details are its card.
    private var recordedPad: some View {
        recordedPage(openSection: { section in
            switch section {
            case .recorded: break
            case .scheduled: padCard = .scheduled
            case .recurring: path.append(.rules)
            }
        }, openDetails: { padCard = .recording($0.id) })
        .pigPopUp(item: $padCard, afterClose: {
            guard let after = padAfter else { return }
            padAfter = nil
            after()
        }) { card in
            padCardView(card)
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
            padAfter = nil
            padCard = nil
        }
        #if DEBUG
        .onAppear {
            switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_CARD"] {
            case "scheduled": padCard = .scheduled
            case "recording": if let first = shelf.first { padCard = .recording(first.id) }
            default: break
            }
        }
        #endif
    }
    #endif

    // MARK: Apple TV and iPad (before 1.17.0)

    #if os(tvOS)
    /// Round 53, F4 B: the recordings of the pill chosen, and the hero and Latest drawn from them.
    private var tvShelf: [Recording] { RecordingsTV.filtered(shelf, filter, games: games) }
    private var tvFeatured: Recording? { RecordingsHome.featured(tvShelf) { model.progress(for: $0) } }
    /// 1.4.3 (item 21): Coming up through the same pill.
    private var tvComingUp: [ScheduledRecording] { RecordingsTV.comingUp(comingUp, filter, rules: store.rules) }

    /// The All / Sport / Shows pills, one line under the hero.
    private var tvPills: some View {
        HStack(spacing: PigRootHeaderMetrics.pillSpacing) {
            ForEach(RecordingsTV.Filter.allCases) { item in
                Button { filter = item } label: { Text(item.title) }
                    .buttonStyle(PigRootPillStyle(selected: filter == item))
                    .accessibilityIdentifier("recordings.filter.\(item.rawValue)")
                    .accessibilityAddTraits(filter == item ? .isSelected : [])
            }
        }
        .focusSection()
    }

    /// Codex round 1 (1.4.3 items 21, 22): nothing recorded yet. With schedules the pills stay and Coming up goes
    /// through them, the hero's place saying the pill has no recording; with none, the tab's own empty page.
    @ViewBuilder
    private var tvEmpty: some View {
        let page = RecordingsTV.emptyPage(comingUp: comingUp, filter: filter, rules: store.rules)
        if let title = RecordingsTV.emptyTitle(page.filter), let text = RecordingsTV.emptyText(page.filter) {
            RecordingsTVFilterEmpty(title: title, text: text)
        } else {
            // Round 53 (R53TvRecEmpty): the message in the banner's place, Coming up's column below it.
            RecordingsEmpty(openGuide: openGuide, inHero: true)
                .recordingsHeroHeight()
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                .focusSection()
        }
        if page.showsPills { tvPills }
        HStack {
            Spacer(minLength: 0)
            RecordingsTVComingUp(items: page.comingUp, empty: comingUpEmpty) { path.append(.scheduled) }
        }
    }

    /// F4 B: the hero banner, then Latest beside Coming up.
    @ViewBuilder
    private var tvContent: some View {
        if let featured = tvFeatured {
            RecordingsTVBanner(item: featured, progress: model.progress(for: featured),
                               teams: RecordingTeams.match(featured, games: games, known: knownTeams),
                               client: model.client, canWatchFromStart: featured.canWatchFromStart,
                               watch: { watch(featured) },
                               watchFromStart: { playing = RecordingPlay(recording: featured, fromStart: true) },
                               watchFromLive: { playing = RecordingPlay(recording: featured, fromLive: true) },
                               toggleWatched: { Task { await model.toggleWatched(featured) } },
                               details: { open(featured) },
                               delete: { model.deleteWithUndo(featured, presenter: presenter) })
                .focusSection()
        } else if let title = RecordingsTV.emptyTitle(filter), let text = RecordingsTV.emptyText(filter) {
            // 1.4.3 (item 22): nothing in the pill: its empty state in the hero's place, no Latest under it.
            RecordingsTVFilterEmpty(title: title, text: text)
        }
        // Build 2 (D2): the All / Sport / Shows filter lost its header row, so it is one line of pills under the hero.
        if !isEmptyState { tvPills }
        HStack(alignment: .top, spacing: RecordingsMetrics.gap) {
            if tvShelf.isEmpty {
                Spacer(minLength: 0) // Coming up keeps its place on the right (as the tab's empty page)
            } else {
                RecordingsTVLatest(items: RecordingsTV.latest(tvShelf), total: tvShelf.count,
                                   summary: RecordingsTV.latestSummary(tvShelf) { model.progress(for: $0) },
                                   progress: { model.progress(for: $0) },
                                   teams: { RecordingTeams.match($0, games: games, known: knownTeams) },
                                   league: { RecordingsTV.league($0, games: games) },
                                   client: model.client,
                                   open: open, openAll: { path.append(.all) })
            }
            RecordingsTVComingUp(items: tvComingUp, empty: comingUpEmpty) { path.append(.scheduled) }
        }
    }
    #endif

    private var wide: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            // Build 2 (D2): no header row on the Apple TV; the hero starts at y 140 (`pigTabRootTop`).
            #if !os(tvOS)
            PigPageHeader(title: "Recordings") { downloadsButton }
            #endif
            status
            ScrollView {
                VStack(alignment: .leading, spacing: RecordingsMetrics.gap) {
                    switch state {
                    case .loading:
                        RecordingsPlaceholder()
                        #if os(tvOS)
                        ComingUpPlaceholder()
                        #endif
                    case .failed(let failure):
                        PigErrorState(failure: failure, retry: { await model.loadRecordings() }, identifier: "recordings.error",
                                      schedule: store.schedule)
                            .pigStateFillsPage()
                    case .empty, .emptyStale:
                        #if os(tvOS)
                        tvEmpty
                        #else
                        RecordingsEmpty(openGuide: openGuide).pigStateFillsPage()
                        #endif
                    case .content, .stale:
                        #if os(tvOS)
                        tvContent
                        #else
                        wideContent
                        #endif
                    }
                }

                #if os(tvOS)
                // Round 53: the content's edges are the header's (x 80, the safe area), as in R53TvRecordings.
                .padding(.bottom, PigSpacing.l)
                #else
                .padding(.horizontal, RecordingsMetrics.pagePadding)
                .padding(.bottom, PigSpacing.l)
                #endif
            }
            #if os(tvOS)
            .scrollClipDisabled() // a focused row's ring and lift at the safe-area edge
            #else
            .refreshable { await model.loadRecordings(); await model.reloadRules() }
            #endif
        }
        .pigTabRootTop("recordings")
        #if !os(tvOS)
        .safeAreaInset(edge: .bottom) {
            Group {
                switch state {
                case .loading: ComingUpPlaceholder()
                case .failed: EmptyView()
                default: ComingUpStrip(items: comingUp, now: Date(), empty: comingUpEmpty) { path.append(.scheduled) }
                }
            }
            .padding(.horizontal, RecordingsMetrics.pagePadding).padding(.bottom, PigSpacing.s)
        }
        #endif
    }

    /// The recordings (the layout batch K settled), current or with the stale notice above.
    @ViewBuilder
    private var wideContent: some View {
                    if let featured {
                        FeaturedRecording(item: featured, progress: model.progress(for: featured),
                                          teams: RecordingTeams.match(featured, games: games, known: knownTeams),
                                          client: model.client, canWatchFromStart: featured.canWatchFromStart,
                                          play: { playing = RecordingPlay(recording: featured, fromStart: $0) },
                                          playFromLive: { playing = RecordingPlay(recording: featured, fromLive: true) },
                                          details: { open(featured) },
                                          delete: { model.deleteWithUndo(featured, presenter: presenter) })
                            .tvFocusSection()
                    }
                    if !cards.isEmpty {
                        VStack(alignment: .leading, spacing: PigSpacing.s) {
                            PigSectionHeader(title: "Ready to watch")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: RecordingsMetrics.spacing) {
                                    ForEach(cards) { item in
                                        RecordingCard(item: item, progress: model.progress(for: item),
                                                      teams: RecordingTeams.match(item, games: games, known: knownTeams),
                                                      client: model.client) { open(item) }
                                            .frame(width: RecordingsMetrics.cardWidth)
                                            .focused($railFocus, equals: RecordingsHome.key(item))
                                            // S2 (D-85; Codex review of 465, finding 8): only the card the rail's end
                                            // cuts is dimmed, and not once it is whole on screen or focused.
                                            .modifier(RailHint(railWidth: railWidth, focused: railFocus == RecordingsHome.key(item)))
                                    }
                                }
                                .padding(.vertical, PigSpacing.s).padding(.horizontal, PigSpacing.xs)
                            }
                            .scrollClipDisabled()
                            #if os(iOS)
                            // Codex review of 478 (finding G): on the iPad the cards stop at the rail's own edges, not in
                            // the 20 pt gutters. The clip is horizontal only, so a lifted card keeps its room above and
                            // below (why the scroll view's own clip is off); RailHint still dims the card the end cuts.
                            .mask { Rectangle().padding(.vertical, -RecordingsMetrics.railLiftRoom) }
                            #endif
                            .coordinateSpace(name: RailHint.space)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { railWidth = $0 }
                        }
                        .tvFocusSection()
                    }
                    #if os(tvOS)
                    ComingUpStrip(items: comingUp, now: Date(), empty: comingUpEmpty) { path.append(.scheduled) }
                        .tvFocusSection()
                    #endif
    }

    // MARK: iPad (1.11.0)

    #if os(iOS)
    private var padContinuing: [Recording] { RecordingsPad.continueRow(shelf) { model.progress(for: $0) } }

    private var padPage: some View {
        let continuing = padContinuing
        return RecordingsPadPage(
            state: state, continuing: continuing, latest: RecordingsPad.latest(shelf, continuing: continuing),
            total: shelf.count, comingUp: comingUp, comingUpEmpty: comingUpEmpty,
            progress: { model.progress(for: $0) },
            teams: { RecordingTeams.match($0, games: games, known: knownTeams) },
            league: { RecordingsTV.league($0, games: games) },
            client: model.client, showsDownloads: showsDownloads,
            open: { padCard = .recording($0.id) }, openAll: { padCard = .all }, openScheduled: { padCard = .scheduled },
            openDownloads: { path.append(.downloads) }, openGuide: openGuide,
            retry: { await model.loadRecordings() }, schedule: store.schedule,
            message: model.actionError ?? model.actionMessage)
            .refreshable { await model.loadRecordings(); await model.reloadRules() }
            // 1.11.1 (item 13): the cards in the pop-up host, over the blurred page.
            // Codex round 2: the card's own action, run only once that card (not one dropped meanwhile) has gone.
            .pigPopUp(item: $padCard, afterClose: {
                guard let after = padAfter else { return }
                padAfter = nil
                after()
            }) { card in
                padCardView(card)
            }
            // Playback started elsewhere closes every cover, with nothing queued.
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
                padAfter = nil
                padCard = nil
            }
            #if DEBUG
            .onAppear {
                // UI tests: PIGTV_UI_TEST_RECORDINGS_CARD=scheduled|recording opens that card once the page is up.
                switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_CARD"] {
                case "scheduled": padCard = .scheduled
                case "recording": if let first = shelf.first { padCard = .recording(first.id) }
                default: break
                }
            }
            #endif
    }

    /// Downloads on this device (or a list that could not be read: its page says why).
    private var showsDownloads: Bool {
        guard let scope = RecordingDownloads.scope(model.client) else { return false }
        return RecordingDownloads.shared.manifestUnreadable || !RecordingDownloads.shared.list(scope: scope).isEmpty
    }

    /// Closes the card, then runs `action` (A2: never a second cover over the card).
    private func afterCard(_ action: @escaping @MainActor () -> Void) {
        padAfter = action
        padCard = nil
    }

    @ViewBuilder
    private func padCardView(_ card: RecordingsPadCard) -> some View {
        GeometryReader { proxy in
            let cap = CGFloat(PadCardMetrics.maxHeight(screen: proxy.size.height) - 2 * PadCardMetrics.padding)
            switch card {
            case .recording(let id):
                if let item = model.recordings.first(where: { $0.id == id }) {
                    PadCard(width: .medium, close: { padCard = nil }) {
                        PadHugScroll(cap: cap) {
                            RecordingPadCard(model: model, item: item, progress: model.progress(for: item),
                                             teams: RecordingTeams.match(item, games: games, known: knownTeams),
                                             league: RecordingsTV.league(item, games: games),
                                             watch: { afterCard { watch(item) } },
                                             watchFromStart: { afterCard { playing = RecordingPlay(recording: item, fromStart: true) } },
                                             watchFromLive: { afterCard { playing = RecordingPlay(recording: item, fromLive: true) } },
                                             delete: { afterCard { model.deleteWithUndo(item, presenter: presenter) } },
                                             removeDownload: { download in afterCard { RecordingDownloads.shared.removeWithUndo(download, presenter: presenter) } })
                        }
                    }
                } else {
                    // Deleted (or gone) meanwhile: nothing to show.
                    Color.clear.onAppear { padCard = nil }
                }
            case .scheduled:
                PadCard(width: .wide, close: { padCard = nil }) {
                    PadHugScroll(cap: cap) {
                        ScheduledPage(model: model, presenter: presenter, openGuide: { afterCard(openGuide) }, card: true,
                                      closeForUndo: { padCard = nil })
                    }
                }
            case .all:
                PadCard(width: .wide, hug: false, close: { padCard = nil }) {
                    RecordingsPadAllList(items: shelf, progress: { model.progress(for: $0) },
                                         teams: { RecordingTeams.match($0, games: games, known: knownTeams) },
                                         league: { RecordingsTV.league($0, games: games) }, client: model.client,
                                         open: { item in afterCard { padCard = .recording(item.id) } })
                }
            }
        }
        .ignoresSafeArea()
    }
    #endif

    // MARK: iPhone

    private var all: [Recording] { featured.map { [$0] + cards } ?? cards }

    @ViewBuilder
    private var stack: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            PigPageHeader(title: "Recordings") {
                downloadsButton
                if all.count > 1 {
                    Text("\((all.firstIndex { $0.id == page } ?? 0) + 1) of \(all.count)")
                        .font(.subheadline).pigFigures().foregroundStyle(.secondary)
                        .accessibilityIdentifier("recordings.stack.position")
                }
            }
            status
            switch state {
            case .loading:
                // #229, #280: while the first answer loads, the recording card's shape where it will be, so nothing jumps;
                // then the recordings, E1 or the error, faded in.
                RecordingsPhonePlaceholder().padding(.horizontal, RecordingsMetrics.phoneEdge).transition(.opacity)
                Spacer()
            case .failed(let failure):
                ScrollView {
                    PigErrorState(failure: failure, retry: { await model.loadRecordings() }, identifier: "recordings.error",
                                  schedule: store.schedule)
                        .pigStateFillsPage()
                }
                .transition(.opacity)
            case .empty, .emptyStale:
                ScrollView {
                    RecordingsEmpty(openGuide: openGuide, phone: true).pigStateFillsPage()
                }
                .transition(.opacity)
            case .content, .stale:
                TabView(selection: Binding(get: { page ?? all.first?.id }, set: { page = $0 })) {
                    ForEach(all) { item in
                        RecordingStackCard(item: item, progress: model.progress(for: item),
                                           teams: RecordingTeams.match(item, games: games, known: knownTeams), client: model.client,
                                           canWatchFromStart: item.canWatchFromStart,
                                           play: { playing = RecordingPlay(recording: item, fromStart: $0) },
                                           details: { open(item) })
                            .padding(.horizontal, RecordingsMetrics.phoneEdge).padding(.bottom, PigSpacing.section)
                            .tag(Optional(item.id))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .never))
                .accessibilityIdentifier("recordings.stack")
                .transition(.opacity)
            }
        }
        .pigAnimation(value: all.isEmpty)
        .pigAnimation(value: store.loaded)
        .safeAreaInset(edge: .bottom) {
            switch state {
            case .loading:
                ComingUpPlaceholder(card: true).padding(.horizontal, RecordingsMetrics.phoneEdge).padding(.bottom, PigSpacing.s)
            case .failed: EmptyView()
            default: ComingUpCard(items: comingUp, now: Date(), empty: comingUpEmpty) { path.append(.scheduled) }
            }
        }
        .refreshable { await model.loadRecordings(); await model.reloadRules() }
        #endif
    }
}

/// 1.11.0 (iPad): the centred card the Recordings page shows.
enum RecordingsPadCard: Hashable, Identifiable {
    case recording(Int)
    case scheduled
    case all
    var id: Self { self }
}

/// Nothing recorded yet (E1, #280): the pig, the words and Open the TV Guide, the page's one action.
struct RecordingsEmpty: View {
    let openGuide: () -> Void
    /// 1.6.2 (item 31): in the Apple TV hero's place, whose height is the banner's: the empty state's own 80 pt above
    /// and below would not fit in it, so the hero's inset (the words are centred in it).
    var inHero = false
    /// 1.17.0 (item 9): the iPhone keeps the hint line; the Apple TV and the iPad drop it.
    var phone = false
    var body: some View {
        PigEmptyState(title: PageWords.noRecordingsTitle, text: RecordedRules.emptyText(phone: phone),
                      action: PigStateAction(label: PageWords.openGuide, run: openGuide), identifier: "recordings.empty",
                      showsMark: Self.showsMark,
                      verticalPadding: inHero ? RecordingsTVMetrics.bannerInset : PigSpacing.empty)
    }
    #if os(tvOS)
    static let showsMark = false // R53TvRecEmpty: the words in the banner's place, no pig
    #else
    static let showsMark = true
    #endif
}

// MARK: Art

/// A recording's art: the two teams' badges for a game ("A v B"), else the programme's artwork (C-N), else the channel's
/// logo, else the channel's name. Never a frame grab, which could spoil a result.
struct RecordingArt: View {
    let item: Recording
    let teams: [RecordTeam]?
    let client: APIClient
    var badge: CGFloat = RecordingsMetrics.cardBadge
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color.logoTile(scheme)
            if let teams, teams.count == 2 {
                HStack(spacing: badge * 0.3) {
                    SportBadge(name: teams[0].name, logo: teams[0].logo, league: "", client: client, size: badge)
                    Text("v").font(.system(size: max(PigType.minimum, badge * 0.3), weight: .heavy)).foregroundStyle(.secondary)
                    SportBadge(name: teams[1].name, logo: teams[1].logo, league: "", client: client, size: badge)
                }
            } else if item.image != nil {
                ChannelArtwork(logo: item.image, client: client, fill: true)
            } else if item.channel_logo != nil {
                ChannelArtwork(logo: item.channel_logo, client: client).padding(.horizontal, badge * 0.5).padding(.vertical, badge * 0.3)
            } else {
                Text(item.channel_name ?? item.title).font(.system(size: badge * 0.4, weight: .heavy))
                    .foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center).padding(PigSpacing.s)
            }
        }
        .accessibilityHidden(true)
    }
}

/// D-85 (rules 13, 41): a recording being made: the rose filled mark and "Recording" (sentence case) in the accent text
/// colour, on the canvas plate. Red means live only.
private struct RecNowBadge: View {
    var body: some View {
        HStack(spacing: PigSpacing.xs) {
            PigRecordingMark(state: .recording).accessibilityHidden(true)
            Text(RecordingsHome.recordingWord)
        }
        .font(CardBadgeFont.font)
        .foregroundStyle(Color.pigAccentText)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recordings.recordingNow")
        .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
        .background(Color.pigCanvas, in: RoundedRectangle(cornerRadius: PigRadius.inner))
    }
}

/// S2 (D-85; Codex review of 465, finding 8): a rail card the rail's trailing end cuts is drawn at
/// `RecordingsMetrics.hintOpacity`; whole on screen, or focused, it is drawn in full.
private struct RailHint: ViewModifier {
    static let space = "recordings.rail"
    let railWidth: CGFloat
    let focused: Bool
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame = $0 }
            .opacity(RecordingsHome.hintOpacity(minX: frame.minX, maxX: frame.maxX, railWidth: railWidth, focused: focused))
    }
}

private enum CardBadgeFont {
    #if os(tvOS)
    static let font: Font = .system(size: PigType.caption, weight: .heavy)
    #else
    static let font: Font = .caption2.weight(.heavy)
    #endif
}

/// The accessibility label shared by a recording's card and featured block.
nonisolated enum RecordingLabel {
    static func text(_ item: Recording, progress: RecordingProgress) -> String {
        var parts = [item.title, item.channel_name ?? "channel unavailable"]
        if let duration = item.duration_sec, duration > 0 { parts.append(DetailText.duration(duration)) }
        if item.status == "recording" { parts.append("recording now") }
        else if item.isPreparingForPlayback { parts.append("preparing for playback") }
        else if progress.watched { parts.append("watched") }
        else if let fraction = progress.fraction { parts.append("\(Int((fraction * 100).rounded())) percent watched") }
        return parts.joined(separator: ", ")
    }
}

// MARK: Featured

/// The featured recording (Apple TV, iPad): its art with the resume bar, the kicker, title and line, and its actions.
private struct FeaturedRecording: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    let client: APIClient
    let canWatchFromStart: Bool
    let play: (_ fromStart: Bool) -> Void
    /// #17: Play from live, beside Watch from start.
    let playFromLive: () -> Void
    let details: () -> Void
    /// Apple 122: at once, with Undo.
    let delete: () -> Void
    @FocusState private var primaryFocused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: RecordingsMetrics.gap * 1.6) {
            RecordingArt(item: item, teams: teams, client: client, badge: RecordingsMetrics.featuredBadge)
                .frame(width: RecordingsMetrics.featuredArtWidth, height: RecordingsMetrics.featuredArtHeight)
                .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                .overlay(alignment: .bottom) {
                    if let fraction = progress.fraction {
                        PigProgressBar(fraction: fraction, height: 8).padding(PigSpacing.l)
                    }
                }
                .overlay(alignment: .topLeading) { if item.status == "recording" { RecNowBadge().padding(PigSpacing.m) } }
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                Text(RecordingsHome.kicker(item, progress: progress, now: Date()))
                    .font(RecordingsMetrics.kicker).tracking(1).foregroundStyle(Color.pigAccentText)
                Text(item.title).font(RecordingsMetrics.featuredTitle).lineLimit(2).pigMinimumScale(0.7, size: PigType.hero)
                Text(RecordingsHome.meta(item, progress: progress))
                    .font(RecordingsMetrics.featuredMeta).pigFigures().foregroundStyle(.secondary)
                if item.isPreparingForPlayback {
                    Text("Preparing for playback…").font(RecordingsMetrics.featuredMeta).foregroundStyle(.secondary)
                }
                #if os(iOS)
                // 1.8.0 (#387, A6): on a narrow column (the 11-inch iPad upright) the buttons never squeeze their words
                // ("Resume" one letter a line): each keeps one line, and the row breaks in two, else stacks.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PigSpacing.m) { primaryButtons; secondaryButtons }
                    VStack(alignment: .leading, spacing: PigSpacing.m) {
                        HStack(spacing: PigSpacing.m) { primaryButtons }
                        HStack(spacing: PigSpacing.m) { secondaryButtons }
                    }
                    VStack(alignment: .leading, spacing: PigSpacing.m) { primaryButtons; secondaryButtons }
                }
                .lineLimit(1)
                .padding(.top, PigSpacing.m)
                .defaultFocus($primaryFocused, true)
                #else
                HStack(spacing: PigSpacing.m) {
                    if let label = item.playLabel {
                        Button(progress.fraction == nil ? "Play" : "Resume", systemImage: "play.fill") { play(false) }
                            .pigPrimaryButton()
                            .focused($primaryFocused)
                            .accessibilityLabel(progress.fraction == nil ? label : "Resume \(item.title)")
                            .accessibilityIdentifier("recordings.featured.play")
                    } else if canWatchFromStart {
                        Button("Watch from start", systemImage: "play.fill") { play(true) }
                            .pigPrimaryButton()
                            .focused($primaryFocused)
                            .accessibilityIdentifier("recordings.featured.watchFromStart")
                        Button(RecordingLiveEdge.title, systemImage: "dot.radiowaves.left.and.right") { playFromLive() }
                            .accessibilityIdentifier("recordings.featured.playFromLive")
                    }
                    #if os(iOS)
                    // Mark, 9 Dec 2026: Download on the Recordings screen, not only in the recording's details.
                    RecordingDownloadButton(recording: item, client: client).pigSecondaryButton()
                    #endif
                    Button("Details") { details() }
                        .pigSecondaryButton()
                        .accessibilityLabel("Details of \(item.title)")
                        .accessibilityIdentifier("recordings.featured.details")
                    Button { delete() } label: { Text("Delete").foregroundStyle(Color.pigDanger) }
                        .pigSecondaryButton()
                        .accessibilityLabel("Delete \(item.title)")
                        .accessibilityIdentifier("recordings.featured.delete")
                }
                .padding(.top, PigSpacing.m)
                .defaultFocus($primaryFocused, true)
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(RecordingLabel.text(item, progress: progress))
        .accessibilityIdentifier("recordings.featured")
    }

    #if os(iOS)
    /// Play or Resume (or Watch from start and from live), and Download: each at its own width, one line (#387).
    @ViewBuilder
    private var primaryButtons: some View {
        if let label = item.playLabel {
            Button(progress.fraction == nil ? "Play" : "Resume", systemImage: "play.fill") { play(false) }
                .pigPrimaryButton()
                .fixedSize()
                .focused($primaryFocused)
                .accessibilityLabel(progress.fraction == nil ? label : "Resume \(item.title)")
                .accessibilityIdentifier("recordings.featured.play")
        } else if canWatchFromStart {
            Button("Watch from start", systemImage: "play.fill") { play(true) }
                .pigPrimaryButton()
                .fixedSize()
                .focused($primaryFocused)
                .accessibilityIdentifier("recordings.featured.watchFromStart")
            Button(RecordingLiveEdge.title, systemImage: "dot.radiowaves.left.and.right") { playFromLive() }
                .fixedSize()
                .accessibilityIdentifier("recordings.featured.playFromLive")
        }
        // Mark, 9 Dec 2026: Download on the Recordings screen, not only in the recording's details.
        RecordingDownloadButton(recording: item, client: client).pigSecondaryButton().fixedSize()
    }

    /// Details and Delete (#387: one line each).
    @ViewBuilder
    private var secondaryButtons: some View {
        Button("Details") { details() }
            .pigSecondaryButton()
            .fixedSize()
            .accessibilityLabel("Details of \(item.title)")
            .accessibilityIdentifier("recordings.featured.details")
        Button { delete() } label: { Text("Delete").foregroundStyle(Color.pigDanger) }
            .pigSecondaryButton()
            .fixedSize()
            .accessibilityLabel("Delete \(item.title)")
            .accessibilityIdentifier("recordings.featured.delete")
    }
    #endif
}

// MARK: Cards

/// A recording as a large card: its art (Recording, Watched), title, line and resume bar.
private struct RecordingCard: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    let client: APIClient
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                RecordingArt(item: item, teams: teams, client: client)
                    .aspectRatio(RecordingsMetrics.artRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                    .overlay(alignment: .topLeading) { if item.status == "recording" { RecNowBadge().padding(PigSpacing.s) } }
                    #if os(iOS)
                    .overlay(alignment: .bottomTrailing) { RecordingDownloadMark(recording: item, client: client).padding(PigSpacing.s) }
                    #endif
                    .overlay(alignment: .topTrailing) {
                        if progress.watched {
                            Text("Watched").font(CardBadgeFont.font).foregroundStyle(.secondary)
                                .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                                .background(Color.pigCanvas, in: RoundedRectangle(cornerRadius: PigRadius.inner))
                                .padding(PigSpacing.s)
                        }
                    }
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(item.title).font(RecordingsMetrics.title).lineLimit(1)
                    if item.isPreparingForPlayback {
                        Text("Preparing for playback…").font(RecordingsMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        HStack(spacing: PigSpacing.xs) {
                            // D-85: the rose mark before the line while it records; the words stay grey.
                            if item.status == "recording" { PigRecordingMark(state: .recording).accessibilityHidden(true) }
                            Text(RecordingsHome.meta(item, progress: progress))
                                .font(RecordingsMetrics.detail).pigFigures()
                                .foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                    }
                    PigProgressBar(fraction: progress.fraction ?? 0, height: 5)
                        .opacity(progress.fraction == nil ? 0 : 1)
                }
                .padding(.horizontal, PigSpacing.xxs)
            }
            .padding(PigSpacing.s)
            .opacity(progress.watched ? 0.55 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: RecordingsMetrics.radius))
        .accessibilityLabel(RecordingLabel.text(item, progress: progress))
        #if os(iOS)
        // Mark, 9 Dec 2026: Download from the card itself (a long press), with a mark once it is on this device.
        .contextMenu { RecordingDownloadMenuItems(recording: item, client: client) }
        #endif
    }
}

// MARK: Coming up

/// The slim strip at the bottom (Apple TV, iPad): Coming up, the next few schedules (a clash on the amber tint, S7), and
/// "All ›", which opens Scheduled; so does every chip.
private struct ComingUpStrip: View {
    let items: [ScheduledRecording]
    let now: Date
    var empty = "Nothing scheduled"
    let open: () -> Void

    #if os(tvOS)
    private let shown = 4
    #else
    private let shown = 3
    #endif

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Text("Coming up").font(RecordingsMetrics.stripLabel).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if items.isEmpty {
                Text(empty).font(RecordingsMetrics.strip).foregroundStyle(.secondary)
            }
            ForEach(items.prefix(shown)) { item in
                let clash = RecordingsHome.clashes(item)
                Button(action: open) {
                    HStack(spacing: PigSpacing.s) {
                        Text(RecordingsHome.chip(item, now: now))
                            .pigFigures()
                            .foregroundStyle(clash ? Color.pigWarning : Color.pigSecondary)
                        Text(item.title).fontWeight(.bold).lineLimit(1)
                        // 1.4.2 (Codex round 1): a game with no channel yet says so, never looks booked
                        if item.isWaitingForChannel {
                            Text(PendingGames.words).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .font(RecordingsMetrics.strip)
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                    // S7 (D-85): a clash is the warning tint and the warning words, never an outline.
                    .background(clash ? Color.pigWarning.opacity(RecordingsMetrics.clashTint) : .clear,
                                in: RoundedRectangle(cornerRadius: PigRadius.compact))
                }
                .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact))
                .accessibilityLabel([item.title, RecordingsHome.chip(item, now: now), item.isWaitingForChannel ? PendingGames.words : nil]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityIdentifier("recordings.comingUp.item")
            }
            Spacer(minLength: 0)
            Button(action: open) {
                Text(items.isEmpty ? "All ›" : "All \(items.count) ›").font(RecordingsMetrics.strip.weight(.bold)).pigFigures()
                    .foregroundStyle(Color.pigAccentText)
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            }
            .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.compact))
            .accessibilityLabel("All scheduled recordings")
            .accessibilityIdentifier("recordings.comingUp.all")
        }
        .padding(.leading, PigSpacing.l).padding(.trailing, PigSpacing.s).padding(.vertical, PigSpacing.s)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.comingUp")
    }
}

#if os(iOS)
/// The iPhone's Coming up: a fixed card at the bottom; a tap opens Scheduled.
private struct ComingUpCard: View {
    let items: [ScheduledRecording]
    let now: Date
    var empty = "Nothing scheduled"
    let open: () -> Void

    private var clashes: Int { items.filter(RecordingsHome.clashes).count }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text(items.isEmpty ? "Coming up" : "Coming up · \(items.count)").font(.headline.weight(.heavy))
                    Spacer()
                    if clashes > 0 {
                        Text(clashes == 1 ? "1 clash" : "\(clashes) clashes").font(.footnote.weight(.bold))
                            .foregroundStyle(Color.pigWarning)
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let next = items.first {
                    HStack(spacing: PigSpacing.m) {
                        Text(RecordingsHome.when(next.start, now: now)).font(.subheadline).pigFigures()
                            .foregroundStyle(.secondary)
                        Text(next.title).font(.subheadline.weight(.bold)).lineLimit(1)
                    }
                    if next.isWaitingForChannel {
                        Text(PendingGames.words).font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text(empty).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(Color.pigText)
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
            .shadow(color: Color.pigShadow.opacity(0.3), radius: 14, y: -6)
        }
        .pigPressable()
        .padding(.horizontal, RecordingsMetrics.phoneEdge).padding(.bottom, PigSpacing.s)
        .accessibilityLabel(items.first.map {
            "Coming up, \(PendingGames.counts(items)). Next: \($0.title), \(RecordingsHome.when($0.start, now: now))"
                + ($0.isWaitingForChannel ? ", \(PendingGames.words)" : "")
        } ?? "Coming up, \(empty.lowercased())")
        .accessibilityHint("Opens Scheduled")
        .accessibilityIdentifier("recordings.comingUp.card")
    }
}

/// One card of the iPhone's stack: the art with Continue, the resume bar, the kicker and title, and Play/Resume and
/// a More menu.
private struct RecordingStackCard: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    let client: APIClient
    let canWatchFromStart: Bool
    let play: (_ fromStart: Bool) -> Void
    let details: () -> Void

    private var kicker: String {
        var parts: [String] = []
        if let started = item.started { parts.append(started.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) }
        if let channel = item.channel_name { parts.append(channel) }
        return parts.joined(separator: " · ").uppercased()
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: details) {
                RecordingArt(item: item, teams: teams, client: client, badge: 110)
                    .overlay(alignment: .topLeading) {
                        if item.status == "recording" {
                            RecNowBadge().padding(PigSpacing.l)
                        } else if let fraction = progress.fraction, let duration = item.duration_sec {
                            Text("Continue · \(DetailText.duration(duration * (1 - fraction))) left")
                                .font(.caption.weight(.bold)).foregroundStyle(Color.pigAccentText)
                                .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
                                .background(Color.pigAccent.opacity(0.18), in: Capsule())
                                .padding(PigSpacing.l)
                        }
                    }
            }
            .pigPressable()
            .accessibilityLabel(RecordingLabel.text(item, progress: progress))
            .accessibilityHint("Opens the recording")
            PigProgressBar(fraction: progress.fraction ?? 0, height: 4).opacity(progress.fraction == nil ? 0 : 1)
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(kicker).font(.caption2.weight(.bold)).tracking(1.2).foregroundStyle(.secondary).lineLimit(1)
                Text(item.title).font(.title3.weight(.heavy)).lineLimit(2)
                HStack(spacing: PigSpacing.s) {
                    if item.playLabel != nil {
                        Button { play(false) } label: {
                            Label(progress.fraction == nil ? "Play" : "Resume", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .pigPrimaryButton()
                    } else if canWatchFromStart {
                        Button { play(true) } label: {
                            Label("Watch from start", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .pigPrimaryButton()
                    } else if item.isPreparingForPlayback {
                        Text("Preparing for playback…")
                            .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // Mark, 9 Dec 2026: Download on the Recordings screen, not only in the recording's details.
                    RecordingDownloadButton(recording: item, client: client, iconOnly: true)
                        .frame(minWidth: 30, minHeight: 30)
                        .pigSecondaryButton()
                    Button(action: details) {
                        Image(systemName: "ellipsis").frame(width: 30, height: 30)
                    }
                    .pigSecondaryButton()
                    .accessibilityLabel("Details of \(item.title)")
                }
                .padding(.top, PigSpacing.s)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pigSurface)
        }
        .background(Color.pigRaised)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .shadow(color: Color.pigShadow.opacity(0.4), radius: 20, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.stack.card")
    }
}
#endif

#if os(tvOS)
/// #311: while active, the column is at least as high as the scroll view shows (less the page's bottom padding), so a
/// flexible child fills what the others leave and nothing starts below the first screen. #313 item 6: at least, not
/// exactly: content taller than one screen (large text) keeps its height and scrolls, where a fixed height let it
/// overflow the column.
struct OneScreenHigh: ViewModifier {
    let active: Bool
    let trailing: CGFloat
    /// The scroll view's height, measured.
    @State private var screen: CGFloat = 0

    func body(content: Content) -> some View {
        if active {
            AtLeastHigh(minimum: max(0, screen - trailing)) { content }
                .background(alignment: .top) {
                    Color.clear
                        .containerRelativeFrame(.vertical)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { screen = $0 }
                }
        } else {
            content
        }
    }
}

/// Its content at its own height, or `minimum` when that is more (the content is then offered `minimum`, so a flexible
/// child fills it).
struct AtLeastHigh: Layout {
    let minimum: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let own = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let height = max(own.height, minimum)
        return CGSize(width: proposal.width ?? own.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
#endif
