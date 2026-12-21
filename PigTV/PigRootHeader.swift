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

#endif
