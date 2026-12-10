#if os(tvOS)
import SwiftUI

/// #377, Codex high on 499: the TV Guide's category pills in at most two rows. When they all fit, every pill shows;
/// otherwise the first that fit with a More pill after them, the chosen category always among them (it takes the last
/// place when it would be hidden), and More opens `GuideCategoryPicker` with every category. Unbounded rows pushed the day
/// strip and the grid off the screen (fifteen rows were about 1,158 of its 1,080 points).
@MainActor
struct GuideHeaderPills {
    static let moreTitle = "More"
    static let moreID = "more"

    /// The pills shown, in order (the chosen one last when it was moved up).
    let shown: [GuideChip]
    /// Whether the More pill follows them.
    let more: Bool
    /// The widest a pill may be with More showing: a long name shares its row with More (nil: the row's width).
    let cap: CGFloat?

    /// `selected`: the chosen chip's index; `width`: the pill row's (0 before it is laid out: every pill, for one pass).
    init(chips: [GuideChip], width: CGFloat, selected: Int?) {
        let spacing = PigRootHeaderMetrics.pillSpacing
        let sizes = chips.indices.map { PigRootPillFlow.pillSize(chips[$0].title, selected: $0 == selected) }
        let moreSize = PigRootPillFlow.pillSize(Self.moreTitle, selected: false)
        let widest = max(moreSize.width, width - moreSize.width - spacing)
        if width > 0, let indices = PigRootPillFlow.cut(sizes, selected: selected, more: moreSize, width: width,
                                                         spacing: spacing, cap: widest) {
            shown = indices.map { chips[$0] }
            more = true
            cap = widest
        } else {
            shown = chips
            more = false
            cap = nil
        }
    }
}

/// #377: More's list of every category, on the remote; the chosen one is a rose tick and rose name (rule 26, D-85, as
/// Settings' choices). Choosing one sets the filter and closes it; Menu closes it with no change.
struct GuideCategoryPicker: View {
    let chips: [GuideChip]
    let isSelected: (GuideChip) -> Bool
    let choose: (GuideChip) -> Void

    var body: some View {
        List {
            Section("Categories") {
                ForEach(chips) { chip in
                    let selected = isSelected(chip)
                    Button { choose(chip) } label: {
                        HStack {
                            Text(chip.title)
                                .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.pigAccentText)
                                    .accessibilityHidden(true)
                            }
                        }
                        .font(.system(size: PigType.body))
                        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("guide.category.\(chip.id)")
                    .accessibilityLabel(chip.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .accessibilityIdentifier("guide.category.picker")
    }
}
#endif
