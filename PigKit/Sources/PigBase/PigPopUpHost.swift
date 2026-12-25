import SwiftUI
import UIKit

// 1.11.1 (items 13-14, POPUP-MOTION-SPEC option B "Fade and grow", S16): every centred pop-up on the iPad (Record, the
// Watch card, Choose a channel, a sport event, the full games and list cards, the programme and channel cards, the
// recording and Scheduled cards, the Guide's Category list) is hosted in one overlay at the root (`pigPopUpHost`, on
// LibraryView's tabs), not in a sheet or a full-screen cover, so the real page can blur under it: the page blurs 6 pt
// under a 15 % media-canvas scrim, no frost, and the card fades and grows in (`PigPopUpMotion`). None slides up from
// the bottom, and none sets a background of its own. The overlay is modal: the page is hidden from VoiceOver while a
// pop-up is up, VoiceOver moves into it and back to what opened it after; a tap outside, Escape or Command-. closes it
// from wherever its open has got to; nothing under the backdrop takes a touch until it starts to close; a card with a
// field keeps the keyboard's room. A second pop-up closes the first, then opens (never stacked). Sites present through
// `pigPopUp(item:)` / `pigPopUp(isPresented:)`, which mirror `fullScreenCover`'s arguments; without the host (the Apple
// TV, the iPhone: "iPhone later") they are that cover, with `PigPopUpBackdrop`. 1.12.0 (items 1 and 3): on the Apple TV
// the cover draws S16 from a capture of the page and plays the same fade and grow inside it (`PigPopUpTVCover`).
// #452 (1.20.1): one exception to "never stacked": a full list (All live games, Coming up: `pigPopUp(staysUnder: true)`)
// stays up under the pop-up another site opens from it (Record, Choose quality, the game card), one level, under its
// own scrim; once that one has gone the list is up again as it was (`PigPopUpFlow.parent`). The page stays blurred
// under both. On the Apple TV the list's cover presents those over itself (`appPopUpsOver`, `sportPagesOver`).
// The iPhone has the host too: the same one pop-up over the blurred page, as a sheet up from the bottom edge
// (`PigPopUpSheet`, `PigPopUpShape`). A page of its own over the tabs (a sheet, Search) has a host of its own
// (`pigPopUpOverPage`), so what it opens is over it and not under.

/// One pop-up the host shows, or will once what is up has gone. Its content is the presenting site's, kept fresh by the
/// site (`PigPopUpRelay`) and drawn in the site's environment, as a cover's would be.
@Observable @MainActor
final package class PigPopUpEntry {
    package let token: PigPopUpFlow.Token
    /// The site's item (its id), so the site's next draw updates this one and not one closing before it.
    package let key: AnyHashable
    package var content: AnyView
    package var environment: EnvironmentValues
    /// Sets the site's binding back (a tap outside, Escape, a pop-up from another site replacing it).
    package let close: () -> Void
    /// Runs once it has gone, or once it was dropped without showing (an acknowledgement: the app presenter's).
    package let onDismiss: (() -> Void)?
    /// Runs only if it was shown, once its close has finished: the viewer's own action from it (Codex round 2: a request
    /// dropped meanwhile never runs the shown one's action early).
    package let afterClose: (() -> Void)?

    package init(token: PigPopUpFlow.Token, key: AnyHashable, content: AnyView, environment: EnvironmentValues,
         close: @escaping () -> Void, onDismiss: (() -> Void)?, afterClose: (() -> Void)? = nil) {
        self.token = token
        self.key = key
        self.content = content
        self.environment = environment
        self.close = close
        self.onDismiss = onDismiss
        self.afterClose = afterClose
    }
}

/// #618: whether anything opened over the pages is on screen now, whoever opened it: a hold menu, a card, a detail page. A
/// line told at the foot of the screen (`AppPresenter.notice`) waits for it: under a cover its time would run out unseen,
/// and over a card it would hide the card's buttons.
@Observable @MainActor
final package class PigPopUpsUp {
    package static let shared = PigPopUpsUp()
    private struct Host { weak var host: PigPopUpHost? }
    /// The hosts that have opened a pop-up: each says for itself whether one is up, and one that has gone has none.
    private var hosts: [Host] = []
    /// The covers and sheets on screen (`pigCountsAsUp`).
    private var covers: Set<UUID> = []

    package var any: Bool { !covers.isEmpty || hosts.contains { $0.host?.entry != nil } }

    fileprivate func opens(_ host: PigPopUpHost) {
        guard !hosts.contains(where: { $0.host === host }) else { return }
        hosts.removeAll { $0.host == nil }
        hosts.append(Host(host: host))
    }

    fileprivate func cover(_ id: UUID, up: Bool) {
        if up { covers.insert(id) } else { covers.remove(id) }
    }
}

private struct PigCountsAsUp: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { PigPopUpsUp.shared.cover(id, up: true) }
            .onDisappear { PigPopUpsUp.shared.cover(id, up: false) }
    }
}

extension View {
    /// On a cover's or a sheet's content: it counts as up while it is on screen (`PigPopUpsUp`).
    package func pigCountsAsUp() -> some View { modifier(PigCountsAsUp()) }
}

/// The iPad's one pop-up slot (`PigPopUpFlow`) and its motion's stage. Installed once at the root (`pigPopUpHost`) and
/// reached through the environment (`pigPopUpHost`).
@Observable @MainActor
final package class PigPopUpHost {
    /// The pop-up on screen (opening, open or closing).
    private(set) package var entry: PigPopUpEntry?
    /// #452 (1.20.1): the full list under `entry` (one level), drawn open under its own scrim; up again once `entry` has
    /// gone.
    private(set) package var under: PigPopUpEntry?
    /// Where its motion is.
    private(set) package var stage: PigPopUpMotion.Stage = .before
    /// Its own content keeps it up for now (the Record pop-up while it saves: `pigPopUpDismissDisabled`).
    package var dismissDisabled = false

    @ObservationIgnored private var flow = PigPopUpFlow()
    /// Every pop-up handed over and not yet gone (up, or waiting), by its token's id.
    @ObservationIgnored private var entries: [UUID: PigPopUpEntry] = [:]
    /// What VoiceOver was on when the pop-up opened: it goes back there once the pop-up has gone.
    @ObservationIgnored private var opener: Any?
    /// The clock (tests inject one).
    @ObservationIgnored package var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// UI tests: Reduce Motion forced on (`PIGTV_UI_TEST_REDUCE_MOTION=1`); the system's setting is read by the views.
    package let forcesReduceMotion: Bool
    /// UI tests: every opening held this many milliseconds in (`PIGTV_UI_TEST_POPUP_HOLD`), for a mid-open screenshot.
    package let hold: Double?

    package init(forcesReduceMotion: Bool = false, hold: Double? = nil) {
        self.forcesReduceMotion = forcesReduceMotion
        self.hold = hold
    }

    /// The app's host; a UI test's launch may force Reduce Motion or hold the openings.
    package static func forLaunch() -> PigPopUpHost {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        return PigPopUpHost(forcesReduceMotion: environment["PIGTV_UI_TEST_REDUCE_MOTION"] == "1",
                            hold: environment["PIGTV_UI_TEST_POPUP_HOLD"].flatMap { Double($0) })
        #else
        return PigPopUpHost()
        #endif
    }

    /// #453 (1.20.1): the environment a hosted pop-up is drawn in: its site's (as a cover's content inherits it), in the
    /// appearance the host has now. The site's copy is refreshed only when the site draws again, so after Dark to Light
    /// with a pop-up up (Live now, Coming up) it was drawn dark until the page under it refreshed.
    package static func drawnEnvironment(_ site: EnvironmentValues, colorScheme: ColorScheme) -> EnvironmentValues {
        var drawn = site
        drawn.colorScheme = colorScheme
        return drawn
    }

    /// A pop-up is up and not closing (#452: or a list stays under the one closing): the backdrop takes every touch and
    /// the page is hidden from VoiceOver.
    package var blocksPage: Bool { entry != nil && (stage != .after || under != nil) }

    /// #452 (1.20.1): what the page's blur and the backdrop follow: open while a list stays under the pop-up on screen
    /// (the page stays blurred as the pop-up over the list comes and goes), else the pop-up's own stage.
    package var backdropStage: PigPopUpMotion.Stage { under != nil ? .open : stage }

    /// #452: what is drawn, bottom first: the list under (if any), then the pop-up on screen.
    package var stack: [PigPopUpEntry] { [under, entry].compactMap { $0 } }

    /// #402 (1.20.1): the iPad's real tab bar is hidden (`PigPopUpTabBar`) while a pop-up is up: from its open until the
    /// last one starts to close. A pop-up over a list (#452), the list again once it has gone, or one waiting to replace
    /// the one closing keeps it hidden, so it never comes back between them.
    /// Codex R1 (1.21.0): this host's own hide of its window's tab bar (nothing on the Apple TV).
    package let tabBar = PigPopUpTabBar()

    package var coversTabBar: Bool { Self.coversTabBar(shown: entry != nil, closing: stage == .after, under: under != nil,
                                               queued: flow.queued != nil) }

    /// #402: `coversTabBar`, pure.
    nonisolated package static func coversTabBar(shown: Bool, closing: Bool, under: Bool, queued: Bool) -> Bool {
        shown && (!closing || under || queued)
    }

    // MARK: The sites

    /// A site's binding holds `key`: shown now, or once what is up has closed. The same one again only refreshes it.
    /// `staysUnder` (#452): a full list, which another site's pop-up opens over instead of closing.
    package func present(owner: UUID, key: AnyHashable, content: AnyView, environment: EnvironmentValues,
                 close: @escaping () -> Void, onDismiss: (() -> Void)?, afterClose: (() -> Void)? = nil,
                 staysUnder: Bool = false) {
        if let same = pending(owner: owner, key: key) {
            same.content = content
            same.environment = environment
            return
        }
        let token = PigPopUpFlow.Token(id: UUID(), owner: owner, staysUnder: staysUnder)
        entries[token.id] = PigPopUpEntry(token: token, key: key, content: content, environment: environment,
                                          close: close, onDismiss: onDismiss, afterClose: afterClose)
        run(flow.present(token))
    }

    /// The site drew again: its pop-up's content and environment, as a cover's would follow the site.
    package func update(owner: UUID, key: AnyHashable, content: AnyView, environment: EnvironmentValues) {
        guard let same = pending(owner: owner, key: key) else { return }
        same.content = content
        same.environment = environment
    }

    /// A site's binding went back (or the site went away): its pop-up closes, or stops waiting.
    package func dismiss(owner: UUID) {
        run(flow.dismiss(owner: owner))
    }

    // MARK: The overlay

    /// A tap outside, Escape, Command-. or VoiceOver's escape: closes from wherever the open has got to.
    package func requestClose() {
        guard !dismissDisabled else { return }
        run(flow.closeShown())
    }

    /// The pop-up's first frame is drawn at its start: now it opens (or holds, under a UI test).
    package func appeared(_ id: UUID) {
        guard let entry, entry.token.id == id, stage == .before else { return }
        stage = hold.map { .held(milliseconds: $0) } ?? .open
        let token = entry.token
        let seconds = PigPopUpMotion.openSeconds(reduceMotion: forcesReduceMotion)
        let sleep = self.sleep
        Task { [weak self] in
            try? await sleep(.seconds(seconds))
            guard let self else { return }
            self.flow.opened(token)
            // Codex round 1: VoiceOver moves in once the card is opaque (a transparent one is not in the tree yet), to
            // its first element: the card's heading (the tap-outside surface is hidden from VoiceOver).
            if self.flow.shown == token, self.flow.phase == .open { self.announce(nil) }
        }
    }

    /// The pop-up's view has left the tree: VoiceOver goes back to what opened it, unless another pop-up has taken its
    /// place (Codex round 1: posted before, VoiceOver could land on the leaving modal).
    package func left(_ id: UUID) {
        guard flow.shown == nil, entries[id] == nil else { return }
        announce(opener)
        opener = nil
    }

    // MARK: Running the flow

    private func pending(owner: UUID, key: AnyHashable) -> PigPopUpEntry? {
        if let shown = flow.shown, shown.owner == owner, flow.phase != .closing, let up = entries[shown.id], up.key == key {
            return up
        }
        // #452: the list under the pop-up on screen keeps following its site (a booked game's mark).
        if let parent = flow.parent, parent.owner == owner, let kept = entries[parent.id], kept.key == key {
            return kept
        }
        if let queued = flow.queued, queued.owner == owner, let waiting = entries[queued.id], waiting.key == key {
            return waiting
        }
        return nil
    }

    private func run(_ effects: [PigPopUpFlow.Effect]) {
        for effect in effects {
            switch effect {
            case .open(let token): open(token)
            case .close(let token, let askOwner): beginClose(token, askOwner: askOwner)
            case .dismissed(let token): finish(token)
            case .dropped(let token, let askOwner):
                // Gone from the host first, so its site's binding going back (`close`, only if it still holds this
                // request) finds nothing more to close and its dismissal completes exactly once.
                guard let gone = entries.removeValue(forKey: token.id) else { break }
                if askOwner { gone.close() }
                gone.onDismiss?()
            case .uncovered(let token): uncover(token)
            }
        }
    }

    private func open(_ token: PigPopUpFlow.Token) {
        guard let next = entries[token.id] else { return }
        if opener == nil { opener = Self.focusedElement() }
        // #452: opening over the list: the list stays, drawn under the new one.
        if let parent = flow.parent, let current = entry, current.token == parent { under = current }
        dismissDisabled = false
        stage = .before
        PigPopUpsUp.shared.opens(self)
        entry = next
        #if os(iOS)
        // Codex round 2: the page's text field (Search's) gives up the keyboard, so typing never edits the page under the
        // modal; a card with a field of its own focuses it itself.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }

    private func beginClose(_ token: PigPopUpFlow.Token, askOwner: Bool) {
        guard let current = entry, current.token == token else { return }
        stage = .after
        if askOwner { current.close() }
        let seconds = PigPopUpMotion.closeSeconds(reduceMotion: forcesReduceMotion)
        let sleep = self.sleep
        Task { [weak self] in
            try? await sleep(.seconds(seconds))
            guard let self else { return }
            self.run(self.flow.closed(token))
        }
    }

    private func finish(_ token: PigPopUpFlow.Token) {
        let gone = entries.removeValue(forKey: token.id)
        if entry?.token == token { entry = nil }
        dismissDisabled = false
        gone?.onDismiss?()
        gone?.afterClose?()
        // VoiceOver goes back to what opened it once the view has left the tree (`left`, from the overlay).
    }

    /// #452 (1.20.1): the pop-up over the list has gone: the list is the one up again, open as it was (its view never
    /// left the tree, so its scroll, scope and filters are kept), and VoiceOver goes into it.
    private func uncover(_ token: PigPopUpFlow.Token) {
        guard let back = entries[token.id] else { return }
        under = nil
        entry = back
        stage = .open
        dismissDisabled = false
        announce(nil)
    }

    private func announce(_ element: Any?) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .screenChanged, argument: element)
    }

    private static func focusedElement() -> Any? {
        UIAccessibility.isVoiceOverRunning ? UIAccessibility.focusedElement(using: .notificationVoiceOver) : nil
    }

    #if DEBUG
    /// UI tests: the card's width class, as the card reported it (`pigPopUpCard`).
    @ObservationIgnored package var cardWidth: PadCardWidth?
    /// #453 (UI tests): the appearance the card is drawn in, as the card reported it.
    @ObservationIgnored package var cardScheme: ColorScheme?
    /// #402 (1.21.0, UI tests): where the scrim's frame and the blurred page start, in window points (the page at 0:
    /// up under the status bar, so nothing of the window shows in the top strip).
    @ObservationIgnored package var scrimTop: CGFloat?
    @ObservationIgnored package var pageTop: CGFloat?

    /// UI tests (`PigPopUpProbe`): the stage and the values drawn for it.
    package var probe: String {
        guard entry != nil else { return "none" }
        let reduceMotion = forcesReduceMotion || UIAccessibility.isReduceMotionEnabled
        let width = cardWidth ?? .medium
        let name = switch stage {
        case .before: "before"
        case .open: "open"
        case .after: "after"
        case .held: "held"
        }
        let figure = { (value: Double) in String(format: "%.3f", value) }
        let dim = PigPopUpMotion.dim(reduceTransparency: UIAccessibility.isReduceTransparencyEnabled)
        var line = "stage=\(name) start=\(figure(reduceMotion ? 1 : PigPopUpMotion.startScale(for: width)))"
            + " scale=\(figure(PigPopUpMotion.cardScale(stage, width: width, reduceMotion: reduceMotion)))"
            + " opacity=\(figure(PigPopUpMotion.cardOpacity(stage, reduceMotion: reduceMotion)))"
            + " blur=\(figure(PigPopUpMotion.blur(stage, reduceTransparency: UIAccessibility.isReduceTransparencyEnabled)))"
            + " dim=\(figure(dim * PigPopUpMotion.backdrop(stage)))"
            + " reduceMotion=\(reduceMotion ? 1 : 0)"
        // #452 (1.20.1): 2 while a pop-up is over a list.
        line += " stack=\(stack.count)"
        // #453 (1.20.1): the appearance the card is drawn in.
        let scheme: String = switch cardScheme {
        case .light?: "light"
        case .dark?: "dark"
        default: "unknown"
        }
        line += " scheme=\(scheme)"
        #if os(iOS)
        line += " bar=\(realTabBar)"
        // #402 (1.20.1): whether the host has the tab bar controller's bar hidden now (`PigPopUpTabBar`).
        line += " tabs=\(tabBar.hiddenNow.map { $0 ? "hidden" : "shown" } ?? "none")"
        // #402 (1.21.0): for a run on a real iPad: how the tab bar controller was found (anchor: up a tab page's
        // responder chain; window: the walk of the host's own window; waiting: no window yet; none), how often the host hid and showed it,
        // and where the scrim's frame and the blurred page start (0: under the status bar too).
        line += " tabsVia=\(tabBar.via) tabsHides=\(tabBar.hides) tabsShows=\(tabBar.shows)"
        line += " scrimTop=\(scrimTop.map { String(format: "%.0f", $0) } ?? "none")"
        line += " pageTop=\(pageTop.map { String(format: "%.0f", $0) } ?? "none")"
        #endif
        return line
    }

    #if os(iOS)
    /// UI tests (#402, 1.19.0): the real tab bar as it is now, read from UIKit when the probe is read: `shown` (on screen,
    /// not hidden, alpha 1 down to the window), `hidden:<hidden>/<alpha>`, or `none` (no bar in a window). Under a pop-up
    /// the bar stays itself, dimmed by the scrim; 1.18.1's picture of it hid the bar (alpha 0) and was taken out.
    private var realTabBar: String {
        // #402 (1.21.0): the controller the host hides, found as it finds it.
        guard let tabs = tabBar.controller() else { return "none" }
        // iPadOS 26 and later: the bar drawn is the tab container's floating bar, and the controller's tabBar is in no window.
        guard let bar = tabs.tabBar.window != nil ? tabs.tabBar : Self.floatingBar(in: tabs.view) else { return "none" }
        var hidden = false
        var alpha: CGFloat = 1
        var view: UIView? = bar
        while let current = view {
            hidden = hidden || current.isHidden
            alpha *= current.alpha
            view = current.superview
        }
        return hidden || alpha < 0.99 ? "hidden:\(hidden ? 1 : 0)/\(String(format: "%.2f", alpha))" : "shown"
    }

    private static func floatingBar(in view: UIView) -> UIView? {
        var level = [view]
        for _ in 0..<12 where !level.isEmpty {
            if let found = level.first(where: { String(describing: type(of: $0)).hasSuffix("FloatingTabBar") && $0.window != nil }) {
                return found
            }
            level = level.flatMap(\.subviews)
        }
        return nil
    }
    #endif
    #endif
}

// MARK: The environment

private struct PigPopUpHostKey: EnvironmentKey {
    static let defaultValue: PigPopUpHost? = nil
}

private struct PigPopUpCardKey: EnvironmentKey {
    static let defaultValue: PigPopUpCardState? = nil
}

private struct PigPopUpDismissKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

private struct PigPopUpCoverKey: EnvironmentKey {
    static let defaultValue: PigPopUpCoverState? = nil
}

/// 1.12.0 (item 3, POPUP-MOTION-SPEC B on the Apple TV): one TV pop-up cover's motion (`pigPopUp` without the host on
/// tvOS): where its fade and grow is, and whether its content keeps it up for now (Record while it saves).
@Observable @MainActor
final package class PigPopUpCoverState {
    package var stage: PigPopUpMotion.Stage = .before
    /// `pigPopUpDismissDisabled`: Menu leaves it up.
    package var dismissDisabled = false
    /// The close playing now: its end lets the cover go only if no other close or open came meanwhile.
    @ObservationIgnored package var closing: UUID?
    /// Codex R1 #4: the cover and its site's requests (`PigPopUpMotion.CoverFlow`): what is shown, closing or leaving,
    /// and what waits for it to have gone.
    @ObservationIgnored package var flow = PigPopUpMotion.CoverFlow()
    /// Codex R1 #5: the page under the cover, taken just before the cover is requested (the backdrop's S16 blur);
    /// nil when none was taken or the draw was incomplete (the plain dim). Released when the cover has gone.
    package var capture: UIImage?
    /// #453 (1.20.1): how many of the screen's layers were under the cover when `capture` was taken (a new capture leaves
    /// out the cover itself and anything over it); nil: not a cover's capture (nothing is taken again).
    @ObservationIgnored package var captureLayers: Int?

    /// The cover's first frame is drawn at the start values: now it opens.
    package func appeared() {
        if stage == .before { stage = .open }
    }

    #if os(tvOS)
    /// #453 (1.20.1): the appearance changed while the cover is up (Dark to Light): the page under it draws again in the
    /// new appearance, but the capture was of the old one, so Live now and Coming up stayed dark behind the pop-up until
    /// it was opened again. The page under the cover is captured again once it has drawn (`recaptureWait`).
    package func recapture() {
        guard let layers = captureLayers, capture != nil else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: PigPopUpMotion.recaptureWait(layers: layers))
            guard let self, self.captureLayers == layers, self.capture != nil else { return }
            self.capture = PigPopUpCapture.screen(layers: layers)
        }
    }
    #endif

    package init() {}
}

/// What a hosted pop-up's card grows by (`pigPopUpCard`): nil outside the host.
nonisolated package struct PigPopUpCardState: Equatable, Sendable {
    package var stage: PigPopUpMotion.Stage
    package var reduceMotion: Bool
}

extension EnvironmentValues {
    /// The pop-up host (the iPad, the iPhone), under the root that installs it (`pigPopUpHost`); nil elsewhere (the Apple TV).
    package var pigPopUpHost: PigPopUpHost? {
        get { self[PigPopUpHostKey.self] }
        set { self[PigPopUpHostKey.self] = newValue }
    }

    /// Inside a hosted pop-up: its motion's stage, for the card's grow (`pigPopUpCard`); nil when not hosted.
    package var pigPopUpCard: PigPopUpCardState? {
        get { self[PigPopUpCardKey.self] }
        set { self[PigPopUpCardKey.self] = newValue }
    }

    /// Inside a hosted pop-up: closes it (its own Done, which has no SwiftUI presentation to `dismiss`: Codex round 2);
    /// nil when not hosted.
    package var pigPopUpDismiss: (@MainActor () -> Void)? {
        get { self[PigPopUpDismissKey.self] }
        set { self[PigPopUpDismissKey.self] = newValue }
    }

    /// 1.12.0 (item 3): inside a TV pop-up's cover (`pigPopUp` on tvOS), its motion; nil elsewhere.
    package var pigPopUpCover: PigPopUpCoverState? {
        get { self[PigPopUpCoverKey.self] }
        set { self[PigPopUpCoverKey.self] = newValue }
    }
}

// MARK: The root and its overlay

extension View {
    /// Installs `host` over this view on the iPad and the iPhone: the view (the tabs) blurs under the backdrop and the
    /// pop-up, and is hidden from VoiceOver while one is up. Nothing changes on the Apple TV.
    @ViewBuilder
    package func pigPopUpHost(_ host: PigPopUpHost) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(PigPopUpRoot(host: host))
        #endif
    }

    /// A page that covers the tabs on the iPhone (a page sheet, Search) hosts its own pop-ups: the tabs' host is under it.
    /// Nothing changes on the iPad and the Apple TV.
    @ViewBuilder
    package func pigPopUpOverPage() -> some View {
        #if os(tvOS)
        self
        #else
        if PadIdiom.isPad { self } else { modifier(PigPopUpPageHost()) }
        #endif
    }

    /// A tab's page: hidden from VoiceOver while a hosted pop-up covers it. The root's own `accessibilityHidden` does not
    /// reach into the TabView's tabs (each tab is hosted apart: the 1.11.1 gate found the Recordings page still in the
    /// tree under its card), so each tab carries this too. Nothing changes without a host (the Apple TV, the iPhone).
    package func pigPopUpCoveredPage() -> some View {
        modifier(PigPopUpCoveredPage())
    }
}

private struct PigPopUpCoveredPage: ViewModifier {
    @Environment(\.pigPopUpHost) private var host

    func body(content: Content) -> some View {
        content.accessibilityHidden(host?.blocksPage ?? false)
            #if os(iOS)
            // #402 (1.21.0): a tab's page is inside the TabView's controller, so it finds it up its responder chain.
            .background { if let host { PigPopUpTabAnchor(tabBar: host.tabBar) } }
            #endif
    }
}

#if os(iOS)
/// `pigPopUpOverPage`: the page's own host.
private struct PigPopUpPageHost: ViewModifier {
    @State private var host = PigPopUpHost.forLaunch()

    func body(content: Content) -> some View { content.pigPopUpHost(host) }
}
#endif

private struct PigPopUpRoot: ViewModifier {
    let host: PigPopUpHost
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// The window's edges outside the page's frame (the status bar, the home indicator).
    @State private var outside = EdgeInsets()

    func body(content: Content) -> some View {
        // #452: the page stays blurred while a pop-up over a list comes and goes.
        let stage = host.backdropStage
        content
            // #402: an opaque blur cuts the picture off at the frame it is given, so what the tabs draw under the status bar
            // was lost and a flat strip showed there. It is given the whole window; the padding taken off again after it
            // leaves the page where it was.
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { outside = $0 }
            .padding(outside)
            // S16: the real page, blurred (none under Reduce Transparency: the fallback dim is solid).
            .animation(PigMotion.popUp(PigPopUpMotion.backdropCurve(into: stage))) {
                $0.blur(radius: CGFloat(PigPopUpMotion.blur(stage, reduceTransparency: reduceTransparency)), opaque: true)
            }
            #if DEBUG
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { host.pageTop = $0 }
            #endif
            .padding(EdgeInsets(top: -outside.top, leading: -outside.leading, bottom: -outside.bottom, trailing: -outside.trailing))
            // #402 (1.21.0): behind the page and up under the status bar, the page's canvas while a pop-up is up, never
            // the window's grey. No layout changes (a background).
            .background { if host.entry != nil { Color.pigCanvas.ignoresSafeArea() } }
            .accessibilityHidden(host.blocksPage)
            .overlay { PigPopUpLayer(host: host) }
            .environment(\.pigPopUpHost, host)
            #if os(iOS)
            // #402 (1.20.1): the real tab bar goes while a pop-up is up (a list and the one over it, #452) and comes
            // back as the last one starts to close.
            .onChange(of: host.coversTabBar) { _, covers in host.tabBar.cover(covers) }
            // Codex R1 (1.21.0): the host's own window (its anchor), and the bar it hid back if it leaves the screen.
            .background { PigPopUpTabAnchor(tabBar: host.tabBar) }
            .onDisappear { host.tabBar.release() }
            .onAppear { host.tabBar.cover(host.coversTabBar) }
            #endif
    }
}

/// The backdrop and the pop-up, over the blurred page.
private struct PigPopUpLayer: View {
    let host: PigPopUpHost
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// #453 (1.20.1): the app's appearance now (the root's: Settings › Appearance, or the system's).
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let stage = host.stage
        let reduceMotion = systemReduceMotion || host.forcesReduceMotion
        ZStack {
            if host.entry != nil {
                // #452: under a list, the page's backdrop stays open while the pop-up over the list comes and goes.
                backdrop(host.backdropStage)
                    #if DEBUG
                    // #402 (1.21.0): the probe's scrimTop (its frame's; the scrim draws on past it, under the status bar).
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { host.scrimTop = $0 }
                    #endif
            }
            // #452 (1.20.1): the list under (if any), then the pop-up on screen; each keeps its view (by its token) as it
            // moves between the two, so the list keeps its scroll and filters under the pop-up over it.
            ForEach(host.stack, id: \.token.id) { entry in
                layer(entry, top: entry === host.entry, stage: stage, reduceMotion: reduceMotion)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Touches reach the page from the moment the close starts.
        .allowsHitTesting(host.blocksPage)
        #if DEBUG
        // UI tests: the probe stays in the tree whether or not a pop-up is up ("none" when nothing is), so a read never
        // races a pop-up leaving (1.11.1 gate: a replace removed it between a test's exists and its label).
        .overlay(alignment: .topLeading) {
            if PigPopUpProbe.enabled { PigPopUpProbe(host: host).frame(width: 8, height: 8).allowsHitTesting(false) }
        }
        #endif
    }

    /// One pop-up: on screen (`top`), or the list under it (#452: drawn open, out of reach of touch and VoiceOver until
    /// the one over it starts to close). A pop-up over a list has a scrim of its own over the list; a tap on it closes
    /// the pop-up, and the list stays.
    @ViewBuilder
    private func layer(_ entry: PigPopUpEntry, top: Bool, stage: PigPopUpMotion.Stage, reduceMotion: Bool) -> some View {
        let drawn: PigPopUpMotion.Stage = top ? stage : .open
        ZStack {
            if top && host.under != nil { backdrop(stage) }
            entry.content
                // The site's environment (as its cover's content had), then the stage for the card's grow. The site
                // is on the page hidden from VoiceOver meanwhile: the pop-up never is.
                .environment(\.pigPopUpCard, PigPopUpCardState(stage: drawn, reduceMotion: reduceMotion))
                .environment(\.pigPopUpDismiss) { host.requestClose() }
                .accessibilityHidden(false)
                // #453 (1.20.1): in the host's appearance now, not the one in the site's copy of its environment.
                .environment(\.self, PigPopUpHost.drawnEnvironment(entry.environment, colorScheme: colorScheme))
                .animation(PigMotion.popUp(PigPopUpMotion.fadeCurve(into: drawn, reduceMotion: reduceMotion))) {
                    $0.opacity(PigPopUpMotion.opacity(drawn, shape: .device, reduceMotion: reduceMotion))
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { host.requestClose() }
                // #452: the list under a pop-up takes no touch and is hidden from VoiceOver until that one closes.
                .allowsHitTesting(top || stage == .after)
                .accessibilityHidden(!top)
                .onAppear { host.appeared(entry.token.id) }
                .onDisappear { host.left(entry.token.id) }
                // 1.11.1 (gate): the id outermost, so a pop-up that replaces another (card -> Record, Watch's ask,
                // programme -> channel) is a new view whose onAppear runs: with the id inside, the replacing pop-up
                // never left its start (94 %, transparent).
                .id(entry.token.id)
            #if os(iOS)
            // Codex fix check 4: keyed to the pop-up, so a replacing one gets a new key view that takes first
            // responder again (`open` resigns it, and a reused view would never ask again).
            if top { closeKeys.id(entry.token.id) }
            #endif
        }
    }

    /// The one backdrop: the scrim over the blurred page; a tap on it closes the pop-up. Under Reduce Transparency the
    /// page is not blurred and the scrim reads as solid (`PigPopUpMotion.dim`).
    private func backdrop(_ stage: PigPopUpMotion.Stage) -> some View {
        Color.pigMediaCanvas.opacity(PigPopUpMotion.dim(reduceTransparency: reduceTransparency)).ignoresSafeArea()
        .animation(PigMotion.popUp(PigPopUpMotion.backdropCurve(into: stage))) {
            $0.opacity(PigPopUpMotion.backdrop(stage))
        }
        .contentShape(Rectangle())
        .onTapGesture { host.requestClose() }
        .accessibilityHidden(true)
    }

    #if os(iOS)
    /// A hardware keyboard's Escape and Command-. close it, as they would a sheet. 1.11.1 (gate): hidden buttons with
    /// `keyboardShortcut(.cancelAction)` never heard Escape (nothing on the page is first responder once the pop-up has
    /// opened), so a key view takes first responder while the pop-up is up and answers both keys itself.
    private var closeKeys: some View {
        PigPopUpCloseKeys { host.requestClose() }
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
    #endif
}

/// #402 (1.21.0): `PigPopUpTabBar`'s decisions, pure (every platform, for the unit tests).
nonisolated package enum PigPopUpTabBarRule {
    nonisolated package enum Step: Equatable, Sendable { case hide, show, none }

    /// How many times a cover looks again (the controller not found yet, or a hide to check it held).
    package static let attempts = 4
    /// How long before each look again: after the hide's animation.
    package static let recheck: Duration = .milliseconds(250)

    /// What to do with the bar now. `covers`: a pop-up is up (`PigPopUpHost.coversTabBar`); `found`: a tab bar controller
    /// was found; `barHidden`: its bar is hidden now; `hid`: this hid it and has not shown it again. A bar hidden by
    /// something else (the slim Guide) is left to it; one this hid that came back while a pop-up is still up is hidden
    /// again; and it shows only a bar it hid, once.
    package static func step(covers: Bool, found: Bool, barHidden: Bool, hid: Bool) -> Step {
        guard found else { return .none }
        if covers { return barHidden ? .none : .hide }
        return hid ? .show : .none
    }

    /// Whether to look again: a pop-up is still up, and the controller was not found or was just told to hide (checked
    /// once the animation is over, in case the TabView's own update showed the bar again).
    package static func checksAgain(covers: Bool, found: Bool, step: Step, attempt: Int) -> Bool {
        covers && attempt < attempts && (!found || step == .hide)
    }

    /// The first node that `matches`, depth first: each root in order, then a node before its children and then what it
    /// presents. At most `limit` nodes are looked at.
    package static func first<Node>(in roots: [Node], children: (Node) -> [Node], presented: (Node) -> Node?, limit: Int = 500,
                            where matches: (Node) -> Bool) -> Node? {
        var pending = Array(roots.reversed())
        var looked = 0
        while looked < limit, let node = pending.popLast() {
            looked += 1
            if matches(node) { return node }
            if let shown = presented(node) { pending.append(shown) }
            pending.append(contentsOf: children(node).reversed())
        }
        return nil
    }

    /// Codex fix check (1.21.0): whether a tab bar controller shown in `shown` is the host's: only one in the host's own
    /// window (`own`). Before the host's anchor has given it a window none is, so a pop-up never hides another window's
    /// bar (the key window of another scene); its cover waits for the anchor.
    package static func belongs<Window: AnyObject>(_ shown: Window?, to own: Window?) -> Bool {
        guard let shown, let own else { return false }
        return shown === own
    }
}

/// #402 (1.20.1): the iPad's real tab bar goes while a hosted pop-up is up and comes back as the last one closes, by the
/// system's own hide and show (`UITabBarController.setTabBarHidden(_:animated:)`, iPadOS 18 and later; on iPadOS 17 it
/// stays as before, under the scrim). Never a picture of it: 1.18.1's drawn stand-in showed on a real iPad as a squared
/// block with a black strip (any snapshot of the iPadOS 26 floating bar fails). It brings back only a bar it hid itself.
/// #402 (1.21.0): on Mark's iPad the bar still showed, and 1.20.1 found the controller only by walking the key window's
/// children (the simulator test used the same walk). It is now found up a tab page's responder chain
/// (`PigPopUpTabAnchor`), else in the host's own window and then its scene's others; a cover looks again while it is
/// not found or until its hide has held (`PigPopUpTabBarRule`), and the bar is shown again on the controller that hid it.
/// Codex R1 (1.21.0): one per host (`PigPopUpHost.tabBar`), never process-wide, so a pop-up in one window never hides,
/// or shows again, another window's bar; a host that leaves the screen shows the bar it hid. Nothing on the Apple TV.
@MainActor
final package class PigPopUpTabBar {
    #if os(iOS)
    /// The bar this hid, and has not shown again yet.
    private var hid = false
    /// The controller whose bar this hid.
    private weak var hidden: UITabBarController?
    /// The TabView's controller, found up a tab page's responder chain.
    private weak var anchored: UITabBarController?
    /// The host's window, from its anchors.
    private weak var window: UIWindow?
    /// What the host wants now (`coversTabBar`).
    private var wanted = false
    private var check: Task<Void, Never>?
    /// The probe (#402, 1.21.0): how the controller was last found, and how often this hid and showed the bar.
    private(set) package var via = "none"
    private(set) package var hides = 0
    private(set) package var shows = 0

    /// The host's `coversTabBar` changed.
    package func cover(_ covers: Bool) {
        // The iPhone's sheet comes up over its tab bar, which stays (hiding it would move the page under the sheet).
        wanted = covers && PigPopUpShape.device == .card
        check?.cancel()
        check = nil
        apply(attempt: 0)
    }

    /// Codex R1: the host has left the screen: the bar it hid comes back, and nothing looks again.
    package func release() {
        cover(false)
    }

    private func apply(attempt: Int) {
        // The controller that hid the bar has gone (and its bar with it).
        if hid && hidden == nil { hid = false }
        let found = hidden ?? controller()
        let step = PigPopUpTabBarRule.step(covers: wanted, found: found != nil, barHidden: found?.isTabBarHidden ?? false,
                                           hid: hid)
        if let tabs = found {
            switch step {
            case .hide:
                hid = true
                hidden = tabs
                hides += 1
                tabs.setTabBarHidden(true, animated: true)
            case .show:
                hid = false
                hidden = nil
                shows += 1
                tabs.setTabBarHidden(false, animated: true)
            case .none:
                break
            }
        }
        guard PigPopUpTabBarRule.checksAgain(covers: wanted, found: found != nil, step: step, attempt: attempt) else { return }
        check = Task { @MainActor [weak self] in
            try? await Task.sleep(for: PigPopUpTabBarRule.recheck)
            guard !Task.isCancelled, let self else { return }
            self.apply(attempt: attempt + 1)
        }
    }

    /// UI tests: the tab bar controller's own reading (nil: none found).
    package var hiddenNow: Bool? {
        guard let tabs = hidden ?? controller() else { return nil }
        return tabs.isTabBarHidden
    }

    /// One of the host's anchors is in a window (`PigPopUpTabAnchor`): that is the host's window, and a tab's page finds
    /// the TabView's controller up its responder chain (the root's own anchor finds none, and keeps the one found).
    package func anchor(from view: UIView) {
        var changed = false
        if let own = view.window, own !== window {
            window = own
            changed = true
        }
        var responder: UIResponder? = view
        while let current = responder {
            if let tabs = current as? UITabBarController {
                if tabs !== anchored { changed = true }
                anchored = tabs
                break
            }
            responder = current.next
        }
        // Codex fix check: a cover asked for before the host had its window is applied now.
        if changed && wanted && !hid {
            check?.cancel()
            check = nil
            apply(attempt: 0)
        }
    }

    /// The host's TabView controller: the one its tab's page found, else the first from the host's window's root down
    /// its children and what each presents; either only while it is shown in the host's window
    /// (`PigPopUpTabBarRule.belongs`). None before the host's anchor has given it a window (`via=waiting`): no other
    /// window's, not even the key window's (Codex fix check).
    package func controller() -> UITabBarController? {
        guard let window else {
            via = "waiting"
            return nil
        }
        if let anchored, PigPopUpTabBarRule.belongs(anchored.viewIfLoaded?.window, to: window) {
            via = "anchor"
            return anchored
        }
        let found = PigPopUpTabBarRule.first(in: [window.rootViewController].compactMap { $0 }, children: { $0.children },
                                             presented: { $0.presentedViewController }) { $0 is UITabBarController }
        guard let tabs = found as? UITabBarController, PigPopUpTabBarRule.belongs(tabs.viewIfLoaded?.window, to: window) else {
            via = "none"
            return nil
        }
        via = "window"
        return tabs
    }
    #endif
}

#if os(iOS)
/// #402 (1.21.0): a hidden UIKit view of the host's (on its root, and on each tab's page through `pigPopUpCoveredPage`):
/// once in a window it tells the host's `PigPopUpTabBar` its window, and a page finds the TabView's controller up its
/// responder chain, which no walk down from a window can miss.
private struct PigPopUpTabAnchor: UIViewRepresentable {
    let tabBar: PigPopUpTabBar

    final class AnchorView: UIView {
        weak var tabBar: PigPopUpTabBar?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { tabBar?.anchor(from: self) }
        }
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.tabBar = tabBar
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.tabBar = tabBar
        if uiView.window != nil { tabBar.anchor(from: uiView) }
    }
}
#endif

#if os(iOS)
/// Escape and Command-. for the hosted pop-up (`closeKeys`): first responder from when it is in the window.
private struct PigPopUpCloseKeys: UIViewRepresentable {
    let close: @MainActor () -> Void

    final class KeyView: UIView {
        var close: (@MainActor () -> Void)?

        override var canBecomeFirstResponder: Bool { true }

        override var keyCommands: [UIKeyCommand]? {
            let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(closeKey))
            let period = UIKeyCommand(input: ".", modifierFlags: .command, action: #selector(closeKey))
            escape.wantsPriorityOverSystemBehavior = true
            period.wantsPriorityOverSystemBehavior = true
            return [escape, period]
        }

        @objc private func closeKey() { close?() }

        /// 1.11.1 (gate): Escape as a raw press too: the gate's simulator delivered Command-. to the key command, never
        /// Escape.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if presses.contains(where: { $0.key?.keyCode == .keyboardEscape }) { close?(); return }
            super.pressesBegan(presses, with: event)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }
    }

    func makeUIView(context: Context) -> KeyView {
        let view = KeyView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.isAccessibilityElement = false
        view.close = close
        return view
    }

    func updateUIView(_ view: KeyView, context: Context) { view.close = close }
}
#endif

// MARK: The card

extension View {
    /// A hosted pop-up's card: it grows about its own centre from 94 % (97 % for the widest card), and shrinks to 97 % as
    /// it closes; nothing under Reduce Motion or outside the host. PadCard and `pigPopUpPresentation` apply it.
    package func pigPopUpCard(width: PadCardWidth = .medium) -> some View {
        modifier(PigPopUpCardMotion(width: width))
    }

    /// While `disabled`, a tap outside, Escape and Command-. leave the hosted pop-up up (the iPad's
    /// `interactiveDismissDisabled`).
    package func pigPopUpDismissDisabled(_ disabled: Bool) -> some View {
        modifier(PigPopUpDismissDisabled(disabled: disabled))
    }
}

private struct PigPopUpCardMotion: ViewModifier {
    let width: PadCardWidth
    @Environment(\.pigPopUpCard) private var card
    /// 1.12.0 (item 3): in a TV pop-up's cover the card grows by the cover's stage.
    @Environment(\.pigPopUpCover) private var cover
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    #if DEBUG
    @Environment(\.pigPopUpHost) private var host
    /// #453 (UI tests): the appearance the card is drawn in, for the host's probe.
    @Environment(\.colorScheme) private var colorScheme
    #endif

    func body(content: Content) -> some View {
        let stage = card?.stage ?? cover?.stage ?? .open
        let reduceMotion = card?.reduceMotion ?? (cover == nil ? true : systemReduceMotion)
        content
            .animation(PigMotion.popUp(PigPopUpMotion.scaleCurve(into: stage, reduceMotion: reduceMotion))) {
                $0.scaleEffect(CGFloat(PigPopUpMotion.cardScale(stage, width: width, reduceMotion: reduceMotion)))
            }
            #if DEBUG
            .onAppear { if card != nil { host?.cardWidth = width } }
            .onChange(of: colorScheme, initial: true) { _, now in if card != nil { host?.cardScheme = now } }
            #endif
    }
}

private struct PigPopUpDismissDisabled: ViewModifier {
    let disabled: Bool
    @Environment(\.pigPopUpHost) private var host
    @Environment(\.pigPopUpCard) private var card
    @Environment(\.pigPopUpCover) private var cover

    func body(content: Content) -> some View {
        content.onChange(of: disabled, initial: true) { _, now in
            if card != nil { host?.dismissDisabled = now }
            // 1.12.0 (item 3): a TV pop-up's cover stays up on Menu meanwhile.
            cover?.dismissDisabled = now
        }
    }
}

// MARK: The sites

extension View {
    /// A pop-up for `item`: on the iPad and the iPhone, in the host over the blurred page; elsewhere `fullScreenCover(item:)`
    /// with the same arguments. `onDismiss` runs once it has gone (or was dropped before it showed).
    /// `afterClose` (Codex round 2) runs only for a request that was shown, once its close has finished: a viewer's
    /// action kept for after the card (play, open a menu) belongs to the card it was chosen on, never to one dropped
    /// while that card closed. Without the host it runs after `onDismiss`, as the cover's dismissal.
    /// `staysUnder` (#452, 1.20.1): a full list (All live games, Coming up): on the iPad another site's pop-up opens over
    /// it, one level, and it stays up under it (`PigPopUpFlow.parent`). Nothing changes without the host.
    package func pigPopUp<Item: Identifiable, Card: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                   afterClose: (() -> Void)? = nil, staysUnder: Bool = false,
                                                   @ViewBuilder content: @escaping (Item) -> Card) -> some View {
        modifier(PigPopUpItem(item: item, onDismiss: onDismiss, afterClose: afterClose, card: content,
                              staysUnder: staysUnder))
    }

    /// A pop-up while `isPresented`: on the iPad, in the root's host over the blurred page; elsewhere
    /// `fullScreenCover(isPresented:)` with the same arguments. `afterClose` as for `pigPopUp(item:)`.
    package func pigPopUp<Card: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                              afterClose: (() -> Void)? = nil,
                              @ViewBuilder content: @escaping () -> Card) -> some View {
        modifier(PigPopUpFlag(isPresented: isPresented, onDismiss: onDismiss, afterClose: afterClose, card: content))
    }
}

/// The cover's one dismissal, where there is no host: `onDismiss`, then `afterClose`.
private func pigPopUpCoverDismissal(_ onDismiss: (() -> Void)?, _ afterClose: (() -> Void)?) -> (() -> Void)? {
    guard onDismiss != nil || afterClose != nil else { return nil }
    return {
        onDismiss?()
        afterClose?()
    }
}

private struct PigPopUpItem<Item: Identifiable, Card: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let afterClose: (() -> Void)?
    let card: (Item) -> Card
    /// #452 (1.20.1): a full list, which another site's pop-up opens over (`pigPopUp(staysUnder:)`).
    var staysUnder = false
    @Environment(\.pigPopUpHost) private var host
    /// The site's environment, which the pop-up is drawn in (as a cover's content inherits it).
    @Environment(\.self) private var environment
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        if let host {
            content
                .onChange(of: item?.id, initial: true) { _, _ in sync(host) }
                .background { relay(host) }
                // The site went (its page closed): its pop-up goes with it, as a cover would.
                .onDisappear { host.dismiss(owner: owner) }
        } else {
            #if os(tvOS)
            // 1.12.0 (item 3): the TV's cover, with the pop-up's fade and grow.
            content.modifier(PigPopUpTVCover(item: $item, onDismiss: onDismiss, afterClose: afterClose, card: card))
            #else
            content.fullScreenCover(item: $item, onDismiss: pigPopUpCoverDismissal(onDismiss, afterClose)) { card($0).pigCountsAsUp() }
            #endif
        }
    }

    private func sync(_ host: PigPopUpHost) {
        guard let shown = item else {
            host.dismiss(owner: owner)
            return
        }
        host.present(owner: owner, key: AnyHashable(shown.id), content: AnyView(card(shown)), environment: environment,
                     close: PigPopUpCancel.item($item, id: shown.id), onDismiss: onDismiss, afterClose: afterClose,
                     staysUnder: staysUnder)
    }

    @ViewBuilder
    private func relay(_ host: PigPopUpHost) -> some View {
        if let shown = item {
            PigPopUpRelay {
                host.update(owner: owner, key: AnyHashable(shown.id), content: AnyView(card(shown)), environment: environment)
            }
        }
    }
}

private struct PigPopUpFlag<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let afterClose: (() -> Void)?
    let card: () -> Card
    @Environment(\.pigPopUpHost) private var host
    @Environment(\.self) private var environment
    @State private var owner = UUID()

    /// The one key a flag's pop-up has.
    private static var key: AnyHashable { AnyHashable("shown") }

    func body(content: Content) -> some View {
        if let host {
            content
                .onChange(of: isPresented, initial: true) { _, _ in sync(host) }
                .background { relay(host) }
                .onDisappear { host.dismiss(owner: owner) }
        } else {
            #if os(tvOS)
            // 1.12.0 (item 3): the TV's cover, with the pop-up's fade and grow (the flag as its one request).
            let flag = $isPresented
            let card = self.card
            content.modifier(PigPopUpTVCover(item: Binding<PigPopUpFlagRequest?>(get: { flag.wrappedValue ? PigPopUpFlagRequest() : nil },
                                                                                 set: { flag.wrappedValue = $0 != nil }),
                                             onDismiss: onDismiss, afterClose: afterClose, card: { _ in card() }))
            #else
            content.fullScreenCover(isPresented: $isPresented, onDismiss: pigPopUpCoverDismissal(onDismiss, afterClose)) {
                card().pigCountsAsUp()
            }
            #endif
        }
    }

    private func sync(_ host: PigPopUpHost) {
        guard isPresented else {
            host.dismiss(owner: owner)
            return
        }
        host.present(owner: owner, key: Self.key, content: AnyView(card()), environment: environment,
                     close: PigPopUpCancel.flag($isPresented), onDismiss: onDismiss, afterClose: afterClose)
    }

    @ViewBuilder
    private func relay(_ host: PigPopUpHost) -> some View {
        if isPresented {
            PigPopUpRelay {
                host.update(owner: owner, key: Self.key, content: AnyView(card()), environment: environment)
            }
        }
    }
}

/// A request's cancel (Codex round 1): sets its site's binding back only while the binding still holds that request, so
/// a late close (a tap outside as it closes, a waiting one dropped) never clears a newer one.
package enum PigPopUpCancel {
    package static func item<Item: Identifiable>(_ binding: Binding<Item?>, id: Item.ID) -> () -> Void {
        { if binding.wrappedValue?.id == id { binding.wrappedValue = nil } }
    }

    package static func flag(_ binding: Binding<Bool>) -> () -> Void {
        { if binding.wrappedValue { binding.wrappedValue = false } }
    }
}

#if os(tvOS)
/// A flag's one request, as its TV cover's item.
private struct PigPopUpFlagRequest: Identifiable {
    var id: Int { 0 }
}

/// 1.12.0 (item 3, POPUP-MOTION-SPEC B "Fade and grow" on the Apple TV): a pop-up's cover, so the system keeps the focus
/// inside it, Menu, focus back on what opened it and one cover at a time; inside it the backdrop (S16) and the card fade
/// and grow by `PigPopUpMotion` (94 % to 100 %, 97 % for the wide card; Reduce Motion a fade only). The cover itself comes
/// and goes without the system's fade: it shows the site's request (`shown`) at once, and when the site lets it go the
/// close plays first and the cover leaves at its end. A second request waits for that, then opens (never stacked).
/// Codex R1 #4: the cover counts as gone only at its native `onDismiss` (`PigPopUpMotion.CoverFlow`): a request made
/// before then waits for it, and Menu sets the site's request back only once its close has played.
/// Simulator check (the Mac gate): that presenting under `disablesAnimations` drops tvOS's cover fade. If it does not,
/// the result is the system's fade with the grow inside it, acceptable for now.
private struct PigPopUpTVCover<Item: Identifiable, Card: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let afterClose: (() -> Void)?
    let card: (Item) -> Card
    /// The request on screen: the site's, kept until its close has played.
    @State private var shown: Item?
    @State private var cover = PigPopUpCoverState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: Binding(get: { shown }, set: { if $0 == nil { systemClosed() } }),
                             onDismiss: dismissed) { presented in
                PigPopUpCoverContent(cover: cover, close: { requestClose() }) {
                    card(current(presented))
                }
            }
            .onChange(of: item?.id, initial: true) { _, _ in sync() }
            // A play started from outside (a Top Shelf channel, a timer) closes it, as a detail cover (#14).
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
                if let shown { PigPopUpCancel.item($item, id: shown.id)() }
            }
    }

    /// The site's latest copy of the request on screen (it follows the site, as a cover's content did).
    private func current(_ presented: Item) -> Item {
        if let item, item.id == presented.id { return item }
        return presented
    }

    /// The site's request, as the flow names it.
    private var requested: AnyHashable? { item.map { AnyHashable($0.id) } }

    /// The site's request changed.
    private func sync() {
        run(cover.flow.request(requested))
    }

    /// Codex R1 #4: does what the cover's flow says.
    private func run(_ effects: [PigPopUpMotion.CoverFlow.Effect]) {
        for effect in effects {
            switch effect {
            case .present(let id):
                // The site's dismissal (run just before) may have changed its request: then the flow takes the new one.
                if let item, AnyHashable(item.id) == id { open(item) } else { run(cover.flow.notPresented(id, now: requested)) }
            case .playClose(let id): close(id)
            case .release(let id):
                if let item, AnyHashable(item.id) == id { self.item = nil }
            case .remove(let id):
                guard let shown, AnyHashable(shown.id) == id else { break }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { self.shown = nil }
            case .dismissed: finish()
            }
        }
    }

    private func open(_ request: Item) {
        cover.closing = nil
        cover.dismissDisabled = false
        cover.stage = .before
        // Codex R1 #5: the page is captured before the cover is requested (before, as the cover joined the window).
        cover.capture = PigPopUpCapture.screen()
        // #453 (1.20.1): the layers under the cover, for a capture taken again after a switch of appearance.
        cover.captureLayers = PigPopUpCapture.layerCount()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { shown = request }
    }

    /// The close plays (the backdrop clears, the card fades and shrinks), then the cover is let go.
    private func close(_ id: AnyHashable) {
        cover.stage = .after
        let token = UUID()
        cover.closing = token
        let cover = self.cover
        let seconds = PigPopUpMotion.closeSeconds(reduceMotion: reduceMotion)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard cover.closing == token else { return }
            cover.closing = nil
            run(cover.flow.closePlayed(id))
        }
    }

    /// Menu (unless the content handles it, or keeps the pop-up up while it saves): the close plays, then the site's
    /// request is set back (Codex R1 #4: before, it was set back at once).
    private func requestClose() {
        guard !cover.dismissDisabled else { return }
        run(cover.flow.menu())
    }

    /// The system took the cover down itself: the site lets it go too.
    private func systemClosed() {
        guard let shown else { return }
        cover.closing = nil
        run(cover.flow.systemClosed(AnyHashable(shown.id)))
    }

    /// SwiftUI reports the cover gone (Codex R1 #4: only now is it gone): the site's dismissal, then a request made
    /// meanwhile opens. The flow first hears the site's latest request, in case its change has not reached `sync` yet.
    private func dismissed() {
        guard cover.flow.phase == .dismissing, let gone = cover.flow.shown else { return }
        _ = cover.flow.request(requested)  // while it leaves, this only records the request
        run(cover.flow.coverGone(gone))
    }

    /// The cover has gone: the site's dismissal, as the cover's was.
    private func finish() {
        cover.closing = nil
        cover.stage = .before
        cover.capture = nil
        cover.captureLayers = nil
        pigPopUpCoverDismissal(onDismiss, afterClose)?()
    }
}

/// A TV pop-up cover's content: the card fades by the cover's stage (its grow is `pigPopUpCard`, its backdrop
/// `pigPopUpBackground`), opens once its first frame is drawn, and Menu closes it with the close motion.
private struct PigPopUpCoverContent<Card: View>: View {
    let cover: PigPopUpCoverState
    let close: () -> Void
    @ViewBuilder let card: () -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stage = cover.stage
        card()
            .environment(\.pigPopUpCover, cover)
            .animation(PigMotion.popUp(PigPopUpMotion.fadeCurve(into: stage, reduceMotion: reduceMotion))) {
                $0.opacity(PigPopUpMotion.cardOpacity(stage, reduceMotion: reduceMotion))
            }
            .onExitCommand(perform: close)
            .onAppear { cover.appeared() }
            .pigCountsAsUp()
    }
}
#endif

/// Hands a site's pop-up to the host each time the site draws, so the pop-up follows the site's state (its clock, its
/// lists) as a cover's content did. A representable because its update is where SwiftUI hands a view's new state to
/// something outside it; it draws nothing.
private struct PigPopUpRelay: UIViewRepresentable {
    let send: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) { send() }
}

#if DEBUG
/// UI tests (PIGTV_UI_TEST_POPUP_PROBE=1): the host's state as an accessibility label ("debug.popUp"), for
/// IPadPopUpMotionUITests.
package struct PigPopUpProbe: UIViewRepresentable {
    package static let enabled = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_POPUP_PROBE"] == "1"
    package let host: PigPopUpHost

    final package class ProbeView: UIView {
        weak package var host: PigPopUpHost?

        override package init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityIdentifier = "debug.popUp"
            isUserInteractionEnabled = false
            alpha = 0.02
        }

        required package init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override package var accessibilityLabel: String? {
            get { host?.probe ?? "none" }
            set {}
        }
    }

    package func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        view.host = host
        return view
    }

    package func updateUIView(_ view: ProbeView, context: Context) { view.host = host }
}
#endif
