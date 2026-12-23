import SwiftUI
import PigBase
import PigState
import PlayerCore

// MARK: Pieces

package enum RecordedText {
    #if os(tvOS)
    package static let heading = PigType.sectionTitle
    package static let title = PigType.cardTitle
    package static let meta = PigType.body
    package static let row = PigType.cardTitle
    #else
    package static let heading = PigPadType.heading
    package static let title = PigPadType.cardTitle
    package static let meta = PigPadType.label
    package static let row = PigPadType.rowTitle
    #endif
}

package enum RecordedHeaderMetrics {
    #if os(tvOS)
    package static let badge: CGFloat = 56
    package static let padding: CGFloat = 24
    package static let cardWidth: CGFloat = 720
    package static let cardPadding: CGFloat = 40
    #else
    package static let badge: CGFloat = 32
    package static let padding: CGFloat = 14
    package static let cardWidth: CGFloat = 420
    package static let cardPadding: CGFloat = 20
    #endif
}

/// A pop-up's row (Mocks 14, 17): words at the left, a value at the right, a full-width target.
package struct RecordedRowStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    @Environment(\.pigPopUpInSheet) private var inSheet

    package func makeBody(configuration: Configuration) -> some View {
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
            .frame(maxWidth: .infinity, minHeight: inSheet ? PigSheetRowMetrics.height : 44, alignment: .leading)
            .background(Color.pigFillSecondary, in: shape)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }

    package init() {}
}
