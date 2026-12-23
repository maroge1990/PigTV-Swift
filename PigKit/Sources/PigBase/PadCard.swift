import SwiftUI

// 1.8.0 (iPad parity, SPEC-1.8.0 A2): what opened a new page opens a centred card over the dimmed page. Three widths
// (`PadCardWidth`), the card hugs its content, never taller than the screen less its margins (its content splits into
// columns before it would scroll), a tap outside closes it. Cards never stack (a second one replaces the first).
// 1.11.1 (items 13-14): present it with `pigPopUp` (the iPad's pop-up host, `PigPopUpHost`): the host draws the one
// backdrop over the blurred page and the card fades and grows in (`pigPopUpCard`: from 97 % for the wide card, 94 % for
// the others); the card sets no background of its own. On the iPhone it is a sheet instead (`PigPopUpSheet`).

package struct PadCard<Content: View>: View {
    package let width: PadCardWidth
    /// false: the content draws its own card (the channel card shared with the Apple TV); only the centring, the dimmed
    /// page and the tap outside are this view's.
    package var chrome = true
    /// The card hugs its content's height; false: it takes the room it is given (a list that splits into columns, a page
    /// with its own scroll).
    package var hug = true
    /// #454 (1.20.1): the tallest the content may be, when it sets its own (the All live games pop-up: the screen less
    /// 24 pt a side); nil: `PadCardMetrics.maxHeight`.
    package var maxHeight: Double? = nil
    package let close: () -> Void
    @ViewBuilder package let content: () -> Content

    package var body: some View {
        #if os(iOS)
        // The iPhone's sheet, up from the bottom edge.
        if PigPopUpShape.device == .sheet {
            PigPopUpSheet(fit: hug ? (maxHeight == nil ? .scrolls : .ownScroll) : .tall, close: close) {
                if chrome { content().padding(PigSheetMetrics.padding) } else { content() }
            }
        } else {
            card
        }
        #else
        card
        #endif
    }

    private var card: some View {
        GeometryReader { proxy in
            let screen = proxy.size
            let room = maxHeight ?? PadCardMetrics.maxHeight(screen: screen.height)
            ZStack {
                // A tap on the dimmed page closes the card. 1.11.1 (Codex round 1): hidden from VoiceOver, so its focus
                // lands on the card's heading, not on a "Close" ahead of it; VoiceOver closes the card with its escape
                // gesture (the card's, and the pop-up host's).
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                Group {
                    if chrome {
                        content()
                            .padding(PadCardMetrics.padding)
                            .frame(width: width.fitted(screen: screen.width))
                            .frame(maxHeight: room)
                            .fixedSize(horizontal: false, vertical: hug)
                            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                    } else {
                        content().frame(maxHeight: room)
                    }
                }
                .pigPopUpCard(width: width)
                .accessibilityElement(children: .contain)
                .accessibilityAction(.escape, close)
                .accessibilityIdentifier("pad.card")
            }
            .frame(width: screen.width, height: screen.height)
        }
        // 1.11.1 (item 13): the keyboard's room is kept, so a card with a field rises above it.
        .ignoresSafeArea(.container)
        .pigPopUpBackground()
    }

    package init(
        width: PadCardWidth,
        chrome: Bool = true,
        hug: Bool = true,
        maxHeight: Double? = nil,
        close: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.width = width
        self.chrome = chrome
        self.hug = hug
        self.maxHeight = maxHeight
        self.close = close
        self.content = content
    }
}

nonisolated package enum PadCardMetrics {
    package static let padding: CGFloat = 24

    /// The tallest a card gets: the screen less the tab line's room above and as much below (A1: never past the screen).
    package static func maxHeight(screen height: Double) -> Double { max(0, height - 2 * PadMetrics.contentTop) }
}
