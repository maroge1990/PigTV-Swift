import SwiftUI
import GuideCore
import PigBase
import SportCore

/// #448 item 3 (1.20.1, Board E): with no team or competition logo, our line art for the sport stands in the badge's
/// slot: the whole drawing fitted to `badgeShare` of the badge, centred, in the text colour at 80 %, a stroke a badge
/// can carry (`badgeStroke`). Never initials.
nonisolated extension SportLineArtRules {
    static let badgeShare: CGFloat = 0.8
    static let badgeOpacity: Double = 0.8

    /// The stroke on a badge `side` points square.
    static func badgeStroke(_ side: CGFloat) -> CGFloat { max(1.5, (side / 22 * 10).rounded() / 10) }

    /// The drawing's bounds in the canvas (every stroke's points); nil for a sport with no drawing.
    static func bounds(_ sport: String) -> CGRect? {
        let points = strokes(sport).flatMap { $0 }
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { box, point in
            box.union(CGRect(origin: point, size: .zero))
        }
    }

    /// The drawing fitted (aspect kept, centred) into `badgeShare` of a `side` x `side` badge.
    static func badgePath(_ sport: String, side: CGFloat) -> Path? {
        guard let box = bounds(sport), box.width > 0 || box.height > 0, side > 0 else { return nil }
        let room = side * badgeShare
        let scale = room / max(box.width, box.height)
        let dx = (side - box.width * scale) / 2 - box.minX * scale
        let dy = (side - box.height * scale) / 2 - box.minY * scale
        var path = Path()
        for stroke in strokes(sport) {
            guard let first = stroke.first else { continue }
            path.move(to: first)
            for point in stroke.dropFirst() { path.addLine(to: point) }
        }
        return path.applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale))
    }
}

/// #448 item 3: the sport's line art as a badge (`SportLineArtRules.badgePath`).
package struct SportLineArtBadge: View {
    package let sport: String
    package let size: CGFloat

    package var body: some View {
        Group {
            if let path = SportLineArtRules.badgePath(sport, side: size) {
                path.stroke(Color.pigText.opacity(SportLineArtRules.badgeOpacity),
                            style: StrokeStyle(lineWidth: SportLineArtRules.badgeStroke(size), lineCap: .round,
                                               lineJoin: .round))
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    package init(sport: String, size: CGFloat) {
        self.sport = sport
        self.size = size
    }
}
