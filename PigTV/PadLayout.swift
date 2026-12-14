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

    /// A3: the system tab bar's line (y 24, 44 high, centred) and the pig at its left (x = margin, y 28, 36 pt).
    static let tabBarTop: Double = 24
    static let tabBarHeight: Double = 44
    static let pigTop: Double = 28
    static let pigSize: Double = 36
    /// Where a page's content starts under the tab line.
    static let contentTop: Double = 80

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

    /// The banner's height: 220 on the 13-inch, 196 on the 11-inch, in both orientations (B5: it never slims).
    static func bannerHeight(_ size: PadMetrics.Size) -> Double { size == .large ? 220 : 196 }
    /// A tile's hug height: its content at the 13-inch's and the 11-inch's widths (IP7: 90 and 95).
    static func hug(_ size: PadMetrics.Size) -> Double { size == .large ? 90 : 95 }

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
