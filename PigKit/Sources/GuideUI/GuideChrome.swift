import SwiftUI
import PigBase
import PigState
import SportCore

/// The chips the data has. Pure; tested (GuideChromeTests).
/// D-44: an iPhone (compact width) lists what is on now when upright and
/// becomes the grid when turned sideways (compact height), every model alike;
/// the iPad and the Apple TV always show the grid.
nonisolated enum GuideLayout {
    static func usesOnNowList(compactWidth: Bool, compactHeight: Bool) -> Bool {
        compactWidth && !compactHeight
    }
}

/// The slim strip above the grid: title (with the rose recording mark and a word when it records), times, channel, status and a
/// short description on one line, then Details.
struct GuideFocusStrip<Trailing: View>: View {
    let text: GuideStripText
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Self.spacing) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.s) {
                    if let mark = text.mark {
                        PigRecordingMark(state: mark, size: Self.dot).accessibilityHidden(true)
                    }
                    Text(text.title).font(Self.titleFont).lineLimit(1).truncationMode(.tail)
                }
                if text.times != nil || !text.detail.isEmpty {
                    detailLine.font(Self.detailFont).foregroundStyle(Color.pigSecondary).lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.title)
            .accessibilityValue([text.times, text.detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityIdentifier("guide.strip")
            trailing
        }
        .padding(.horizontal, Self.padding)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    private var detailLine: Text {
        guard let times = text.times else { return Text(text.detail) }
        return Text(times).pigFigures() + Text(" · \(text.detail)")
    }

    #if os(tvOS)
    static var height: CGFloat { 110 }
    static var padding: CGFloat { 28 }
    static var spacing: CGFloat { PigSpacing.l }
    static var dot: CGFloat { 12 }
    static var titleFont: Font { .system(size: PigType.sectionTitle, weight: .heavy) }
    static var detailFont: Font { .system(size: PigType.secondary) }
    #else
    static var height: CGFloat { 64 }
    static var padding: CGFloat { 16 }
    static var spacing: CGFloat { PigSpacing.m }
    static var dot: CGFloat { 9 }
    static var titleFont: Font { .headline.weight(.heavy) }
    static var detailFont: Font { .caption }
    #endif
}

/// A tool beside the chips (Now, Earlier, Later, Search): the chip look without a selection.
struct GuideToolLabel: View {
    let title: String
    let systemImage: String
    var trailingIcon = false
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            if !trailingIcon { Image(systemName: systemImage).accessibilityHidden(true) }
            Text(title).fixedSize()
            if trailingIcon { Image(systemName: systemImage).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
