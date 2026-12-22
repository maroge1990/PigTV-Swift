import SwiftUI
#if os(tvOS)
import UIKit
#endif

// Round 53, F1 B (TV-TABS-DECISIONS.md, Mark 10 Dec): every Apple TV tab root leads with the pig (66 high) and a 46 pt
// title, the page's filter pills beside it (the chosen one on the rose selection tint) and a Search pill (magnifier and
// "Search") at the trailing edge, under the system tab bar. The splash's pig lands on this pig (#342: the flight is
// unchanged, it reads the mark's frame). Pushed pages have no pig. On iPhone and iPad `PigPageHeader` keeps its own
// header (#226).

nonisolated package enum PigRootHeaderMetrics {
    /// The pig's height (it was 48 in the tab header before round 53) and its width (the mark's 1000:797 ink).
    package static let markHeight: CGFloat = 66
    package static let markWidth: CGFloat = 80
    /// The row is the pig's height; pills and the Search pill are 66 high too.
    package static let rowHeight: CGFloat = markHeight
    package static let pillHeight: CGFloat = 66
    package static let pillPadding: CGFloat = 28
    package static let titleSize: CGFloat = PigType.pageTitle
    package static let pillSize: CGFloat = PigType.cardTitle
    package static let gap: CGFloat = 24
    package static let pillSpacing: CGFloat = 12
}

/// A header pill: a filter on a tab root. 26 pt; the chosen one on the rose selection tint with rose text; at rest the
/// translucent fill (S5); focus draws the shared ring and lift.
package struct PigRootPillStyle: ButtonStyle {
    package var selected = false
    /// 1.12.0 (Codex R1 #14 follow-up, spec item 2 "never cut"): the Record pop-up's show pills. Their label sets its own
    /// lines (`RecordPillLabel`: shrinks to fit, then wraps, never "…") and the pill grows to them, never under its height.
    package var wraps = false
    @Environment(\.isFocused) private var focused

    /// The pill's fill: focus first, then the chosen one's rose tint, else the resting translucent fill.
    package static func fill(selected: Bool, focused: Bool) -> Color {
        if focused { return PigFocus.fill }
        return selected ? Color.pigSelection : Color.pigFillSecondary
    }

    package func makeBody(configuration: Configuration) -> some View {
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
            // #377: one line, cut short with an ellipsis when the row caps a pill at its width; the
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

    package init(selected: Bool = false, wraps: Bool = false) {
        self.selected = selected
        self.wraps = wraps
    }
}
