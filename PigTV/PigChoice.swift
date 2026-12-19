import SwiftUI

// #405 (finding item 23, Mark's design, 19 Dec 2026): the two-way choice (Upcoming's Following / All events). Before
// 1.19.0 it was a faint capsule on `pigRaised` with the chosen half in `pigFillSecondary`, illegible on the iPad.

/// #405: the two-way choice's sizes. Pure.
nonisolated enum PigChoiceMetrics {
    #if os(tvOS)
    /// The halves' words: 24 pt on the TV, 19 pt on the iPad.
    static let text: CGFloat = 24
    static let halfHorizontal: CGFloat = 24
    static let halfVertical: CGFloat = 12
    #else
    static let text: CGFloat = 19
    static let halfHorizontal: CGFloat = 19
    static let halfVertical: CGFloat = 10
    #endif
    /// Between the track's edge and the halves.
    static let trackInset: CGFloat = 4
    /// Between the two halves.
    static let gap: CGFloat = 6
    /// The track's edge (white 16 % on dark).
    static let edgeWidth: CGFloat = 1
    /// A choice that can't be changed: at 38 %, as the switch.
    static let disabledOpacity: Double = PigSwitchMetrics.disabledOpacity
}

/// #405: how a half of the two-way choice looks. The chosen half is solid (`pigChoiceChosen`, #F5F1F4 on dark) with dark
/// semibold words; the other has no fill and light regular words; never rose. On the TV a focused half that is not
/// chosen takes white 16 % and white words; the chosen half stays as it is while focus is on the other. Pure.
nonisolated enum PigChoiceLook {
    enum Fill: String, Equatable, Sendable {
        case chosen = "pigChoiceChosen"
        case focus = "pigChoiceLine"
        case none = "clear"
    }

    enum Ink: String, Equatable, Sendable {
        case chosen = "pigChoiceChosenText"
        case focus = "pigChoiceFocusText"
        case rest = "pigChoiceText"
    }

    static func fill(chosen: Bool, focused: Bool) -> Fill { chosen ? .chosen : focused ? .focus : .none }
    static func ink(chosen: Bool, focused: Bool) -> Ink { chosen ? .chosen : focused ? .focus : .rest }
    static func semibold(chosen: Bool) -> Bool { chosen }
    static func opacity(enabled: Bool) -> Double { enabled ? 1 : PigChoiceMetrics.disabledOpacity }
}

extension PigChoiceLook.Fill {
    var color: Color {
        switch self {
        case .chosen: Color.pigChoiceChosen
        case .focus: Color.pigChoiceLine
        case .none: Color.clear
        }
    }
}

extension PigChoiceLook.Ink {
    var color: Color {
        switch self {
        case .chosen: Color.pigChoiceChosenText
        case .focus: Color.pigChoiceFocusText
        case .rest: Color.pigChoiceText
        }
    }
}

/// #405: one option of a `PigTwoWayChoice`.
nonisolated struct PigChoiceOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    let value: Value
    let title: String
    let identifier: String
    var id: Value { value }
}

/// #405: two options in one track (white 8 % with a 1 pt white 16 % edge on dark), the chosen one solid. On the TV each
/// half is a focus stop and Select chooses it; on the iPad a tap does.
struct PigTwoWayChoice<Value: Hashable & Sendable>: View {
    let options: [PigChoiceOption<Value>]
    @Binding var selection: Value

    var body: some View {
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
}

/// #405: a half of the two-way choice. TV: the shared focus treatment (the ring outside and a 1.03 lift, `.choice`); the
/// focus fill is the choice's own (white 16 % on a half that is not chosen; the chosen half keeps its solid fill).
struct PigChoiceHalfStyle: ButtonStyle {
    let chosen: Bool
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        #if os(tvOS)
        configuration.label
            .font(.system(size: PigChoiceMetrics.text, weight: PigChoiceLook.semibold(chosen: chosen) ? .semibold : .regular))
            .foregroundStyle(PigChoiceLook.ink(chosen: chosen, focused: focused).color)
            .padding(.horizontal, PigChoiceMetrics.halfHorizontal)
            .padding(.vertical, PigChoiceMetrics.halfVertical)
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
            .padding(.vertical, PigChoiceMetrics.halfVertical)
            .background(PigChoiceLook.fill(chosen: chosen, focused: false).color, in: Capsule())
            .contentShape(Capsule())
            .opacity(PigChoiceLook.opacity(enabled: enabled) * PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}
