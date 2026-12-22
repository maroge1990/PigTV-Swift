import SwiftUI
import PigBase
import PlayerUI
import SportCore

/// The line art as a background layer: fills its box (put it in the card's background, under the text, clipped by the
/// card's shape). Draws nothing for a sport with no drawing.
struct SportLineArt: View {
    let sport: String?
    /// The lift the card gets when the drawing is to sit a little lower (e.g. behind a live card's scores); 1 = as drawn.
    var scale: CGFloat = 1

    var body: some View {
        if let sport, SportLineArtData.strokes[sport] != nil {
            GeometryReader { geo in
                let box = CGSize(width: geo.size.width, height: geo.size.height * scale)
                let t = SportLineArtRules.transform(for: box)
                let dy = geo.size.height - box.height
                SportLineArtRules.path(sport, in: box)
                    .offsetBy(dx: 0, dy: dy)
                    .stroke(Color.sportLineArtStroke,
                            style: StrokeStyle(lineWidth: SportLineArtRules.strokeWidth * t.a, lineCap: .round, lineJoin: .round))
                    .mask(
                        LinearGradient(colors: [Color.sportLineArtStroke.opacity(0), Color.sportLineArtStroke],
                                       startPoint: unit(SportLineArtRules.fadeStart.applying(t), in: geo.size, dy: dy),
                                       endPoint: unit(SportLineArtRules.fadeEnd.applying(t), in: geo.size, dy: dy))
                    )
                    .compositingGroup()
                    .opacity(SportLineArtRules.opacity)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func unit(_ p: CGPoint, in size: CGSize, dy: CGFloat) -> UnitPoint {
        guard size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: p.x / size.width, y: (p.y + dy) / size.height)
    }
}
