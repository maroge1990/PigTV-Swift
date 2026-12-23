import Foundation
import CoreGraphics
import PigBase

// 1.20.0 (L2b, Mark's decision): the Sport home's All live games pop-up on the Apple TV and the iPad draws each game as
// the home's Live now card (its team tint, line art and star) at fixed point sizes, never derived from the card's or
// the pop-up's size: badge / team name / score 52 / 29 / 40 on the Apple TV, 46 / 25 / 36 on a 13-inch iPad, 40 / 22 / 32
// on an 11-inch (the split is `PadMetrics.size`, as every iPad rule decides it). The games sit in an even 3-column grid,
// as the Recordings Library's, with its gap; the grid's visible height ends partway through the next row's badges (the
// middle of its first badge), the cue that it scrolls. Pure (SportLiveGridRulesTests); drawn by `SportLiveGridTile`,
// `SportLiveGridTVCard` and the iPad's `SportPadHomeList`.
// #454 (1.20.1, Board F, F1; Mark 20 Dec 2026): on the iPad the pop-up grows to the screen less 24 pt a side and its
// cards are the home's card family at Board F's fixed numbers (13-inch 416 x 190, 50 / 26 / 40; 11-inch 364 x 186,
// 42 / 23 / 33), three across, 12 / 11 apart; a long list runs under the pop-up's bottom edge. The Apple TV's pop-up is
// unchanged.
nonisolated package enum SportLiveGridRules {
    package enum Device: String, Equatable, Sendable, CaseIterable {
        case tv, pad13, pad11
    }

    /// A tile's fixed sizes (points). Only `badge`, `name` and `score` are Mark's (L2b); the rest is the tile's own
    /// fixed frame round them (the top line, the padding, the gaps), so no size follows the tile's width or height.
    package struct Sizes: Equatable, Sendable {
        package let badge: Double
        package let name: Double
        package let score: Double
        /// The top line's text (competition, live status).
        package let topLine: Double
        package let padding: Double
        /// Between the top line and the first side.
        package let topGap: Double
        /// Between the two sides.
        package let sideGap: Double
        /// #448 (1.20.1, Board E2/F1): the card's padding at the sides and the foot (nil: `padding`, which is then the
        /// top's only), the cricket overs' type (nil: `topLine`), a single event's session line (nil: the card's own),
        /// the Catch up bar's height (edge to edge on the foot), the card's fixed height (nil: `tileHeight`'s sum), and
        /// `spread`: the top line, the two rows and the foot evenly spaced in the card's height (`topGap`/`sideGap`
        /// unused), so a device's Live now, Coming up and Catch up cards put their rows in the same places.
        package var side: Double? = nil
        package var bottom: Double? = nil
        package var overs: Double? = nil
        package var session: Double? = nil
        package var bar: Double = 0
        package var height: Double? = nil
        package var spread = false

        /// The top line's fixed height (its text with room for the line's leading).
        package var topLineHeight: Double { (topLine * 1.3).rounded() }
        /// A side row is as tall as its badge (the name and the score are shorter: `SportLiveGridRulesTests`).
        package var sideHeight: Double { badge }
        /// The tile: padding, top line, gap, two sides with their gap, padding; or its fixed `height`.
        package var tileHeight: Double { height ?? (2 * padding + topLineHeight + topGap + 2 * sideHeight + sideGap) }
        /// The first side's badge top inside the tile.
        package var badgeTop: Double { padding + topLineHeight + (spread ? spreadGap : topGap) }
        /// #448: a spread card's three equal gaps (under the top line, between the rows, above the foot's padding).
        package var spreadGap: Double { max(0, (tileHeight - padding - topLineHeight - (bottom ?? padding) - 2 * badge) / 3) }
        /// How much of the next row shows below the last whole one: down to the middle of its first badge.
        package var cut: Double { badgeTop + badge / 2 }

        /// #448 (Codex R1, medium): the least height a card of this set holds its top line and both side rows in: the
        /// paddings, the top line and two badges, with `minimumSpreadGap` for each of a spread card's three gaps (else
        /// the set's own gaps). The Sport home never makes its cards shorter (an 11-inch iPad's 138 pt with no gaps:
        /// a short multitasking window gave them 120, which clipped the second row); the page scrolls instead.
        package var minimumHeight: Double {
            padding + topLineHeight + 2 * badge + (bottom ?? padding) + (spread ? 3 * Self.minimumSpreadGap : topGap + sideGap)
        }
        package static let minimumSpreadGap: Double = 4

        /// #448 (Codex R2, medium): the least width a card of this set keeps a usable team name in: the side paddings, the
        /// badge, its gap to the name (a quarter badge, as `SportHomeCardMetrics.rowGap`), `minimumName`, the least gap
        /// before the score and a two-figure score (1.2 of its type size). Below it a narrow iPad window (split view, Stage
        /// Manager) puts fewer cards across (`SportLiveGridRules.fittingColumns`); the type sizes never change. Every
        /// full-screen iPad layout is wider (the 11-inch's portrait pop-up's 238 pt is the closest, against 229).
        package var minimumWidth: Double {
            2 * (side ?? padding) + badge + (badge * 0.25).rounded() + Self.minimumName + Self.scoreGap
                + (score * 1.2).rounded(.up)
        }
        /// The least team name width (Mark, 20 Dec 2026: about 100 pt, so no full-screen layout changes).
        package static let minimumName: Double = 100
        /// The row's least gap before the score (`PigSpacing.xs` on the iPad).
        package static let scoreGap: Double = 4

        /// #448 (Codex R1): whether a card `height` high shows both side rows whole (the top line, the two badges and
        /// the paddings, as `SportHomeCard` lays them out: a spread card's gaps shrink to nothing first).
        package func rowsFit(height: Double) -> Bool {
            height >= padding + topLineHeight + 2 * badge + (bottom ?? padding) + (spread ? 0 : topGap + sideGap)
        }
    }

    package static func sizes(_ device: Device) -> Sizes {
        switch device {
        case .tv: Sizes(badge: 52, name: 29, score: 40, topLine: 23, padding: 24, topGap: 10, sideGap: 10)
        // #454 (1.20.1, Board F, F1): the iPad's pop-up card is the home's family (`home`'s parts, spread) at Board F's
        // fixed numbers: 13-inch card 416 x 190, 50 · 26 · 40, top line 17, overs 15, padding 13 / 18 / 12; 11-inch
        // 364 x 186, 42 · 23 · 33, top line 15.5, overs 13.5, padding 12 / 16 / 11.
        case .pad13:
            Sizes(badge: 50, name: 26, score: 40, topLine: 17, padding: 13, topGap: 0, sideGap: 0, side: 18, bottom: 12,
                  overs: 15, height: 190, spread: true)
        case .pad11:
            Sizes(badge: 42, name: 23, score: 33, topLine: 15.5, padding: 12, topGap: 0, sideGap: 0, side: 16, bottom: 11,
                  overs: 13.5, height: 186, spread: true)
        }
    }

    /// #448 items 8/18 (1.20.1, Board E2, Mark 20 Dec 2026): the Sport home's one card family, a fixed set per device for
    /// Live now, Coming up and Catch up alike (badge · name · score · corner text): Apple TV 60 · 31 · 44 · 23, iPad 13
    /// 56 · 28 · 40 · 16.5, iPad 11 48 · 25 · 34 · 15.5; padding top / sides / foot 18/22/18, 12/18/12, 11/16/11; overs
    /// 20 / 14 / 13; a single event's session line 24 / 17.5 / 16.5; the Catch up bar 7 / 6 / 5 high on the card's foot.
    /// The rows are spread evenly in the card's height (the lane's, `SportHomeLayout`).
    package static func home(_ device: Device) -> Sizes {
        switch device {
        case .tv:
            Sizes(badge: 60, name: 31, score: 44, topLine: 23, padding: 18, topGap: 0, sideGap: 0, side: 22, bottom: 18,
                  overs: 20, session: 24, bar: 7, spread: true)
        case .pad13:
            Sizes(badge: 56, name: 28, score: 40, topLine: 16.5, padding: 12, topGap: 0, sideGap: 0, side: 18, bottom: 12,
                  overs: 14, session: 17.5, bar: 6, spread: true)
        case .pad11:
            Sizes(badge: 48, name: 25, score: 34, topLine: 15.5, padding: 11, topGap: 0, sideGap: 0, side: 16, bottom: 11,
                  overs: 13, session: 16.5, bar: 5, spread: true)
        }
    }

    /// The iPhone's set (iPhone design spec, section 1): the same card, 124 high at the page's full width.
    package static let phone = Sizes(badge: 34, name: 20, score: 28, topLine: 13.5, padding: 10, topGap: 0, sideGap: 0, side: 14,
                                     bottom: 10, overs: 12, session: 13.5, bar: 4, height: 124, spread: true)

    /// The iPad's size from its window (`PadMetrics.size`: a longer side of 1300 pt or more is the 13-inch).
    package static func padDevice(width: Double, height: Double) -> Device {
        PadMetrics(width: width, height: height).size == .large ? .pad13 : .pad11
    }

    // MARK: The grid

    package static let columns = 3

    /// #448 (Codex R2, medium): how many cards go across `width` (`most` at most, then fewer, at least one) with `gap`
    /// between them, each at least `minimum` wide (`Sizes.minimumWidth`).
    package static func fittingColumns(width: Double, gap: Double, minimum: Double, most: Int = 3) -> Int {
        // (Codex fix check: used only for a window narrower than the screen; a full screen keeps its columns.)
        for count in stride(from: most, to: 1, by: -1)
        where ((width - Double(count - 1) * gap) / Double(count)).rounded(.down) >= minimum {
            return count
        }
        return 1
    }

    /// The Recordings Library's gap (`RecordedLayout.gap`) on the Apple TV, 40; #454 (F1) the iPad pop-up's 12 on the
    /// 13-inch and 11 on the 11-inch.
    package static func gap(_ device: Device) -> Double {
        switch device {
        case .tv: 40
        case .pad13: 12
        case .pad11: 11
        }
    }

    /// Apple TV: the card is the full list's widest (1680) with its side and end padding; the header (title, count,
    /// pills) is 64 high, 24 above the grid; the card keeps 60 pt clear above and below on the 1080 pt screen.
    package static let tvCardWidth: Double = 1680
    package static let tvSidePadding: Double = 40
    package static let tvEndPadding: Double = 36
    package static let tvHeader: Double = 64
    package static let tvHeaderGap: Double = 24
    package static let tvScreenHeight: Double = 1080
    package static let tvScreenMargin: Double = 60

    /// iPad: the header is a touch target high (44), two grid gaps (16) above the grid.
    package static let padHeader: Double = PadMetrics.minTarget
    package static let padHeaderGap: Double = 2 * PadMetrics.gap

    /// #454 (1.20.1, Board F, F1): the iPad pop-up grows to the screen less 24 pt a side (1328 x 984 on the 13-inch,
    /// 1162 x 786 on the 11-inch; a smaller window takes its own less the margin), corner 32 / 28, padding 28 / 24;
    /// its cards are 416 / 364 wide (narrower only where three would not fit, as in portrait).
    package static let padMargin: Double = 24
    package static func padPopUp(_ device: Device) -> (width: Double, height: Double) {
        device == .pad11 ? (width: 1162, height: 786) : (width: 1328, height: 984)
    }
    package static func padPadding(_ device: Device) -> Double { device == .pad11 ? 24 : 28 }
    package static func padCorner(_ device: Device) -> Double { device == .pad11 ? 28 : 32 }
    package static func padCardWidth(_ device: Device) -> Double { device == .pad11 ? 364 : 416 }

    package struct Grid: Equatable, Sendable {
        package let device: Device
        package let sizes: Sizes
        /// The grid's width inside the card's padding.
        package let width: Double
        package let gap: Double
        /// Apple TV: the focus room the scrolling grid keeps round its tiles (#422); none on the iPad.
        package let inset: Double
        package let columnWidth: Double
        package let rows: Int
        /// The scroll view's height: every row, or the whole rows that fit and the next one down to its badges.
        package let visibleHeight: Double
        package let scrolls: Bool
        /// #454 (iPad, F1): the pop-up's own card (its width and tallest height, padding and corner); 0 on the Apple TV.
        package var popUpWidth: Double = 0
        package var popUpHeight: Double = 0
        package var popUpPadding: Double = 0
        package var popUpCorner: Double = 0
        /// #448 (Codex R2, medium): cards across (3; fewer in a narrow iPad window: `fittingColumns`).
        package var columns: Int = 3

        package init(
            device: Device,
            sizes: Sizes,
            width: Double,
            gap: Double,
            inset: Double,
            columnWidth: Double,
            rows: Int,
            visibleHeight: Double,
            scrolls: Bool,
            popUpWidth: Double = 0,
            popUpHeight: Double = 0,
            popUpPadding: Double = 0,
            popUpCorner: Double = 0,
            columns: Int = 3
        ) {
            self.device = device
            self.sizes = sizes
            self.width = width
            self.gap = gap
            self.inset = inset
            self.columnWidth = columnWidth
            self.rows = rows
            self.visibleHeight = visibleHeight
            self.scrolls = scrolls
            self.popUpWidth = popUpWidth
            self.popUpHeight = popUpHeight
            self.popUpPadding = popUpPadding
            self.popUpCorner = popUpCorner
            self.columns = columns
        }
    }

    /// Rows of three, filled across.
    package static func rows(_ count: Int) -> Int { count <= 0 ? 0 : (count + columns - 1) / columns }

    /// Three even columns in `width` (less `inset` a side), `gap` between them, whole points.
    package static func columnWidth(width: Double, gap: Double, inset: Double = 0) -> Double {
        max(0, ((width - 2 * inset - Double(columns - 1) * gap) / Double(columns)).rounded(.down))
    }

    /// Every row with the inset above and below.
    package static func fullHeight(rows: Int, sizes: Sizes, gap: Double, inset: Double = 0) -> Double {
        guard rows > 0 else { return 0 }
        return 2 * inset + Double(rows) * sizes.tileHeight + Double(rows - 1) * gap
    }

    /// The grid's visible height in `room`: every row when they fit; else the inset, as many whole rows as fit (at
    /// least one) and the next row down to the middle of its first badges, so the cut runs through them.
    package static func visibleHeight(rows: Int, sizes: Sizes, gap: Double, room: Double, inset: Double = 0) -> Double {
        let full = fullHeight(rows: rows, sizes: sizes, gap: gap, inset: inset)
        guard full > room, rows > 1 else { return full }
        let step = sizes.tileHeight + gap
        let fitting = Int(((room - inset - sizes.cut) / step).rounded(.down))
        let whole = min(rows - 1, max(1, fitting))
        return inset + Double(whole) * step + sizes.cut
    }

    package static func grid(_ device: Device, width: Double, room: Double, count: Int) -> Grid {
        let fixed = Self.sizes(device)
        let between = Self.gap(device)
        let inset = device == .tv
            ? Double(PigFocusLift.tile.focusRoom(forWidth: CGFloat(Self.columnWidth(width: width, gap: between)))) : 0
        let rowCount = Self.rows(count)
        let visible = Self.visibleHeight(rows: rowCount, sizes: fixed, gap: between, room: room, inset: inset)
        return Grid(device: device, sizes: fixed, width: width, gap: between, inset: inset,
                    columnWidth: Self.columnWidth(width: width, gap: between, inset: inset), rows: rowCount,
                    visibleHeight: visible,
                    scrolls: visible < Self.fullHeight(rows: rowCount, sizes: fixed, gap: between, inset: inset))
    }

    /// The Apple TV's grid: room is the screen less its clear margins, the card's end padding and the header.
    package static var tvRoom: Double { tvScreenHeight - 2 * tvScreenMargin - 2 * tvEndPadding - tvHeader - tvHeaderGap }

    package static func tv(count: Int) -> Grid {
        grid(.tv, width: tvCardWidth - 2 * tvSidePadding, room: tvRoom, count: count)
    }

    /// #454 (1.20.1, F1): the iPad's grid in its pop-up on a `width` x `height` window: the pop-up's fixed size (no
    /// larger than the window less the margin) less its padding and the header. A list longer than the room scrolls
    /// under the pop-up's bottom edge (no padding there: the cut row is the only cue); a shorter one shows every row and
    /// the pop-up gets shorter (the cards keep their height).
    /// `fillsScreen` (#448, Codex fix check): the window is the whole screen: three across, as today, on every iPad (a
    /// mini in portrait too); only a narrower window (split view, Stage Manager) puts fewer across.
    package static func pad(screenWidth width: Double, screenHeight height: Double, count: Int, fillsScreen: Bool = true) -> Grid {
        let device = Self.padDevice(width: width, height: height)
        let fixed = Self.sizes(device)
        let between = Self.gap(device)
        let size = Self.padPopUp(device)
        let popUpWidth = min(size.width, max(0, width - 2 * padMargin))
        let popUpHeight = min(size.height, max(0, height - 2 * padMargin))
        let padding = Self.padPadding(device)
        let inner = max(0, popUpWidth - 2 * padding)
        let room = max(0, popUpHeight - padding - padHeader - padHeaderGap)
        // #448 (Codex R2, medium): three across while each card keeps a usable name, else two, else one (a narrow split
        // view gave three 101 pt cards); the sizes stay Board F's.
        // #448 (Codex fix check): never on a full screen (an iPad mini's portrait 208 pt cards stay three across).
        let across = fillsScreen ? Self.columns : Self.fittingColumns(width: inner, gap: between, minimum: fixed.minimumWidth)
        let rowCount = count <= 0 ? 0 : (count + across - 1) / across
        let full = Self.fullHeight(rows: rowCount, sizes: fixed, gap: between)
        let scrolls = full > room
        let even = max(0, ((inner - Double(across - 1) * between) / Double(across)).rounded(.down))
        return Grid(device: device, sizes: fixed, width: inner, gap: between, inset: 0,
                    columnWidth: min(Self.padCardWidth(device), even),
                    rows: rowCount, visibleHeight: scrolls ? room : full, scrolls: scrolls,
                    popUpWidth: popUpWidth, popUpHeight: popUpHeight, popUpPadding: padding,
                    popUpCorner: Self.padCorner(device), columns: across)
    }
}
