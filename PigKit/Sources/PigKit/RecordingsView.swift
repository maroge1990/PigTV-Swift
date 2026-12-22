import Combine
import SwiftUI

// D-44 batch 5 (Apple 119, R5-Recordings-*): the Recordings tab. No library: the featured recording across the top
// (Continue, else the newest), the rest as large cards, and Coming up as a slim strip at the bottom whose "All ›" opens
// Scheduled. The iPhone draws the same recordings as a swipeable card stack, with Coming up as a fixed card at the
// bottom that opens Scheduled. What it lists is `RecordingsHome` (pure, tested).

/// Sizes for the Recordings tab.
enum RecordingsMetrics {
    /// S7 (D-85): a clash's warning tint.
    nonisolated static let clashTint: Double = 0.14
    #if os(tvOS)
    static let pagePadding: CGFloat = 40
    static let gap: CGFloat = 28
    static let featuredArtWidth: CGFloat = 760
    static let featuredArtHeight: CGFloat = 428
    static let cardWidth: CGFloat = 330
    static let cardBadge: CGFloat = 70
    static let spacing: CGFloat = PigSpacing.l
    static let title: Font = .system(size: PigType.body, weight: .semibold)
    static let detail: Font = .system(size: PigType.caption)
    #else
    static let pagePadding: CGFloat = 20
    static let gap: CGFloat = 18
    static let featuredArtWidth: CGFloat = 500
    static let featuredArtHeight: CGFloat = 282
    static let cardWidth: CGFloat = 250
    static let cardBadge: CGFloat = 46
    static let spacing: CGFloat = PigSpacing.l
    static let title: Font = .subheadline.weight(.semibold)
    static let detail: Font = .caption
    #endif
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
    /// 1.18.0 (item 5): the section the strip has chosen (Recorded, Scheduled, Recurring) on the Apple TV and iPad; the
    /// tab's home request goes back to Recorded.
    @Published var section: RecordedRules.Section = RecordingsNavigation.initialSection

    /// The offline fixture can open on Scheduled or Recurring (PIGTV_UI_TEST_RECORDINGS_SECTION, DEBUG only).
    private static var initialSection: RecordedRules.Section {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_SECTION"],
           let section = RecordedRules.Section(rawValue: value) { return section }
        #endif
        return .recorded
    }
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
    /// The iPhone's card stack: the recording shown.
    @State private var page: Int?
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

    /// The offline fixture can open on Scheduled (PIGTV_UI_TEST_RECORDINGS_SECTION=scheduled, DEBUG only): the iPhone's
    /// page; 1.18.0: the Apple TV and iPad choose the section in the strip instead (`RecordingsNavigation.section`).
    private static var initialPath: [RecordingsRoute] {
        #if DEBUG
        #if os(iOS)
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_SECTION"] == "scheduled", !PadIdiom.isPad { return [.scheduled] }
        #endif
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

    #if os(iOS)
    /// The iPhone's stack, by device: every iPhone, whatever its width, and an iPad's narrow window.
    private var compact: Bool { !PadIdiom.isPad || sizeClass == .compact }
    #else
    private var compact: Bool { false }
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                #if os(iOS)
                // 1.11.0 (iPad parity R1-R4): the iPad's own page in both orientations; a compact window keeps the stack.
                if compact { stack } else { recordedPad }
                #else
                recorded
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
            .overlay(alignment: .topLeading) { if !compact && path.isEmpty { SportPadPig() } }
            #endif
            .recordingPlayerCover($playing, model: model)
            .watchAskPopUp($asking) { recording, resumeAt in playing = RecordingPlay.chosen(recording, resumeAt: resumeAt) }
            .onDisappear { watchPress = nil }
            // 1.12.0 (fix 4): selecting the tab (coming back, or again while on it) shows the home page: no pushed page, the
            // iPhone's first card, no Watch card open.
            .onChange(of: navigation.homeRequests) {
                path = []
                page = nil
                asking = nil
                navigation.section = .recorded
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

    /// 1.18.0 (item 5): the strip's Scheduled and Recurring are sections of this page (ScheduledSection.swift), no longer
    /// the pages and card 1.17.0 opened.
    private func recordedPage(openDetails: @escaping (Recording) -> Void) -> some View {
        RecordedPage(model: model, presenter: presenter, shelf: shelf, hasContent: hasContent,
                     openDetails: openDetails, play: { playing = $0 },
                     showsDownloads: recordedShowsDownloads, openDownloads: { path.append(.downloads) }) {
            recordedOther
        }
        .safeAreaInset(edge: .bottom) { recordedNotice } // the recordings and the bookings are one answer
    }

    private var recordedShowsDownloads: Bool {
        #if os(iOS)
        showsDownloads
        #else
        false
        #endif
    }

    /// The Apple TV: a recording with nothing to play yet opens its page.
    private var recorded: some View {
        recordedPage(openDetails: { open($0) })
            .pigTabRootTop("recordings")
    }

    #if os(iOS)
    /// The iPad: a recording's details are its card.
    private var recordedPad: some View {
        recordedPage(openDetails: { padCard = .recording($0.id) })
        // 1.20.0 (#441): the strip starts at y 100 in window points, measured from the screen's top like the other tabs.
        .padTabRootTop("recordings")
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
            // 1.18.0: Scheduled is a section now (PIGTV_UI_TEST_RECORDINGS_SECTION), no longer a card.
            if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORDINGS_CARD"] == "recording", let first = shelf.first {
                padCard = .recording(first.id)
            }
        }
        #endif
    }
    #endif

    // MARK: iPad (1.11.0)

    #if os(iOS)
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
    case all
    var id: Self { self }
}

/// Nothing recorded yet (E1, #280): the pig, the words and Open the TV Guide, the page's one action.
struct RecordingsEmpty: View {
    let openGuide: () -> Void
    /// 1.17.0 (item 9): the iPhone keeps the hint line; the Apple TV and the iPad drop it.
    var phone = false
    var body: some View {
        PigEmptyState(title: PageWords.noRecordingsTitle, text: RecordedRules.emptyText(phone: phone),
                      action: PigStateAction(label: PageWords.openGuide, run: openGuide), identifier: "recordings.empty",
                      showsMark: Self.showsMark,
                      verticalPadding: PigSpacing.empty)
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

// MARK: Cards

// MARK: Coming up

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
