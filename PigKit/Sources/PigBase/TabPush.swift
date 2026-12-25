import SwiftUI
#if os(tvOS)
import QuartzCore
import UIKit
#endif

// Build 2, D11 (BUILD2-SPEC.md › 2b, motion board M1 option C): an Apple TV tab switch pushes whole pages in the direction of
// the tab order (a tab to the right comes in from the right), 0.5 s, cubic-bezier(.3,.7,.2,1). Only page content moves: the
// corner pig (PigCornerMark, over the tab view), the tab bar and the pink canvas (PageBackdrop.installTabCanvas, the tab
// view's bottom subview) stay still. UIKit's transition is completed at once (no system cross-fade) and the push is drawn
// afterwards with a snapshot of the page left behind, so a fast hop never waits for or stacks transitions: a switch in
// flight is retargeted from where its page is now, the old snapshot dropped, and at most the outgoing and the incoming page
// are ever on screen. Reduce Motion, or a switch made in code from inside a page (PigTV#671): the system's own switch, no
// slide. iPhone and iPad are unchanged.

/// The push's numbers and rules (pure, `TabPushTests`).
nonisolated package enum TabPush {
    package static let duration: Double = 0.5
    /// cubic-bezier(.3, .7, .2, 1)
    package static let control1 = CGPoint(x: 0.3, y: 0.7)
    package static let control2 = CGPoint(x: 0.2, y: 1)

    /// +1: the new tab is to the right of the old one in the tab order (its page comes in from the right); -1: to the left;
    /// 0: no slide (the same tab, or either not in the bar).
    package static func direction(from: Int?, to: Int?) -> CGFloat {
        guard let from, let to, from != to else { return 0 }
        return to > from ? 1 : -1
    }

    /// Whether a switch slides at all. Only one made on the tab bar does (PigTV#671): one made in code while the focus is
    /// in a page ("All recordings") is the system's own. The page that holds the focus goes with it, and under the push the
    /// focus landed on the tab left behind, which the bar then showed as chosen; the system's switch puts it on the new tab.
    package static func slides(direction: CGFloat, reduceMotion: Bool, focusInBar: Bool) -> Bool {
        direction != 0 && !reduceMotion && focusInBar
    }

    /// Each page's horizontal offset at the push's start and end.
    nonisolated package struct Offsets: Equatable, Sendable {
        package var outgoingStart: CGFloat
        package var outgoingEnd: CGFloat
        package var incomingStart: CGFloat
        package var incomingEnd: CGFloat
    }

    /// The push for a page `width` wide. `outgoingX`: where the outgoing page is drawn now, 0 at rest; mid-flight (a new
    /// switch while a push runs) its current offset, so the push is retargeted from there, never restarted. The incoming
    /// page starts right beside the outgoing one on the side it comes from and both move as one strip: the outgoing ends a
    /// whole width off the other side, the incoming at 0.
    package static func offsets(direction: CGFloat, width: CGFloat, outgoingX: CGFloat = 0) -> Offsets {
        Offsets(outgoingStart: outgoingX, outgoingEnd: -direction * width,
                incomingStart: outgoingX + direction * width, incomingEnd: 0)
    }

    /// The pages on screen: the shown tab's page, plus the snapshot of the page being pushed off while a push runs. A new
    /// switch drops every earlier snapshot first, so this is never more than two, and one once the push has ended.
    package static func pagesOnScreen(pushRunning: Bool) -> Int { pushRunning ? 2 : 1 }
}

#if os(tvOS)
/// Runs the pushes: one at a time, a new one taking over from the one in flight.
@MainActor
final package class TabPushCoordinator {
    package static let shared = TabPushCoordinator()

    private var proxy: TabDelegateProxy?
    private weak var tabs: UITabBarController?
    private var animator: UIViewPropertyAnimator?
    private var snapshot: UIView?
    private weak var incoming: UIView?
    #if DEBUG
    private var pushes = 0
    #endif

    /// Puts the push's delegate on the tab view's controller, wrapping the delegate SwiftUI gave it (every other message
    /// goes on to that one). Again whenever the controller's delegate is no longer the proxy (SwiftUI replaced it).
    package func install(on tabs: UITabBarController) {
        if let proxy, proxy.tabs === tabs, tabs.delegate === proxy { return }
        let proxy = (self.proxy?.tabs === tabs ? self.proxy : nil) ?? TabDelegateProxy(tabs: tabs)
        if let current = tabs.delegate, current !== proxy { proxy.inner = current }
        self.proxy = proxy // held here: UIKit's delegate is weak
        self.tabs = tabs
        tabs.delegate = proxy
    }

    /// The transition for a switch: the push, or nil (the system's own) under Reduce Motion, without a direction, or with
    /// the focus outside the tab bar.
    package func animationController(for tabs: UITabBarController, from: UIViewController,
                             to: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        let controllers = tabs.viewControllers ?? []
        let direction = TabPush.direction(from: controllers.firstIndex { $0 === from }, to: controllers.firstIndex { $0 === to })
        guard TabPush.slides(direction: direction, reduceMotion: UIAccessibility.isReduceMotionEnabled,
                             focusInBar: Self.focusInBar(of: tabs)) else {
            stop()
            return nil
        }
        return TabPushAnimator(direction: direction)
    }

    /// The focus is on one of the tab bar's buttons.
    private static func focusInBar(of tabs: UITabBarController) -> Bool {
        let focused = UIFocusSystem.focusSystem(for: tabs)?.focusedItem as? UIView
        return focused?.isDescendant(of: tabs.tabBar) ?? false
    }

    /// A push is in flight.
    package var isPushing: Bool { animator != nil }

    /// Where `view` is drawn now, sideways (mid-push its presentation; 0 at rest).
    package func currentX(of view: UIView?) -> CGFloat {
        guard let view else { return 0 }
        return (view.layer.presentation() ?? view.layer).affineTransform().tx
    }

    /// Ends the push in flight where it is: its animator stopped (no completion), its snapshot removed, its incoming page
    /// put back in place. Idempotent.
    package func stop() {
        if let animator, animator.state == .active { animator.stopAnimation(true) }
        animator = nil
        snapshot?.removeFromSuperview()
        snapshot = nil
        incoming?.transform = .identity
        incoming = nil
        report()
    }

    /// Pushes `shot` (the outgoing page's snapshot, drawn at `outgoingX`) off and `toView` in, `toView` already in place
    /// in the tab view (UIKit's transition has completed).
    package func run(shot: UIView?, frame: CGRect, to toView: UIView, outgoingX: CGFloat, direction: CGFloat) {
        guard let parent = toView.superview else { return }
        let offsets = TabPush.offsets(direction: direction, width: parent.bounds.width, outgoingX: outgoingX)
        if let shot {
            shot.frame = frame
            shot.transform = CGAffineTransform(translationX: offsets.outgoingStart, y: 0)
            shot.isUserInteractionEnabled = false
            shot.isAccessibilityElement = false
            shot.accessibilityElementsHidden = true
            parent.insertSubview(shot, belowSubview: toView)
            snapshot = shot
        }
        toView.transform = CGAffineTransform(translationX: offsets.incomingStart, y: 0)
        incoming = toView
        let timing = UICubicTimingParameters(controlPoint1: TabPush.control1, controlPoint2: TabPush.control2)
        let animator = UIViewPropertyAnimator(duration: TabPush.duration, timingParameters: timing) // motion: D11 tab push
        animator.addAnimations { [weak shot, weak toView] in
            shot?.transform = CGAffineTransform(translationX: offsets.outgoingEnd, y: 0)
            toView?.transform = CGAffineTransform(translationX: offsets.incomingEnd, y: 0)
        }
        animator.addCompletion { [weak self, weak animator] _ in
            MainActor.assumeIsolated {
                guard let self, let animator, self.animator === animator else { return }
                self.animator = nil
                self.snapshot?.removeFromSuperview()
                self.snapshot = nil
                self.incoming?.transform = .identity
                self.incoming = nil
                self.report()
            }
        }
        self.animator = animator
        animator.startAnimation()
        #if DEBUG
        pushes += 1
        #endif
        report()
    }

    /// DEBUG: the pages on screen for the UI tests (TabPushUITests): the tab pages in the window plus a live snapshot.
    private func report() {
        #if DEBUG
        guard TabPushProbe.enabled else { return }
        let pages = (tabs?.viewControllers ?? []).filter { controller in
            guard let view = controller.viewIfLoaded else { return false }
            return view.window != nil && !view.isHidden && view.alpha > 0.01
        }.count
        let shots = snapshot?.superview == nil ? 0 : 1
        TabPushProbe.shared.report = "pages \(pages + shots) pushes \(pushes)"
        #endif
    }
}

/// Completes UIKit's switch at once (the new page in place, no system animation) and hands the push to the coordinator.
final package class TabPushAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let direction: CGFloat

    package init(direction: CGFloat) { self.direction = direction }

    package func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }

    package func animateTransition(using context: any UIViewControllerContextTransitioning) {
        let coordinator = TabPushCoordinator.shared
        guard let toController = context.viewController(forKey: .to),
              let toView = context.view(forKey: .to) ?? toController.view else {
            context.completeTransition(!context.transitionWasCancelled)
            return
        }
        let fromView = context.view(forKey: .from) ?? context.viewController(forKey: .from)?.view
        // Mid-push (Codex on build 2): what is on screen now, both the leaving snapshot and the arriving page where they
        // are drawn, is taken as one picture and pushed off whole, so a second hop the same way never uncovers the canvas.
        // At rest: the outgoing page alone. Taken before the push in flight is ended (that puts its pages back).
        var outgoingX = coordinator.currentX(of: fromView)
        var shot: UIView?
        var frame = fromView?.frame ?? context.finalFrame(for: toController)
        if coordinator.isPushing, let container = fromView?.superview,
           let composite = container.snapshotView(afterScreenUpdates: false) {
            shot = composite
            frame = container.bounds
            outgoingX = 0
        } else {
            shot = fromView?.snapshotView(afterScreenUpdates: false)
        }
        coordinator.stop()
        toView.transform = .identity
        toView.frame = context.finalFrame(for: toController)
        if toView.superview !== context.containerView { context.containerView.addSubview(toView) }
        context.completeTransition(!context.transitionWasCancelled)
        coordinator.run(shot: shot, frame: frame, to: toView, outgoingX: outgoingX, direction: direction)
    }
}

/// The tab view controller's delegate while the push is installed: it answers the transition and passes every other
/// message to the delegate SwiftUI set (`inner`), so the TabView's selection keeps working.
final package class TabDelegateProxy: NSObject, UITabBarControllerDelegate {
    weak package var tabs: UITabBarController?
    nonisolated(unsafe) weak package var inner: (any UITabBarControllerDelegate)?

    package init(tabs: UITabBarController) {
        self.tabs = tabs
        super.init()
    }

    nonisolated override package func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return inner?.responds(to: aSelector) ?? false
    }

    nonisolated override package func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let inner, inner.responds(to: aSelector) { return inner }
        return super.forwardingTarget(for: aSelector)
    }

    package func tabBarController(_ tabBarController: UITabBarController,
                          animationControllerForTransitionFrom fromVC: UIViewController,
                          to toVC: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        TabPushCoordinator.shared.animationController(for: tabBarController, from: fromVC, to: toVC)
    }
}

#if DEBUG
/// The pages on screen after tab switches, for TabPushUITests (PIGTV_UI_TEST_TABPUSH=1).
@Observable @MainActor
final package class TabPushProbe {
    package static let enabled = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_TABPUSH"] == "1"
    package static let shared = TabPushProbe()
    package var report = "pages 1 pushes 0"
}

package struct TabPushProbeLabel: View {
    package var body: some View {
        Text(TabPushProbe.shared.report).font(.caption2).opacity(0.02)
            .accessibilityIdentifier("debug.tabPush")
    }

    package init() {}
}
#endif
#endif
