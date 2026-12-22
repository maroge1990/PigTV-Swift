import SwiftUI
import UIKit

// Build 32 (Mark, on device: "a white flash when moving between the top
// tabs"). SwiftUI's TabView is a UITabBarController underneath, and tvOS
// cross-fades the outgoing and incoming tab. During the fade both pages are
// partly transparent, so whatever lies behind them shows through: nothing
// the app painted, so tvOS's own backdrop (a light, blurred grey in light
// appearance; dark grey in dark), the window's default background, and any
// UIKit container between them. Recorded in the simulator (60 fps, frame by
// frame; see blueprint.md build 32) as a grey veil in both appearances.
//
// Every UIKit layer that can be seen during a switch is painted the page
// colour, which is dynamic (dark violet in dark, warm paper in light) so it follows the
// window's appearance override as well as the system's:
// - the window (PigTVApp's scene: `WindowBackdrop`);
// - every view controller from a tab's page up to the window (tab root
//   hosting controller, navigation controller, tab bar controller, root
//   hosting controller) and the tab bar controller's other loaded children,
//   when a page enters the window (`PageBackdropPainter`, placed behind each
//   tab's page by `pigPageBackdrop()`), before it is first drawn;
// - the guide grid's UIKit controller and collection view are clear over the page's SwiftUI background
//   (PigPageBackground: the same opaque canvas plus the corner bloom), so the grid shows that canvas too;
// - the tab bar's own background (TabBarStyle).

extension UIColor {
    /// PigPageBackground's colour: near-black violet in dark appearance, warm paper in light. The UIKit layers behind a page
    /// are flat (no bloom); the SwiftUI page background above them carries the corner bloom.
    package static let pigPage = UIColor(resource: .pigCanvas)
}

@MainActor
package enum PageBackdrop {
    /// Paints the window and every container view controller that holds
    /// `view`, plus the tab bar controller's other loaded children.
    package static func paint(from view: UIView) {
        guard let window = view.window else { return }
        paint(window)
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController { paintContainer(controller) }
            responder = current.next
        }
        if let root = window.rootViewController { paintContainers(below: root) }
    }

    package static func paint(_ window: UIWindow) {
        if window.backgroundColor != .pigPage { window.backgroundColor = .pigPage }
    }

    /// The root, tab bar and navigation controllers below it, and the tab bar
    /// controllers' loaded children. Presented controllers (the player,
    /// detail covers) are not children, so they are never touched.
    private static func paintContainers(below controller: UIViewController, isRoot: Bool = true) {
        if isRoot || controller is UITabBarController || controller is UINavigationController {
            paintContainer(controller)
        }
        if let tabs = controller as? UITabBarController {
            for child in tabs.viewControllers ?? [] { paintContainer(child) }
        }
        for child in controller.children { paintContainers(below: child, isRoot: false) }
    }

    private static func paintContainer(_ controller: UIViewController) {
        guard !cleared.contains(controller) else { return }
        guard let view = controller.viewIfLoaded, view.backgroundColor != .pigPage else { return }
        view.backgroundColor = .pigPage
    }
}

extension PageBackdrop {
    /// Controllers kept clear (`ClearStackBackdrop`): never painted the page colour.
    package static let cleared = NSHashTable<UIViewController>.weakObjects()

    /// Clears the controllers holding `view` up to and including the first navigation controller, so the SwiftUI
    /// background behind that NavigationStack shows through it.
    package static func clear(from view: UIView) {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController {
                cleared.add(controller)
                controller.viewIfLoaded?.backgroundColor = .clear
                if controller is UINavigationController { return }
            }
            responder = current.next
        }
    }
}

/// #317 (Mark, 14 Nov 2026: "the right hand settings shouldn't have its own background"): a zero-size view behind a
/// page inside the iPad's Settings stack (beside the menu) that keeps that stack and the page's hosting controller clear,
/// so the one page backdrop behind both columns shows through. Without it the stack paints white (or, once
/// `PageBackdrop` has painted it, the flat page colour without the bloom).
package struct ClearStackBackdrop: UIViewRepresentable {
    package func makeUIView(context: Context) -> ClearView { ClearView() }
    package func updateUIView(_ view: ClearView, context: Context) {}

    final package class ClearView: UIView {
        override package init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required package init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override package func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { PageBackdrop.clear(from: self) }
        }
    }

    package init() {}
}

/// A zero-size view behind a tab's page that paints its UIKit containers as
/// soon as it enters a window (before the page's first frame).
package struct PageBackdropPainter: UIViewRepresentable {
    package func makeUIView(context: Context) -> PainterView { PainterView() }
    package func updateUIView(_ view: PainterView, context: Context) {}

    final package class PainterView: UIView {
        override package init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required package init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override package func didMoveToWindow() {
            super.didMoveToWindow()
            PageBackdrop.paint(from: self)
        }
    }
}

/// The window behind everything: painted once when the scene's first view
/// enters it (PigTVApp puts this behind every root screen).
package struct WindowBackdrop: UIViewRepresentable {
    package func makeUIView(context: Context) -> WindowView { WindowView() }
    package func updateUIView(_ view: WindowView, context: Context) {}

    final package class WindowView: UIView {
        override package func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            PageBackdrop.paint(window)
            #if DEBUG
            // Fixtures (PIGTV_UI_TEST_APPEARANCE) set the window's style as
            // ContentView.syncWindowStyle does for the app's Appearance setting.
            switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_APPEARANCE"] {
            case "dark": window.overrideUserInterfaceStyle = .dark
            case "light": window.overrideUserInterfaceStyle = .light
            default: break
            }
            #endif
        }
    }

    package init() {}
}

extension View {
    /// The page background (PigPageBackground) plus the UIKit layers behind
    /// it painted the same colour, so a tab switch never shows another one.
    package func pigPageBackdrop() -> some View {
        background {
            ZStack {
                PageBackdropPainter().frame(width: 0, height: 0).accessibilityHidden(true)
                PigPageBackground()
            }
        }
    }
}

extension PageBackdrop {
    /// A19: clears the controllers holding a tab root's page up to and including the tab bar controller (its tab's
    /// hosting and navigation controllers too), so the one canvas pinned behind the tab view (`installTabCanvas`)
    /// shows through them. `paint(from:)` leaves them clear (`cleared`).
    package static func clearToTabs(from view: UIView) {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController {
                cleared.add(controller)
                controller.viewIfLoaded?.backgroundColor = .clear
                if controller is UITabBarController {
                    if let view = controller.viewIfLoaded { installTabCanvas(in: view) }
                    return
                }
            }
            responder = current.next
        }
    }
}

extension PageBackdrop {
    /// A19: the canvas pinned behind the tab view: a SwiftUI `PigPageBackground` hosted as the tab bar controller view's
    /// bottom subview, so the tab transition moves the pages over it and it stays put. In UIKit, not a SwiftUI
    /// `.background` on the TabView: that one took the focus out of Settings' pages (SettingsUITests on 507: focus
    /// stayed on the tab bar). Not interactive, never focusable, hidden from VoiceOver; installed once per tab view.
    package static func installTabCanvas(in view: UIView) {
        guard !view.subviews.contains(where: { $0 is TabCanvasView }) else { return }
        let canvas = TabCanvasView(frame: view.bounds)
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(canvas, at: 0)
    }

    final package class TabCanvasView: UIView {
        private let host = UIHostingController(rootView: PigPageBackground())
        override package init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
            host.view.backgroundColor = .clear
            host.view.frame = bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.view.isUserInteractionEnabled = false
            addSubview(host.view)
        }
        required package init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override package var canBecomeFocused: Bool { false }
    }
}

/// A19: a zero-size view behind a tab root's page (tvOS) that keeps its containers, up to the tab bar controller, clear
/// as soon as it enters a window (before the page's first frame).
package struct TabRootBackdropClearer: UIViewRepresentable {
    package func makeUIView(context: Context) -> ClearView { ClearView() }
    package func updateUIView(_ view: ClearView, context: Context) {}

    final package class ClearView: UIView {
        override package init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required package init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override package func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { PageBackdrop.clearToTabs(from: self) }
        }
    }
}

extension View {
    /// A19 (Mark: "the background moves in the tab transition, revealing the plain non-pink background"): a tab root's
    /// page. On the Apple TV the page draws no canvas of its own: each tab's page carried its own canvas and bloom, so
    /// tvOS's tab transition moved them with the page and showed the flat colour painted on the UIKit containers
    /// behind it. The canvas is pinned behind the tab view instead (`PageBackdrop.installTabCanvas`) and the
    /// containers are kept clear, so the page moves over a canvas that stays put. Elsewhere (touch, or a Settings shown
    /// outside the tabs: `isTabRoot` false) the page's own canvas, as `pigPageBackdrop()`.
    @ViewBuilder
    package func pigTabRootBackdrop(_ isTabRoot: Bool = true) -> some View {
        #if os(tvOS)
        if isTabRoot {
            background { TabRootBackdropClearer().frame(width: 0, height: 0).accessibilityHidden(true) }
        } else {
            pigPageBackdrop()
        }
        #else
        pigPageBackdrop()
        #endif
    }

    /// A19: the canvas behind a page shown outside the tab view (a design fixture), where a tab root's page draws none
    /// of its own (`pigTabRootBackdrop()`). Inside the tab view it is `PageBackdrop.installTabCanvas`. Nothing on touch.
    @ViewBuilder
    package func pigPinnedTabBackdrop() -> some View {
        #if os(tvOS)
        background { PigPageBackground() }
        #else
        self
        #endif
    }
}

extension View {
    /// The page canvas, except on a page embedded under a sport page's banner (D-43), which already sits on one.
    @ViewBuilder
    package func pigPageBackdrop(unless embedded: Bool) -> some View {
        if embedded { self } else { pigPageBackdrop() }
    }
}
