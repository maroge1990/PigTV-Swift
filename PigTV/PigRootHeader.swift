import SwiftUI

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
    @Environment(\.isFocused) private var focused

    /// The pill's fill: focus first, then the chosen one's rose tint, else the resting translucent fill.
    static func fill(selected: Bool, focused: Bool) -> Color {
        if focused { return PigFocus.fill }
        return selected ? Color.pigSelection : Color.pigFillSecondary
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: PigRootHeaderMetrics.pillSize, weight: selected ? .bold : .medium))
            .foregroundStyle(selected && !focused ? Color.pigAccentText : Color.pigText)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, PigRootHeaderMetrics.pillPadding)
            .frame(height: PigRootHeaderMetrics.pillHeight)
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
    #endif

    var body: some View {
        HStack(spacing: PigRootHeaderMetrics.gap) {
            HStack(spacing: PigRootHeaderMetrics.gap) {
            PigBrandMark(width: PigRootHeaderMetrics.markWidth, height: PigRootHeaderMetrics.markHeight)
                .splashLandingSpot(title) // #342: the splash's pig lands here
            Text(title).font(.system(size: PigRootHeaderMetrics.titleSize, weight: .bold)).lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.header.title")
            if let subtitle {
                subtitle.font(.system(size: PigType.body)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            HStack(spacing: PigRootHeaderMetrics.pillSpacing) { pills }
                #if os(tvOS)
                .focusSection()
                // #377: the page marks its last pill with `pigRootLastPill(_:)`, which sends Right to Search.
                .environment(\.pigFocusRootSearch, focusSearch)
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
        .frame(height: PigRootHeaderMetrics.rowHeight)
    }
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

#if os(tvOS)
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
    @Environment(\.pigFocusRootSearch) private var focusSearch
    func body(content: Content) -> some View {
        content.onMoveCommand { direction in
            if isLast, direction == .right { focusSearch?() }
        }
    }
}

extension View {
    /// On a root header pill: `isLast` marks the page's last one (see PigRootLastPill).
    func pigRootLastPill(_ isLast: Bool) -> some View { modifier(PigRootLastPill(isLast: isLast)) }
}
#endif
