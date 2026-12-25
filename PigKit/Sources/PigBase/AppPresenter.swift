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

    /// Shown by the touch pop-up host (`PigPopUpHost`) on touch: every pop-up, centred on an iPad, up from the
    /// bottom on an iPhone.
    package var hostedPopUp: Bool {
        #if os(tvOS)
        false
        #else
        isPadPopUp
        #endif
    }

    /// Presented through `pigPopUp`: the touch host, and 1.12.0 (item 3) on the Apple TV the pop-up's cover with its
    /// fade and grow (Record, the Watch card; the programme and channel cards when the TV draws them).
    package var presentsAsPopUp: Bool {
        #if os(tvOS)
        isPadPopUp
        #else
        hostedPopUp
        #endif
    }

    /// Shown full screen on every platform (a player), not as a page.
    package var isPlayer: Bool {
        switch self {
        case .recordingPlayer, .playRecording: true
        default: false
        }
    }

    /// Covers the whole screen on touch rather than being a page sheet: a player. On the TV every page covers the screen.
    package var coversScreen: Bool {
        if isPlayer { return true }
        #if os(iOS)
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
    /// page and the one queued after it are dropped, and so are the actions waiting for the page to close (`dismiss(then:)`: a Watch from a channel's page or Search, a game from Search: plays on the ended session),
    /// never run. The host resolves a page against whatever session exists when it draws, so one left here would reopen
    /// in the next session (another server or account). The host's late onDismiss for the page that was open then finds
    /// nothing to run.
    package func endSession() {
        presented = nil
        generation += 1
        queued = nil
        closing = false
        afterClose = []
        notices = []
    }

    // MARK: Notices

    /// #618: a failure that answered after the viewer had moved on: told in a line at the foot of the screen, never as a
    /// page. Nothing to press; gone once it has been read (`noticeSeen`).
    package struct Notice: Identifiable, Equatable {
        package let id = UUID()
        package let text: String
    }
    /// How long one stays on screen.
    package static let noticeWindow: Duration = .seconds(8)
    private var notices: [Notice] = []
    /// The one to show now, if any: only with nothing open, closing or waiting to open and no Undo on screen, so it never
    /// covers either; it waits for them.
    package var notice: Notice? { idle && pendingUndo == nil ? notices.first : nil }

    /// Tells the viewer `text` as soon as nothing is in its way. The same words already waiting are told once; at most
    /// three wait, the newest kept.
    package func tell(_ text: String) {
        guard !refusing, !notices.contains(where: { $0.text == text }) else { return }
        notices.append(Notice(text: text))
        if notices.count > 3 { notices.removeFirst() }
    }

    /// PigTV#623: the answer to a press just made ("couldn't be read"): told as a failure is, but never later than `window`,
    /// so it does not come back after a recording that a second press opened.
    package func answer(_ text: String, within window: Duration = .seconds(10)) {
        tell(text)
        guard let id = notices.first(where: { $0.text == text })?.id else { return }
        Task { [weak self] in
            try? await Task.sleep(for: window)
            self?.noticeSeen(id)
        }
    }

    /// `id` has been on screen for its time: it goes, and the next one shows.
    package func noticeSeen(_ id: Notice.ID) { notices.removeAll { $0.id == id } }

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
