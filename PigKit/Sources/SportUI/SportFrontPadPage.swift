import SwiftUI
import GuideCore
import PigBase
import PigState

// 1.8.0 (iPad parity, SPEC-1.8.0 A3): the iPad's Sport tab has no header row; the pig is on the tab line (`SportPadPig`,
// drawn by `SportFrontView`), centred on the tab bar the probe finds.

#if os(iOS)

/// 1.11.1 (R1): the tab bar's measured frame in window points, written by `PadTabBarProbe` (nil until found). The corner pig
/// centres on it (`PadMetrics.pigFrame(bar:)`); with none it sits where the bar is known to be (y 31-75).
@Observable @MainActor
final class PadTabBarState {
    static let shared = PadTabBarState()
    private(set) var bar: CGRect?

    func update(_ frame: CGRect?) {
        let frame = frame.map { CGRect(x: $0.minX.rounded(), y: $0.minY.rounded(), width: $0.width.rounded(), height: $0.height.rounded()) }
        if frame != bar { bar = frame }
    }
}

/// A3, 1.11.1 (R1): the one corner pig on every iPad tab (Sport, Guide, Search, Recordings, Settings; the tabs have no
/// header row): 44 pt at x = margin, centred on the system tab bar, whose frame is measured (fallback y 31-75, centre 53).
/// The splash's pig lands on it (`SplashTimeline.padCornerKey`). The name keeps its callers (`SportFrontView`, `GuideView`).
package struct SportPadPig: View {
    private let tabBar = PadTabBarState.shared

    package var body: some View {
        GeometryReader { proxy in
            let metrics = PadMetrics(width: proxy.size.width, height: proxy.size.height)
            let frame = metrics.pigFrame(bar: tabBar.bar)
            // 1.12.1 (FIXES.md item C): placed by layout (padding), not `.offset`: an offset only moves the drawing, so
            // the landing spot below measured the unmoved frame at the window's very corner (0, 0) and the splash's pig
            // flew there instead of onto this pig.
            PigBrandMark(width: PadMetrics.pigSize, height: PadMetrics.pigSize)
                .frame(width: PadMetrics.pigSize, height: PadMetrics.pigSize)
                .splashLandingSpot(SplashTimeline.padCornerKey) // R1, item 1: the splash's pig lands here
                .accessibilityIdentifier("sport.pad.pig")
                .padding(.leading, frame.minX)
                .padding(.top, frame.minY)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .background { PadTabBarProbe().frame(width: 0, height: 0).accessibilityHidden(true) }
    }

    package init() {}
}

/// Finds the tab bar controller above this view and keeps `PadTabBarState` at its bar's frame in window coordinates.
private struct PadTabBarProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        private func measure() {
            guard let window else { return }
            var view = superview
            while let candidate = view {
                if let tabs = candidate.next as? UITabBarController {
                    let bar = tabs.tabBar
                    PadTabBarState.shared.update(bar.isHidden ? nil : bar.convert(bar.bounds, to: window))
                    return
                }
                view = candidate.superview
            }
        }
    }
}
#endif
