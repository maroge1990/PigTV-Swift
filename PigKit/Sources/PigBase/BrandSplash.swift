import SwiftUI
import UIKit
import QuartzCore

// The branded start-up view (Pig family brand), maroge1990/PigTV#342 option C, "Into the header" (Mark, 18 Nov 2026).
// One pig from the first frame to the last:
//   the launch frame: the canvas colour, the pig and its static halo, exactly the launch image (BrandLayout is the
//             geometry of both; Tools/render-launch.swift draws the image), so nothing jumps. It holds (at least 0.6 s)
//             until the app is ready: start-up has finished, the page Home opens on has its first content in and laid
//             out, and the first freshness pass (the guide, the Top Shelf) is done; the page and the pass are waited
//             for at most 4 s past start-up's end (1.6.2, Mark: the animation stalled while the app worked under it).
//   from ready (A) the halo's bloom swells and settles (1.5 s); the name alone (the kit's wordmark, placed where the
//             stacked lockup has it, never a second pig) rises 10 pt and fades in under the pig (from A + 0.35 s, 0.65 s).
//   A + 1.4 s the name fades out; the pig glides and shrinks onto the pig mark of Home's page header (PigPageHeader; on
//             the Apple TV the tab view's corner pig, PigCornerMark) while the halo, the bloom and the canvas fade and
//             Home fades in and glides 18 pt up into place; at A + 2.6 s the header's own mark takes over at the same
//             place and size, so nothing visibly swaps. Nothing loads while it plays (`AppRootCover.keepFresh`).
// Home's glide is drawn, never laid out: a Core Animation animation on the layer of the view that holds Home's tabs (found
// from the header's landing spot, `SplashGlideProbe`), which neither SwiftUI's layout nor UIKit's (the view's own
// transform and safe area never move: 1.6.2) sees. A SwiftUI offset (or visualEffect, or projection)
// moved Home against the screen's safe area and SwiftUI laid the page out again by its new insets (60 pt lower on the
// Apple TV, a 1-2 pt shimmer on the iPad and iPhone), so the pig landed where the header was while risen and the page
// jumped when it settled. Home without tabs (sign-in, Offline) has no header to land on and only fades.
// The splash plays its full sequence even when start-up is quicker (this changes brand §8's "never adds delay"; Mark's
// choice), and only once the opening page's first content is in, so the pig lands on a page that is already still (Mark,
// 19 Nov 2026). It plays on a cold launch only: a return from the background shows the app as it was left, with no splash. With
// no saved sign-in there is no splash (LaunchStep): the first screen is sign-in, not Home.
//
// Reduce Motion: no bloom, the name fades in without rising, and the splash cross-fades to Home (no flight). Reduce
// Transparency: plain canvas, no glow. The quiet progress indicator shows over the launch frame only when start-up is
// still running after the whole sequence would have ended.

/// #342: the splash's timeline in seconds from its first frame, and its decisions (pure, `SplashTimelineTests`).
nonisolated package enum SplashTimeline {
    /// The launch frame holds at least this long.
    package static let launchHold: Double = 0.6
    /// The bloom swells, then settles.
    package static let bloomSwell: Double = 0.75
    package static let bloomSettle: Double = 0.75
    /// The name starts rising in this long after the launch frame, and takes `nameIn`.
    package static let nameDelay: Double = 0.35
    package static let nameIn: Double = 0.65
    /// The earliest hand-off: the pig and the name have settled.
    package static let settled: Double = 2.0
    /// From the animation's start (the launch frame's end) to the settled pig and name, the hand-off's start: 1.4 s.
    package static var playToSettled: Double { settled - launchHold }
    /// From the hand-off's start: the name fades out at once; the pig flies after `flightDelay`; Home glides in after
    /// `revealDelay`. Both end together.
    package static let nameOut: Double = 0.3
    package static let flightDelay: Double = 0.35
    package static let flight: Double = 0.85
    package static let revealDelay: Double = 0.4
    package static let reveal: Double = 0.8
    /// Halo and bloom fade out over the flight's first part.
    package static let glowOut: Double = 0.5

    /// How far the name rises and Home glides, in points on a 600 pt splash (scaled with the splash's side).
    package static let nameRise: CGFloat = 10
    package static let contentRise: CGFloat = 18

    /// From the hand-off's start to Home on its own (the header's mark taking over): 1.2 s.
    package static var handoff: Double { max(flightDelay + flight, revealDelay + reveal) }
    /// The whole splash when start-up is quicker than it: 3.2 s.
    package static var minimumLength: Double { settled + handoff }

    /// The page Home opens on is laid out this long after it says its first content is in (`splashPageReady`).
    package static let pageSettle: Double = 0.15
    /// The longest the launch frame waits for that page and the first freshness pass, past start-up's end.
    package static let readyWaitCap: Double = 4

    /// 1.6.2: when the launch frame ends and the whole animation plays (the app is ready): start-up has finished, the
    /// opening page's first content is in and laid out (`pageReadyAt` + `pageSettle`) and the first freshness pass has
    /// finished (`freshAt`), and the launch frame has held `launchHold`, whichever is latest; but the page and the pass
    /// are waited for at most `readyWaitCap` past start-up's end. nil while start-up still runs (it has no cap).
    /// `pageReadyAt`, `freshAt`: when the page said its content is in, when the pass finished; nil: not yet (the answer
    /// is then the cap, which a later answer can only bring forward); 0: nothing to wait for (sign-in, Offline).
    package static func animationStart(restoreFinishedAt: Double?, pageReadyAt: Double? = 0, freshAt: Double? = 0) -> Double? {
        guard let restoreFinishedAt else { return nil }
        let earliest = max(launchHold, restoreFinishedAt)
        let latest = max(earliest, restoreFinishedAt + readyWaitCap)
        guard let pageReadyAt, let freshAt else { return latest }
        return min(max(earliest, pageReadyAt + pageSettle, freshAt), latest)
    }

    /// When the hand-off starts: the settled pig and name, `playToSettled` after the animation's start.
    package static func handoffStart(restoreFinishedAt: Double?, pageReadyAt: Double? = 0, freshAt: Double? = 0) -> Double? {
        animationStart(restoreFinishedAt: restoreFinishedAt, pageReadyAt: pageReadyAt, freshAt: freshAt).map { $0 + playToSettled }
    }

    /// When Home is on its own.
    package static func end(restoreFinishedAt: Double?, pageReadyAt: Double? = 0, freshAt: Double? = 0) -> Double? {
        handoffStart(restoreFinishedAt: restoreFinishedAt, pageReadyAt: pageReadyAt, freshAt: freshAt).map { $0 + handoff }
    }

    /// The quiet progress indicator (over the launch frame): only when start-up is still running after the whole
    /// sequence would have ended.
    package static func showsProgress(at t: Double, restoreFinished: Bool) -> Bool {
        !restoreFinished && t >= minimumLength
    }

    nonisolated package enum Phase: Equatable, Sendable { case launchFrame, namingIn, settled, handingOff, done }

    package static func phase(at t: Double, restoreFinishedAt: Double?, pageReadyAt: Double? = 0, freshAt: Double? = 0) -> Phase {
        guard let start = animationStart(restoreFinishedAt: restoreFinishedAt, pageReadyAt: pageReadyAt, freshAt: freshAt),
              t >= start else { return .launchFrame }
        if t >= start + playToSettled + handoff { return .done }
        if t >= start + playToSettled { return .handingOff }
        return t < start + nameDelay + nameIn ? .namingIn : .settled
    }

    nonisolated package enum Handoff: Equatable, Sendable { case flight, crossFade }

    /// 1.11.1 (R1): the key the iPad's corner pig reports its frame under (every tab shares the one pig, so it is not a tab's
    /// title). Item 1: the iPad's splash pig did not reduce to the top corner, as its tabs have no header mark of their own.
    package static let padCornerKey = "pad.cornerPig"

    /// 1.11.1 (R1): which reported frame the splash lands on. The iPad lands on its corner pig whatever the opening tab (its
    /// frame is the same on every tab), else on the tab's own header mark; any other device on the tab's header mark alone,
    /// as before. nil: nothing to land on (a cross-fade).
    package static func landingKey(title: String?, frames: [String: CGRect], isPad: Bool) -> String? {
        if isPad, frames[padCornerKey] != nil { return padCornerKey }
        guard let title, frames[title] != nil else { return nil }
        return title
    }

    /// The flight needs motion and a header pig to land on (sign-in or Offline has none): else a plain cross-fade.
    package static func handoff(reduceMotion: Bool, hasTarget: Bool) -> Handoff {
        !reduceMotion && hasTarget ? .flight : .crossFade
    }

    /// #354: the flight's landing is worked out once, for the screen it started on. The screen changing size during the
    /// hand-off (an iPhone rotated, an iPad window resized) moves the header, so the flight is abandoned for a cross-fade.
    package static func flightHolds(started: CGSize, now: CGSize) -> Bool {
        abs(started.width - now.width) < 0.5 && abs(started.height - now.height) < 0.5
    }

    /// When the splash goes and the header's mark shows, in seconds from the hand-off's start (Codex sign-off of #347):
    /// at `handoff`, or, when a screen change started the fallback fade (`fallbackStartedAt`), once that fade has run its
    /// whole `reveal`, so a resize just before the landing never cuts it to a frame or two.
    package static func landsAt(fallbackStartedAt: Double?) -> Double {
        max(handoff, (fallbackStartedAt ?? -.infinity) + reveal)
    }

    /// 1.6.2 (SPLASH.md suspect 2), tvOS: focus moves onto the tab bar's selected tab this long before the splash goes,
    /// so the bar is shown and highlighted as the pig lands (its highlight comes in under the last of the canvas's fade),
    /// not a moment after.
    package static let focusLead: Double = 0.25

    /// When focus moves onto the tab bar, in seconds from the hand-off's start.
    package static func focusAt(landsAt: Double) -> Double { max(0, landsAt - focusLead) }

    // The splash's own timing (brand §8 and #342's mock) is Core Animation's (`SplashStageView`): the curves are marked
    // there for BrandRulesTests.
}

/// #342: where the splash's pig lands. The header mark is a `PigBrandMark` (its ink centred in its frame, as wide as
/// `min(width, height x 1000/797)`); the splash pig's ink is `pigInkWidth` wide, centred in the splash.
nonisolated package enum SplashFlight {
    package static func landing(mark: CGRect, splash: CGRect, pigInkWidth: CGFloat) -> (offset: CGSize, scale: CGFloat) {
        let markInk = min(mark.width, mark.height * 1000 / 797)
        return (CGSize(width: mark.midX - splash.midX, height: mark.midY - splash.midY), markInk / pigInkWidth)
    }
}

/// #342: what the splash and Home share during the hand-off. ContentView owns it; the header's pig mark reports where it
/// is (`SplashLandingSpot`) and stays hidden until the splash's pig has landed on it.
@Observable @MainActor
final package class SplashHandoff {
    /// The splash is over (or never played): the header's own mark shows and the splash is gone.
    private(set) package var landed: Bool
    /// Home is shown: from the splash's animation's start, under its still opaque canvas, whose fade reveals it (1.6.2).
    private(set) package var contentShown: Bool
    package let contentRise: CGFloat
    /// Home takes touches, presses, focus and VoiceOver only once the splash is gone (#342, Codex review: not while it
    /// still fades in under the splash's overlay).
    package var homeInteractive: Bool { landed }
    /// Start-up finished, in seconds from the splash's first frame.
    private(set) package var restoreFinishedAt: Double?
    /// The header Home opens on (its title), once signed in; nil: there is no header to land on.
    package var landingTitle: String?
    /// Each header mark's frame in window coordinates: where it settles (SwiftUI's frames never include the glide's
    /// transform, which is UIKit's alone).
    @ObservationIgnored private(set) package var markFrames: [String: CGRect] = [:]
    /// When each page said its first content was in, in seconds from the splash's first frame (`splashPageReady`).
    @ObservationIgnored private var pagesReadyAt: [String: Double] = [:]
    @ObservationIgnored private var revealing = false
    /// Where the splash's pig flew to; nil: no flight (the UI tests compare it with the header's own pig).
    private(set) package var flewTo: CGRect?
    /// The view that holds Home's tabs (`SplashGlideProbe`), and how far below its place the glide starts.
    @ObservationIgnored private weak var glideView: UIView?
    @ObservationIgnored private var glideRise: CGFloat = 0
    /// The glide's animation on the tabs' view's layer.
    package static let glideKey = "pig.splash.glide"
    /// Reduce Motion is on now (BrandSplashView tells it, its first value included): nothing glides, a fade only.
    @ObservationIgnored private(set) package var motionReduced = false
    @ObservationIgnored private let started = ContinuousClock.now

    package init(playing: Bool, contentRise: CGFloat = 0) {
        landed = !playing
        contentShown = !playing
        self.contentRise = playing ? contentRise : 0
    }

    /// The view that holds Home's tabs was found under the splash: at the reveal it glides up from `rise` below its place
    /// (0 under Reduce Motion: no glide). 1.6.2: the glide is drawn only, a Core Animation animation on the view's layer
    /// (the render server runs it, whatever the main thread does), and the view's own transform never moves: the tab
    /// view drawn low by its transform had UIKit lay the tab bar out higher inside it (its safe area followed the
    /// transform), so when the reveal put the transform back the bar was laid out again and snapped 32 pt on the Apple TV.
    /// SwiftUI and UIKit lay Home out in place throughout, so its frames are the settled ones. A view found again (the
    /// same probe) changes nothing; another view (the tab controller replaced) takes over from the one before.
    package func glide(_ view: UIView, rise: CGFloat) {
        guard !landed, !revealing, !motionReduced, glideView !== view else { return }
        resetGlide()
        glideView = view
        glideRise = rise
    }

    /// The probe that found `view` left the window: the view is put back in place (a probe that finds it again glides it
    /// again).
    package func glideViewLost(_ view: UIView) {
        guard glideView === view else { return }
        resetGlide()
    }

    /// Reduce Motion changed, perhaps in the middle of the splash: turned on, the tabs' view is put back at once (no glide
    /// left to animate back at the reveal).
    package func reduceMotionChanged(_ on: Bool) {
        motionReduced = on
        if on { resetGlide() }
    }

    /// Puts the tabs' view back in place at once and forgets it: the glide's animation, if any, is removed (land, a
    /// cancelled splash, a lost or replaced view, Reduce Motion). Idempotent.
    package func resetGlide() {
        guard let view = glideView else { return }
        view.layer.removeAnimation(forKey: Self.glideKey)
        glideView = nil
    }

    /// Waits on the launch frame for the app to be ready (start-up, then the opening page's first content and the first
    /// freshness pass, capped: `SplashTimeline.animationStart`), then up to 0.6 s for the header to report its pig, so
    /// the whole animation plays with the landing spot known. Cancelled (the splash went away): the tabs' view is put
    /// back in place.
    package func waitForStart(poll: Duration = .milliseconds(50)) async throws {
        do {
            while true {
                if let start = animationStart, elapsed >= start { break }
                try await Task.sleep(for: poll)
            }
            // Home has just been laid out under the splash: give its header a moment to report where its pig is.
            if landingTitle != nil {
                for _ in 0..<12 where target == nil { try await Task.sleep(for: poll) }
            }
        } catch {
            resetGlide()
            throw error
        }
    }

    package var elapsed: Double {
        let d = ContinuousClock.now - started
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    package func restoreFinished() { if restoreFinishedAt == nil { restoreFinishedAt = elapsed } }

    /// A page (by its header's title) has its first content in: the first time counts.
    package func pageReady(title: String) { if pagesReadyAt[title] == nil { pagesReadyAt[title] = elapsed } }

    /// When the page Home opens on had its first content; 0 when there is no header to land on (nothing to wait for).
    package var pageReadyAt: Double? {
        guard let landingTitle else { return 0 }
        return pagesReadyAt[landingTitle]
    }

    /// 1.6.2: the launch waits for the first freshness pass (`AppRootCover.keepFresh`): set once signed in, with a guide
    /// to keep fresh. False: nothing to wait for (sign-in, Offline).
    @ObservationIgnored package var awaitsFreshness = false
    /// When the first freshness pass finished (the guide, the Top Shelf), in seconds from the splash's first frame.
    @ObservationIgnored private(set) package var freshnessFinishedAt: Double?
    /// The first freshness pass has finished: the first time counts.
    package func freshnessFinished() { if freshnessFinishedAt == nil { freshnessFinishedAt = elapsed } }
    /// When the first freshness pass finished; 0 when the launch does not wait for one.
    package var freshAt: Double? { awaitsFreshness ? freshnessFinishedAt : 0 }

    /// When the launch frame ends and the animation plays (SplashTimeline), nil while start-up runs.
    package var animationStart: Double? {
        SplashTimeline.animationStart(restoreFinishedAt: restoreFinishedAt, pageReadyAt: pageReadyAt, freshAt: freshAt)
    }

    /// When the hand-off starts (SplashTimeline), nil while start-up runs.
    package var handoffStart: Double? {
        SplashTimeline.handoffStart(restoreFinishedAt: restoreFinishedAt, pageReadyAt: pageReadyAt, freshAt: freshAt)
    }

    /// 1.6.2: returns once the splash has gone (at once when it never played), so work that would run under its
    /// animation (a later freshness pass, the provider reminders) waits for it. Throws when cancelled.
    package func waitUntilLanded(poll: Duration = .milliseconds(50)) async throws {
        while !landed { try await Task.sleep(for: poll) }
    }

    /// A header mark's frame (window coordinates), taken until Home starts gliding in. It is the settled frame whatever
    /// the glide's transform, so the landing spot is the frame as reported.
    package func report(title: String, frame: CGRect) {
        guard !landed, !revealing else { return }
        markFrames[title] = frame
    }

    /// Where the pig lands: the opening tab's header mark; on the iPad its corner pig (1.11.1 R1, `SplashTimeline.landingKey`).
    package var target: CGRect? {
        guard let key = SplashTimeline.landingKey(title: landingTitle, frames: markFrames, isPad: PadIdiom.isPad) else { return nil }
        return markFrames[key]
    }

    package func flying(to target: CGRect) { flewTo = target }

    /// Home is shown and, when `glides` (Reduce Motion is off now), its tabs glide into place from `delay` seconds on,
    /// drawn `rise` low until then; else they stay in place and Home only fades.
    package func reveal(glides: Bool, after delay: Double = 0) {
        revealing = true
        contentShown = true
        guard glides, !motionReduced, let glideView, glideRise != 0 else { resetGlide(); return }
        let layer = glideView.layer
        let glide = CABasicAnimation(keyPath: "transform.translation.y")
        glide.fromValue = NSNumber(value: Double(glideRise))
        glide.toValue = NSNumber(value: 0.0)
        glide.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        glide.duration = SplashTimeline.reveal
        glide.timingFunction = CAMediaTimingFunction(name: .easeOut) // motion: #342 Home glides in
        glide.fillMode = .backwards // drawn low until it starts
        layer.add(glide, forKey: Self.glideKey)
    }

    /// 1.6.2: focus was moved onto the tab bar just before the landing (`focusTabBar`), so the reset after the landing
    /// (`SplashFocusHandoff`) leaves it there.
    @ObservationIgnored private(set) package var focusedTabBar = false

    #if os(tvOS)
    /// 1.6.2 (SPLASH.md suspect 2): moves focus from the splash onto the tab bar's selected tab just before the landing
    /// (`SplashTimeline.focusAt`), so the bar is shown and highlighted as the pig lands; before, focus reached Home only
    /// after the splash had gone (`resetFocus`), and the Sport tab's highlight came visibly after the landing. Home with
    /// no tab bar (Offline) is left to that reset.
    package func focusTabBar() {
        guard !landed else { return }
        let window = glideView?.window ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        guard let window, let tabs = UITabBarController.pigFind(in: window),
              let focus = UIFocusSystem.focusSystem(for: window) else { return }
        focus.requestFocusUpdate(to: tabs.tabBar)
        focus.updateFocusIfNeeded()
        if let item = focus.focusedItem as? UIView { focusedTabBar = item.isDescendant(of: tabs.tabBar) }
    }
    #endif

    /// The header's mark takes over and the splash goes.
    package func land() {
        revealing = true
        resetGlide()
        contentShown = true
        landed = true
    }
}

/// #342: a header's pig mark as the splash's landing spot: hidden while the splash plays, its frame reported.
private struct SplashLandingSpot: ViewModifier {
    let title: String
    @Environment(SplashHandoff.self) private var handoff: SplashHandoff?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The mark's last frame: build 2's corner pig keeps its place while its title (the shown tab) changes, so a new
    /// title is reported at the same frame.
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        content
            .opacity((handoff?.landed ?? true) ? 1 : 0)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                self.frame = frame
                handoff?.report(title: title, frame: frame)
            }
            .onChange(of: title) { _, title in
                if let frame { handoff?.report(title: title, frame: frame) }
            }
            .background {
                if let handoff, !handoff.landed {
                    SplashGlideProbe(handoff: handoff, rise: reduceMotion ? 0 : handoff.contentRise).accessibilityHidden(true)
                }
            }
    }
}

/// #342: finds the UIKit view that holds Home's tabs (the tab bar controller's view) for the glide: above the mark when the
/// mark is inside a page (iPhone, iPad), else down from the window's root (build 2's Apple TV corner pig lies over the tab
/// view, outside it: the pages and the bar glide, the pig the splash lands on does not).
private struct SplashGlideProbe: UIViewRepresentable {
    let handoff: SplashHandoff
    let rise: CGFloat

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.found = { [weak handoff] view in handoff?.glide(view, rise: rise) }
        probe.lost = { [weak handoff] view in handoff?.glideViewLost(view) }
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {}

    /// The probe went away with its view (the splash landed, or the page was rebuilt): its tabs' view is put back.
    static func dismantleUIView(_ probe: Probe, coordinator: ()) { probe.detach() }

    final class Probe: UIView {
        var found: ((UIView) -> Void)?
        var lost: ((UIView) -> Void)?
        private weak var tabs: UIView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { detach(); return }
            var view = superview
            while let candidate = view {
                if candidate.next is UITabBarController { tabs = candidate; found?(candidate); return }
                view = candidate.superview
            }
            #if os(tvOS)
            if let below = UITabBarController.pigFind(in: window)?.viewIfLoaded { tabs = below; found?(below) }
            #endif
        }

        func detach() {
            if let tabs { lost?(tabs) }
            tabs = nil
        }
    }
}

/// #342: the page Home opens on says when its first content is in (not its loading placeholder), so the splash hands
/// over to a page that is already still.
private struct SplashPageReady: ViewModifier {
    let title: String
    let ready: Bool
    @Environment(SplashHandoff.self) private var handoff: SplashHandoff?

    func body(content: Content) -> some View {
        content.onChange(of: ready, initial: true) { _, ready in
            if ready { handoff?.pageReady(title: title) }
        }
    }
}

extension View {
    package func splashLandingSpot(_ title: String) -> some View { modifier(SplashLandingSpot(title: title)) }
    /// `title`: the page's header title (`LibraryView.title(of:)`); `ready`: its first content is in.
    package func splashPageReady(_ title: String, when ready: Bool) -> some View { modifier(SplashPageReady(title: title, ready: ready)) }
}

package struct BrandSplashView: View {
    /// The layout square's side in points (BrandLayout's unit S); the launch image is sized from the same value.
    #if os(tvOS)
    package static let side: CGFloat = 1080
    #else
    package static let side: CGFloat = 600
    #endif
    /// Points per point of the 600 pt splash (the mock's rise distances).
    package static var unit: CGFloat { side / 600 }

    /// nil: the splash alone (PIGTV_UI_TEST_SCREEN=splash), which plays to the settled pig and name and stays.
    package var handoff: SplashHandoff? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    /// 1.6.2: the drawn splash (`SplashStageView`), whose animation Core Animation runs.
    @State private var stage = SplashStageHolder()
    @State private var slowStart = false
    #if os(tvOS)
    /// 1.6.2: the splash holds the TV's focus while it shows (it covers the screen, so no move leaves it), so Home under
    /// it takes no focus or press without being disabled (a disabled Home flipped every control's look as it landed).
    @FocusState private var holdsFocus: Bool
    #endif

    package var body: some View {
        let s = Self.side
        // The canvas is exactly the screen and the pig sits at its centre, as the launch image's does (it is centred on
        // the screen, ignoring the safe area). The bloom is wider than an iPhone is tall; left to size the stack, it made the
        // stack overflow the screen, which was then centred in the safe area instead: 14 pt lower on an iPhone with a
        // notch (its top inset is 62 pt, its bottom 34), the jump from the launch screen's pig to the splash's.
        GeometryReader { screen in
            ZStack {
                SplashStage(holder: stage, dark: scheme == .dark, glow: !reduceTransparency)
                if slowStart {
                    ProgressView().controlSize(.small).opacity(0.55)
                        .offset(y: s * 0.40)
                        .transition(.opacity)
                }
            }
            .frame(width: screen.size.width, height: screen.size.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Starting PigTV")
        #if os(tvOS)
        .focusable()
        .focusEffectDisabled()
        .focused($holdsFocus)
        .defaultFocus($holdsFocus, true)
        .onAppear { holdsFocus = true }
        #endif
        .task { await play() }
        .onChange(of: frame.size) { _, size in screenChanged(to: size) }
        // Reduce Motion turned on mid-splash: Home's glide is dropped at once (the probe's rise was taken earlier).
        .onChange(of: reduceMotion, initial: true) { _, on in handoff?.reduceMotionChanged(on) }
        .task {
            // A quiet progress indicator over the launch frame, only when start-up is still running after the whole
            // sequence would have ended.
            try? await Task.sleep(for: .seconds(SplashTimeline.minimumLength))
            guard !Task.isCancelled, SplashTimeline.showsProgress(at: SplashTimeline.minimumLength,
                                                                   restoreFinished: handoff?.restoreFinishedAt != nil) else { return }
            withAnimation(PigMotion.standard) { slowStart = true }
        }
    }

    @State private var frame: CGRect = .zero
    /// #354: the screen's size when the animation started (nil before), and whether a change of it abandoned the flight.
    @State private var stageScreen: CGSize? = nil
    @State private var fellBack = false
    /// The hand-off's start, and when (seconds into it) the fallback fade began (`SplashTimeline.landsAt`).
    @State private var handoffBegan: ContinuousClock.Instant? = nil
    @State private var fallbackStartedAt: Double? = nil

    /// #354: the screen changed size once the animation was under way: the pig and the splash fade where they are (no
    /// landing), Home's glide is dropped, and Home shows as the cross-fade has it.
    private func screenChanged(to size: CGSize) {
        guard let started = stageScreen, !fellBack, let handoff, !handoff.landed,
              !SplashTimeline.flightHolds(started: started, now: size) else { return }
        fellBack = true
        if let began = handoffBegan {
            let d = ContinuousClock.now - began
            fallbackStartedAt = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        }
        handoff.resetGlide()
        handoff.reveal(glides: false)
        stage.view?.fallBack()
    }

    /// Holds the launch frame (the first frame is already on screen) until the app is ready, then hands the whole
    /// animation to Core Animation at once (`SplashStageView.play`, Home's glide `SplashHandoff.reveal`), so it runs to
    /// its end whatever the main thread does (1.6.2: and nothing loads under it). The main thread only removes the
    /// splash once it has run (a late removal leaves its last frame, which is Home with the pig on its header's mark).
    private func play() async {
        let clock = ContinuousClock()
        do {
            if let handoff {
                try await handoff.waitForStart()
            } else {
                try await Task.sleep(for: .milliseconds(Int(SplashTimeline.launchHold * 1000))) // the splash alone
            }
            let start = clock.now
            withAnimation(PigMotion.standard) { slowStart = false }
            var plan = SplashStageView.Plan(motion: !reduceMotion, ending: nil)
            if let handoff {
                switch SplashTimeline.handoff(reduceMotion: reduceMotion, hasTarget: handoff.target != nil) {
                case .flight:
                    if let target = handoff.target {
                        handoff.flying(to: target)
                        let to = SplashFlight.landing(mark: target, splash: frame, pigInkWidth: BrandLayout.pigInkWidth * Self.side)
                        plan.ending = .flight(offset: to.offset, scale: to.scale)
                    } else {
                        plan.ending = .crossFade
                    }
                case .crossFade:
                    plan.ending = .crossFade
                }
                stageScreen = frame.size
                handoffBegan = start.advanced(by: .milliseconds(Int(SplashTimeline.playToSettled * 1000)))
                // Home is shown now, under the still opaque canvas (no layout: it was laid out under the splash), and its
                // tabs glide in with the canvas's fade.
                handoff.reveal(glides: !reduceMotion && plan.flies,
                               after: SplashTimeline.playToSettled + SplashTimeline.revealDelay)
            }
            stage.view?.play(plan)
            guard let handoff else { return } // the splash alone stays on the settled pig and name
            func at(_ t: Double) async throws { try await clock.sleep(until: start + .milliseconds(Int(t * 1000))) }
            #if os(tvOS)
            // The tab bar takes focus just before the landing, so it is shown and highlighted as the pig lands.
            try await at(SplashTimeline.playToSettled
                         + SplashTimeline.focusAt(landsAt: SplashTimeline.landsAt(fallbackStartedAt: fallbackStartedAt)))
            handoff.focusTabBar()
            #endif
            // The splash goes when the hand-off is done, or once a fallback fade (a resize) has finished, if that is later.
            var landsAt = SplashTimeline.landsAt(fallbackStartedAt: fallbackStartedAt)
            try await at(SplashTimeline.playToSettled + landsAt)
            while SplashTimeline.landsAt(fallbackStartedAt: fallbackStartedAt) > landsAt {
                landsAt = SplashTimeline.landsAt(fallbackStartedAt: fallbackStartedAt)
                try await at(SplashTimeline.playToSettled + landsAt)
            }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { handoff.land() }
        } catch {
            handoff?.resetGlide() // cancelled: the view went away; Home's tabs are never left gliding
            return
        }
    }

    package init(handoff: SplashHandoff? = nil) {
        self.handoff = handoff
    }
}

/// 1.6.2: the drawn splash, held for `BrandSplashView.play`.
@MainActor
final package class SplashStageHolder {
    weak package var view: SplashStageView?
}

private struct SplashStage: UIViewRepresentable {
    let holder: SplashStageHolder
    let dark: Bool
    let glow: Bool

    func makeUIView(context: Context) -> SplashStageView {
        let view = SplashStageView(side: BrandSplashView.side)
        view.configure(dark: dark, glow: glow)
        holder.view = view
        return view
    }

    func updateUIView(_ view: SplashStageView, context: Context) {
        view.configure(dark: dark, glow: glow)
        holder.view = view
    }
}

/// 1.6.2 (Mark: the splash was jumpy, worse on the older Apple TV): the splash as drawn, the canvas, the halo and its
/// bloom, the name and the pig, at BrandLayout's geometry (the launch image's). It was SwiftUI animation, which the main
/// thread drives frame by frame, so any work there froze it; `play` now hands the whole sequence to Core Animation at
/// once, each part with its start time, and the render server runs it to the end. The halo and the bloom are radial
/// gradients drawn once into images, as Tools/render-launch.swift draws the launch image's halo (no live gradient,
/// blur or shadow to redraw while they scale and fade).
final package class SplashStageView: UIView {
    /// How the animation ends: the pig flies onto the header's mark (`SplashFlight.landing`), or everything fades.
    nonisolated package enum Ending: Equatable, Sendable {
        case flight(offset: CGSize, scale: CGFloat)
        case crossFade
    }

    nonisolated package struct Plan: Sendable {
        /// Reduce Motion is off: the bloom swells and the name rises.
        package var motion: Bool
        /// nil: the splash alone, which stays on the settled pig and name.
        package var ending: Ending?
        package var flies: Bool { if case .flight = ending { true } else { false } }
    }

    // The splash's own timing (brand §8 and #342's mock), as SwiftUI's curves of the same names.
    private static let splashEaseInOut = CAMediaTimingFunction(name: .easeInEaseOut) // motion: #342 splash bloom
    private static let splashEaseOut = CAMediaTimingFunction(name: .easeOut) // motion: #342 splash name, glow and canvas
    private static let flightCurve = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.25, 1) // motion: #342 flight

    private let side: CGFloat
    package let canvas = UIView()
    /// The halo and the bloom, which fade out together.
    package let glow = UIView()
    private let halo = CALayer()
    /// The bloom's two washes, which swell and settle together.
    package let bloom = CALayer()
    private let bloomWide = CALayer()
    private let bloomCore = CALayer()
    package let name = UIImageView()
    package let pig = UIImageView()
    private var dark: Bool?
    private var glowShown = true
    private(set) package var played = false

    package init(side: CGFloat) {
        self.side = side
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        for view in [canvas, glow, name, pig] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        glow.layer.addSublayer(halo)
        glow.layer.addSublayer(bloom)
        bloom.addSublayer(bloomWide)
        bloom.addSublayer(bloomCore)
        bloom.opacity = 0
        name.contentMode = .scaleToFill
        name.alpha = 0
        pig.contentMode = .scaleToFill
        pig.image = UIImage(named: "PigLogo")
    }

    required package init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The appearance's colours and images; Reduce Transparency: no glow, the plain canvas.
    package func configure(dark: Bool, glow shown: Bool) {
        glowShown = shown
        glow.isHidden = !shown
        guard dark != self.dark else { return }
        self.dark = dark
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        overrideUserInterfaceStyle = dark ? .dark : .light
        canvas.backgroundColor = UIColor(named: "LaunchEdge")?.resolvedColor(with: traits)
        name.image = UIImage(named: "BrandWordmark", in: nil, compatibleWith: traits)
        let r = BrandLayout.haloRadius * side
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The halo is the launch frame's, so it is drawn at the screen's points; the bloom (never still) at half.
        halo.contents = Self.radial(BrandLayout.halo(dark: dark), radius: r, scale: 1)?.cgImage
        bloomWide.contents = Self.radial(BrandLayout.bloomWide(dark: dark), radius: BrandLayout.bloomWideRadius * r, scale: 0.5)?.cgImage
        bloomCore.contents = Self.radial(BrandLayout.bloomCore(dark: dark), radius: BrandLayout.bloomCoreRadius * r, scale: 0.5)?.cgImage
        CATransaction.commit()
    }

    override package func layoutSubviews() {
        super.layoutSubviews()
        let s = side
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let pigWidth = BrandLayout.pigInkWidth * s
        let r = BrandLayout.haloRadius * s
        let wide = BrandLayout.bloomWideRadius * r, core = BrandLayout.bloomCoreRadius * r
        canvas.frame = bounds
        glow.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        halo.frame = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        bloom.bounds = CGRect(x: 0, y: 0, width: 2 * wide, height: 2 * wide)
        bloom.position = c
        bloomWide.frame = bloom.bounds
        bloomCore.frame = CGRect(x: wide - core, y: wide - core, width: 2 * core, height: 2 * core)
        CATransaction.commit()
        // The name alone, where the kit's stacked lockup has it under this pig.
        let word = BrandLayout.stackedWordmarkSize, centre = BrandLayout.stackedWordmarkCentreFromPig
        name.bounds = CGRect(x: 0, y: 0, width: word.width * pigWidth, height: word.height * pigWidth)
        name.center = CGPoint(x: c.x + centre.x * pigWidth, y: c.y + centre.y * pigWidth)
        // The one pig: the launch image's, later flying onto the header's mark (its transform, never its frame).
        let mark = BrandLayout.markSide * s
        pig.bounds = CGRect(x: 0, y: 0, width: mark, height: mark)
        pig.center = c
    }

    /// Hands the whole animation to Core Animation from now (the end of the launch frame), each part with its own start
    /// time: the bloom swells and settles, the name rises in; from `playToSettled` the hand-off (`plan.ending`). Each
    /// layer's own value is set to where it ends, so nothing depends on the main thread after this. Once only.
    package func play(_ plan: Plan) {
        guard !played else { return }
        played = true
        let t0 = layer.convertTime(CACurrentMediaTime(), from: nil)
        let T = SplashTimeline.self
        if plan.motion, glowShown {
            // brand splashMotion: bloom opacity 0 -> 1 and scale 0.9 -> 1.12 at its peak; it settles between.
            let swellShare = NSNumber(value: T.bloomSwell / (T.bloomSwell + T.bloomSettle))
            for (keyPath, values) in [("opacity", [0, 1, 0.6]), ("transform.scale", [0.9, 1.12, 1.0])] {
                let bloomIn = CAKeyframeAnimation(keyPath: keyPath)
                bloomIn.values = values.map { NSNumber(value: $0) }
                bloomIn.keyTimes = [NSNumber(value: 0), swellShare, NSNumber(value: 1)]
                bloomIn.timingFunctions = [Self.splashEaseInOut, Self.splashEaseInOut]
                bloomIn.beginTime = t0
                bloomIn.duration = T.bloomSwell + T.bloomSettle
                bloomIn.fillMode = .both
                bloomIn.isRemovedOnCompletion = false
                bloom.add(bloomIn, forKey: "bloom." + keyPath)
            }
            quietly { bloom.opacity = 0.6 }
        }
        // The name rises (not under Reduce Motion) and fades in.
        name.layer.add(Self.basic("opacity", from: 0, to: 1, at: t0 + T.nameDelay, duration: T.nameIn, timing: Self.splashEaseOut, fill: .both),
                       forKey: "name.in")
        if plan.motion {
            name.layer.add(Self.basic("transform.translation.y", from: Double(T.nameRise * BrandSplashView.unit), to: 0,
                                      at: t0 + T.nameDelay, duration: T.nameIn, timing: Self.splashEaseOut, fill: .both),
                           forKey: "name.rise")
        }
        name.alpha = 1
        guard let ending = plan.ending else { return }
        let h = t0 + T.playToSettled
        switch ending {
        case .flight(let offset, let scale):
            name.layer.add(Self.basic("opacity", from: 1, to: 0, at: h, duration: T.nameOut, timing: Self.splashEaseOut, fill: .forwards),
                           forKey: "name.out")
            let landing = CATransform3DScale(CATransform3DMakeTranslation(offset.width, offset.height, 0), scale, scale, 1)
            pig.layer.add(Self.basic("transform", fromValue: NSValue(caTransform3D: CATransform3DIdentity), toValue: NSValue(caTransform3D: landing),
                                     at: h + T.flightDelay, duration: T.flight, timing: Self.flightCurve, fill: .both),
                          forKey: "pig.flight")
            glow.layer.add(Self.basic("opacity", from: 1, to: 0, at: h + T.flightDelay, duration: T.glowOut, timing: Self.splashEaseOut, fill: .both),
                           forKey: "glow.out")
            canvas.layer.add(Self.basic("opacity", from: 1, to: 0, at: h + T.revealDelay, duration: T.reveal, timing: Self.splashEaseOut, fill: .both),
                             forKey: "canvas.out")
            quietly {
                pig.layer.transform = landing
                name.layer.opacity = 0
                glow.layer.opacity = 0
                canvas.layer.opacity = 0
            }
        case .crossFade:
            // Reduce Motion (or nothing to land on): the splash fades out as Home shows; nothing moves.
            let fadeAt = h + T.revealDelay
            name.layer.add(Self.basic("opacity", from: 1, to: 0, at: fadeAt, duration: T.reveal, timing: Self.splashEaseOut, fill: .forwards),
                           forKey: "name.out")
            for (view, key) in [(pig, "pig.out"), (glow, "glow.out"), (canvas, "canvas.out")] as [(UIView, String)] {
                view.layer.add(Self.basic("opacity", from: 1, to: 0, at: fadeAt, duration: T.reveal, timing: Self.splashEaseOut, fill: .both),
                               forKey: key)
            }
            quietly {
                for view in [name, pig, glow, canvas] as [UIView] { view.layer.opacity = 0 }
            }
        }
    }

    /// #354: the screen changed size mid-animation: everything fades out from where it is drawn now (the pig stops where
    /// it is), over the reveal's length.
    package func fallBack() {
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        for view in [canvas, glow, name, pig] as [UIView] {
            let layer = view.layer
            let shown = layer.presentation()
            let opacity = shown?.opacity ?? layer.opacity
            let transform = shown?.transform ?? layer.transform
            layer.removeAllAnimations()
            quietly {
                layer.transform = transform
                layer.opacity = 0
            }
            layer.add(Self.basic("opacity", from: Double(opacity), to: 0, at: now, duration: SplashTimeline.reveal,
                                 timing: Self.splashEaseOut, fill: .both), forKey: "fallback")
        }
    }

    /// Sets layer values with no implicit animation.
    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private static func basic(_ keyPath: String, from: Double, to: Double, at begin: CFTimeInterval, duration: Double,
                              timing: CAMediaTimingFunction, fill: CAMediaTimingFillMode) -> CABasicAnimation {
        basic(keyPath, fromValue: NSNumber(value: from), toValue: NSNumber(value: to), at: begin, duration: duration, timing: timing,
              fill: fill)
    }

    private static func basic(_ keyPath: String, fromValue: NSValue, toValue: NSValue, at begin: CFTimeInterval,
                              duration: Double, timing: CAMediaTimingFunction, fill: CAMediaTimingFillMode) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = fromValue
        animation.toValue = toValue
        animation.beginTime = begin
        animation.duration = duration
        animation.timingFunction = timing
        animation.fillMode = fill
        animation.isRemovedOnCompletion = false
        return animation
    }

    /// A radial gradient drawn once with the call and stops Tools/render-launch.swift draws the launch image's halo
    /// with: `radius` points, at `scale` pixels per point (gradients this soft need no more).
    private static func radial(_ stops: [BrandLayout.Stop], radius: CGFloat, scale: CGFloat) -> UIImage? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorSpace: srgb,
                                        colorComponents: stops.flatMap { [CGFloat($0.r / 255), CGFloat($0.g / 255), CGFloat($0.b / 255), CGFloat($0.a)] },
                                        locations: stops.map { CGFloat($0.at) }, count: stops.count) else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard
        let size = CGSize(width: 2 * radius, height: 2 * radius)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let centre = CGPoint(x: radius, y: radius)
            context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre,
                                                 endRadius: radius, options: [])
        }
    }
}

#Preview { BrandSplashView() }
