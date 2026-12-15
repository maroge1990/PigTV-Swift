import Foundation

// 1.12.0 (items 2 and 12, Mark 15 Dec 06:04Z): the Record pop-up's plan pills. A game's pop-up on the Apple TV has none
// (header, Quality, Extra time, one Record button): it records this game, and "every game of a followed team" lives in
// Settings › Sport (Q5 A). A show keeps This programme / Every new episode / Every episode, in one row of one width, its
// words never cut (record-popup-compare item 5: two per row when the widest does not fit its share). The iPad and iPhone
// keep their pills until 1.12.1. Pure, so tested without the view (`RecordPopUpRulesTests`).

nonisolated enum RecordPopUpRules {
    /// Whether a game's pop-up offers its plan pills (This game / Every <team> game / Every <league> game): not on the
    /// Apple TV since 1.12.0; the iPad and iPhone until their record pop-up follows it (1.12.1).
    static var gamePlanPills: Bool {
        #if os(tvOS)
        false
        #else
        true
        #endif
    }

    /// Whether the pop-up shows its plan choices at all: a show always (when it has more than one), a game only where
    /// `gamePills` (the platform's `gamePlanPills`).
    static func offersPlans(isGame: Bool, choices: Int, gamePills: Bool = gamePlanPills) -> Bool {
        choices > 1 && (!isGame || gamePills)
    }

    /// How many pills sit in a row: all of them when the widest label fits its share of `width` (with `spacing` between
    /// them), else two per row (2 × 2 for four, 2 + 1 for three), never a cut label. One or two pills, or no width
    /// offered: one row. Half a point of slack so a row measured at its own width still fits.
    static func pillsPerRow(widest: Double, width: Double?, count: Int, spacing: Double) -> Int {
        guard count > 2, let width, width.isFinite else { return max(1, count) }
        let share = (width - spacing * Double(count - 1)) / Double(count)
        return widest <= share + 0.5 ? count : 2
    }
}
