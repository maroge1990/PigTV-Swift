import SwiftUI

// #405 (finding item 23, Mark's design, 19 Dec 2026): the two-way choice (Upcoming's Following / All events). Before
// 1.19.0 it was a faint capsule on `pigRaised` with the chosen half in `pigFillSecondary`, illegible on the iPad.

/// #405: the two-way choice's sizes. Pure.
nonisolated package enum PigChoiceMetrics {
    // #451 (1.20.1, Board G3): the choice and the Coming up filter pills are one height and one type size
    // (`SportUpcomingMetrics` takes these). iPad: 40 high, 17 pt words, 16 pt sides. Apple TV: 24 pt words, 23 pt sides,
    // and a half keeps the 56 pt focus minimum (Brand §15), so the track and the pills are 64 high (Mark's call over
    // G3's 56). Before, the choice was 19 pt / about 51 high on the iPad beside 14 pt / 32 high pills.
    #if os(tvOS)
    /// The halves' words: 24 pt on the TV, 17 pt on the iPad.
    package static let text: CGFloat = 24
    package static let halfHorizontal: CGFloat = 23
    /// The control's height: the track's outer edge (a 56 pt half, `PigFocus.minTarget`, and the inset; PigChoiceTests).
    package static let height: CGFloat = 64
    #else
    package static let text: CGFloat = 17
    package static let halfHorizontal: CGFloat = 16
    package static let height: CGFloat = 40
    #endif
    /// A half: the track less its inset above and below (8 less high).
    package static var halfHeight: CGFloat { height - 2 * trackInset }
    /// Between the track's edge and the halves.
    package static let trackInset: CGFloat = 4
    /// Between the two halves.
    package static let gap: CGFloat = 6
    /// The track's edge (white 16 % on dark).
    package static let edgeWidth: CGFloat = 1
    /// A choice that can't be changed: at 38 %, as the switch.
    package static let disabledOpacity: Double = PigSwitchMetrics.disabledOpacity
}

/// #405: how a half of the two-way choice looks. The chosen half is solid (`pigChoiceChosen`, #F5F1F4 on dark) with dark
/// semibold words; the other has no fill and light regular words; never rose. On the TV a focused half that is not
/// chosen takes white 16 % and white words; the chosen half stays as it is while focus is on the other. Pure.
nonisolated package enum PigChoiceLook {
    package enum Fill: String, Equatable, Sendable {
        case chosen = "pigChoiceChosen"
        case focus = "pigChoiceLine"
        case none = "clear"
    }

    package enum Ink: String, Equatable, Sendable {
        case chosen = "pigChoiceChosenText"
        case focus = "pigChoiceFocusText"
        case rest = "pigChoiceText"
    }

    package static func fill(chosen: Bool, focused: Bool) -> Fill { chosen ? .chosen : focused ? .focus : .none }
    package static func ink(chosen: Bool, focused: Bool) -> Ink { chosen ? .chosen : focused ? .focus : .rest }
    package static func semibold(chosen: Bool) -> Bool { chosen }
    package static func opacity(enabled: Bool) -> Double { enabled ? 1 : PigChoiceMetrics.disabledOpacity }
}

extension PigChoiceLook.Fill {
    package var color: Color {
        switch self {
        case .chosen: Color.pigChoiceChosen
        case .focus: Color.pigChoiceLine
        case .none: Color.clear
        }
    }
}

extension PigChoiceLook.Ink {
    package var color: Color {
        switch self {
        case .chosen: Color.pigChoiceChosenText
        case .focus: Color.pigChoiceFocusText
        case .rest: Color.pigChoiceText
        }
    }
}

/// #405: one option of a `PigTwoWayChoice`.
nonisolated package struct PigChoiceOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    package let value: Value
    package let title: String
    package let identifier: String
    package var id: Value { value }

    package init(value: Value, title: String, identifier: String) {
        self.value = value
        self.title = title
        self.identifier = identifier
    }
}

/// #405: two options in one track (white 8 % with a 1 pt white 16 % edge on dark), the chosen one solid. On the TV each
/// half is a focus stop and Select chooses it; on the iPad a tap does.
package struct PigTwoWayChoice<Value: Hashable & Sendable>: View {
    package let options: [PigChoiceOption<Value>]
    @Binding package var selection: Value

    package var body: some View {
        HStack(spacing: PigChoiceMetrics.gap) {
            ForEach(options) { option in
                let chosen = selection == option.value
                Button { selection = option.value } label: {
                    Text(option.title).lineLimit(1).fixedSize()
                }
                .buttonStyle(PigChoiceHalfStyle(chosen: chosen))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier(option.identifier)
            }
        }
        .padding(PigChoiceMetrics.trackInset)
        .background {
            Capsule().fill(Color.pigChoiceTrack)
                .overlay { Capsule().strokeBorder(Color.pigChoiceLine, lineWidth: PigChoiceMetrics.edgeWidth) }
        }
        .pigAnimation(value: selection)
    }

    package init(options: [PigChoiceOption<Value>], selection: Binding<Value>) {
        self.options = options
        _selection = selection
    }
}

/// #451 (1.20.1): an invisible touch area at least `minHeight` high, grown above and below the drawn control (never
/// sideways), so a control drawn under the 44 pt touch minimum (G3: the choice's 32 pt halves, the 40 pt filter pills)
/// is still easy to tap. Layout is unchanged: only the hit shape is larger. Pure.
nonisolated package struct PigVerticalHitArea: Shape {
    package let minHeight: CGFloat

    package func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: 0, dy: -max(0, (minHeight - rect.height) / 2)))
    }

    package init(minHeight: CGFloat) {
        self.minHeight = minHeight
    }
}

/// #405: a half of the two-way choice. TV: the shared focus treatment (the ring outside and a 1.03 lift, `.choice`); the
/// focus fill is the choice's own (white 16 % on a half that is not chosen; the chosen half keeps its solid fill).
package struct PigChoiceHalfStyle: ButtonStyle {
    package let chosen: Bool
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled

    package func makeBody(configuration: Configuration) -> some View {
        #if os(tvOS)
        configuration.label
            .font(.system(size: PigChoiceMetrics.text, weight: PigChoiceLook.semibold(chosen: chosen) ? .semibold : .regular))
            .foregroundStyle(PigChoiceLook.ink(chosen: chosen, focused: focused).color)
            .padding(.horizontal, PigChoiceMetrics.halfHorizontal)
            .frame(height: PigChoiceMetrics.halfHeight)
            .pigTarget()
            .background(PigChoiceLook.fill(chosen: chosen, focused: focused).color, in: Capsule())
            .contentShape(Capsule())
            .pigFocus(focused, in: Capsule(), lift: .choice)
            .opacity(PigChoiceLook.opacity(enabled: enabled))
        #else
        configuration.label
            .font(.system(size: PigChoiceMetrics.text, weight: PigChoiceLook.semibold(chosen: chosen) ? .semibold : .regular))
            .foregroundStyle(PigChoiceLook.ink(chosen: chosen, focused: false).color)
            .padding(.horizontal, PigChoiceMetrics.halfHorizontal)
            .frame(height: PigChoiceMetrics.halfHeight)
            .background(PigChoiceLook.fill(chosen: chosen, focused: false).color, in: Capsule())
            // #451 (1.20.1): a 32 pt half answers a touch over 44 pt (above and below only: its neighbour is 6 pt away).
            .contentShape(PigVerticalHitArea(minHeight: PigTouch.minTarget))
            .opacity(PigChoiceLook.opacity(enabled: enabled) * PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}
