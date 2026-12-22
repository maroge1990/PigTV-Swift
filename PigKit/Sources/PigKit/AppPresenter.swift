import SwiftUI
import Observation

/// #49 groundwork (Apple 105): what the app-level presentation layer can show. Each page is drawn by the root host
/// (`appPresentations`), above every tab, so a page never sits under another page's cover.
package enum AppPresentation: Identifiable {
    case recording(Recording)
    case channelSchedule(GuideChannel)
    /// D-44 (Apple 114): the record page (More options…, every Record button, Change recording), the Guide's and Sport's.
    case record(RecordRequest)
    /// D-44 (Apple 107): Watch from start: the recording being made, from its beginning (C-L), full screen.
    /// `noLive` (#345): opened from a finished game's Sport card: no Go to live (its live edge is the coverage after
    /// the game, a spoiler), as the web's `noLive`.
    case recordingPlayer(Recording, noLive: Bool = false, fromLive: Bool = false)
    /// #57: Play on a Search result: the recording player, from where this device left off (as Recordings' Play).
    /// `fromBeginning` (#345): from a finished game's Sport card: from the start, no Resume question.
    /// 1.5.0 (R4): `resumeAt`: Resume chosen on the Watch card, from there with no question.
    case playRecording(Recording, fromBeginning: Bool = false, resumeAt: Double? = nil)
    /// 1.5.0 (R4): what Watch asks on a recording partly watched (the Sport banner's), a card over the page.
    case watchAsk(Recording, position: Double)
    /// Item 11 (1.21.0): what the Sport hub's Catch up card asks of a recording still being recorded, as the Recordings
    /// page does: Watch from start or Watch from live.
    case watchLiveAsk(Recording)
    /// D-66 (#57): Search, from a page header's magnifier on any tab (`from`: that tab's name).
    case search(from: String)
    /// 1.9.0 (iPad, SPEC-1.9.0 G1): a programme's card, the one programme details pop-up on the iPad (the Guide, Search and
    /// the channel card open it). `origin`: what a Watch from it says it played from.
    case programmeCard(GuideChannel, GuideProgramme, origin: String)
    /// 1.9.0 (iPad, G2): a channel's card (on now, then its schedule in one scrolling column).
    case channelCard(GuideChannel, origin: String)

    package var id: String {
        switch self {
        case .recording(let recording): "recording:\(recording.id)"
        case .channelSchedule(let channel): "schedule:\(channel.id)"
        case .record(let request): "record:\(request.id)"
        case .recordingPlayer(let recording, _, _): "player:\(recording.id)"
        case .playRecording(let recording, _, _): "play:\(recording.id)"
        case .watchAsk(let recording, _): "ask:\(recording.id)"
        case .watchLiveAsk(let recording): "askLive:\(recording.id)"
        case .search: "search"
        case .programmeCard(let channel, let programme, _): "programmeCard:\(channel.id)|\(programme.startTime)"
        case .channelCard(let channel, _): "channelCard:\(channel.id)"
        }
    }

    /// 1.9.0: an iPad card (A2: centred over the dimmed page, full screen so the page stays under it).
    package var isPadCard: Bool {
        switch self {
        case .programmeCard, .channelCard: true
        default: false
        }
    }

    /// 1.11.1 (item 13): a centred pop-up on the iPad (Record, the Watch card, the programme and channel cards), hosted
    /// over the blurred page (`PigPopUpHost`) rather than in a sheet or a cover. The rest are pages or players.
    package var isPadPopUp: Bool {
        switch self {
        case .record, .watchAsk, .watchLiveAsk, .programmeCard, .channelCard: true
        default: false
        }
    }

    /// Shown by the iPad's pop-up host on this device: a pop-up, on an iPad.
    package var hostedPopUp: Bool { PadIdiom.isPad && isPadPopUp }

    /// Presented through `pigPopUp`: the iPad's host, and 1.12.0 (item 3) on the Apple TV the pop-up's cover with its
    /// fade and grow (Record, the Watch card; the programme and channel cards when the TV draws them). The iPhone keeps
    /// its pages.
    package var presentsAsPopUp: Bool {
        #if os(tvOS)
        isPadPopUp
        #else
        hostedPopUp
        #endif
    }

    /// 1.12.0 (item 8): a programme opens its card (a pop-up) rather than its page: on the Apple TV and the iPad. The
    /// iPhone keeps the pages.
    package static var programmesOpenCards: Bool {
        #if os(tvOS)
        true
        #else
        PadIdiom.isPad
        #endif
    }

    /// Shown full screen on every platform (a player), not as a page.
    package var isPlayer: Bool {
        switch self {
        case .recordingPlayer, .playRecording: true
        default: false
        }
    }

    /// Covers the whole screen on touch rather than being a page sheet: a player, and Search (D-66: its page is too wide
    /// for a narrow iPad sheet). On the TV every page covers the screen.
    package var coversScreen: Bool {
        if isPlayer { return true }
        #if os(iOS)
        if case .search = self { return true }
        if isPadCard { return true }
        #endif
        return false
    }
}

/// #49 groundwork (Apple 105): one app-level presentation layer, owned by the session root (`AppModel.presenter`).
/// One thing at a time: presenting while something is open closes it first and presents the new one once the old one
/// has gone (the host's `onDismiss`, `didDismiss`); `dismiss(then:)` runs an action once nothing is open (a play after a
/// page closes: the player cannot present over a cover). It also holds the Undo toast: an action offered with
/// `offerUndo` commits when its 10 s run out or when the app goes to the background (`commitPendingUndo`), unless Undo
/// (`undoPending`) cancels it. No screen uses it yet; the existing covers move to it with #49.
@Observable @MainActor
final package class AppPresenter {
    /// On screen now.
    private(set) package var presented: AppPresentation?
    /// Waiting for the open one to finish closing (the latest request wins).
    private(set) package var queued: AppPresentation?
    /// The open one was asked to close and its dismissal has not finished.
    private(set) package var closing = false
    /// #398 item 1: nothing open, closing or waiting to open (a swap's queued card opens after didDismiss).
    package var idle: Bool { presented == nil && queued == nil && !closing }
    /// #452 (Codex R2, high): moves on each time what is on screen changes (a presentation put up, closed or dropped), so
    /// work that started under one presentation can tell whether it still owns the screen (`isShowing`). Not drawn.
    @ObservationIgnored private(set) package var generation = 0

    /// #452 (Codex R2, high): something is on screen and it is still the presentation that was up at `generation` (a
    /// Record card's save that answers late closes only its own card, never a newer one opened meanwhile).
    package func isShowing(_ generation: Int) -> Bool { presented != nil && self.generation == generation }
    /// #452 (1.20.1, Apple TV): the full list's cover (All live games, Coming up) presenting the pop-ups over itself while
    /// it is up (`appPopUpsOver`), since a cover cannot present over another from under it; nil: the root's.
    private(set) package var popUpLayer: UUID?

    /// #452: a full list's cover takes the pop-ups while it is up (`appPopUpsOver`).
    package func claimPopUps(_ layer: UUID) { popUpLayer = layer }

    /// #452: and gives them back to the root as it goes (a later list's claim stays).
    package func releasePopUps(_ layer: UUID) {
        if popUpLayer == layer { popUpLayer = nil }
    }

    /// #452: whether the layer `layer` (nil: the root's) draws `item` now: a pop-up, where the claimed layer is.
    package func popUp(for layer: UUID?) -> AppPresentation? {
        guard popUpLayer == layer, let item = presented, item.presentsAsPopUp else { return nil }
        return item
    }
    @ObservationIgnored private var afterClose: [() -> Void] = []
    #if os(iOS)
    /// D-66: Jump to's Show guide on the app-level Search page: the time the Guide shows when it next appears (it takes it
    /// then, and clears it). Touch only since 1.12.0 (Codex R1 #9: the Apple TV has no Jump to, item 11).
    package var guideJump: Date?
    #endif

    /// #54 (Codex review of 394): the session is ending: nothing new is presented until `endSession` has run.
    @ObservationIgnored package var refusing = false
    /// 1.12.0 (Codex R2 #8): the close-covers notification's observer (`outsidePlay`).
    @ObservationIgnored private nonisolated(unsafe) var outsidePlayObserver: (any NSObjectProtocol)?

    package init() {
        // 1.12.0 (Codex R2 #8): a play started from outside (a Top Shelf channel, a "watch when it starts" reminder) posts
        // `pigCloseCovers`. The hosts only set their binding back, which never reached `queued` or `afterClose`.
        outsidePlayObserver = NotificationCenter.default.addObserver(forName: .pigCloseCovers, object: nil, queue: nil) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.outsidePlay() }
            } else {
                Task { @MainActor in self?.outsidePlay() }
            }
        }
    }

    deinit {
        if let outsidePlayObserver { NotificationCenter.default.removeObserver(outsidePlayObserver) }
    }

    /// 1.12.0 (Codex R2 #8): a play started from outside has taken over. What is open closes, and the presentation
    /// waiting for it (the channel card of a programme → channel swap) and the actions waiting for it (a Watch kept for
    /// after a page: `dismiss(then:)`) are dropped. Nothing opens or plays when the native dismissal finishes
    /// (`didDismiss`). Before, the presenter's binding was set back but a swap's `queued` card opened over the outside play.
    package func outsidePlay() {
        queued = nil
        afterClose = []
        close()
    }

    package func present(_ item: AppPresentation) {
        guard !refusing else { return }
        if presented == nil && !closing {
            presented = item
            generation += 1
            return
        }
        queued = item
        close()
    }

    /// Closes what is open; `action` runs once it has gone (at once when nothing is open).
    package func dismiss(then action: (() -> Void)? = nil) {
        queued = nil
        if let action { afterClose.append(action) }
        if presented == nil && !closing { finish(); return }
        close()
    }

    /// The host's binding: a nil write is the viewer closing the page (Menu, a swipe).
    package func hostSet(_ item: AppPresentation?) {
        if item == nil { close() } else if let item { present(item) }
    }

    /// The host's onDismiss: the page has gone.
    package func didDismiss() {
        closing = false
        guard !refusing else { return } // #54: nothing waiting runs, nothing queued opens, while a session ends
        finish()
    }

    private func close() {
        guard presented != nil else { return }
        presented = nil
        generation += 1
        closing = true
    }

    private func finish() {
        guard !refusing else { return }
        let actions = afterClose
        afterClose = []
        for action in actions { action() }
        if let next = queued, presented == nil, !closing {
            queued = nil
            presented = next
            generation += 1
        }
    }

    /// #54 (Codex review of 394): the session that owned what is open has ended (Sign out, or a confirmed refusal). Its
    /// page, the one queued after it and (touch) Search's guide jump are dropped, and so are the actions waiting for the page to
    /// close (`dismiss(then:)`: a Watch from a channel's page or Search, a game from Search: plays on the ended session),
    /// never run. The host resolves a page against whatever session exists when it draws, so one left here would reopen
    /// in the next session (another server or account). The host's late onDismiss for the page that was open then finds
    /// nothing to run.
    package func endSession() {
        presented = nil
        generation += 1
        queued = nil
        closing = false
        afterClose = []
        #if os(iOS)
        guideJump = nil
        #endif
    }

    // MARK: Undo toast

    package struct PendingUndo: Identifiable {
        package let id = UUID()
        package let message: String
        /// The toast's second line (D-44 R5-Undo; #341: none by default).
        package var detail: String? = nil
        /// #313 item 3: what the action removes (`PendingRemoval.key`, "rule:7"), so a caller can settle this one only.
        package var key: String? = nil
        fileprivate let commit: () -> Void
        /// Apple 122: puts back what the action hid at once (Undo).
        fileprivate var undone: (() -> Void)? = nil
    }

    package static let undoWindow: Duration = .seconds(10)
    /// The toast on screen, if any.
    private(set) package var pendingUndo: PendingUndo?
    /// Mac gate (1.18.1, Codex check of 660): how the last toast ended (by Undo or not) and whether its Undo still had
    /// focus then; a page puts focus back only for its own toast, and only when the viewer had not moved on.
    package struct UndoEnd: Equatable {
        package let id: UUID
        package let undone: Bool
        package let hadFocus: Bool
    }
    private(set) package var lastUndoEnd: UndoEnd?
    /// The toast's Undo has focus now (the toast reports it).
    @ObservationIgnored package var undoButtonFocused = false

    private func ended(_ pending: PendingUndo, undone: Bool) {
        lastUndoEnd = UndoEnd(id: pending.id, undone: undone, hadFocus: undoButtonFocused)
        undoButtonFocused = false
    }
    @ObservationIgnored private var undoTimer: Task<Void, Never>?
    /// The clock (tests inject one).
    @ObservationIgnored package var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// Shows the toast; `commit` runs when the 10 s end or the app goes to the background, never after Undo. A new
    /// offer commits the one before it first.
    /// `undone` runs on Undo instead (Apple 122: it shows again what the action hid at once).
    /// `key` names what it removes (`commitPendingUndo(key:)`).
    package func offerUndo(_ message: String, detail: String? = nil, key: String? = nil, undone: (() -> Void)? = nil,
                   commit: @escaping () -> Void) {
        commitPendingUndo()
        let pending = PendingUndo(message: message, detail: detail, key: key, commit: commit, undone: undone)
        pendingUndo = pending
        let sleep = self.sleep
        undoTimer = Task { [weak self] in
            do { try await sleep(Self.undoWindow) } catch { return }
            guard let self, self.pendingUndo?.id == pending.id else { return }
            // 1.12.0 (Codex R2 #3): reserved by a Record pressed inside the window: its end waits for that Record.
            // Codex V1: by this Undo's own id, while any Record still holds it.
            if self.reservedUndoID == pending.id, !self.undoClaims.isEmpty {
                self.reservedUndoExpired = true
                return
            }
            self.commitPendingUndo()
        }
    }

    /// 1.12.0 (Codex R2 #3, high): the open Undo a Record pressed inside its window depends on (`BrowseModel.record`).
    /// Reserved at the press, before anything is awaited, its 10 s end no longer commits it on its own: the Record decides
    /// (takes it back or commits it), or releases it. Undo by the viewer, and the app going to the background, still act.
    /// Codex V1 (medium): one Record's hold on one Undo (by that Undo's id, not its key), so overlapping Records each
    /// hold it: an older Record can never release a newer one's hold, nor a later press wipe out that the 10 s ran out.
    package struct UndoReservation {
        fileprivate let undo: UUID
        fileprivate let claim = UUID()
    }
    /// The Undo reserved (`PendingUndo.id`), and the Records holding it.
    @ObservationIgnored private var reservedUndoID: UUID?
    @ObservationIgnored private var undoClaims: Set<UUID> = []
    /// The reserved Undo's 10 s ran out while it was reserved: kept until the last Record lets go, which commits it.
    @ObservationIgnored private var reservedUndoExpired = false

    /// Reserves the open Undo of `key` for one Record; nil when it is not the one open.
    package func reserveUndo(key: String) -> UndoReservation? {
        guard let pending = pendingUndo, pending.key == key else { return nil }
        if reservedUndoID != pending.id {
            reservedUndoID = pending.id
            undoClaims = []
            reservedUndoExpired = false
        }
        let reservation = UndoReservation(undo: pending.id)
        undoClaims.insert(reservation.claim)
        return reservation
    }

    /// Ends one Record's hold: once no Record holds it, an Undo still open whose 10 s ran out meanwhile commits now. A
    /// hold on an Undo already gone (taken back, committed, replaced) does nothing.
    package func releaseUndo(_ reservation: UndoReservation) {
        guard reservedUndoID == reservation.undo, undoClaims.remove(reservation.claim) != nil, undoClaims.isEmpty else { return }
        let expired = reservedUndoExpired
        clearUndoReservation()
        if expired, pendingUndo?.id == reservation.undo { commitPendingUndo() }
    }

    private func clearUndoReservation() {
        reservedUndoID = nil
        undoClaims = []
        reservedUndoExpired = false
    }

    /// Undo: the pending action never runs.
    package func undoPending() {
        undoTimer?.cancel()
        undoTimer = nil
        clearUndoReservation()
        let undone = pendingUndo?.undone
        if let pending = pendingUndo { ended(pending, undone: true) }
        pendingUndo = nil
        undone?()
    }

    /// #313 item 3: runs the pending action now only when it removes `key` (another action's Undo stays open).
    package func commitPendingUndo(key: String) {
        guard pendingUndo?.key == key else { return }
        commitPendingUndo()
    }

    /// Runs the pending action now (its time is up, or the app is going to the background).
    package func commitPendingUndo() {
        guard let pending = pendingUndo else { return }
        undoTimer?.cancel()
        undoTimer = nil
        clearUndoReservation()
        ended(pending, undone: false)
        pendingUndo = nil
        pending.commit()
    }
}

extension View {
    /// The presentation layer's host, at the tab container (LibraryView): the presenter's page as a detail cover.
    package func appPresentations(_ presenter: AppPresenter, app: AppModel, browse: BrowseModel?) -> some View {
        detailCover(item: Binding(get: { presenter.presented.flatMap { $0.coversScreen || $0.presentsAsPopUp ? nil : $0 } },
                                  set: { presenter.hostSet($0) }),
                    onDismiss: { presenter.didDismiss() }) { item in
            if let browse {
                switch item {
                case .recording(let recording):
                    RecordingView(model: browse, presenter: presenter, original: recording)
                case .channelSchedule(let channel):
                    ChannelPageView(model: browse, presenter: presenter, channel: channel) {
                        app.playAfterClosingPages { app.beginPlayback(browse.asChannel(channel)) }
                    }
                case .record(let request):
                    RecordPage(model: browse, presenter: presenter, request: request) { presenter.dismiss() }
                case .watchAsk(let recording, let position):
                    // R4: Resume or Start again replaces the card with the player (the presenter closes it first).
                    WatchAskCard(title: recording.title, position: position,
                                 resume: { presenter.present(.playRecording(recording, resumeAt: position)) },
                                 startAgain: { presenter.present(.playRecording(recording, fromBeginning: true)) },
                                 close: { presenter.dismiss() })
                        .pigPopUpPresentation()
                case .watchLiveAsk(let recording):
                    // Item 11: the Recordings page's choice for one still recording; each replaces the card with the player.
                    WatchAskCard(title: recording.title, position: 0, live: true,
                                 resume: { SportGamePress.playLiveChoice(recording, fromLive: false, app: app) },
                                 startAgain: { SportGamePress.playLiveChoice(recording, fromLive: true, app: app) },
                                 close: { presenter.dismiss() })
                        .pigPopUpPresentation()
                case .search(let from):
                    AppSearchHost(app: app, browse: browse, from: from)
                case .recordingPlayer, .playRecording, .programmeCard, .channelCard:
                    EmptyView()
                }
            }
        }
        // The player's own layer: full screen on iOS too (a page is a sheet there). Hosted on a background so it never
        // shares a view with the page cover.
        .background {
            Color.clear.fullScreenCover(item: Binding(get: { presenter.presented.flatMap { $0.coversScreen && !$0.presentsAsPopUp ? $0 : nil } },
                                                      set: { presenter.hostSet($0) }),
                                        onDismiss: { presenter.didDismiss() }) { item in
                if let browse, case .search(let from) = item {
                    // iOS only (`coversScreen`): Search as a full page, as the Guide's.
                    AppSearchHost(app: app, browse: browse, from: from)
                } else if let browse, case .recordingPlayer(let recording, let noLive, let fromLive) = item {
                    RecordingPlayerScreen(recording: recording, client: browse.client, fromStart: !fromLive, fromLive: fromLive,
                                          noLive: noLive) {
                        Task { await browse.loadRecordings() }
                    }
                } else if let browse, case .playRecording(let recording, let fromBeginning, let resumeAt) = item {
                    RecordingPlayerScreen(recording: recording, client: browse.client, fromBeginning: fromBeginning, resumeAt: resumeAt,
                                          download: RecordingDownloads.shared.media(for: recording, client: browse.client)) {
                        Task { await browse.loadRecordings() }
                    }
                }
            }
        }
        // 1.11.1 (item 13): the iPad's pop-ups (Record, the Watch card, the programme and channel cards) in the pop-up
        // host over the blurred page, never a sheet or a cover; the presenter's one-at-a-time rule holds (its
        // `didDismiss` once the card has gone). 1.12.0 (item 3): the Apple TV's too, in their covers with the fade and grow.
        // #452 (1.20.1): on the Apple TV not while a full list's cover has claimed them (`appPopUpsOver`).
        .pigPopUp(item: Binding(get: { presenter.popUp(for: nil) }, set: { presenter.hostSet($0) }),
                  onDismiss: { presenter.didDismiss() }) { item in
            if let browse { AppPopUp(item: item, app: app, browse: browse, presenter: presenter) }
        }
    }

    #if os(tvOS)
    /// #452 (1.20.1, Apple TV): inside a full list's cover (All live games, Coming up): the app's pop-ups (Record, Change
    /// recording, the Watch card) present over the list while it is up, so the list stays under their backdrop and Menu
    /// on them goes back to the row that opened them (a cover cannot present over another from under it). The Undo toast
    /// (Record's Cancel recording) is drawn here too: the root's is under the list's cover.
    package func appPopUpsOver(_ presenter: AppPresenter, app: AppModel, browse: BrowseModel?) -> some View {
        modifier(AppPopUpLayer(presenter: presenter, app: app, browse: browse))
    }
    #endif
}

#if os(tvOS)
/// #452 (1.20.1): `appPopUpsOver`: claims the presenter's pop-ups while it is in the window.
private struct AppPopUpLayer: ViewModifier {
    let presenter: AppPresenter
    let app: AppModel
    let browse: BrowseModel?
    @State private var layer = UUID()

    func body(content: Content) -> some View {
        content
            .pigPopUp(item: Binding(get: { presenter.popUp(for: layer) }, set: { presenter.hostSet($0) }),
                      onDismiss: { presenter.didDismiss() }) { item in
                if let browse { AppPopUp(item: item, app: app, browse: browse, presenter: presenter) }
            }
            .overlay(alignment: .bottom) { UndoToast(presenter: presenter) }
            .onAppear { presenter.claimPopUps(layer) }
            .onDisappear { presenter.releasePopUps(layer) }
    }
}
#endif

/// 1.11.1 (item 13): an app-level pop-up on the iPad (`AppPresentation.isPadPopUp`), drawn by the pop-up host.
private struct AppPopUp: View {
    let item: AppPresentation
    let app: AppModel
    let browse: BrowseModel
    let presenter: AppPresenter

    var body: some View {
        switch item {
        case .record(let request):
            // On the iPad a card over the blurred page (RecordPage draws it in the host), no longer a form sheet.
            RecordPage(model: browse, presenter: presenter, request: request) { presenter.dismiss() }
                #if os(tvOS)
                // 1.12.0 (item 3): the TV's centred 1120 card grows as the widest card (97 %), about the screen's centre.
                .pigPopUpCard(width: .wide)
                #endif
        case .watchAsk(let recording, let position):
            // R4: Resume or Start again replaces the card with the player (the presenter closes it first).
            WatchAskCard(title: recording.title, position: position,
                         resume: { presenter.present(.playRecording(recording, resumeAt: position)) },
                         startAgain: { presenter.present(.playRecording(recording, fromBeginning: true)) },
                         close: { presenter.dismiss() })
                .pigPopUpPresentation(width: .narrow)
        case .watchLiveAsk(let recording):
            // Item 11: Watch from start or Watch from live replaces the card with the recording player.
            WatchAskCard(title: recording.title, position: 0, live: true,
                         resume: { SportGamePress.playLiveChoice(recording, fromLive: false, app: app) },
                         startAgain: { SportGamePress.playLiveChoice(recording, fromLive: true, app: app) },
                         close: { presenter.dismiss() })
                .pigPopUpPresentation(width: .narrow)
        case .programmeCard, .channelCard:
            #if os(iOS)
            // 1.9.0 (iPad, A2): the programme and channel cards, centred over the page.
            GuidePadCardHost(presentation: item, app: app, browse: browse)
            #else
            // 1.12.0 (item 8, Q1 B): the Apple TV's cards, 1120 wide over the page's backdrop; they grow as the Record
            // pop-up's 1120 card does (the widest card's 97 %).
            GuideTVCardHost(presentation: item, app: app, browse: browse)
                .pigPopUpPresentation(width: .wide)
            #endif
        default:
            EmptyView()
        }
    }
}

/// The Undo toast (D-44 R5-Undo): what was done and the Undo button, gone after 10 s
/// (AppPresenter). An overlay, never a cover. On the TV it takes focus when it appears, so Select undoes at once.
package struct UndoToast: View {
    package let presenter: AppPresenter
    @FocusState private var focused: Bool
    #if os(iOS)
    /// The iPhone's tab bar is at the bottom: the toast sits above it.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var bottom: CGFloat { sizeClass == .compact ? 96 : Self.bottom }
    #else
    private var bottom: CGFloat { Self.bottom }
    #endif

    #if os(tvOS)
    private static let title: Font = .system(size: PigType.body, weight: .bold)
    private static let detail: Font = .system(size: PigType.caption)
    private static let bottom: CGFloat = 64
    #else
    private static let title: Font = .subheadline.weight(.bold)
    private static let detail: Font = .caption
    private static let bottom: CGFloat = 24
    #endif

    package var body: some View {
        if let pending = presenter.pendingUndo {
            HStack(spacing: PigSpacing.l) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(pending.message).font(Self.title).foregroundStyle(Color.pigText).lineLimit(2)
                    if let detail = pending.detail {
                        Text(detail).font(Self.detail).foregroundStyle(Color.pigSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Button("Undo") { presenter.undoPending() }
                    .pigPrimaryButton()
                    .focused($focused)
                    .accessibilityLabel("Undo: \(pending.message)")
                    .accessibilityIdentifier("undo.toast.undo")
            }
            .padding(.leading, PigSpacing.xl).padding(.trailing, PigSpacing.m).padding(.vertical, PigSpacing.m)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .shadow(color: Color.pigShadow.opacity(0.5), radius: 30, y: 14)
            .padding(.horizontal, PigSpacing.s)
            .padding(.bottom, bottom)
            .pigSlide(from: .bottom)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("undo.toast")
            #if os(tvOS)
            .focusSection()
            .onChange(of: focused) { _, now in presenter.undoButtonFocused = now }
            // Apple 128: a claim made while the toast slides in, with the focus engine still leaving the row that
            // went, can be dropped on a slow device (CI's runner). Claim until it takes, for at most a second.
            .task(id: pending.id) {
                for _ in 0..<10 where !focused {
                    focused = true
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            #endif
        }
    }

    package init(presenter: AppPresenter) {
        self.presenter = presenter
    }
}

/// Work that must finish once started, even if the app goes to the background meanwhile (an Undo's committed call):
/// it runs as a background task, ended when the work is done or the system's time runs out.
@MainActor
package enum BackgroundWork {
    @MainActor private final class Token { var id = UIBackgroundTaskIdentifier.invalid }

    package static func run(_ name: String, _ work: @escaping @MainActor () async -> Void) {
        let token = Token()
        token.id = UIApplication.shared.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated { end(token) }
        }
        Task { @MainActor in
            await work()
            end(token)
        }
    }

    private static func end(_ token: Token) {
        guard token.id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(token.id)
        token.id = .invalid
    }
}

/// #49 (maroge1990/PigTV#280): something to do once an event has happened (a page has closed, a step has appeared), in
/// place of a guessed wait for it. Pure.
nonisolated package struct PendingUntil<Value: Equatable & Sendable>: Equatable, Sendable {
    private(set) package var value: Value?

    /// Asks for `value` once the event comes (a newer request replaces it).
    mutating package func request(_ value: Value) { self.value = value }

    /// The event came: what was asked for, once.
    mutating package func take() -> Value? {
        defer { value = nil }
        return value
    }

    /// The event for `value` came (a step appeared): true, once, when that is what was asked for.
    mutating package func take(when appeared: Value) -> Bool {
        guard value == appeared else { return false }
        value = nil
        return true
    }

    package init(value: Value? = nil) {
        self.value = value
    }
}
