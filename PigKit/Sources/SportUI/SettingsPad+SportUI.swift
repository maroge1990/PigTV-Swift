import SwiftUI
import PigBase
import PigState

/// R9: a step one or more levels down from a Settings page on the iPad, drawn in place of the right side.
nonisolated package enum SettingsPadStep: Hashable, Sendable {
    /// A followed sport's page (its leagues and its teams or people).
    case sport(String)
    case addSport
    /// A sport's "Follow a team…" search.
    case follow(String)

    /// The step's name: its heading, and the back link's words on the step above it.
    package var title: String {
        switch self {
        case .sport(let sport): sport
        case .addSport: "Add a sport"
        case .follow(let sport): sport
        }
    }
}

/// #434 (1.19.0): a Settings › Sport pop-up on the iPad (Choose competitions, Add favourite, the team). The Apple TV frames
/// its card's content at 960 (`settingsPopUpCard`); the iPad's did nothing, so the competitions' full-width switch rows
/// were not bound to the `PadCard`'s inner width and sat outside its edge. The content is bound to the card's width less
/// its padding, and the switch rows are inset inside that. Pure.
nonisolated enum SettingsPadPopUp {
    static let card = PadCardWidth.medium
    /// How far a switch row sits inside the content's edges.
    static let rowInset: Double = 4

    /// The content's width: the card on a screen `screen` wide (`PadCardWidth.fitted`), less its padding each side.
    static func contentWidth(screen: Double) -> Double {
        max(0, card.fitted(screen: screen) - 2 * Double(PadCardMetrics.padding))
    }

    /// The widest the content gets (the card at its full width): what the view binds it to.
    static var maxContentWidth: Double { max(0, card.points - 2 * Double(PadCardMetrics.padding)) }

    /// A switch row's width: the content's, less its inset each side.
    static func rowWidth(screen: Double) -> Double { max(0, contentWidth(screen: screen) - 2 * rowInset) }
}
#if os(iOS)
/// R9: the iPad's step actions, given to the pages beside the menu (nil on the iPhone: its pages push and pop).
package struct SettingsStepActions {
    package let open: @MainActor (SettingsPadStep) -> Void
    /// Closes the step these actions were given to (Codex r1: only that step, only while it is shown, once; on a page,
    /// nothing).
    package let close: @MainActor () -> Void

    package init(open: @escaping @MainActor (SettingsPadStep) -> Void, close: @escaping @MainActor () -> Void) {
        self.open = open
        self.close = close
    }
}

private struct SettingsStepActionsKey: EnvironmentKey {
    static let defaultValue: SettingsStepActions? = nil
}

extension EnvironmentValues {
    /// R9: set beside the iPad's Settings menu; a page's deeper rows open steps in place, and a step's finish goes back.
    package var settingsSteps: SettingsStepActions? {
        get { self[SettingsStepActionsKey.self] }
        set { self[SettingsStepActionsKey.self] = newValue }
    }
}

/// R9: a button's words, with its icon only off the iPad (no icons on the iPad's buttons).
struct SettingsPlainLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        if PadIdiom.isPad { Text(title) } else { Label(title, systemImage: systemImage) }
    }
}

extension View {
    /// R9: on the iPad, a Settings button of a group, text only and `width` wide; elsewhere as it was.
    @ViewBuilder
    func settingsPadButton(width: CGFloat? = SettingsPadButtons.pair) -> some View {
        if PadIdiom.isPad { buttonStyle(SettingsPadButtonStyle(width: width)) } else { self }
    }
}

/// R9: one width for the buttons of a group (text only, never an icon) on the iPad's Settings pages.
nonisolated package enum SettingsPadButtons {
    /// A row's own action (Remove, Unfollow).
    package static let rowAction: CGFloat = 104
    /// A pair of actions (Stay signed in / Sign out, Add / No thanks).
    package static let pair: CGFloat = 180
    /// The same pair in an iPhone's row.
    package static let phonePair: CGFloat = 144
}

/// R9: a text-only button of the iPad's Settings pages: the text colour on the neutral fill, `width` wide (nil: its words'
/// width, for a button alone in its row).
/// Two buttons side by side, one above the other where they don't fit (a half-width card).
package struct SettingsPadPair<Content: View>: View {
    @ViewBuilder package let content: Content

    package var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PigSpacing.s) { content }
            VStack(alignment: .leading, spacing: PigSpacing.s) { content }
        }
    }

    package init(@ViewBuilder content: () -> Content) { self.content = content() }
}

package struct SettingsPadButtonStyle: ButtonStyle {
    package var width: CGFloat? = SettingsPadButtons.pair
    package var primary = false
    @Environment(\.isEnabled) private var enabled

    package func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(primary ? Color.pigOnAccent : Color.pigText)
            .padding(.horizontal, width == nil ? PigSpacing.l : 0)
            .frame(width: width, height: CGFloat(PadMetrics.pill))
            .background(primary ? Color.pigAccent : PigSecondaryButtonStyle.restFill, in: Capsule())
            .frame(minHeight: CGFloat(PadMetrics.minTarget))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
    }

    package init(width: CGFloat? = SettingsPadButtons.pair, primary: Bool = false) {
        self.width = width
        self.primary = primary
    }
}
#endif
