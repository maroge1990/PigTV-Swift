import SwiftUI
import GuideCore
import PigBase
import SportCore

/// #448 item 3 (1.20.1, Board E): with no team or competition logo, our line art for the sport stands in the badge's
/// slot: its main object fitted to `badgeShare` of the badge, centred, in the text colour at 80 %, a stroke a badge
/// can carry (`badgeStroke`). Never initials.
nonisolated extension SportLineArtRules {
    static let badgeShare: CGFloat = 0.8
    static let badgeOpacity: Double = 0.8

    /// The stroke on a badge `side` points square.
    static func badgeStroke(_ side: CGFloat) -> CGFloat { max(1.5, (side / 22 * 10).rounded() / 10) }

    /// Look review: a badge draws the drawing's main object alone, by stroke number in `SportLineArtData` (the ball; the
    /// stumps and bat; the posts and ball). Fitted whole, long pitch, net and grid lines shrank it to a fragment.
    /// The other sports' drawings are one object already.
    static let badgeStrokes: [String: [Int]] = [
        "Football": Array(20...27) + Array(29...37) + Array(39...44) + Array(46...61) + [63],
        "Cricket": [5, 7, 8, 10, 11] + Array(13...19) + Array(23...27),
        "Australian football": [1, 3] + Array(6...14) + [16, 17, 19, 20],
        "Rugby league": Array(4...9) + [12, 13, 14],
    ]

    /// Motorsport's badge has a drawing of its own: the car's wheels are plain ovals, which read as a target at this size.
    /// A wheel seen from the front: the tyre, the rim, the hub and five spokes.
    static let badgeWheel: [[CGPoint]] = {
        func point(_ turn: Double, _ radius: Double) -> CGPoint {
            CGPoint(x: radius * sin(turn * 2 * .pi), y: -radius * cos(turn * 2 * .pi))
        }
        let rings: [[CGPoint]] = [50, 33, 8].map { radius in (0...48).map { point(Double($0) / 48, radius) } }
        let spokes: [[CGPoint]] = (0..<5).map { [point(Double($0) / 5, 8), point(Double($0) / 5, 33)] }
        return rings + spokes
    }()

    static func badgeArt(_ sport: String) -> [[CGPoint]] {
        if sport == "Motorsport" { return badgeWheel }
        let all = strokes(sport)
        guard let chosen = badgeStrokes[sport] else { return all }
        return chosen.filter(all.indices.contains).map { all[$0] }
    }

    /// The badge drawing's bounds in the canvas (every stroke's points); nil for a sport with no drawing.
    static func bounds(_ sport: String) -> CGRect? {
        let points = badgeArt(sport).flatMap { $0 }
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
        for stroke in badgeArt(sport) {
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
