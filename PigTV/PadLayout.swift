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
    /// A6: above and below a section label.
    static let labelAbove: Double = 16
    static let labelBelow: Double = 8
    /// A6: the smallest type, and the smallest touch target (a visible pill may be 36).
    static let minType: Double = 12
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

/// B (SPEC-1.8.0; IP7 landscape, IP9 portrait, IP8 a quiet day): the iPad Sport home, one screen in both orientations.
/// From the top: the banner (y 80, its height never changes), 12 below it the live count label, 8 below that the game
/// grid (4 across in landscape, 3 in portrait), "All N games ›" when some games do not fit, and the sport buttons at the
/// foot (48 high, top at H - 68). A1: spare height goes first to more games (rows at the tile's hug height), then the
/// tiles grow to their cap (108), then the rest stays empty.
nonisolated struct SportPadHomeLayout: Equatable, Sendable {
    static let bannerTop: Double = PadMetrics.contentTop
    static let labelGap: Double = 12
    static let labelHeight: Double = 16
    static let tileCap: Double = 108
    static let buttonHeight: Double = 48
    /// The sport buttons' top is this far above the screen's foot.
    static let buttonsFromFoot: Double = 68
    static let linkHeight: Double = 20
    static let buttonsAcross = 6

    let metrics: PadMetrics
    let bannerHeight: Double
    let columns: Int
    let labelTop: Double
    let gridTop: Double
    /// Rows drawn, and the games in them (never more than there are).
    let rows: Int
    let shown: Int
    let tileHeight: Double
    let tileWidth: Double
    /// B4: "All N games ›" shows only when some games do not fit.
    let showsLink: Bool
    let buttonsTop: Double
    let buttonWidth: Double

    /// The banner's height in both orientations (B5: it never slims). 1.11.1 (R2.1): 264 on the 13-inch, 240 on the
    /// 11-inch (were 220 and 196), for the Apple TV bar scaled (88).
    static func bannerHeight(_ size: PadMetrics.Size) -> Double { size == .large ? 264 : 240 }
    /// A tile's hug height. 1.11.1 (R2.7): the venue and channel line has gone (it stays on the tile's pop-up): 72 on the
    /// 13-inch, 76 on the 11-inch (were 90 and 95): two team lines (18 + 1 + 18), 1 pt, the time line (22), and
    /// `tilePadding` above and below.
    static func hug(_ size: PadMetrics.Size) -> Double { size == .large ? 72 : 76 }
    /// R2.7: a tile's padding above and below: 6 on a tile under the 11-inch's hug (the 13-inch's 72, the time line's
    /// words then 4 under the second team line), else 8.
    static func tilePadding(_ height: Double) -> Double { height < hug(.small) ? 6 : 8 }

    /// How many rows of `height` fit `space` with 8 pt between them.
    static func rowsFitting(_ space: Double, height: Double) -> Int {
        guard height > 0, space >= height else { return 0 }
        return Int(((space + PadMetrics.gap) / (height + PadMetrics.gap)).rounded(.down))
    }

    /// `notice`: the height of a slim notice above the banner (a failed refresh), which moves everything under it down.
    static func make(width: Double, height: Double, games: Int, sports: Int = buttonsAcross,
                     notice: Double = 0) -> SportPadHomeLayout {
        let metrics = PadMetrics(width: width, height: height)
        let banner = bannerHeight(metrics.size)
        let columns = metrics.landscape ? 4 : 3
        let labelTop = bannerTop + notice + banner + labelGap
        let gridTop = labelTop + labelHeight + PadMetrics.labelBelow
        let buttonsTop = height - buttonsFromFoot
        let full = max(0, buttonsTop - PadMetrics.gap - gridTop)
        let withLink = max(0, full - linkHeight - PadMetrics.gap)
        let hug = hug(metrics.size)
        let needed = games <= 0 ? 0 : (games + columns - 1) / columns
        let fitsAll = needed <= rowsFitting(full, height: hug)
        let space = fitsAll ? full : withLink
        let rows = fitsAll ? needed : rowsFitting(withLink, height: hug)
        let grown = rows > 0 ? (space - PadMetrics.gap * Double(rows - 1)) / Double(rows) : hug
        let tileHeight = min(tileCap, max(hug, grown))
        let tileWidth = (metrics.contentWidth - PadMetrics.gap * Double(columns - 1)) / Double(columns)
        let across = max(buttonsAcross, sports)
        let buttonWidth = (metrics.contentWidth - PadMetrics.gap * Double(across - 1)) / Double(across)
        return SportPadHomeLayout(metrics: metrics, bannerHeight: banner, columns: columns, labelTop: labelTop,
                                  gridTop: gridTop, rows: rows, shown: min(max(0, games), rows * columns),
                                  tileHeight: tileHeight, tileWidth: tileWidth, showsLink: !fitsAll && games > 0,
                                  buttonsTop: buttonsTop, buttonWidth: buttonWidth)
    }

    /// The grid's foot (its last row's bottom edge).
    var gridBottom: Double { gridTop + Double(rows) * tileHeight + Double(max(0, rows - 1)) * PadMetrics.gap }
    /// The link's line: right-aligned between the grid and the sport buttons.
    var linkTop: Double { buttonsTop - PadMetrics.gap - Self.linkHeight }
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
