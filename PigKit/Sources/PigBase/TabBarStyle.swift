#if os(tvOS)
import UIKit

// Build 27 (Mark's test block): once focus moved from the top tab bar into
// the page, the selected tab was pink text on the system's light grey pill,
// hard to read in light and dark. Now it follows the app's focus language:
// - focus in the tab bar: the focused tab is a solid pink pill, white text;
// - focus in the page: the selected tab keeps pink text over a faint pink
//   pill; the other tabs use the system colours.
// tvOS draws both pills from one `selectionIndicatorTintColor` (and moving
// focus along the bar selects the tab, so the two states never coexist), so
// the bar's appearance is swapped when focus enters or leaves it.
package enum TabBarStyle {
    private static var observer: NSObjectProtocol?
    private static weak var tabBar: UITabBar?
    private static var focusInBar: Bool?

    package static func appearance(focusInBar: Bool) -> UITabBarAppearance {
        let pink = UIColor(named: "AccentColor") ?? .systemPink
        let item = UITabBarItemAppearance(style: .stacked)
        item.selected.titleTextAttributes = [.foregroundColor: pink]
        item.selected.iconColor = pink
        item.focused.titleTextAttributes = [.foregroundColor: UIColor(resource: .pigOnAccent)]
        item.focused.iconColor = UIColor(resource: .pigOnAccent)
        let appearance = UITabBarAppearance()
        appearance.stackedLayoutAppearance = item
        appearance.inlineLayoutAppearance = item
        appearance.compactInlineLayoutAppearance = item
        appearance.selectionIndicatorTintColor = focusInBar ? pink : UIColor { traits in
            pink.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.22 : 0.12)
        }
        // Separate the outer navigation capsule from the page in both appearances.
        // Keep the native material, selected pill and focus behaviour intact.
        appearance.backgroundColor = UIColor { traits in
            UIColor(resource: .pigRaised).resolvedColor(with: traits)
        }
        return appearance
    }

    package static func apply() {
        UITabBar.appearance().standardAppearance = appearance(focusInBar: false)
        guard observer == nil, !Trial671.on("nostyle") else { return }
        observer = NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification,
                                                          object: nil, queue: .main) { @Sendable note in
            // queue: .main, and focus updates are main-thread only, so the
            // notification never leaves the main thread.
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated {
                let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
                focusMoved(to: context?.nextFocusedView)
            }
        }
    }

    private static func focusMoved(to view: UIView?) {
        var bar: UITabBar?
        var current = view
        while let candidate = current {
            if let found = candidate as? UITabBar { bar = found; break }
            current = candidate.superview
        }
        if let bar { tabBar = bar }
        let inBar = bar != nil
        guard inBar != focusInBar, let target = tabBar else { return }
        focusInBar = inBar
        target.standardAppearance = appearance(focusInBar: inBar)
    }
}
#endif

#if DEBUG
import QuartzCore
import SwiftUI
import Observation

/// Build 31, measurement only (PIGTV_UI_TEST_TABPROBE=1): after a tab
/// switch, watches display-link frames for 1.5 s and reports the longest
/// main-thread stall and the total time lost to stalls (frame gaps beyond
/// one refresh), which is what "stuck on the tab you moved from" feels like.
/// Read by TabSwitchUITests through an accessibility element.
@MainActor @Observable
final package class TabSwitchProbe: NSObject {
    package static let enabled = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_TABPROBE"] == "1"
    /// Shared, and observed only by its label, so the probe's own updates
    /// never re-render the tabs it measures.
    package static let shared = TabSwitchProbe()
    private(set) package var report = "idle"
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var began: CFTimeInterval = 0
    @ObservationIgnored private var switchedAt: CFTimeInterval = 0
    @ObservationIgnored private var longest: CFTimeInterval = 0
    @ObservationIgnored private var lost: CFTimeInterval = 0
    @ObservationIgnored private var count = 0

    package func tabChanged() {
        count += 1
        link?.invalidate()
        switchedAt = CACurrentMediaTime()
        began = switchedAt
        last = switchedAt
        longest = 0
        lost = 0
        report = "measuring \(count)"
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = link.timestamp
        let gap = now - last
        let frame = max(link.duration, 1.0 / 60)
        longest = max(longest, gap)
        if gap > frame * 1.5 { lost += gap - frame }
        last = now
        if now - began > 1.5 {
            link.invalidate()
            self.link = nil
            report = String(format: "switch %d longest %.0f ms lost %.0f ms", count, longest * 1000, lost * 1000)
        }
    }
}

/// The probe's result as an (almost invisible) accessibility element.
package struct TabSwitchProbeLabel: View {
    private let probe = TabSwitchProbe.shared
    package var body: some View {
        Text(probe.report).font(.caption2).opacity(0.02)
            .accessibilityIdentifier("debug.tabSwitch")
    }

    package init() {}
}
#endif
