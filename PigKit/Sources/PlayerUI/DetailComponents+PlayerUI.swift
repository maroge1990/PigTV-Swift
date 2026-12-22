import SwiftUI

/// C-A, build 29: a channel number as small, muted text placed after the
/// channel's name, never over artwork (Mark: numbers are secondary to him).
/// `Text(verbatim:)` so it is never locale-grouped.
struct ChannelNumberText: View {
    let number: String
    let font: Font
    /// Over the player's always-dark chrome use a fixed white; elsewhere the
    /// hierarchy's tertiary style.
    var onDark = false
    var body: some View {
        Text(verbatim: number).font(font).pigFigures()
            .foregroundStyle(onDark ? AnyShapeStyle(Color.pigMediaText.opacity(0.5)) : AnyShapeStyle(.tertiary))
    }
}

/// The pink progress bar (Home cards, detail heroes).
struct PigProgressBar: View {
    let fraction: Double
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pigBorder)
                Capsule().fill(Color.pigAccent)
                    .frame(width: max(height, geometry.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
