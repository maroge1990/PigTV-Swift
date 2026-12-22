import SwiftUI
import Combine
import PigBase
import SportCore

/// maroge1990/PigTV#310 (owner, 14 Nov): a record mark is an icon in the card's top-trailing corner, never a row, so a card
/// with one is exactly as tall as one without. Round 50 (rules 14, 41: red means live only): a rose mark on a dark disc.
/// Recording: a filled dot; Set to record: a ring; #234 "Records when it's listed": a dashed ring; a clash turns the mark
/// `pigWarning`. The words stay for VoiceOver.
package struct SportCardMark: Equatable {
    package enum Shape: Equatable { case recording, set, waiting }
    package let shape: Shape
    package let clash: Bool
    package let label: String
    package let identifier: String

    /// `waiting`: a `game` rule waits for the guide (this device's answer or the card's `recordWhenListed`, #234).
    package init?(_ game: SportsGame, waiting: Bool) {
        if let mark = game.recordingMark {
            shape = mark.isRecording ? .recording : .set
            clash = mark.clashLine != nil
            label = [mark.label, mark.clashLine].compactMap { $0 }.joined(separator: ", ")
            identifier = "sport.card.recording.\(game.id)"
        } else if waiting {
            shape = .waiting
            clash = false
            label = SportFutureRecord.waitingLabel
            identifier = "sport.card.recordWhenListed.\(game.id)"
        } else {
            return nil
        }
    }

    /// 1.11.1 (item 5): the mark a card draws, with this device's own waiting-rule answer (`answered`, the presenter's) ahead
    /// of the card's: Record on a game whose provider is not known shows the dashed ring at once.
    package init?(_ game: SportsGame, answered: SportFutureRecord.Answer?) {
        self.init(game, waiting: SportFutureRecord.waiting(game, answered: answered) != nil)
    }

    /// The width a row reserves beside it (the icon and a gap).
    package static var reserved: CGFloat { icon + PigSpacing.s }
    /// The first row's height the icon centres on: a team row (its logo) or a session card's kicker line.
    package static let teamRow: CGFloat = 40
    package static let sessionRow: CGFloat = 14
    /// How far below the card's top padding the icon sits, centred on the first row.
    package static func topInset(teams: Bool) -> CGFloat { max(0, ((teams ? teamRow : sessionRow) - icon) / 2) }
    package static func topInset(for game: SportsGame) -> CGFloat { topInset(teams: game.competitors.count == 2) }
    #if os(tvOS)
    package static let icon: CGFloat = 22
    #else
    package static let icon: CGFloat = 16
    #endif
    /// The mark inside the disc (rule 14: 12 pt in a 22 pt disc).
    package static var markSize: CGFloat { icon * 12 / 22 }
}
