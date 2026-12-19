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

/// One pop-up the host shows, or will once what is up has gone. Its content is the presenting site's, kept fresh by the
/// site (`PigPopUpRelay`) and drawn in the site's environment, as a cover's would be.
@Observable @MainActor
final class PigPopUpEntry {
    let token: PigPopUpFlow.Token
    /// The site's item (its id), so the site's next draw updates this one and not one closing before it.
    let key: AnyHashable
    var content: AnyView
    var environment: EnvironmentValues
    /// Sets the site's binding back (a tap outside, Escape, a pop-up from another site replacing it).
    let close: () -> Void
    /// Runs once it has gone, or once it was dropped without showing (an acknowledgement: the app presenter's).
    let onDismiss: (() -> Void)?
    /// Runs only if it was shown, once its close has finished: the viewer's own action from it (Codex round 2: a request
    /// dropped meanwhile never runs the shown one's action early).
    let afterClose: (() -> Void)?

    init(token: PigPopUpFlow.Token, key: AnyHashable, content: AnyView, environment: EnvironmentValues,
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

/// The iPad's one pop-up slot (`PigPopUpFlow`) and its motion's stage. Installed once at the root (`pigPopUpHost`) and
/// reached through the environment (`pigPopUpHost`).
@Observable @MainActor
final class PigPopUpHost {
    /// The pop-up on screen (opening, open or closing).
    private(set) var entry: PigPopUpEntry?
    /// Where its motion is.
    private(set) var stage: PigPopUpMotion.Stage = .before
    /// Its own content keeps it up for now (the Record pop-up while it saves: `pigPopUpDismissDisabled`).
    var dismissDisabled = false

    @ObservationIgnored private var flow = PigPopUpFlow()
    /// Every pop-up handed over and not yet gone (up, or waiting), by its token's id.
    @ObservationIgnored private var entries: [UUID: PigPopUpEntry] = [:]
    /// What VoiceOver was on when the pop-up opened: it goes back there once the pop-up has gone.
    @ObservationIgnored private var opener: Any?
    /// The clock (tests inject one).
    @ObservationIgnored var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// UI tests: Reduce Motion forced on (`PIGTV_UI_TEST_REDUCE_MOTION=1`); the system's setting is read by the views.
    let forcesReduceMotion: Bool
    /// UI tests: every opening held this many milliseconds in (`PIGTV_UI_TEST_POPUP_HOLD`), for a mid-open screenshot.
    let hold: Double?

    init(forcesReduceMotion: Bool = false, hold: Double? = nil) {
        self.forcesReduceMotion = forcesReduceMotion
        self.hold = hold
    }

    /// The app's host; a UI test's launch may force Reduce Motion or hold the openings.
    static func forLaunch() -> PigPopUpHost {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        return PigPopUpHost(forcesReduceMotion: environment["PIGTV_UI_TEST_REDUCE_MOTION"] == "1",
                            hold: environment["PIGTV_UI_TEST_POPUP_HOLD"].flatMap { Double($0) })
        #else
        return PigPopUpHost()
        #endif
    }

    /// A pop-up is up and not closing: the backdrop takes every touch and the page is hidden from VoiceOver.
    var blocksPage: Bool { entry != nil && stage != .after }

    // MARK: The sites

    /// A site's binding holds `key`: shown now, or once what is up has closed. The same one again only refreshes it.
    func present(owner: UUID, key: AnyHashable, content: AnyView, environment: EnvironmentValues,
                 close: @escaping () -> Void, onDismiss: (() -> Void)?, afterClose: (() -> Void)? = nil) {
        if let same = pending(owner: owner, key: key) {
            same.content = content
            same.environment = environment
            return
        }
        let token = PigPopUpFlow.Token(id: UUID(), owner: owner)
        entries[token.id] = PigPopUpEntry(token: token, key: key, content: content, environment: environment,
                                          close: close, onDismiss: onDismiss, afterClose: afterClose)
        run(flow.present(token))
    }

    /// The site drew again: its pop-up's content and environment, as a cover's would follow the site.
    func update(owner: UUID, key: AnyHashable, content: AnyView, environment: EnvironmentValues) {
        guard let same = pending(owner: owner, key: key) else { return }
        same.content = content
        same.environment = environment
    }

    /// A site's binding went back (or the site went away): its pop-up closes, or stops waiting.
    func dismiss(owner: UUID) {
        run(flow.dismiss(owner: owner))
    }

    // MARK: The overlay

    /// A tap outside, Escape, Command-. or VoiceOver's escape: closes from wherever the open has got to.
    func requestClose() {
        guard !dismissDisabled else { return }
        run(flow.closeShown())
    }

    /// The pop-up's first frame is drawn at its start: now it opens (or holds, under a UI test).
    func appeared(_ id: UUID) {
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
    func left(_ id: UUID) {
        guard flow.shown == nil, entries[id] == nil else { return }
        announce(opener)
        opener = nil
    }

    // MARK: Running the flow

    private func pending(owner: UUID, key: AnyHashable) -> PigPopUpEntry? {
        if let shown = flow.shown, shown.owner == owner, flow.phase != .closing, let up = entries[shown.id], up.key == key {
            return up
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
            }
        }
    }

    private func open(_ token: PigPopUpFlow.Token) {
        guard let next = entries[token.id] else { return }
        if opener == nil { opener = Self.focusedElement() }
        dismissDisabled = false
        stage = .before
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

    private func announce(_ element: Any?) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .screenChanged, argument: element)
    }

    private static func focusedElement() -> Any? {
        UIAccessibility.isVoiceOverRunning ? UIAccessibility.focusedElement(using: .notificationVoiceOver) : nil
    }

    #if DEBUG
    /// UI tests: the card's width class, as the card reported it (`pigPopUpCard`).
    @ObservationIgnored var cardWidth: PadCardWidth?
    /// UI tests (#402): the system tab bar's picture stands in for it inside the blurred page (`PigPopUpTabBarStandIn`).
    @ObservationIgnored var tabBarPictured = false
    /// UI tests (Codex review of 1.18.1, medium): where the picture is drawn, in window points (`barFrame=x,y,w,h`).
    @ObservationIgnored var tabBarFrame: CGRect = .zero
    /// UI tests (Mac gate, 1.18.1): why no picture was taken, when none was (`barMiss=`).
    @ObservationIgnored var tabBarMiss = ""

    /// UI tests (`PigPopUpProbe`): the stage and the values drawn for it.
    var probe: String {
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
        return "stage=\(name) start=\(figure(reduceMotion ? 1 : PigPopUpMotion.startScale(for: width)))"
            + " scale=\(figure(PigPopUpMotion.cardScale(stage, width: width, reduceMotion: reduceMotion)))"
            + " opacity=\(figure(PigPopUpMotion.cardOpacity(stage, reduceMotion: reduceMotion)))"
            + " blur=\(figure(PigPopUpMotion.blur(stage, reduceTransparency: UIAccessibility.isReduceTransparencyEnabled)))"
            + " dim=\(figure(dim * PigPopUpMotion.backdrop(stage)))"
            + " reduceMotion=\(reduceMotion ? 1 : 0)"
            + " bar=\(tabBarPictured ? "picture" : "system")"
            + " barMiss=\(tabBarMiss.isEmpty ? "-" : tabBarMiss)"
            + " barFrame=\([tabBarFrame.minX, tabBarFrame.minY, tabBarFrame.width, tabBarFrame.height].map { String(Int($0.rounded())) }.joined(separator: ","))"
    }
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
final class PigPopUpCoverState {
    var stage: PigPopUpMotion.Stage = .before
    /// `pigPopUpDismissDisabled`: Menu leaves it up.
    var dismissDisabled = false
    /// The close playing now: its end lets the cover go only if no other close or open came meanwhile.
    @ObservationIgnored var closing: UUID?
    /// Codex R1 #4: the cover and its site's requests (`PigPopUpMotion.CoverFlow`): what is shown, closing or leaving,
    /// and what waits for it to have gone.
    @ObservationIgnored var flow = PigPopUpMotion.CoverFlow()
    /// Codex R1 #5: the page under the cover, taken just before the cover is requested (the backdrop's S16 blur);
    /// nil when none was taken or the draw was incomplete (the plain dim). Released when the cover has gone.
    var capture: UIImage?

    /// The cover's first frame is drawn at the start values: now it opens.
    func appeared() {
        if stage == .before { stage = .open }
    }
}

/// What a hosted pop-up's card grows by (`pigPopUpCard`): nil outside the host.
nonisolated struct PigPopUpCardState: Equatable, Sendable {
    var stage: PigPopUpMotion.Stage
    var reduceMotion: Bool
}

extension EnvironmentValues {
    /// The iPad's pop-up host, under the root that installs it (`pigPopUpHost`); nil elsewhere (the Apple TV, the iPhone).
    var pigPopUpHost: PigPopUpHost? {
        get { self[PigPopUpHostKey.self] }
        set { self[PigPopUpHostKey.self] = newValue }
    }

    /// Inside a hosted pop-up: its motion's stage, for the card's grow (`pigPopUpCard`); nil when not hosted.
    var pigPopUpCard: PigPopUpCardState? {
        get { self[PigPopUpCardKey.self] }
        set { self[PigPopUpCardKey.self] = newValue }
    }

    /// Inside a hosted pop-up: closes it (its own Done, which has no SwiftUI presentation to `dismiss`: Codex round 2);
    /// nil when not hosted.
    var pigPopUpDismiss: (@MainActor () -> Void)? {
        get { self[PigPopUpDismissKey.self] }
        set { self[PigPopUpDismissKey.self] = newValue }
    }

    /// 1.12.0 (item 3): inside a TV pop-up's cover (`pigPopUp` on tvOS), its motion; nil elsewhere.
    var pigPopUpCover: PigPopUpCoverState? {
        get { self[PigPopUpCoverKey.self] }
        set { self[PigPopUpCoverKey.self] = newValue }
    }
}

// MARK: The root and its overlay

extension View {
    /// Installs `host` over this view on the iPad: the view (the tabs) blurs under the backdrop and the pop-up, and is
    /// hidden from VoiceOver while one is up. Elsewhere nothing changes.
    @ViewBuilder
    func pigPopUpHost(_ host: PigPopUpHost) -> some View {
        if PadIdiom.isPad { modifier(PigPopUpRoot(host: host)) } else { self }
    }

    /// A tab's page: hidden from VoiceOver while a hosted pop-up covers it. The root's own `accessibilityHidden` does not
    /// reach into the TabView's tabs (each tab is hosted apart: the 1.11.1 gate found the Recordings page still in the
    /// tree under its card), so each tab carries this too. Nothing changes without a host (the Apple TV, the iPhone).
    func pigPopUpCoveredPage() -> some View {
        modifier(PigPopUpCoveredPage())
    }
}

private struct PigPopUpCoveredPage: ViewModifier {
    @Environment(\.pigPopUpHost) private var host

    func body(content: Content) -> some View {
        content.accessibilityHidden(host?.blocksPage ?? false)
    }
}

private struct PigPopUpRoot: ViewModifier {
    let host: PigPopUpHost
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    #if os(iOS)
    /// #402: the system tab bar's picture while a pop-up is up.
    @State private var tabBar = PigPopUpTabBarStandIn()
    #endif

    func body(content: Content) -> some View {
        let stage = host.stage
        content
            #if os(iOS)
            // #402: the system's floating tab bar is drawn by UIKit outside the content this blur reaches (only the scrim
            // covered it, so it stayed sharp over the blurred page). While a pop-up is up the bar is hidden and its
            // picture, drawn here inside the page, blurs with it; no frost.
            .overlay { PigPopUpTabBarPicture(standIn: tabBar) }
            #endif
            // S16: the real page, blurred (none under Reduce Transparency: the fallback dim is solid).
            .animation(PigMotion.popUp(PigPopUpMotion.backdropCurve(into: stage))) {
                $0.blur(radius: CGFloat(PigPopUpMotion.blur(stage, reduceTransparency: reduceTransparency)), opaque: true)
            }
            .accessibilityHidden(host.blocksPage)
            .overlay { PigPopUpLayer(host: host) }
            .environment(\.pigPopUpHost, host)
            #if os(iOS)
            .onChange(of: host.entry != nil) { _, up in standIn(popUpUp: up, reduceTransparency: reduceTransparency) }
            .onChange(of: reduceTransparency) { _, now in standIn(popUpUp: host.entry != nil, reduceTransparency: now) }
            // Codex review of 1.18.1 (medium): a turn or a resize with a pop-up up makes the picture stale (its size and
            // place are the old layout's): the bar comes back at once, and is pictured again once the new layout is drawn.
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                tabBar.layoutChanged(popUpUp: { host.entry != nil }, reduceTransparency: { reduceTransparency }) { noteBar() }
                noteBar()
            }
            .onDisappear { tabBar.restore(); noteBar() }
            #endif
    }

    #if os(iOS)
    private func standIn(popUpUp: Bool, reduceTransparency: Bool) {
        tabBar.update(popUpUp: popUpUp, reduceTransparency: reduceTransparency)
        noteBar()
    }

    private func noteBar() {
        #if DEBUG
        host.tabBarPictured = tabBar.image != nil
        host.tabBarFrame = tabBar.image != nil ? tabBar.shownFrame : .zero
        host.tabBarMiss = tabBar.miss
        #endif
    }
    #endif
}

#if os(iOS)
/// #402 (S16 on the iPad): the system's floating tab bar while a hosted pop-up is up. UIKit draws the bar where the page's
/// SwiftUI blur does not reach, so as the pop-up opens the bar is drawn into a picture, the picture takes its place inside
/// the blurred page (`PigPopUpTabBarPicture`) and the bar itself is hidden (its alpha, so nothing is laid out again); once
/// the pop-up has gone (its close has brought the blur back to 0) the bar comes back. Only when
/// `PigPopUpMotion.tabBarStandsIn` says so: never under Reduce Transparency, nor when the bar is hidden (the slim Guide).
/// An incomplete draw keeps the bar as it was (sharp under the scrim, as before #402).
@Observable @MainActor
final class PigPopUpTabBarStandIn {
    /// The bar's picture, while it stands in.
    private(set) var image: UIImage?
    /// Where the bar is, in window points.
    private(set) var frame: CGRect = .zero
    /// The bar hidden while its picture stands in, and its alpha before.
    @ObservationIgnored private weak var bar: UIView?
    @ObservationIgnored private var alpha: CGFloat = 1
    /// The bar's return once the pop-up has gone, a beat later: a pop-up that replaces another (a card's Record) opens
    /// after the first has gone, and the picture then stays rather than the bar being drawn again while UIKit may still
    /// have it hidden (a picture of nothing). The picture is at blur 0 by then, so the wait does not show.
    @ObservationIgnored private var returning: Task<Void, Never>?
    private static let returnDelay: Duration = .milliseconds(150)

    /// The pop-up came or went, or Reduce Transparency changed.
    func update(popUpUp: Bool, reduceTransparency: Bool) {
        if image != nil {
            returning?.cancel()
            returning = nil
            guard !PigPopUpMotion.tabBarStandsIn(popUpUp: popUpUp, reduceTransparency: reduceTransparency, barShown: true) else {
                return
            }
            if reduceTransparency {
                restore()
                return
            }
            returning = Task { [weak self] in
                try? await Task.sleep(for: PigPopUpTabBarStandIn.returnDelay)
                guard !Task.isCancelled else { return }
                self?.restore()
            }
            return
        }
        guard let found = Self.systemBar() else { miss = popUpUp ? "nobar:" + Self.describeRoot() : ""; return }
        guard let window = found.window else { miss = popUpUp ? "nowindow" : ""; return }
        let bounds = found.bounds
        let shown = !found.isHidden && found.alpha > 0 && bounds.width > 0 && bounds.height > 0
        guard PigPopUpMotion.tabBarStandsIn(popUpUp: popUpUp, reduceTransparency: reduceTransparency, barShown: shown) else {
            miss = popUpUp ? "hidden:\(found.isHidden ? 1 : 0)/\(String(format: "%.2f", found.alpha))/\(Int(bounds.width))x\(Int(bounds.height))" : ""
            return
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale
        format.opaque = false
        // Mac gate (1.18.1, T3): the floating bar is a full-width strip drawn black outside its capsule. The whole bar is
        // drawn and the page shows only its capsule (`PigPopUpTabBarPicture`'s mask). Codex check of 664 (medium): a
        // floating bar whose capsule is not found is left as it is (sharp under the scrim), never pictured whole.
        let shape = Self.capsule(in: found)
        guard shape != nil || found is UITabBar else { miss = popUpUp ? "nocapsule" : ""; return }
        var drawn = false
        let picture = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            drawn = found.drawHierarchy(in: bounds, afterScreenUpdates: false)
        }
        guard drawn else { miss = "nodraw"; return }
        miss = ""
        capsule = shape
        frame = found.convert(bounds, to: window)
        bar = found
        alpha = found.alpha
        image = picture
    }

    /// Codex review of 1.18.1 (medium): the page's size changed (a turn, Stage Manager, Split View). A picture taken
    /// before is the old layout's size and place, so the bar comes back now (sharp under the scrim, as before #402, never
    /// off-centre or left over where the new layout hides it); once the new layout has been drawn, it is pictured again
    /// if a pop-up is still up and the bar is still shown (`update`, which looks the bar up again).
    @ObservationIgnored private var relayout: Task<Void, Never>?
    private static let relayoutDelay: Duration = .milliseconds(400)
    func layoutChanged(popUpUp: @escaping @MainActor () -> Bool, reduceTransparency: @escaping @MainActor () -> Bool,
                       pictured: @escaping @MainActor () -> Void) {
        // Codex round 2 (medium): a picture up, or one waiting to be taken again (a resize still going on, Stage Manager,
        // Split View): each change restores and waits again, so the last one pictures the settled layout.
        let wanted = image != nil || relayout != nil
        relayout?.cancel()
        relayout = nil
        guard wanted else { return }
        if image != nil { restore() }
        relayout = Task { [weak self] in
            try? await Task.sleep(for: PigPopUpTabBarStandIn.relayoutDelay)
            guard !Task.isCancelled, let self, self.image == nil, popUpUp() else { return }
            self.update(popUpUp: true, reduceTransparency: reduceTransparency())
            pictured()
        }
    }

    /// The picture is in the page: the bar itself goes (not before, so the bar never blinks out).
    func pictureShown() {
        guard image != nil, let bar else { return }
        bar.alpha = 0
    }

    /// The bar is back and the picture goes.
    func restore() {
        returning?.cancel()
        returning = nil
        if image == nil { relayout?.cancel(); relayout = nil }
        bar?.alpha = alpha
        bar = nil
        image = nil
        capsule = nil
    }

    /// The tab bar of the TabView under the key window's root (the iPad's tabs, `LibraryView`). Mac gate (1.18.1): on
    /// iPadOS 26 and later the bar drawn at the top is the tab container's floating bar, a view of its own, and the
    /// controller's `tabBar` is in no window; the floating bar is found by its class, the outermost one shown.
    private static func systemBar() -> UIView? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap { $0.keyWindow }
            .first
        guard let root = window?.rootViewController, let tabs = tabs(in: root) else { return nil }
        if tabs.tabBar.window != nil { return tabs.tabBar }
        return floatingBar(in: tabs.view)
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

    /// The floating bar's capsule, in the bar's points: only it is shown (the strip around it draws black).
    private(set) var capsule: CGRect?
    /// What is shown of the picture, in window points.
    var shownFrame: CGRect { capsule.map { $0.offsetBy(dx: frame.minX, dy: frame.minY) } ?? frame }

    /// The floating bar's capsule (iPadOS 26 and later), in the bar's points: its tabs (the item cells, found by their
    /// class) and the capsule's 4 pt edge above and below; nil on a plain bar or when no tab is laid out.
    private static func capsule(in bar: UIView) -> CGRect? {
        guard !(bar is UITabBar) else { return nil }
        var cells: [UIView] = []
        var level = bar.subviews
        for _ in 0..<8 where !level.isEmpty {
            cells += level.filter { String(describing: type(of: $0)).hasSuffix("TabBarItemCell") && !$0.isHidden && !$0.bounds.isEmpty }
            level = level.flatMap(\.subviews)
        }
        guard !cells.isEmpty else { return nil }
        let tabs = cells.map { $0.convert($0.bounds, to: bar) }.reduce(CGRect.null) { $0.union($1) }
        // the capsule is the tabs' own width, 4 pt taller above and below
        return tabs.insetBy(dx: 0, dy: -4).intersection(bar.bounds)
    }

    /// UI tests: why the last look found no picture to take.
    @ObservationIgnored private(set) var miss = ""

    private static func describeRoot() -> String {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.compactMap { $0.keyWindow }.first
        guard let root = window?.rootViewController else { return "noroot" }
        func walk(_ c: UIViewController, _ depth: Int) -> [String] {
            guard depth < 4 else { return [] }
            return [String(describing: type(of: c))] + c.children.flatMap { walk($0, depth + 1) }
        }
        return walk(root, 0).prefix(8).joined(separator: ">")
    }

    private static func tabs(in controller: UIViewController) -> UITabBarController? {
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let found = tabs(in: child) { return found }
        }
        return nil
    }
}

/// #402: the system tab bar's picture where the bar is, inside the page the pop-up blurs (`PigPopUpRoot`).
private struct PigPopUpTabBarPicture: View {
    let standIn: PigPopUpTabBarStandIn

    var body: some View {
        GeometryReader { proxy in
            if let image = standIn.image {
                let origin = proxy.frame(in: .global).origin
                let frame = standIn.frame
                Image(uiImage: image)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .mask(alignment: .topLeading) {
                        if let capsule = standIn.capsule {
                            Capsule()
                                .frame(width: capsule.width, height: capsule.height)
                                .offset(x: capsule.minX, y: capsule.minY)
                        } else {
                            Rectangle()
                        }
                    }
                    .position(x: frame.midX - origin.x, y: frame.midY - origin.y)
                    .onAppear { standIn.pictureShown() }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif

/// The backdrop and the pop-up, over the blurred page.
private struct PigPopUpLayer: View {
    let host: PigPopUpHost
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let stage = host.stage
        let reduceMotion = systemReduceMotion || host.forcesReduceMotion
        ZStack {
            if let entry = host.entry {
                backdrop(stage)
                entry.content
                    // The site's environment (as its cover's content had), then the stage for the card's grow. The site
                    // is on the page hidden from VoiceOver meanwhile: the pop-up never is.
                    .environment(\.pigPopUpCard, PigPopUpCardState(stage: stage, reduceMotion: reduceMotion))
                    .environment(\.pigPopUpDismiss) { host.requestClose() }
                    .accessibilityHidden(false)
                    .environment(\.self, entry.environment)
                    .animation(PigMotion.popUp(PigPopUpMotion.fadeCurve(into: stage, reduceMotion: reduceMotion))) {
                        $0.opacity(PigPopUpMotion.cardOpacity(stage, reduceMotion: reduceMotion))
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { host.requestClose() }
                    .onAppear { host.appeared(entry.token.id) }
                    .onDisappear { host.left(entry.token.id) }
                    // 1.11.1 (gate): the id outermost, so a pop-up that replaces another (card -> Record, Watch's ask,
                    // programme -> channel) is a new view whose onAppear runs: with the id inside, the replacing pop-up
                    // never left its start (94 %, transparent).
                    .id(entry.token.id)
                #if os(iOS)
                // Codex fix check 4: keyed to the pop-up, so a replacing one gets a new key view that takes first
                // responder again (`open` resigns it, and a reused view would never ask again).
                closeKeys.id(entry.token.id)
                #endif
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
    func pigPopUpCard(width: PadCardWidth = .medium) -> some View {
        modifier(PigPopUpCardMotion(width: width))
    }

    /// While `disabled`, a tap outside, Escape and Command-. leave the hosted pop-up up (the iPad's
    /// `interactiveDismissDisabled`).
    func pigPopUpDismissDisabled(_ disabled: Bool) -> some View {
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
    /// A pop-up for `item`: on the iPad, in the root's host over the blurred page; elsewhere `fullScreenCover(item:)`
    /// with the same arguments. `onDismiss` runs once it has gone (or was dropped before it showed).
    /// `afterClose` (Codex round 2) runs only for a request that was shown, once its close has finished: a viewer's
    /// action kept for after the card (play, open a menu) belongs to the card it was chosen on, never to one dropped
    /// while that card closed. Without the host it runs after `onDismiss`, as the cover's dismissal.
    func pigPopUp<Item: Identifiable, Card: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                   afterClose: (() -> Void)? = nil,
                                                   @ViewBuilder content: @escaping (Item) -> Card) -> some View {
        modifier(PigPopUpItem(item: item, onDismiss: onDismiss, afterClose: afterClose, card: content))
    }

    /// A pop-up while `isPresented`: on the iPad, in the root's host over the blurred page; elsewhere
    /// `fullScreenCover(isPresented:)` with the same arguments. `afterClose` as for `pigPopUp(item:)`.
    func pigPopUp<Card: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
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
            content.fullScreenCover(item: $item, onDismiss: pigPopUpCoverDismissal(onDismiss, afterClose), content: card)
            #endif
        }
    }

    private func sync(_ host: PigPopUpHost) {
        guard let shown = item else {
            host.dismiss(owner: owner)
            return
        }
        host.present(owner: owner, key: AnyHashable(shown.id), content: AnyView(card(shown)), environment: environment,
                     close: PigPopUpCancel.item($item, id: shown.id), onDismiss: onDismiss, afterClose: afterClose)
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
            content.fullScreenCover(isPresented: $isPresented, onDismiss: pigPopUpCoverDismissal(onDismiss, afterClose),
                                    content: card)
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
enum PigPopUpCancel {
    static func item<Item: Identifiable>(_ binding: Binding<Item?>, id: Item.ID) -> () -> Void {
        { if binding.wrappedValue?.id == id { binding.wrappedValue = nil } }
    }

    static func flag(_ binding: Binding<Bool>) -> () -> Void {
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
struct PigPopUpProbe: UIViewRepresentable {
    static let enabled = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_POPUP_PROBE"] == "1"
    let host: PigPopUpHost

    final class ProbeView: UIView {
        weak var host: PigPopUpHost?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityIdentifier = "debug.popUp"
            isUserInteractionEnabled = false
            alpha = 0.02
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var accessibilityLabel: String? {
            get { host?.probe ?? "none" }
            set {}
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        view.host = host
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) { view.host = host }
}
#endif
