import SwiftUI

// 1.8.0 (iPad parity, SPEC-1.8.0 B; boards IP7 landscape, IP9 portrait, IP8 a quiet day): the iPad Sport home, one page in
// both orientations (before: landscape drew the Apple TV page and portrait the iPhone's widened). A3: no header row; the
// pig is on the tab line (`SportPadPig`, drawn by `SportFrontView`). One screen (A1): the banner at y 80 (264 high on the
// 13-inch, 240 on the 11-inch since 1.11.1 R2, never slimmer), the live count, a grid of always-open game tiles (B1) in the TV's order
// (B2), "All N games ›" when some do not fit (B4), the sport buttons at the foot (B6). `SportPadHomeLayout` is the maths.

#if os(iOS)

/// B1's sizes, pure (A6: type at least 12 pt). The padding above and below is `SportPadHomeLayout.tilePadding`.
nonisolated enum SportPadTileMetrics {
    static let horizontal: CGFloat = 12
    static let disc: CGFloat = 16
    static let sideHeight: CGFloat = 18
    static let sidesGap: CGFloat = 1
    /// 1.11.1 (R2.7): at least this between the second team line and the time line (whose 12 pt words sit centred in its
    /// 22 pt height, so about 4 pt of clear space at the hug height).
    static let timeGap: CGFloat = 1
    static let name: Font = .system(size: PigPadType.label, weight: .semibold)
    static let score: Font = .system(size: PigPadType.label, weight: .heavy)
    static let record: Font = .system(size: PigPadType.small, weight: .semibold)
    static let small: Font = .system(size: PigPadType.small)
    static let status: Font = .system(size: PigPadType.small, weight: .bold)
}

/// The Sport home's own sizes on iPad.
nonisolated enum SportPadHomeMetrics {
    static let label: Font = .system(size: PigPadType.label, weight: .bold)
    static let noteTitle: Font = .system(size: PigPadType.label, weight: .bold)
    static let small: Font = .system(size: PigPadType.small)
    static let liveDot: CGFloat = 8
    /// A failed refresh's slim notice above the banner.
    static let notice: Double = 44

    /// B4's words.
    static func allGames(_ count: Int) -> String { "All \(count) games ›" }

    /// B6: in portrait the sport button's second line drops "Next" so it fits one line ("Tue 10:33 am").
    static func chipLine(_ line: String?, portrait: Bool) -> String? {
        guard let line, portrait, line.hasPrefix("Next ") else { return line }
        return String(line.dropFirst("Next ".count))
    }
}

nonisolated enum SportPadAllGamesMetrics {
    static let title: Double = 28
    static let row: Double = 90
    /// The shortest a tile gets before the card scrolls (C3's row height).
    static let compactRow: Double = 72
    /// The narrowest a column of tiles gets: a fourth column only when each stays this wide.
    static let minColumn: Double = 200

    struct Fit: Equatable { let columns: Int; let rows: Int; let row: Double; let scrolls: Bool }

    /// A2: the full list fits the card: up to three columns (four when each stays `minColumn` wide) at 90 pt, then the
    /// rows shrink to 72 pt, and only then does the grid scroll (Codex round 1: 24 games clipped on the 11-inch).
    static func layout(items: Int, width: Double, height: Double) -> Fit {
        let most = (width - 3 * PadMetrics.gap) / 4 >= minColumn ? 4 : 3
        let columns = PadCardWidth.columns(items: items, row: row, available: height, maxColumns: most)
        let rows = max(1, (max(1, items) + columns - 1) / columns)
        let fitted = (height - Double(rows - 1) * PadMetrics.gap) / Double(rows)
        if fitted >= compactRow { return Fit(columns: columns, rows: rows, row: min(row, fitted), scrolls: false) }
        return Fit(columns: columns, rows: rows, row: compactRow, scrolls: true)
    }
}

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
struct SportPadPig: View {
    private let tabBar = PadTabBarState.shared

    var body: some View {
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
