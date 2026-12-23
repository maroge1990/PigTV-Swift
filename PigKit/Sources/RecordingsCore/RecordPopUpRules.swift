import Foundation
import PigBase

// 1.12.0 (items 2 and 12, Mark 15 Dec 06:04Z): the Record pop-up's plan pills. A game's pop-up on the Apple TV has none
// (header, Quality, Extra time, one Record button): it records this game, and "every game of a followed team" lives in
// Settings › Sport (Q5 A). A show keeps This programme / Every new episode / Every episode, in one row of one width, its
// words never cut (Codex R1 #14: they shrink to fit, then wrap, never "…"; never 2 + 1; only four choices go 2 × 2).
// 1.12.1 (I1): the iPad takes the Apple TV design (`RecordPopUpLook.pad`), and the iPhone too, in a sheet. Pure, so tested without the view (`RecordPopUpRulesTests`).

/// 1.12.1 (I1, RECORD-POPUP-SPEC.md, Mark 15 Dec: "the Apple TV design should carry across to iPad"): which design the
/// Record pop-up draws. The Apple TV's (`tv`); the iPad's, its touch translation (`pad`: a card that hugs its content, a
/// rose "Record" kicker, the league leading the date line, pills, Quality not Channel, filled rows, one Record button of
/// words only and no Cancel: a tap outside or Escape closes it); the iPhone's (`phone`: the same choices in a sheet from the
/// bottom, iPhone design spec section 6: the badges at the right of its name, each row on its own, the action at the foot).
/// Pure, so tested without the view.
nonisolated package enum RecordPopUpLook: Equatable, Sendable {
    case tv, pad, phone

    /// The rose "Record" kicker over the title (the iPhone's sheet has none).
    package var kicker: Bool { self != .phone }
    /// A game's plan pills (This game / Every <team> game / Every <league> game): none (S17: a followed team's every game
    /// lives in Settings › Sport).
    package var gamePlanPills: Bool { false }
    /// A show's choices as pills of one width (2 × 2 when four do not fit).
    package var pills: Bool { true }
    /// S17 (Q6 A): the Quality row (the feed's quality over its channel's name) opening the ✓ list of feeds, not the
    /// Channel row and page.
    package var qualityRow: Bool { true }
    /// The rows' group and the steppers filled with no border.
    package var groupBorder: Bool { false }
    package var listDividers: Bool { false }
    /// No Cancel button beside Record (Back on the TV; a tap outside, Escape or a swipe down on touch).
    package var cancelButton: Bool { false }
    /// Words only in the primary button.
    package var buttonSymbols: Bool { false }
}

nonisolated package enum RecordPopUpRules {
    /// Whether the pop-up shows its plan choices at all: a show always (when it has more than one), a game only where
    /// `gamePills` (its look's `gamePlanPills`: the iPhone alone since 1.12.1).
    package static func offersPlans(isGame: Bool, choices: Int, gamePills: Bool) -> Bool {
        choices > 1 && (!isGame || gamePills)
    }

    /// How many pills sit in a row. Up to three (a show's This programme / Every new episode / Every episode): always one
    /// row (spec item 2; Codex R1 #14: never 2 + 1), the words shrinking to fit their share (`pillWidth`,
    /// `pillMinimumScale`). Four: all in a row when the widest label fits its share of `width` (with `spacing` between
    /// them), else 2 × 2. No width offered: one row. Half a point of slack so a row measured at its own width still fits.
    package static func pillsPerRow(widest: Double, width: Double?, count: Int, spacing: Double) -> Int {
        guard count > 3, let width, width.isFinite else { return max(1, count) }
        let share = (width - spacing * Double(count - 1)) / Double(count)
        return widest <= share + 0.5 ? count : 2
    }

    /// Every pill's one width in a row of `perRow`: the widest label's own, never more than its share of `width`, so the
    /// row never runs past the card (a label wider than its share shrinks its words, `pillMinimumScale`).
    package static func pillWidth(widest: Double, width: Double?, perRow: Int, spacing: Double) -> Double {
        guard let width, width.isFinite, perRow > 0 else { return widest }
        let share = (width - spacing * Double(perRow - 1)) / Double(perRow)
        return max(0, min(widest, share))
    }

    /// How far a pill's words may shrink to fit its share (the brand's 23 pt TV floor still holds, `pigMinimumScale`).
    package static let pillMinimumScale: Double = 0.7

    /// Codex R1 #14 follow-up (spec item 2 "never cut"): the smallest size a pill's words shrink to before they wrap onto
    /// two lines (never "…"): `pillMinimumScale` of `size`, never under `floor` (the TV's 23 pt, `PigType.minimum`).
    package static func pillMinimumSize(size: Double, floor: Double) -> Double { max(size * pillMinimumScale, floor) }

    /// The UI tests' longer show-pill words (`PIGTV_UI_TEST_RECORD_LONG_PILLS=1`): a show's three are fixed and short,
    /// so these drive the shrink-then-wrap rule through the rendered pop-up (RecordPageUITests).
    package static let longFixtureSuffix = " of this series"
    package static func longFixturePillWords(_ words: String) -> String { words + longFixtureSuffix }

    /// 1.12.0 (Codex R2 #10, Q6 A "default = best feed airing"): a new game recording's Quality default among its airings
    /// (best first, none ended): the first airing the game now, else the first still to come, else the first. Before, the
    /// best of all won, so a better feed starting later beat the one on air. Nil when there are none.
    package static func defaultFeed(_ airings: [(start: Date, end: Date)], now: Date) -> Int? {
        airings.firstIndex { $0.start <= now && now < $0.end }
            ?? airings.firstIndex { $0.start > now }
            ?? (airings.isEmpty ? nil : 0)
    }
}
