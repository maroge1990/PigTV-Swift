import SwiftUI
#if os(iOS)
import UIKit
#endif

// 1.8.0 (iPad parity, SPEC-1.8.0 A and B; boards IP7, IP8, IP9 in PigTV docs/ipad-parity/round1): the iPad's own page
// metrics and the Sport home's one-screen layout, pure. Only an iPad (`userInterfaceIdiom == .pad`) draws from these: the
// Apple TV and the iPhone keep their own layouts and metrics.

/// Whether this device is an iPad. Written once at launch on the main actor (`PigTVApp`), read anywhere (the layout rules
/// are nonisolated). Unit tests set it to draw either device.
nonisolated enum PadIdiom {
    nonisolated(unsafe) static var isPad = false

    /// Reads the device's idiom (the app's launch calls it).
    @MainActor static func detect() {
        #if os(iOS)
        isPad = UIDevice.current.userInterfaceIdiom == .pad
        #else
        isPad = false
        #endif
    }
}

/// A6 and A3: the iPad's page metrics. The 13-inch (1376 x 1032 pt) and the 11-inch (1180 x 820 pt) differ in their margin
/// and the banner's height; any other window (Stage Manager, a split) takes the nearer of the two by its longer side.
nonisolated struct PadMetrics: Equatable, Sendable {
    enum Size: Equatable, Sendable { case large, small }

    let width: Double
    let height: Double

    init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    /// The 13-inch's metrics from a longer side of 1300 pt (the 13-inch is 1376, the 11-inch 1180).
    var size: Size { max(width, height) >= 1300 ? .large : .small }
    var landscape: Bool { width > height }
    /// A6: 24 pt on the 13-inch, 20 on the 11-inch.
    var margin: Double { size == .large ? 24 : 20 }
    var contentWidth: Double { max(0, width - 2 * margin) }

    /// A6: grid gaps.
    static let gap: Double = 8
    /// How many rows of `height` fit `space` with the grid gap between them.
    static func rowsFitting(_ space: Double, height: Double) -> Int {
        guard height > 0, space >= height else { return 0 }
        return Int(((space + gap) / (height + gap)).rounded(.down))
    }

    /// A6: above and below a section label.
    static let labelAbove: Double = 16
    static let labelBelow: Double = 8
    static let minTarget: Double = 44
    static let pill: Double = 36

    /// 1.11.1 (R1, RESPACE-SPEC): the system tab bar measured at y 31-75 (44 high, centre 53); 1.8.0 had assumed y 24-68. The
    /// pig is 44 x 44 at x = margin, centred on the bar (as the Apple TV's `PigCornerMarkLayout.frame(bar:)`), and every
    /// tab's content starts at y 100.
    static let tabBarTop: Double = 31
    static let tabBarHeight: Double = 44
    static let pigSize: Double = 44
    /// The pig's top for the bar at `tabBarTop`: centred on it (y 31).
    static var pigTop: Double { tabBarTop + (tabBarHeight - pigSize) / 2 }
    /// Where a page's content starts under the tab line.
    static let contentTop: Double = 100

    /// 1.11.1 (R1): the corner pig's frame (window points) for the tab bar's measured frame: x = margin, `pigSize` square,
    /// centred on the bar's middle. A bar that was not measured, or one that cannot be the tab line (wrong height, or not at
    /// the top of the screen), gives the bar's known place (centre 53).
    func pigFrame(bar: CGRect?) -> CGRect {
        let mid = Self.tabBarMidY(bar)
        return CGRect(x: margin, y: (mid - Self.pigSize / 2).rounded(), width: Self.pigSize, height: Self.pigSize)
    }

    /// The bar's middle: the measured one when it is a plausible tab line (30-90 high, starting above y 150), else 53.
    nonisolated static func tabBarMidY(_ bar: CGRect?) -> Double {
        let known = tabBarTop + tabBarHeight / 2
        guard let bar, bar.height >= 30, bar.height <= 90, bar.minY >= 0, bar.minY < 150 else { return known }
        return Double(bar.midY)
    }

    /// A5: "‹ Sport" above a page's title, rose, 14 pt semibold.
    static let backSize: Double = 14
    /// B4, C8: "All N games ›", rose, 14 pt semibold, right-aligned.
    static let linkSize: Double = 14
}

/// A2: the pop-up card widths (three; a card hugs its content and is never wider than the screen less its margins).
nonisolated enum PadCardWidth: Equatable, Sendable {
    case narrow, medium, wide

    var points: Double {
        switch self {
        case .narrow: 420
        case .medium: 640
        case .wide: 960
        }
    }

    /// The card's width on a screen `width` wide.
    func fitted(screen width: Double) -> Double {
        min(points, max(0, width - 2 * PadMetrics(width: width, height: 0).margin))
    }

    /// A list's columns before it would scroll: rows of `row` pt in a card at most `height` pt tall (its padding and title
    /// taken off), so a list never scrolls until it would need more columns than `maxColumns`.
    static func columns(items: Int, row: Double, available height: Double, maxColumns: Int = 3) -> Int {
        guard items > 0, row > 0 else { return 1 }
        let perColumn = max(1, Int((height + PadMetrics.gap) / (row + PadMetrics.gap)))
        return min(maxColumns, max(1, (items + perColumn - 1) / perColumn))
    }
}
