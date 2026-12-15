import SwiftUI

// 1.8.0 C (SPEC-1.8.0 C1–C8, A1, A2, A5, A6; board IP10FootballPage in docs/ipad-parity/round1): the iPad's sport page as
// one screen, aligned to the Apple TV. Only an iPad (`PadIdiom.isPad`) in a pad shape (`SportShape.padLandscape`,
// `.padPortrait`) draws from this: `SportPageView` measures the window and puts the layout in the environment
// (`\.sportPadPage`), and the skeleton views read it. Without it (the Apple TV, the iPhone) they keep their own metrics.
//
// From the window's top: "‹ Sport" at y 80 (C1, A5), the title and league pills on one 36 pt line, 12 below it the week or
// round strip (C2, 48 high), 8 below that the games in two columns of five 72 pt rows with 8 between them (C3). In
// landscape the table sits beside them (C4: 400 pt wide on the 13-inch, 340 on the 11-inch, 24 pt gap) from the strip's
// top to the games' foot, its row height worked out so it ends there; in portrait it sits 16 below the games in two
// columns of ten (C5). A table or a list splits into more columns before it would run past the screen's foot (C7, A1).

/// 1.8.0 C: the iPad sport page's geometry, pure (tests `SportPadPageLayoutTests`). Points in window coordinates.
nonisolated struct SportPadPageLayout: Equatable, Sendable {
    /// C1, A5: "‹ Sport", rose, 14 pt semibold, on its own line (20 high) 4 above the title line.
    static let backHeight: Double = 20
    static let backGap: Double = 4
    /// C1: the title (30 pt heavy) and the league pills (36 high, the current one tinted) on one line.
    static let titleSize: Double = 30
    static let titleLine: Double = PadMetrics.pill
    static let pillHeight: Double = PadMetrics.pill
    /// C2: the strip 12 below the title line, five equal cells 48 high.
    static let stripGap: Double = 12
    static let chipHeight: Double = 48
    /// F1 (Mark, 14 Dec, option A): the race weekend's name at the left of the strip's row, at most this wide.
    static let stripTitleWidth: Double = 180
    /// C3: two columns of five 72 pt rows, 8 between rows and columns (A6's grid gap).
    static let gameRow: Double = 72
    static let rowsPerColumn = 5
    static let gap: Double = PadMetrics.gap
    /// C4: the landscape table's width (13-inch, 11-inch) and its gap from the games.
    static let tableWidthLarge: Double = 400
    static let tableWidthSmall: Double = 340
    static let tableGap: Double = 24
    /// The table card's padding above its head row and below its last row.
    static let tablePad: Double = 4
    /// C4: a table row never shorter than this (12 pt type, A6, still fits) and never taller than the board's 34.
    static let minTableRow: Double = 20
    static let maxTableRow: Double = 34
    /// C5, A6: between the games and the table below them.
    static let sectionGap: Double = PadMetrics.labelAbove
    /// C8: "All N games ›" (B4's link), 20 high, 8 below its section.
    static let linkHeight: Double = 20
    /// A one-line list row (golf, tennis's draw), as today.
    static let listRow: Double = 44
    /// The 1 pt line between rows in one card of rows (`SportRowLine`).
    static let rowLine: Double = 1
    /// C7: the most columns a table or list splits into before it would scroll.
    static let maxColumns = 3

    let metrics: PadMetrics
    let landscape: Bool

    /// `landscape`: the shape's (`SportShape.padLandscape`); nil takes the window's own.
    init(width: Double, height: Double, landscape: Bool? = nil) {
        metrics = PadMetrics(width: width, height: height)
        self.landscape = landscape ?? metrics.landscape
    }

    var width: Double { metrics.width }
    var height: Double { metrics.height }
    /// A6: 24 pt on the 13-inch, 20 on the 11-inch.
    var margin: Double { metrics.margin }
    var contentWidth: Double { metrics.contentWidth }
    /// The screen's foot less its margin: nothing is drawn below it.
    var foot: Double { height - margin }

    /// C7, A1: the golf leaderboard's rows above "All N players ›": ten, or nine on a screen under 900 pt tall (the
    /// 11-inch in landscape, where ten put the link 6 pt past the screen's foot in the 14 Dec simulator run).
    var golfRows: Int { height < 900 ? 9 : 10 }

    // MARK: Vertical (window coordinates)

    /// A6: content starts at y 80, below the system tab bar (y 24–68).
    var backTop: Double { PadMetrics.contentTop }
    var titleTop: Double { backTop + Self.backHeight + Self.backGap }
    var titleBottom: Double { titleTop + Self.titleLine }
    var stripTop: Double { titleBottom + Self.stripGap }
    var stripBottom: Double { stripTop + Self.chipHeight }
    var gamesTop: Double { stripBottom + Self.gap }
    var gamesHeight: Double { Double(Self.rowsPerColumn) * Self.gameRow + Double(Self.rowsPerColumn - 1) * Self.gap }
    /// C4: the left column's foot (strip and games), where the landscape table ends.
    var gamesBottom: Double { gamesTop + gamesHeight }

    // MARK: Horizontal

    /// C4: the side column (the table) beside the games in landscape; the content's width below them in portrait.
    var sideWidth: Double {
        guard landscape else { return contentWidth }
        return metrics.size == .large ? Self.tableWidthLarge : Self.tableWidthSmall
    }
    var mainWidth: Double { landscape ? max(0, contentWidth - sideWidth - Self.tableGap) : contentWidth }
    var gameColumnWidth: Double { max(0, (mainWidth - Self.gap) / 2) }

    // MARK: The side column

    /// Where the side column starts: beside the strip in landscape; in portrait 16 below the games (and their link).
    func sideTop(link: Bool = false) -> Double {
        if landscape { return stripTop }
        return gamesBottom + (link ? Self.gap + Self.linkHeight : 0) + Self.sectionGap
    }

    /// The side column's height: to the games' foot in landscape (C4), to the screen's foot in portrait (C5, C6).
    func sideHeight(link: Bool = false) -> Double {
        landscape ? gamesBottom - sideTop(link: link) : max(0, foot - sideTop(link: link))
    }

    /// A table as drawn: its columns, rows per column, row height (the head row is one more), and one column's height.
    struct Table: Equatable, Sendable {
        let columns: Int
        let perColumn: Int
        let row: Double
        let height: Double
        /// It fits the height it was given (false only past `maxColumns`).
        let fits: Bool
        /// A6: the table's type, never below 12 pt: 15 when the rows are roomy, else 13.
        var typeSize: Double { row >= 26 ? Double(PigPadType.table) : Double(PigPadType.meta) }
        var headSize: Double { row >= 26 ? Double(PigPadType.meta) : Double(PigPadType.small) }
    }

    /// C4, C5, C7: `rows` table rows (and a head row) in `height` points: one column (landscape) or two (portrait) at
    /// least, more before the rows would go below `minTableRow`; rows as tall as the height allows, up to `maxTableRow`.
    /// In landscape a full table's rows end exactly on the games' foot.
    static func fit(rows: Int, height: Double, minColumns: Int = 1, maxColumns: Int = SportPadPageLayout.maxColumns) -> Table {
        guard rows > 0 else { return Table(columns: 0, perColumn: 0, row: maxTableRow, height: 0, fits: true) }
        var columns = max(1, min(minColumns, rows))
        func per(_ columns: Int) -> Int { (rows + columns - 1) / columns }
        func needs(_ columns: Int) -> Double { 2 * tablePad + Double(per(columns) + 1) * minTableRow }
        while needs(columns) > height + 0.001 && columns < maxColumns && columns < rows { columns += 1 }
        let lines = Double(per(columns) + 1)
        let row = max(minTableRow, min(maxTableRow, (height - 2 * tablePad) / lines))
        let drawn = 2 * tablePad + lines * row
        return Table(columns: columns, perColumn: per(columns), row: row, height: drawn, fits: drawn <= height + 0.001)
    }

    /// The side table: `rows` rows under `above` points of its own (a heading, the other group's button).
    func table(rows: Int, above: Double = 0, link: Bool = false) -> Table {
        Self.fit(rows: rows, height: max(0, sideHeight(link: link) - above), minColumns: landscape ? 1 : 2)
    }

    /// What sits above a table in the side column: its heading line and the gap under it (`SportHeadingLine`), the other
    /// group's or conference's button and the gap under it (round 2 M5).
    static func above(heading: Bool, button: Bool) -> Double {
        (heading ? Double(SportSkeletonMetrics.headingHeight + SportSkeletonMetrics.stripGap) : 0)
            + (button ? Double(SportSkeletonMetrics.listRow + PigSpacing.xs) : 0)
    }

    /// The table's foot (its last row's bottom edge) in window coordinates.
    func tableBottom(_ table: Table, above: Double = 0, link: Bool = false) -> Double {
        sideTop(link: link) + above + table.height
    }

    /// The NFL's percentage ("1.000") and the AFL's ("134.5") as wide as their text (#387: "1…", "13…"); points ("33"),
    /// played and goal difference ("+24", "−33") narrower, so the team's name keeps its room.
    static func valueWidth(values: [String], size: Double) -> Double {
        let longest = values.map(\.count).max() ?? 0
        return longest >= 4 ? 44 : 32
    }

    /// A rough text width for figures (rounded, semibold): 0.62 of the type size per character.
    static func textWidth(_ text: String, size: Double) -> Double { Double(text.count) * 0.62 * size }

    // MARK: Lists (C7) and the full-list card (C8, A2)

    /// C7: a list of `lines` rows of `row` points from `top` to the screen's foot: its columns (one at least, more before
    /// it would run past the foot).
    func listColumns(lines: Int, row: Double, top: Double, minColumns: Int = 1) -> Int {
        guard lines > 0, row > 0 else { return 1 }
        let room = max(0, foot - top)
        var columns = max(1, minColumns)
        while Double((lines + columns - 1) / columns) * row > room + 0.001 && columns < Self.maxColumns { columns += 1 }
        return columns
    }

    /// C7: an event page's side column top (tennis): in landscape the strip heading's line; in portrait below the main
    /// area (the strip with its event heading, the round heading, the column title, five 72 pt rows, the link).
    var eventSideTop: Double {
        let heading = 24.0, headingGap = 6.0
        if landscape { return stripTop + heading + headingGap }
        // The rows sit in one card with a 1 pt line between them.
        let rows = Double(Self.rowsPerColumn) * Self.gameRow + Double(Self.rowsPerColumn - 1)
        let main = stripTop + heading + headingGap + Self.chipHeight + 18 + heading + 8 + heading
            + rows + Self.gap + Self.linkHeight
        return main + Self.sectionGap + heading + headingGap
    }

    /// A2, C8: the full list's card: its columns (split before it would scroll), rows per column, width, and whether it
    /// still scrolls (only past three columns).
    struct Card: Equatable, Sendable {
        let columns: Int
        let perColumn: Int
        let width: Double
        let scrolls: Bool
    }

    /// The card's padding, its title line and the gap under it.
    static let cardPadding: Double = 24
    static let cardTitle: Double = 28
    static let cardTitleGap: Double = 12

    /// `minColumn`: the narrowest a column's row reads at (Codex round 1: the golf field's five scores need more than a
    /// third of the wide card). Columns stop where the widest card can't give each one that, and the card widens to fit.
    /// `rowGap`: the space between rows as drawn (8 between tiles, a 1 pt line in one card of rows; Codex round 2).
    func card(items: Int, row: Double, minColumn: Double = 0, rowGap: Double = SportPadPageLayout.gap) -> Card {
        let available = height - 2 * margin - 2 * Self.cardPadding - Self.cardTitle - Self.cardTitleGap
        let inner = { (kind: PadCardWidth) in kind.fitted(screen: self.width) - 2 * Self.cardPadding }
        let room = minColumn > 0 ? Int((inner(.wide) + Self.gap) / (minColumn + Self.gap)) : Self.maxColumns
        let most = max(1, min(Self.maxColumns, room))
        let perColumn = max(1, Int((available + rowGap) / (row + rowGap)))
        let columns = items <= 0 ? 1 : min(most, max(1, (items + perColumn - 1) / perColumn))
        let per = max(1, (items + columns - 1) / columns)
        var kind: PadCardWidth = columns <= 1 ? .narrow : columns == 2 ? .medium : .wide
        let needed = Double(columns) * minColumn + Double(columns - 1) * Self.gap
        while inner(kind) < needed - 0.001 && kind != .wide { kind = kind == .narrow ? .medium : .wide }
        let tall = Double(per) * row + Double(max(0, per - 1)) * rowGap
        return Card(columns: columns, perColumn: per, width: kind.fitted(screen: width), scrolls: tall > available + 0.001)
    }

    /// C8: the shown items when the "All N ›" link sits below the section (never a slot): every slot an item.
    static func trim<T>(_ items: [T], slots: Int, key: (T) -> SportSkeletonText.PickKey) -> SportSkeletonText.Trimmed<T> {
        SportSkeletonText.pick(items, slots: slots, link: true, key: key)
    }
}

// MARK: The environment

private struct SportPadPageKey: EnvironmentKey {
    static let defaultValue: SportPadPageLayout? = nil
}

extension EnvironmentValues {
    /// 1.8.0 C: the iPad sport page's layout (set by `SportPageView` on an iPad only; nil on the Apple TV and iPhone).
    var sportPadPage: SportPadPageLayout? {
        get { self[SportPadPageKey.self] }
        set { self[SportPadPageKey.self] = newValue }
    }
}

// MARK: C8: "All N games ›" and its card

/// C8 (B4's style): "All N games ›", a rose 14 pt semibold link, right-aligned below its section; a 44 pt touch target
/// (A6) around a 20 pt line.
struct SportPadAllLink: View {
    let text: String
    var identifier = "sport.pad.all"
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button(action: action) {
                Text("\(text) ›").font(.system(size: CGFloat(PadMetrics.linkSize), weight: .semibold))
                    .foregroundStyle(Color.pigAccentText).lineLimit(1)
                    .frame(height: CGFloat(SportPadPageLayout.linkHeight))
                    .padding(.vertical, CGFloat((PadMetrics.minTarget - SportPadPageLayout.linkHeight) / 2))
                    .contentShape(Rectangle())
                    .padding(.vertical, CGFloat(-(PadMetrics.minTarget - SportPadPageLayout.linkHeight) / 2))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)
        }
        .frame(height: CGFloat(SportPadPageLayout.linkHeight))
    }
}

/// A2, C8: the full list as a centred card over the dimmed page: its title, then the items in columns (split before it
/// would scroll, `SportPadPageLayout.card`). A tap outside the card closes it (VoiceOver: the escape gesture).
struct SportPadListCard<Item, Row: View>: View {
    let title: String
    let items: [Item]
    let rowHeight: CGFloat
    /// The narrowest a column reads at (0: any width).
    var minColumn: Double = 0
    /// Each item drawn on its own raised tile (a game row), else one card of rows.
    var tiles = true
    let close: () -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        GeometryReader { geo in
            let layout = SportPadPageLayout(width: Double(geo.size.width), height: Double(geo.size.height))
            let card = layout.card(items: items.count, row: Double(rowHeight), minColumn: minColumn,
                                   rowGap: tiles ? SportPadPageLayout.gap : SportPadPageLayout.rowLine)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                content(card)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
    }

    private func content(_ card: SportPadPageLayout.Card) -> some View {
        let columns = SportSkeletonText.columns(items, per: card.perColumn)
        let grid = HStack(alignment: .top, spacing: CGFloat(SportPadPageLayout.gap)) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                VStack(spacing: tiles ? CGFloat(SportPadPageLayout.gap) : 0) {
                    ForEach(Array(column.enumerated()), id: \.offset) { offset, item in
                        if !tiles && offset > 0 { SportRowLine() }
                        if tiles {
                            row(item).frame(height: rowHeight)
                                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                        } else {
                            row(item).frame(height: rowHeight)
                        }
                    }
                }
                .background(tiles ? Color.clear : Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
            }
        }
        return VStack(alignment: .leading, spacing: CGFloat(SportPadPageLayout.cardTitleGap)) {
            Text(title).font(.system(size: PigPadType.heading, weight: .heavy)).lineLimit(1)
                .frame(height: CGFloat(SportPadPageLayout.cardTitle), alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if card.scrolls {
                // Past three columns only (A2: split into columns before it would scroll).
                ScrollView(.vertical) { grid }
            } else {
                grid
            }
        }
        .padding(CGFloat(SportPadPageLayout.cardPadding))
        .frame(width: CGFloat(card.width))
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        // 1.11.1 (item 13): grows about its own centre in the pop-up host (less when it is the wide card).
        .pigPopUpCard(width: card.width > PadCardWidth.medium.points + 0.5 ? .wide : .medium)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("sport.pad.list.card")
    }
}

extension View {
    /// C8: the full-list card as a pop-up (A2, the Record card's presentation) on an iPad, and since 1.12.0 (item 9, Q3 A)
    /// on the Apple TV (`SportTVListCard`, the same presentation and the same rules for a row's press and hold menu).
    /// `onDismiss` runs once the card has gone (a row's press, so a second card never stacks on the first).
    /// A hold menu inside the card opens its cover once the card has gone, and the app's close-covers signal (playback
    /// started elsewhere) closes it (Codex round 1).
    func sportPadListCover<Card: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                       @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(SportPadListCover(isPresented: isPresented, onDismiss: onDismiss, card: card))
    }
}

private struct SportPadListCover<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let card: () -> Card
    @State private var pending: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content
            // 1.11.1 (item 13): in the pop-up host, over the blurred page; the card grows itself (its width varies).
            // Codex fix check 1: the caller's `onDismiss` (a row's press kept for after the card: Fixture, Cricket) is a
            // viewer's action, so it runs after the close of the card it was chosen on, never for a dropped request.
            .pigPopUp(isPresented: $isPresented, afterClose: {
                onDismiss?()
                if let action = pending {
                    pending = nil
                    action()
                }
            }) {
                card().pigPopUpPresentation(width: nil)
                    .environment(\.sportMenuGate) { action in
                        pending = action
                        isPresented = false
                    }
            }
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in
                pending = nil
                isPresented = false
            }
    }
}
