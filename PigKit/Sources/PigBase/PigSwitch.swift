import SwiftUI

// #405 (finding item 23, Mark's design, 19 Dec 2026): one app-drawn switch and one two-way choice across the app.
// Before 1.19.0 the TV drew its own switch (grey `pigBorder` off, no edge), the iPad used the system Toggle (green in
// Recording rules), Labs showed "On"/"Off" words and Upcoming's Following / All events was a faint capsule on
// `pigRaised` that was illegible on the iPad.

/// The switch's sizes and looks per platform. Pure, so the tests read them on each platform.
nonisolated package enum PigSwitchMetrics {
    package struct Size: Equatable, Sendable {
        package let trackWidth: CGFloat
        package let trackHeight: CGFloat
        package let knob: CGFloat
        /// Between the knob and the track's edge, on every side.
        package let inset: CGFloat
    }

    /// Apple TV: a 64 x 36 track, a 28 pt knob 4 pt in.
    package static let tv = Size(trackWidth: 64, trackHeight: 36, knob: 28, inset: 4)
    /// iPad (and touch): a 52 x 30 track, a 24 pt knob 3 pt in. The row around it is at least 44 pt high.
    package static let pad = Size(trackWidth: 52, trackHeight: 30, knob: 24, inset: 3)

    #if os(tvOS)
    package static let current = tv
    #else
    package static let current = pad
    #endif

    /// The off track's edge, drawn inside the track.
    package static let offEdgeWidth: CGFloat = 2
    /// A switch that can't be changed: the whole glyph at 38 % (its knob keeps its side).
    package static let disabledOpacity: Double = 0.38
    /// The knob's shadow: 0 x, 1 y, radius 3, black at 35 %.
    package static let knobShadowX: CGFloat = 0
    package static let knobShadowY: CGFloat = 1
    package static let knobShadowRadius: CGFloat = 3
    package static let knobShadowOpacity: Double = 0.35

    /// The colour roles, by name (the view maps them to the catalogue's colours).
    package enum Role: String, Equatable, Sendable {
        /// `pigAccent`, the rose (#EF7AAE on dark).
        case accent = "pigAccent"
        /// `pigSwitchOffFill` (#3D3546 on dark).
        case offFill = "pigSwitchOffFill"
        /// `pigSwitchOffEdge` (#958C9E on dark).
        case offEdge = "pigSwitchOffEdge"
        /// `pigOnStatus`, white.
        case knob = "pigOnStatus"
    }

    package static func trackRole(on: Bool) -> Role { on ? .accent : .offFill }
    /// The edge: off only; on has none.
    package static func edgeRole(on: Bool) -> Role? { on ? nil : .offEdge }
    package static func edgeWidth(on: Bool) -> CGFloat { on ? 0 : offEdgeWidth }
    package static func opacity(enabled: Bool) -> Double { enabled ? 1 : disabledOpacity }

    /// The knob's leading edge from the track's leading edge: off on the left, on on the right.
    package static func knobX(on: Bool, size: Size = current) -> CGFloat {
        on ? size.trackWidth - size.inset - size.knob : size.inset
    }

    /// What VoiceOver (and the UI tests) read as the switch's value.
    package static func value(on: Bool) -> String { on ? "On" : "Off" }
}

/// #405: the switch, drawn by the app on every platform: the track (rose when on; the off fill with its edge inside when
/// off) and the white knob (left off, right on). It is never a focus stop and never changes on focus: on the TV its row
/// or tile takes the focus (`PigSurfaceButtonStyle`) and Select flips it; on the iPad the row or tile is tapped. A
/// disabled row's switch is drawn at 38 %. The knob slides and the track cross-fades (`pigAnimation`), with no motion
/// under Reduce Motion. Hidden from VoiceOver: its row reads as the switch (`pigSwitchAccessibility`).
package struct PigSwitch: View {
    package let on: Bool
    @Environment(\.isEnabled) private var enabled

    package var body: some View {
        let size = PigSwitchMetrics.current
        ZStack(alignment: .leading) {
            Capsule().fill(Color.pigSwitchOffFill)
                .overlay {
                    Capsule().strokeBorder(Color.pigSwitchOffEdge, lineWidth: PigSwitchMetrics.offEdgeWidth)
                }
                .opacity(on ? 0 : 1)
            Capsule().fill(Color.pigAccent)
                .opacity(on ? 1 : 0)
            Circle().fill(Color.pigOnStatus)
                .frame(width: size.knob, height: size.knob)
                .shadow(color: Color.pigShadow.opacity(PigSwitchMetrics.knobShadowOpacity),
                        radius: PigSwitchMetrics.knobShadowRadius,
                        x: PigSwitchMetrics.knobShadowX, y: PigSwitchMetrics.knobShadowY)
                .offset(x: PigSwitchMetrics.knobX(on: on, size: size))
        }
        .frame(width: size.trackWidth, height: size.trackHeight)
        .opacity(PigSwitchMetrics.opacity(enabled: enabled))
        .pigAnimation(value: on, moves: true)
        .accessibilityHidden(true)
    }

    package init(on: Bool) {
        self.on = on
    }
}

extension View {
    /// A row or tile that is a switch, as VoiceOver and the UI tests read it: one element with its label, its value
    /// ("On"/"Off", `PigSwitchMetrics.value`), the toggle trait and an optional hint.
    package func pigSwitchAccessibility(_ label: String, on: Bool, hint: String? = nil) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(PigSwitchMetrics.value(on: on))
            .accessibilityHint(hint ?? "")
            .accessibilityAddTraits(.isToggle)
    }
}

#if os(iOS)
/// #405 (iPad): a whole row that flips its switch: the label, then the switch at the trailing edge; at least 44 pt high
/// and all of it the target. No focus. The caller adds `pigSwitchAccessibility` and its identifier.
package struct PigTouchSwitchRow<Label: View>: View {
    package let on: Bool
    package let action: () -> Void
    @ViewBuilder package let label: () -> Label

    package var body: some View {
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                label().frame(maxWidth: .infinity, alignment: .leading)
                PigSwitch(on: on)
            }
            // The text colour, never a list's tint on a button.
            .foregroundStyle(Color.pigText)
            .frame(minHeight: PigTouch.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigPressStyle())
    }

    package init(on: Bool, action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.on = on
        self.action = action
        self.label = label
    }
}
#endif
