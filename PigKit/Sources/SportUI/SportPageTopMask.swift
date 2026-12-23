import SwiftUI
import PigBase

/// The page's top edge (#263): the scroll's content ends there, under the header, fading over its
/// first few points; sideways and below it may draw `overdraw` past its frame (a focused card grows).
package struct SportPageTopMask: View {
    package var overdraw: CGFloat = 0
    /// #312: how far down the page's top edge starts (the strip's room while it shows).
    package var top: CGFloat = 0
    /// #352: false: no fade at the top (the iPhone page has none: it only hides the strip's room while the strip shows).
    package var fade = true
    /// How far past its sides and bottom a page may draw on the Apple TV (#263): more than a focused card grows.
    package static let tvOverdraw: CGFloat = 200
    /// The fade over the page's first points.
    package static let fade: CGFloat = PigSpacing.s
    /// #339: the room the content keeps below the fade, so the first row rests fully clear of it and a focused card
    /// (its lift, ring and shadow) never reaches into it: the fade, then a card's growth, the ring and the shadow's edge.
    package static let clearance: CGFloat = fade + PigFocusLift.card.maxGrowth + PigFocus.ringWidth + PigSpacing.xs
    package var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: top)
            if fade {
                LinearGradient(colors: [.clear, Color.pigAccent], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
            }
            Rectangle().fill(Color.pigAccent) // a mask reads only alpha: any opaque role
        }
        .padding(.horizontal, -overdraw).padding(.bottom, -overdraw)
    }

    package init(overdraw: CGFloat = 0, top: CGFloat = 0, fade: Bool = true) {
        self.overdraw = overdraw
        self.top = top
        self.fade = fade
    }
}
