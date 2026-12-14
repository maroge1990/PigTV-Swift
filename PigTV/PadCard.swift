import SwiftUI

// 1.8.0 (iPad parity, SPEC-1.8.0 A2): what opened a new page opens a centred card over the dimmed page. Three widths
// (`PadCardWidth`), the card hugs its content, never taller than the screen less its margins (its content splits into
// columns before it would scroll), a tap outside closes it. The iPad Record card (1.5.0) is the model: the presentation's
// background is `PigPopUpBackdrop`, so the page stays under it. Present it in a `fullScreenCover`; cards never stack (a
// second one replaces the first).

struct PadCard<Content: View>: View {
    let width: PadCardWidth
    /// false: the content draws its own card (the channel card shared with the Apple TV); only the centring, the dimmed
    /// page and the tap outside are this view's.
    var chrome = true
    /// The card hugs its content's height; false: it takes the room it is given (a list that splits into columns, a page
    /// with its own scroll).
    var hug = true
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let screen = proxy.size
            let room = PadCardMetrics.maxHeight(screen: screen.height)
            ZStack {
                // A tap on the dimmed page closes the card.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("pad.card.outside")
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
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("pad.card")
            }
            .frame(width: screen.width, height: screen.height)
        }
        .ignoresSafeArea()
        .presentationBackground { PigPopUpBackdrop() }
    }
}

nonisolated enum PadCardMetrics {
    static let padding: CGFloat = 24

    /// The tallest a card gets: the screen less the tab line's room above and as much below (A1: never past the screen).
    static func maxHeight(screen height: Double) -> Double { max(0, height - 2 * PadMetrics.contentTop) }
}
