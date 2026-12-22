import SwiftUI
#if os(tvOS)
import QuartzCore
import UIKit
#endif

// Build 2 (D2, D3, D4; BUILD2-SPEC.md › 1): the Apple TV tab roots have no header row. One pig, `PigCornerMark`, belongs to
// the tab container (LibraryView), not to a page: 66 high at x 80, vertically centred on the system tab bar, and it shows
// and hides with the bar (focus moving down into a page hides the bar and the pig with it). It is outside the pages, so a
// tab switch never moves it (D11). The splash's pig lands on it (#342's anchor: `splashLandingSpot`). Each tab root's
// content starts at y 140 in window coordinates, under the bar (`pigTabRootTop`). iPhone and iPad keep `PigPageHeader`.

/// Where the corner pig sits for a tab bar frame, and how visible it is (pure, `PigCornerMarkTests`).
nonisolated package enum PigCornerMarkLayout {
    /// From the screen's left edge (the pages' content edge).
    package static let x: CGFloat = 80
    package static let height: CGFloat = PigRootHeaderMetrics.markHeight
    package static let width: CGFloat = PigRootHeaderMetrics.markWidth

    /// The pig's frame (window coordinates) for the tab bar's frame: x 80, `height` high, centred on the bar's middle.
    package static func frame(bar: CGRect) -> CGRect {
        CGRect(x: x, y: (bar.midY - height / 2).rounded(), width: width, height: height)
    }

    /// The pig's opacity: the bar's own, 0 when the bar is hidden, has no size or lies wholly off `screen`.
    package static func opacity(bar: CGRect, hidden: Bool, alpha: CGFloat, screen: CGRect) -> CGFloat {
        guard !hidden, bar.width > 0, bar.height > 0, bar.maxY > screen.minY, bar.minY < screen.maxY else { return 0 }
        return min(max(alpha, 0), 1)
    }
}

/// 1.14.0 (Q5 C): the Apple TV's clock, top right on every tab, centred on the tab bar and shown with it (as the pig).
/// Pure (`PigTabClockTests`).
nonisolated package enum PigTabClockLayout {
    /// From the screen's right edge (the pages' content edge, as the pig's x 80 at the left).
    package static let trailing: CGFloat = 80
    package static let fontSize: CGFloat = 38

    /// The clock's frame (window coordinates) for the bar's frame, the screen's width and the text's size.
    package static func frame(bar: CGRect, screenWidth: CGFloat, size: CGSize) -> CGRect {
        let width = size.width.rounded(.up), height = size.height.rounded(.up)
        return CGRect(x: (screenWidth - trailing - width).rounded(), y: (bar.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    /// "7:40 pm": the time as the app writes it, lower case, no seconds.
    package static func text(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)).lowercased()
    }

    /// How long until the next minute begins (the clock changes then, never mid-minute).
    package static func untilNextMinute(_ date: Date) -> TimeInterval {
        max(0.5, 60 - date.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))
    }
}

/// 1.4.1: the tab bar's settled frame, for the splash's landing spot (pure, `PigCornerMarkTests`). While the splash's glide
/// draws the tab view low (a transform), UIKit lays the bar out higher inside it, so the bar keeps its place on screen:
/// its frame without the transform is then wrong by the glide (the pig landed 32 pt above the corner pig). So the frame
/// seen before the glide counts and is kept; with none, the frame on screen, the transform included. (1.6.2: the glide
/// is now an animation only, `SplashHandoff.glide`, and the tab view's transform stays put, so `glide` is 0.)
nonisolated package struct PigLandingBar: Equatable, Sendable {
    private(set) package var frame: CGRect?
    private var seenStill = false

    /// `bar`: the bar's frame without the tab view's transform; `glide`: that transform's y; `opacity`: the corner pig's.
    /// A bar that is hidden, fading or partly above the screen has no settled place and changes nothing.
    mutating package func sample(bar: CGRect, glide: CGFloat, opacity: CGFloat) {
        guard opacity >= 1, bar.minY >= 0 else { return }
        if glide == 0 {
            frame = bar
            seenStill = true
        } else if !seenStill {
            frame = bar.offsetBy(dx: 0, dy: glide)
        }
    }
}

/// D2: where a tab root's content starts (pure, `PigCornerMarkTests`).
nonisolated package enum PigTabRootLayout {
    /// The content's top in window coordinates, under the tab bar (the M1 board's y 140).
    package static let contentTop: CGFloat = 140

    /// The padding that puts the content's top at `contentTop` when the page's own frame starts at `pageMinY` (window
    /// coordinates). Negative when the page starts lower (the content then reaches up into the page's top inset).
    package static func topPadding(pageMinY: CGFloat) -> CGFloat { contentTop - pageMinY.rounded() }

    /// 1.11.1 (R1): the same for another content top (the iPad's y 100, `PadMetrics.contentTop`).
    package static func topPadding(pageMinY: CGFloat, contentTop top: CGFloat) -> CGFloat { top - pageMinY.rounded() }
}

extension View {
    /// 1.11.1 (R1): on the iPad, a tab root laid out inside the safe area (Settings: its columns are a stack, not a
    /// window-sized page) starts its content at y 100 in window coordinates, under the tab line, as the TV's `pigTabRootTop`
    /// does at 140. Nothing on the iPhone or the Apple TV.
    @ViewBuilder
    package func padTabRootTop(_ name: String) -> some View {
        #if os(iOS)
        if PadIdiom.isPad { modifier(PadTabRootTop(name: name)) } else { self }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct PadTabRootTop: ViewModifier {
    let name: String
    /// The page's outer frame's top in window coordinates (nil until measured: no padding before the first layout).
    @State private var pageMinY: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.top, pageMinY.map { PigTabRootLayout.topPadding(pageMinY: $0, contentTop: CGFloat(PadMetrics.contentTop)) } ?? 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { pageMinY = $0 }
    }
}
#endif

extension View {
    /// D2: on the Apple TV, a tab root's content starts at y 140 (window coordinates), under the tab bar, whatever the
    /// page's own top inset is. The page's outer frame is measured and the content padded inside it, so the padding never
    /// moves what is measured (no layout loop). `name` marks the content's top for the UI tests (DEBUG). Nothing elsewhere.
    @ViewBuilder
    package func pigTabRootTop(_ name: String, isTabRoot: Bool = true) -> some View {
        #if os(tvOS)
        if isTabRoot { modifier(PigTabRootTop(name: name)) } else { self }
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct PigTabRootTop: ViewModifier {
    let name: String
    /// The page's outer frame's top in window coordinates (nil until measured: no padding before the first layout).
    @State private var pageMinY: CGFloat?

    func body(content: Content) -> some View {
        content
            #if DEBUG
            .overlay(alignment: .topLeading) {
                // The content's top for the UI tests (PageHeaderPlacementUITests): invisible, never focusable.
                Color.clear.frame(width: 2, height: 2)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("page.top.\(name)")
            }
            #endif
            .padding(.top, pageMinY.map { PigTabRootLayout.topPadding(pageMinY: $0) } ?? 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { pageMinY = $0 }
    }
}

/// The system tab bar as the corner pig needs it: its frame in window coordinates (without the splash's glide, which is a
/// transform on the tab view that SwiftUI's frames never include either) and its opacity.
@Observable @MainActor
final package class PigTabBarState {
    private(set) package var bar: CGRect = .zero
    private(set) package var opacity: CGFloat = 0

    /// The pig's frame, once the bar has been found.
    package var markFrame: CGRect? { bar.isEmpty ? nil : PigCornerMarkLayout.frame(bar: bar) }

    /// The shown tab's name (the pig's DEBUG stand-in names it) and whether the splash has landed (the pig shows only
    /// then). Read by the watcher, which draws the pig, never by a SwiftUI body.
    @ObservationIgnored package var title = "" { didSet { if title != oldValue { changed?() } } }
    @ObservationIgnored package var landed = true { didSet { if landed != oldValue { changed?() } } }
    /// The watcher's redraw of the pig.
    @ObservationIgnored package var changed: (@MainActor () -> Void)?

    package func update(bar: CGRect, opacity: CGFloat) {
        // Rounded so presentation values that differ in the last bits never redraw the pig.
        let bar = CGRect(x: bar.minX.rounded(), y: bar.minY.rounded(), width: bar.width.rounded(), height: bar.height.rounded())
        let opacity = (opacity * 100).rounded() / 100
        if bar != self.bar { self.bar = bar }
        if opacity != self.opacity { self.opacity = opacity }
    }

    package init() {}
}

/// D3/D4: the one corner pig, over the tab view. `title`: the shown tab's name, the splash's landing key.
/// The pig itself is a UIKit view the tab bar watcher places in the tab view and fades with the bar (`PigTabBarWatcher.place`): drawn by
/// SwiftUI in this overlay, reading the bar's state, it broke focus moves made in code inside the pages (Settings' press
/// into its page and Menu back to its menu went to the tab bar). SwiftUI only reports the landing spot to the splash,
/// until the splash's pig has landed there.
package struct PigCornerMark: View {
    package let title: String
    /// Kept up to date by `pigTabBarProbe` on the tab view (LibraryView).
    package let state: PigTabBarState
    @Environment(SplashHandoff.self) private var splash: SplashHandoff?

    package var body: some View {
        Group {
            if let splash, !splash.landed {
                GeometryReader { geometry in
                    let origin = geometry.frame(in: .global).origin
                    if let mark = state.markFrame {
                        Color.clear.frame(width: mark.width, height: mark.height)
                            .splashLandingSpot(title) // #342, D4: the splash's pig lands here
                            .position(x: mark.midX - origin.x, y: mark.midY - origin.y)
                    }
                }
            }
            #if DEBUG
            // Where the splash's pig landed, for SplashPageReadyUITests; a fixed frame, so nothing redraws with the bar.
            if let splash, splash.landed, let spot = splash.flewTo {
                GeometryReader { geometry in
                    let origin = geometry.frame(in: .global).origin
                    Color.clear.frame(width: spot.width, height: spot.height)
                        .accessibilityElement()
                        .accessibilityIdentifier("splash.landedAt")
                        .position(x: spot.midX - origin.x, y: spot.midY - origin.y)
                }
            }
            #endif
        }
        .allowsHitTesting(false)
        .onAppear {
            state.title = title
            state.landed = splash?.landed ?? true
        }
        .onChange(of: title) { _, title in state.title = title }
        .onChange(of: splash?.landed ?? true) { _, landed in state.landed = landed }
    }

    package init(title: String, state: PigTabBarState) {
        self.title = title
        self.state = state
    }
}

extension View {
    /// D3/D4: finds the tab bar and keeps `state` (the corner pig's) up to date; on the tab view's background, never in
    /// its overlay.
    package func pigTabBarProbe(_ state: PigTabBarState) -> some View {
        background { PigTabBarProbe(state: state).frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

extension UITabBarController {
    /// The tab view's controller under `window`: down its view controllers (the TabView's controller is a child of the
    /// hosting controller), else down its views (a view whose next responder is the controller), a few levels deep.
    package static func pigFind(in window: UIWindow?) -> UITabBarController? {
        guard let window else { return nil }
        var controllers: [UIViewController] = window.rootViewController.map { [$0] } ?? []
        while !controllers.isEmpty {
            let controller = controllers.removeFirst()
            if let tabs = controller as? UITabBarController { return tabs }
            controllers += controller.children
        }
        var level: [UIView] = [window]
        for _ in 0..<14 where !level.isEmpty {
            for view in level { if let tabs = view.next as? UITabBarController { return tabs } }
            level = level.flatMap(\.subviews)
        }
        return nil
    }
}

/// Finds the tab bar and keeps `PigTabBarState` up to date. The bar moves and fades in UIKit animations (tvOS hides it
/// when focus goes down into a page), so after anything that can move it (a focus update, a change to its layer, a layout
/// of this probe) the bar's presentation is sampled every frame for a short while, and the pig follows it frame by frame.
private struct PigTabBarProbe: UIViewRepresentable {
    let state: PigTabBarState

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.watcher = PigTabBarWatcher(state: state)
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {}

    static func dismantleUIView(_ probe: Probe, coordinator: ()) { probe.watcher?.stop() }

    final class Probe: UIView {
        var watcher: PigTabBarWatcher?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override var canBecomeFocused: Bool { false }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { watcher?.start(in: window) } else { watcher?.stop() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            watcher?.sample(for: 0.3)
        }
    }
}

@MainActor
final package class PigTabBarWatcher: NSObject {
    private let state: PigTabBarState
    private weak var window: UIWindow?
    private weak var tabs: UITabBarController?
    private var link: CADisplayLink?
    private var sampleUntil: CFTimeInterval = 0
    private var observations: [NSKeyValueObservation] = []
    private var focusObserver: NSObjectProtocol?
    private var retries = 0
    private var landing = PigLandingBar()
    /// The pig: the mark's frame (x 80, 66 high, centred on the bar), its image centred in it.
    private var pig: UIView?
    /// 1.14.0 (Q5 C): the clock at the bar's right, faded with it, and the timer that turns it each minute.
    private var clock: UILabel?
    private var clockTimer: Timer?

    package init(state: PigTabBarState) {
        self.state = state
        super.init()
        state.changed = { [weak self] in self?.read() }
    }

    package func start(in window: UIWindow) {
        self.window = window
        if focusObserver == nil {
            focusObserver = NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil,
                                                                   queue: .main) { @Sendable [weak self] _ in
                // queue: .main, and focus updates are main-thread only (as TabBarStyle).
                MainActor.assumeIsolated { self?.sample(for: 0.8) }
            }
        }
        find()
    }

    package func stop() {
        link?.invalidate()
        link = nil
        pig?.removeFromSuperview()
        pig = nil
        clock?.removeFromSuperview()
        clock = nil
        clockTimer?.invalidate()
        clockTimer = nil
        observations = []
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        focusObserver = nil
        window = nil
        tabs = nil
    }

    /// Looks for the tab view's controller (it may not be in the window yet on the first pass: tried again shortly).
    private func find() {
        guard tabs == nil, let window else { return }
        guard let found = UITabBarController.pigFind(in: window) else {
            guard retries < 20 else { return }
            retries += 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                self?.find()
            }
            return
        }
        tabs = found
        let layer = found.tabBar.layer
        // Swift 6: KVO callbacks are @Sendable and hop to the main actor (AGENTS.md).
        let changed: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in self?.sample(for: 0.8) }
        }
        observations = [
            layer.observe(\.position, options: [.new]) { @Sendable _, _ in changed() },
            layer.observe(\.bounds, options: [.new]) { @Sendable _, _ in changed() },
            layer.observe(\.isHidden, options: [.new]) { @Sendable _, _ in changed() },
            layer.observe(\.opacity, options: [.new]) { @Sendable _, _ in changed() },
        ]
        TabPushCoordinator.shared.install(on: found) // D11: the tab push
        sample(for: 0.5)
    }

    /// Reads the bar now and on every frame for `seconds` (a later call extends it). Each frame moves only the UIKit pig;
    /// SwiftUI's state follows the bar only until the splash has landed (its landing spot): the pig redrawn by SwiftUI on
    /// each frame of a focus change lost focus moves made in code (Settings' press into its page and Menu back to its
    /// menu went to the tab bar).
    package func sample(for seconds: CFTimeInterval) {
        if tabs == nil { find() }
        if let tabs { TabPushCoordinator.shared.install(on: tabs) } // re-installed if SwiftUI replaced the delegate
        sampleUntil = max(sampleUntil, CACurrentMediaTime() + seconds)
        read()
        guard link == nil, tabs != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        read()
        if CACurrentMediaTime() > sampleUntil {
            link.invalidate()
            self.link = nil
        }
    }

    private func read() {
        guard let tabs, let tabsView = tabs.viewIfLoaded, let window = tabsView.window else { return }
        let bar = tabs.tabBar
        // The bar in the tab view's own space, as drawn now (its presentation, mid-animation included); the tab view's own
        // transform (the splash's glide) is left out, as SwiftUI's frames leave it out.
        let local: CGRect
        if let shown = bar.layer.presentation(), let tabsShown = tabsView.layer.presentation() {
            local = shown.convert(shown.bounds, to: tabsShown)
        } else {
            local = bar.convert(bar.bounds, to: tabsView)
        }
        let origin = CGPoint(x: tabsView.center.x - tabsView.bounds.width / 2, y: tabsView.center.y - tabsView.bounds.height / 2)
        var frame = local.offsetBy(dx: origin.x - tabsView.bounds.minX, dy: origin.y - tabsView.bounds.minY)
        if let superview = tabsView.superview { frame = superview.convert(frame, to: window) }
        let alpha = CGFloat((bar.layer.presentation() ?? bar.layer).opacity)
        let opacity = PigCornerMarkLayout.opacity(bar: frame, hidden: bar.isHidden || bar.window == nil, alpha: alpha,
                                                  screen: window.bounds)
        if !state.landed { // the splash's landing spot only
            landing.sample(bar: frame, glide: tabsView.transform.ty, opacity: opacity)
            if let settled = landing.frame { state.update(bar: settled, opacity: opacity) }
        }
        place(bar: frame, opacity: opacity, in: tabsView, window: window)
    }

    /// The pig, the tab view's top subview: over the pages and the push's snapshots (which move inside the tab view's
    /// own transition view), under anything SwiftUI lays over the tabs (the app's presented pages). The splash's glide
    /// (a transform on the tab view) is put back before the pig shows (`SplashHandoff.land`), so it never moves it.
    private func place(bar: CGRect, opacity: CGFloat, in tabsView: UIView, window: UIWindow) {
        let pig = self.pig ?? makePig()
        self.pig = pig
        if pig.superview !== tabsView { tabsView.addSubview(pig) } else if tabsView.subviews.last !== pig { tabsView.bringSubviewToFront(pig) }
        let rounded = CGRect(x: bar.minX.rounded(), y: bar.minY.rounded(), width: bar.width.rounded(), height: bar.height.rounded())
        pig.frame = tabsView.convert(PigCornerMarkLayout.frame(bar: rounded), from: window)
        let shown = state.landed ? (opacity * 100).rounded() / 100 : 0
        pig.alpha = shown
        placeClock(bar: rounded, alpha: shown, in: tabsView, window: window)
        #if DEBUG
        // The pig's place, shown state and tab for the UI tests (PageHeaderPlacementUITests): the pig is hidden from
        // VoiceOver (brand) in a release build.
        pig.isAccessibilityElement = true
        pig.accessibilityIdentifier = "page.cornerMark"
        pig.accessibilityLabel = state.title
        pig.accessibilityValue = shown > 0.5 ? "shown" : "hidden"
        #endif
    }

    /// The clock, the tab view's top subview beside the pig, at the bar's right, with the pig's opacity.
    private func placeClock(bar: CGRect, alpha: CGFloat, in tabsView: UIView, window: UIWindow) {
        let clock = self.clock ?? makeClock()
        self.clock = clock
        if clock.superview !== tabsView { tabsView.addSubview(clock) } else { tabsView.bringSubviewToFront(clock) }
        let frame = PigTabClockLayout.frame(bar: bar, screenWidth: window.bounds.width, size: clock.intrinsicContentSize)
        clock.frame = tabsView.convert(frame, from: window)
        clock.alpha = alpha
        #if DEBUG
        clock.accessibilityIdentifier = "page.clock"
        clock.accessibilityValue = alpha > 0.5 ? "shown" : "hidden"
        #endif
    }

    private func makeClock() -> UILabel {
        let label = UILabel()
        label.isUserInteractionEnabled = false
        label.font = UIFont.monospacedDigitSystemFont(ofSize: PigTabClockLayout.fontSize, weight: .medium)
        label.textColor = UIColor(Color.pigText)
        label.text = PigTabClockLayout.text(Date())
        label.isAccessibilityElement = true
        label.accessibilityTraits = .staticText
        clock = label
        scheduleClockTick()
        return label
    }

    /// Turns the clock at each new minute.
    private func scheduleClockTick() {
        clockTimer?.invalidate()
        let timer = Timer(timeInterval: PigTabClockLayout.untilNextMinute(Date()), repeats: false) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let clock = self.clock else { return }
                clock.text = PigTabClockLayout.text(Date())
                self.sample(for: 0.1)
                self.scheduleClockTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    /// The mark's box with the PigLogo image centred in it, sized as PigBrandMark draws it.
    private func makePig() -> UIView {
        let box = UIView()
        box.isUserInteractionEnabled = false
        box.backgroundColor = .clear
        box.isAccessibilityElement = false
        box.accessibilityElementsHidden = false
        let image = UIImageView(image: UIImage(named: "PigLogo"))
        image.contentMode = .scaleAspectFit
        image.isAccessibilityElement = false
        let width = PigCornerMarkLayout.width, height = PigCornerMarkLayout.height
        let side = min(width, height * 1000 / 797) / BrandLayout.markInkFraction
        image.frame = CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
        image.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        box.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        box.addSubview(image)
        return box
    }
}
#endif
