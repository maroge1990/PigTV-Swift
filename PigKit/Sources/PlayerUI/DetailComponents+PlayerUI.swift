import SwiftUI
import PigBase

/// C-A, build 29: a channel number as small, muted text placed after the
/// channel's name, never over artwork (Mark: numbers are secondary to him).
/// `Text(verbatim:)` so it is never locale-grouped.
package struct ChannelNumberText: View {
    package let number: String
    package let font: Font
    /// Over the player's always-dark chrome use a fixed white; elsewhere the
    /// hierarchy's tertiary style.
    package var onDark = false
    package var body: some View {
        Text(verbatim: number).font(font).pigFigures()
            .foregroundStyle(onDark ? AnyShapeStyle(Color.pigMediaText.opacity(0.5)) : AnyShapeStyle(.tertiary))
    }

    package init(number: String, font: Font, onDark: Bool = false) {
        self.number = number
        self.font = font
        self.onDark = onDark
    }
}

/// The pink progress bar (Home cards, detail heroes).
package struct PigProgressBar: View {
    package let fraction: Double
    package var height: CGFloat = 4
    package var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pigBorder)
                // Nothing watched draws nothing (it drew a rose dot).
                if fraction > 0 {
                    Capsule().fill(Color.pigAccent)
                        .frame(width: max(height, geometry.size.width * min(1, fraction)))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    package init(fraction: Double, height: CGFloat = 4) {
        self.fraction = fraction
        self.height = height
    }
}
