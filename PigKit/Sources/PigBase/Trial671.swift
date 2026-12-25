#if os(tvOS)
import Observation
import QuartzCore
import SwiftUI
import UIKit

/// Trial only (#671), never merged: what the tab bar says after a tab change made in code.
@MainActor @Observable
final package class Trial671 {
    package static let shared = Trial671()
    package static let flags = Set((ProcessInfo.processInfo.environment["PIGTV_TRIAL671"] ?? "").split(separator: ",").map(String.init))
    package static func on(_ flag: String) -> Bool { flags.contains(flag) }
    package var report = "none"
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var began: CFTimeInterval = 0
    @ObservationIgnored private var last = ""

    private static var tabs: UITabBarController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows { if let tabs = UITabBarController.pigFind(in: window) { return tabs } }
        return nil
    }

    private static func state() -> String {
        guard let tabs = Self.tabs else { return "no tabs" }
        let focused = UIFocusSystem.focusSystem(for: tabs)?.focusedItem
        var inBar = false
        var view = focused as? UIView
        while let candidate = view { if candidate is UITabBar { inBar = true; break }; view = candidate.superview }
        let name = (focused as? UIView).map { "\(type(of: $0)):\($0.accessibilityLabel ?? "-")" } ?? "nil"
        return "index=\(tabs.selectedIndex) barItem=\(tabs.tabBar.selectedItem?.title ?? "nil") focus=\(name) inBar=\(inBar)"
    }

    package func start(_ requested: String) {
        timer?.invalidate()
        began = CACurrentMediaTime()
        last = ""
        report = "ask \(requested) \(Self.state())"
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { @Sendable _ in
            MainActor.assumeIsolated { Trial671.shared.tick() }
        }
        for flag in ["focus0", "focus300"] where Self.on(flag) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(flag == "focus0" ? 1 : 300))
                guard let tabs = Self.tabs else { return }
                UIFocusSystem.focusSystem(for: tabs)?.requestFocusUpdate(to: tabs)
                UIFocusSystem.focusSystem(for: tabs)?.updateFocusIfNeeded()
            }
        }
    }

    private func tick() {
        let at = CACurrentMediaTime() - began
        let now = Self.state()
        if now != last { last = now; report += " || \(Int(at * 1000))ms \(now)" }
        if at > 12 { timer?.invalidate(); timer = nil }
    }
}

package struct Trial671Label: View {
    package init() {}
    package var body: some View {
        Text(Trial671.shared.report).font(.system(size: 4)).opacity(0.02).frame(width: 60, height: 10)
            .accessibilityIdentifier("debug.trial671")
    }
}
#endif
