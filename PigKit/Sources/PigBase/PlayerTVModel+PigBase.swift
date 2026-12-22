import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The stack's geometry in screen points (1920 × 1080), from the agreed board (round2/PFinal.png).
nonisolated package enum PlayerSwitcherLayout {
    /// The stack's left edge.
    package static let left: CGFloat = 48
    /// The section pills: top edge and height (Sport only).
    package static let pillTop: CGFloat = 728
    package static let pillHeight: CGFloat = 48
    /// The cursor row: a game row 116 high (S14), a channel row 84, both 640 wide.
    package static let rowWidth: CGFloat = 640
    package static func rowHeight(game: Bool) -> CGFloat { game ? 116 : 84 }
    /// The peeks: 560 wide, 70 high, on darker glass.
    package static let peekWidth: CGFloat = 560
    package static let peekHeight: CGFloat = 70
    /// L2 (live switcher B, Mark 13 Dec 2026): a game peek is as wide as the open row, so the clock and the competition
    /// badge sit at one x on every row; a channel peek keeps 560.
    package static func peekWidth(game: Bool) -> CGFloat { game ? rowWidth : peekWidth }

    // Game rows (L1, L2): names and scores on the left; at the right edge the competition badge (trailing in its slot, so
    // badges of any width end at one x) with the clock just left of it, the channel under the clock on the open row.
    package static let gameBadgeSlot: CGFloat = 84
    package static let gameClockColumn: CGFloat = 160
    /// The open row's names and scores, and the peeks' (about 70 %, Fable), which are dimmed by opacity, not shrunk.
    package static let gameRowText: CGFloat = 32
    package static let gamePeekText: CGFloat = 23
    package static let gamePeekOpacity: Double = 0.75
    /// The open row's team logos, and the peeks'.
    package static let gameRowLogo: CGFloat = 36
    package static let gamePeekLogo: CGFloat = 28
    /// The possession dot beside the team with the ball (NFL).
    package static let possessionDot: CGFloat = 10
    /// The gap between a peek and the cursor row.
    package static let gap: CGFloat = 12
    /// The cursor row's centre (a game stack sits under its pills; a channel stack has none).
    package static func cursorCentre(game: Bool) -> CGFloat { game ? 934 : 920 }
    /// From one row's centre to the next.
    package static func pitch(game: Bool) -> CGFloat { (rowHeight(game: game) + peekHeight) / 2 + gap }
    /// A row's centre at `place`, relative to the cursor row's centre.
    package static func offset(place: Int, game: Bool) -> CGFloat { CGFloat(place) * pitch(game: game) }
    /// How far below its place the stack starts (and ends) when it rises from the bottom edge (P-D7): its top
    /// (the pills, or the peek above) clears the screen.
    package static func riseDistance(game: Bool) -> CGFloat {
        let top = game ? pillTop : cursorCentre(game: false) - pitch(game: false) - peekHeight / 2
        return 1080 - top + gap
    }
}
