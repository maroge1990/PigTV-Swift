import SwiftUI
import GuideCore
import PigBase
import SportCore

#if os(iOS)
/// The Category button of the iPhone's Guide: the chosen category, over the list upright and at the band's start sideways.
struct GuidePhoneCategoryButton: View {
    let title: String
    let size: CGFloat
    let height: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: PigSpacing.s) {
                Text(title).font(.system(size: size, weight: .bold)).lineLimit(1)
                Spacer(minLength: PigSpacing.s)
                Image(systemName: "chevron.down").font(.system(size: size - GuidePhoneRowMetrics.chevronLess, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            }
            .foregroundStyle(Color.pigText)
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .pigPressable()
        .accessibilityLabel(title)
        .accessibilityHint(GuidePhoneWords.category)
        .accessibilityIdentifier("guide.category")
    }
}

/// The sideways iPhone's band (spec, section 4): the Category button, then the iPad's four day buttons. The lit one follows
/// what the grid shows.
struct GuidePhoneBand: View {
    let layout: GuidePhoneLayout
    let category: String
    let chips: [GuideDayChip]
    let lit: GuideDayChip?
    let openCategories: () -> Void
    let choose: (GuideDayChip) -> Void

    var body: some View {
        HStack(spacing: GuidePhoneLayout.bandGap) {
            GuidePhoneCategoryButton(title: category, size: GuidePhoneLayout.buttonSize, height: GuidePhoneLayout.bandHeight,
                                     open: openCategories)
                .frame(width: layout.categoryWidth)
            HStack(spacing: 0) {
                ForEach(chips) { chip in day(chip) }
            }
            .padding(Self.inset)
            .frame(width: layout.daysWidth, height: GuidePhoneLayout.bandHeight)
            .background(Color.pigFillSecondary, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
    }

    private static let inset: CGFloat = 4

    private func day(_ chip: GuideDayChip) -> some View {
        let isLit = chip.id == lit?.id
        return Button { choose(chip) } label: {
            Text(chip.title).font(.system(size: GuidePhoneLayout.buttonSize, weight: isLit ? .bold : .semibold))
                .foregroundStyle(isLit ? Color.pigText : Color.pigSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, PigSpacing.xs)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(isLit ? Color.pigSelection : .clear,
                            in: RoundedRectangle(cornerRadius: PigRadius.card - Self.inset, style: .continuous))
                // To the band's own edges: a full touch target.
                .contentShape(Rectangle().inset(by: -Self.inset))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chip.title)
        .accessibilityValue(chip.detail)
        .accessibilityAddTraits(isLit ? .isSelected : [])
        .accessibilityIdentifier("guide.day.\(chip.title)")
    }
}
#endif
