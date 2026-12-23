import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// 1.4.0 (T3 option A): a game's competition badge (short words in the colour of its sport's button), drawn by the TV
// player's live games and the tuning card, and the focus style every Sport game tile shares.

/// D13 (build 2, M3 option A): a game tile's focus: the shared lift (`PigFocusLift.tile`: scale 1.08, the soft
/// shadow) and the ring round the whole tile; the tile draws its own surface and focus fill. Touch: the press dim.
/// 1.4.0 (D1): the Sport home row's tile opens in place under the same lift (capped to 10 pt an edge at 580 wide).
/// 1.19.0 (#429): a full list's rows hand in `press`, where a press's start and end are noted, so a hold never also
/// fires the row's action (`SportListPress.take`; one press at a time, so one state serves the whole list).
package struct SportGameTileStyle: ButtonStyle {
    package var press: Binding<SportListPress>? = nil
    @Environment(\.isFocused) private var focused

    package init(press: Binding<SportListPress>? = nil) {
        self.press = press
    }

    package func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .pigFocus(focused, in: shape, lift: .tile)
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
            // #521: the hold menu takes the remote's press and the row never hears its end, so the next press ended "that hold" and did
            // nothing. The focus comes back from the menu, or from a pop-up its action opened: what was pressed before is over.
            .onChange(of: focused) { _, focused in if focused { press?.wrappedValue = SportListPress() } }
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
        #endif
    }

    private func note(_ pressed: Bool) {
        guard let press else { return }
        press.wrappedValue.note(pressed: pressed, at: Date())
    }
}
