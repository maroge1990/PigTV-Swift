import SwiftUI

// MARK: Pieces

enum RecordedText {
    #if os(tvOS)
    static let heading = PigType.sectionTitle
    static let title = PigType.cardTitle
    static let meta = PigType.body
    static let row = PigType.cardTitle
    #else
    static let heading = PigPadType.heading
    static let title = PigPadType.cardTitle
    static let meta = PigPadType.label
    static let row = PigPadType.rowTitle
    #endif
}

enum RecordedHeaderMetrics {
    #if os(tvOS)
    static let badge: CGFloat = 56
    static let padding: CGFloat = 24
    static let cardWidth: CGFloat = 720
    static let cardPadding: CGFloat = 40
    #else
    static let badge: CGFloat = 32
    static let padding: CGFloat = 14
    static let cardWidth: CGFloat = 420
    static let cardPadding: CGFloat = 20
    #endif
}

/// A pop-up's row (Mocks 14, 17): words at the left, a value at the right, a full-width target.
struct RecordedRowStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous)
        #if os(tvOS)
        configuration.label
            .font(.system(size: RecordedText.row, weight: .semibold))
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pigTarget()
            .background(focused ? PigFocus.fill : Color.pigFillSecondary, in: shape)
            .pigFocus(focused, in: shape, lift: .control)
        #else
        configuration.label
            .font(.system(size: RecordedText.row, weight: .semibold))
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Color.pigFillSecondary, in: shape)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}
