import SwiftUI
#if os(tvOS)
import UIKit
#endif

// Round 53, F1 B (TV-TABS-DECISIONS.md, Mark 10 Dec): every Apple TV tab root leads with the pig (66 high) and a 46 pt
// title, the page's filter pills beside it (the chosen one on the rose selection tint) and a Search pill (magnifier and
// "Search") at the trailing edge, under the system tab bar. The splash's pig lands on this pig (#342: the flight is
// unchanged, it reads the mark's frame). Pushed pages have no pig. On iPhone and iPad `PigPageHeader` keeps its own
// header (#226).

nonisolated enum PigRootHeaderMetrics {
    /// The pig's height (it was 48 in the tab header before round 53) and its width (the mark's 1000:797 ink).
    static let markHeight: CGFloat = 66
    static let markWidth: CGFloat = 80
    /// The row is the pig's height; pills and the Search pill are 66 high too.
    static let rowHeight: CGFloat = markHeight
    static let pillHeight: CGFloat = 66
    static let pillPadding: CGFloat = 28
    static let titleSize: CGFloat = PigType.pageTitle
    static let pillSize: CGFloat = PigType.cardTitle
    static let gap: CGFloat = 24
    static let pillSpacing: CGFloat = 12
    /// The Search pill's width (README departure 2: room for the magnifier and the word).
    static let searchWidth: CGFloat = 168
}

/// A header pill: a filter on a tab root. 26 pt; the chosen one on the rose selection tint with rose text; at rest the
/// translucent fill (S5); focus draws the shared ring and lift.
struct PigRootPillStyle: ButtonStyle {
    var selected = false
    /// 1.12.0 (Codex R1 #14 follow-up, spec item 2 "never cut"): the Record pop-up's show pills. Their label sets its own
    /// lines (`RecordPillLabel`: shrinks to fit, then wraps, never "…") and the pill grows to them, never under its height.
    var wraps = false
    @Environment(\.isFocused) private var focused

    /// The pill's fill: focus first, then the chosen one's rose tint, else the resting translucent fill.
    static func fill(selected: Bool, focused: Bool) -> Color {
        if focused { return PigFocus.fill }
        return selected ? Color.pigSelection : Color.pigFillSecondary
    }

    func makeBody(configuration: Configuration) -> some View {
        // 1.12.0 (fix 2): the label is drawn once in bold and hidden, so the pill always has the bold width; the visible
        // one (bold when chosen, medium at rest) sits on top. The chosen pill no longer grows and pushes the others.
        ZStack {
            configuration.label
                .font(.system(size: PigRootHeaderMetrics.pillSize, weight: .bold))
                .opacity(0)
                .accessibilityHidden(true)
            configuration.label
                .font(.system(size: PigRootHeaderMetrics.pillSize, weight: selected ? .bold : .medium))
                .foregroundStyle(selected && !focused ? Color.pigAccentText : Color.pigText)
        }
            // #377: one line, cut short with an ellipsis when the row caps a pill at its width (PigRootPillFlow); the
            // label is the whole name for VoiceOver.
            .lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, PigRootHeaderMetrics.pillPadding)
            .frame(minHeight: PigRootHeaderMetrics.pillHeight, maxHeight: wraps ? nil : PigRootHeaderMetrics.pillHeight)
            #if os(tvOS)
            .pigTarget()
            #endif
            .background(Self.fill(selected: selected, focused: focused), in: Capsule())
            #if os(tvOS)
            .pigFocus(focused, in: Capsule(), lift: .control)
            #endif
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The trailing Search pill (D-66: Search from every tab root but Settings).
struct PigRootSearchPill: View {
    @Environment(\.pigOpenSearch) private var openSearch
    #if os(tvOS)
    /// #377: the header's hold on the pill's focus, so Right from the last pill can land here.
    var focus: FocusState<Bool>.Binding
    #endif

    var body: some View {
        if let openSearch {
            Button { openSearch() } label: {
                HStack(spacing: PigSpacing.s) {
                    Image(systemName: "magnifyingglass")
                    Text("Search")
                }
                .frame(minWidth: PigRootHeaderMetrics.searchWidth - 2 * PigRootHeaderMetrics.pillPadding)
            }
            .buttonStyle(PigRootPillStyle())
            .fixedSize()
            .accessibilityIdentifier("page.header.search")
            #if os(tvOS)
            .focused(focus)
            #endif
        }
    }
}

/// F1 B: the tab root's header. `pills` are the page's filters (PigRootPillStyle buttons); `trailing` anything else
/// the page puts before Search (the Sport front's scores chip).
struct PigRootHeader<Pills: View, Trailing: View>: View {
    let title: String
    var subtitle: Text? = nil
    /// Settings has no Search pill (README departure 3).
    var search: Bool = true
    @ViewBuilder var pills: Pills
    @ViewBuilder var trailing: Trailing
    #if os(tvOS)
    @FocusState private var searchFocused: Bool
    /// The page's own hold on the Search pill's focus (`searchFocus(_:)`), else the header's.
    var pageSearchFocus: FocusState<Bool>.Binding? = nil
    private var searchBinding: FocusState<Bool>.Binding { pageSearchFocus ?? $searchFocused }

    /// Moves focus to the Search pill (nil when the header has none).
    private var focusSearch: (@MainActor () -> Void)? {
        guard search else { return nil }
        let focus = searchBinding
        return { focus.wrappedValue = true }
    }

    /// The page watches (and can set) the Search pill's focus: the Guide claims its grid once a pop has put focus back
    /// on Search.
    func searchFocus(_ binding: FocusState<Bool>.Binding) -> Self {
        var copy = self
        copy.pageSearchFocus = binding
        return copy
    }

    /// The pill row's width, for a page that shows only the pills that fit in two rows (`PigRootPillFlow.cut`).
    var pageRowWidth: Binding<CGFloat>? = nil

    /// #377: the page reads the pill row's width (the Guide cuts its categories to two rows and a More pill).
    func pillRowWidth(_ binding: Binding<CGFloat>) -> Self {
        var copy = self
        copy.pageRowWidth = binding
        return copy
    }
    #endif

    var body: some View {
        // #377: everything is centred on the pills' first row (`pigRootFirstRow`), so when the pills wrap their further
        // rows grow the header downwards (the page below it moves down); with one row the header is as before.
        HStack(alignment: .pigRootFirstRow, spacing: PigRootHeaderMetrics.gap) {
            HStack(alignment: .pigRootFirstRow, spacing: PigRootHeaderMetrics.gap) {
            // Build 2 (D4): the splash lands on the tab view's corner pig (PigCornerMark), not here.
            PigBrandMark(width: PigRootHeaderMetrics.markWidth, height: PigRootHeaderMetrics.markHeight)
            Text(title).font(.system(size: PigRootHeaderMetrics.titleSize, weight: .bold)).lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.header.title")
            if let subtitle {
                subtitle.font(.system(size: PigType.body)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            #if os(tvOS)
            PigRootPillRow(width: pageRowWidth) { pills }
                .alignmentGuide(.pigRootFirstRow) { _ in PigRootHeaderMetrics.pillHeight / 2 }
                .focusSection()
                // #377: the page marks its last pill with `pigRootLastPill(_:)`, which sends Right to Search.
                .environment(\.pigFocusRootSearch, focusSearch)
            #else
            HStack(spacing: PigRootHeaderMetrics.pillSpacing) { pills }.fixedSize(horizontal: true, vertical: false)
            #endif
            }
            #if os(tvOS)
            // The pig, the title and the pills are one section: Up from anything under the pig and the title (the
            // Guide's Now chip) enters the pills instead of jumping to the tab bar. Search stays outside it, so Left
            // from Search still reaches the pills.
            .focusSection()
            #endif
            Spacer(minLength: 0)
            trailing
            #if os(tvOS)
            if search { PigRootSearchPill(focus: searchBinding) }
            #else
            if search { PigRootSearchPill() }
            #endif
        }
        .frame(minHeight: PigRootHeaderMetrics.rowHeight, alignment: .top)
    }
}

extension VerticalAlignment {
    /// #377: the middle of the root header's first row (the pills' first row when they wrap; else each view's centre).
    nonisolated private enum PigRootFirstRow: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let pigRootFirstRow = VerticalAlignment(PigRootFirstRow.self)
}

extension PigRootHeader where Trailing == EmptyView {
    init(title: String, subtitle: Text? = nil, search: Bool = true, @ViewBuilder pills: () -> Pills) {
        self.init(title: title, subtitle: subtitle, search: search, pills: pills) { EmptyView() }
    }
}

extension PigRootHeader where Pills == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: Text? = nil, search: Bool = true) {
        self.init(title: title, subtitle: subtitle, search: search, pills: { EmptyView() }) { EmptyView() }
    }
}

/// #377: the header pills' flow: left to right, `spacing` apart, onto a further row (`spacing` below) when the next pill
/// does not fit the row's `width`. A pill wider than the row is capped at its width (its label ends in an ellipsis).
/// Nothing is clipped, slid or hidden: the tvOS focus engine would not move to or from a pill partly clipped or slid
/// under the row's edge (494's sliding row and three other single-row attempts), so the pills wrap instead.
nonisolated enum PigRootPillFlow {
    /// Each pill's frame in the row, from its ideal size. `width` nil or infinite: one row, nothing capped.
    static func frames(_ sizes: [CGSize], width: CGFloat?, spacing: CGFloat) -> [CGRect] {
        let limit = width.flatMap { $0.isFinite ? max(0, $0) : nil }
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for size in sizes {
            let w = limit.map { min(size.width, $0) } ?? size.width
            if let limit, x > 0, x + w > limit + 0.5 { // 0.5: rounding in the sizes never starts a new row
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: w, height: size.height))
            x += w + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }

    /// The space the frames take (zero for none).
    static func size(of frames: [CGRect]) -> CGSize {
        CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    /// How many rows the frames lie in.
    static func rowCount(_ frames: [CGRect]) -> Int { Set(frames.map(\.minY)).count }

    /// The most rows of pills a header shows (Codex high on 499: unbounded rows pushed the day strip and grid off the
    /// screen; fifteen rows were about 1,158 of its 1,080 points).
    static let maxRows = 2

    /// #377: which pills show when they do not all fit in `rows` rows of `width`: nil when they all fit (every pill
    /// shows, no More). Otherwise the indices of the first pills that fit in those rows with the More pill (`more`) after
    /// them; the selected pill, when that would hide it, takes the last of those places (and as many before it give way
    /// as its width needs). Each pill counts capped at `cap` (the page caps the pills to it when More shows).
    static func cut(_ sizes: [CGSize], selected: Int?, more: CGSize, width: CGFloat, spacing: CGFloat,
                    cap: CGFloat = .infinity, rows: Int = maxRows) -> [Int]? {
        func fits(_ indices: [Int], more withMore: Bool) -> Bool {
            // capped only with More: without it the page leaves the pills at the row's width
            var row = indices.map { CGSize(width: withMore ? min(sizes[$0].width, cap) : sizes[$0].width, height: sizes[$0].height) }
            if withMore { row.append(more) }
            return rowCount(frames(row, width: width, spacing: spacing)) <= rows
        }
        let all = Array(sizes.indices)
        if fits(all, more: false) { return nil }
        var shown = all
        while !shown.isEmpty && !fits(shown, more: true) { shown.removeLast() }
        if let selected, sizes.indices.contains(selected), !shown.contains(selected) {
            if !shown.isEmpty { shown.removeLast() }
            while !shown.isEmpty && !fits(shown + [selected], more: true) { shown.removeLast() }
            shown.append(selected)
        }
        return shown
    }
}

#if os(tvOS)
/// The flow as a SwiftUI layout (PigRootPillFlow does the arithmetic).
struct PigRootPillFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return PigRootPillFlow.size(of: PigRootPillFlow.frames(sizes, width: proposal.width, spacing: spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let frames = PigRootPillFlow.frames(sizes, width: proposal.width ?? bounds.width, spacing: spacing)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// #377: the header's pills, as wide as the header leaves them, wrapping onto further rows when they do not fit (left
/// aligned, the pill spacing across and down). Not a ScrollView: with the Guide's pills inside a horizontal ScrollView
/// (468) the focus engine found nothing above or beside them, so Up from a pill never reached the tab bar, Left from
/// Search never reached the pills and Down from the tab bar passed over them (every ScrollView setup tried).
/// Wrapped, the pills are a grid to the focus engine: Up and Down move between the rows, Right and Left along a row (Right
/// at the end of the top row goes on to Search, Left at the start of a row stays), so every pill is reachable.
/// The rows are not bounded here: a page with many pills shows two rows and a More pill (`PigRootPillFlow.cut`), reading
/// the row's width through `width`.
struct PigRootPillRow<Pills: View>: View {
    var width: Binding<CGFloat>? = nil
    @ViewBuilder var pills: Pills

    var body: some View {
        PigRootPillFlowLayout(spacing: PigRootHeaderMetrics.pillSpacing) { pills }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width?.wrappedValue = $0 }
    }
}

extension PigRootPillFlow {
    /// A header pill's size for `title` (26 pt, bold when chosen; the pill's padding each side), for the page's cut.
    /// Rounded up, and 2 points over, so the cut never counts a pill narrower than it draws.
    @MainActor
    static func pillSize(_ title: String, selected: Bool) -> CGSize {
        let font = UIFont.systemFont(ofSize: PigRootHeaderMetrics.pillSize, weight: selected ? .bold : .medium)
        let text = (title as NSString).size(withAttributes: [.font: font]).width
        return CGSize(width: ceil(text) + 2 * PigRootHeaderMetrics.pillPadding + 2, height: PigRootHeaderMetrics.pillHeight)
    }
}

private struct PigFocusRootSearchKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    /// #377: moves focus to the root header's Search pill (PigRootHeader sets it on its pills; nil without Search).
    var pigFocusRootSearch: (@MainActor () -> Void)? {
        get { self[PigFocusRootSearchKey.self] }
        set { self[PigFocusRootSearchKey.self] = newValue }
    }
}

/// #377: on the page's last header pill, Right moves to the header's Search pill. The pills are a focus section of their
/// own and Search is outside it, so the focus engine alone sent Right from the last pill to the tab bar.
/// Every pill carries the handler, so a pill keeps its view identity when it becomes or stops being the last one (the
/// categories arriving while Favourites is focused); a branch here replaced the button and could drop focus. The handler
/// runs only for the focused pill, and only the last one acts on it: the others keep the engine's Right to the next pill.
private struct PigRootLastPill: ViewModifier {
    let isLast: Bool
    /// A17: a pill in a strip under the header (the TV Guide's categories): Up moves to Search too. Search sits at the
    /// header's right end with nothing focusable above the strip's pills, so the engine alone sent Up to the tab bar.
    var upToSearch = false
    @Environment(\.pigFocusRootSearch) private var focusSearch
    func body(content: Content) -> some View {
        content.onMoveCommand { direction in
            if isLast, direction == .right { focusSearch?() }
            if upToSearch, direction == .up { focusSearch?() }
        }
    }
}

extension View {
    /// On a root header pill: `isLast` marks the page's last one (see PigRootLastPill).
    func pigRootLastPill(_ isLast: Bool, upToSearch: Bool = false) -> some View {
        modifier(PigRootLastPill(isLast: isLast, upToSearch: upToSearch))
    }
}
#endif
