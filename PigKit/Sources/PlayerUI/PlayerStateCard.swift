import SwiftUI
import PigBase
import PlayerCore

/// Look review (22 Dec 2026): what a player says when there is no picture (an error, another device watching, a recording
/// in the way, where to carry on), in the tuning card's look: its plate, width and padding, a title, one paragraph and the
/// buttons stacked at one width. Before, plain text on black. On Apple TV there is no Close player (N5: Menu closes the
/// player, `close`); with no button at all the card itself holds the focus, as the tuning card does.
package struct PlayerStateCard<Actions: View>: View {
    package let title: String
    package var message: String? = nil
    /// Whether `actions` draws a button on Apple TV (false: the card takes the focus).
    package var hasActions = true
    /// Menu on Apple TV, Close player on touch.
    package let close: () -> Void
    @ViewBuilder package let actions: () -> Actions
    #if os(tvOS)
    @FocusState private var held: Bool
    #endif

    package init(title: String, message: String? = nil, hasActions: Bool = true, close: @escaping () -> Void,
                 @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.message = message
        self.hasActions = hasActions
        self.close = close
        self.actions = actions
    }

    package var body: some View {
        VStack(spacing: PlayerMetrics.tuningPadding * 0.5) {
            Text(title).font(.system(size: PlayerStateCardMetrics.title, weight: .bold)).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message).font(.system(size: PlayerStateCardMetrics.text)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: PigSpacing.m) {
                actions()
                if TuningCardContent.showsClose {
                    Button(action: close) { PigOneWidthLabel(PageWords.closePlayer) }.pigSecondaryButton()
                }
            }
            #if os(iOS)
            .controlSize(.large)
            #endif
        }
        .foregroundStyle(Color.pigMediaText)
        .padding(PlayerMetrics.tuningPadding)
        .frame(maxWidth: PlayerMetrics.tuningWidth)
        .background(Color.pigMediaPanel, in: RoundedRectangle(cornerRadius: PigRadius.hero))
        .background(Color.pigMediaText.opacity(0.08), in: RoundedRectangle(cornerRadius: PigRadius.hero))
        .padding(PigSpacing.l)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.state")
        #if os(tvOS)
        .focusSection()
        .modifier(PlayerStateCardFocus(holds: !hasActions, held: $held))
        .onExitCommand(perform: close)
        #endif
    }
}

#if os(tvOS)
private struct PlayerStateCardFocus: ViewModifier {
    let holds: Bool
    let held: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        if holds { content.focusable().focused(held).onAppear { held.wrappedValue = true } } else { content }
    }
}
#endif

nonisolated enum PlayerStateCardMetrics {
    #if os(tvOS)
    static let title: CGFloat = PigType.sectionTitle
    static let text: CGFloat = PigType.body
    #else
    static let title: CGFloat = 22
    static let text: CGFloat = 15
    #endif
}
