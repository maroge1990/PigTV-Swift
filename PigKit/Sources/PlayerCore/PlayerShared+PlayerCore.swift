import SwiftUI
import PigBase

/// The player's two lists for a play from Sport (Mark, 8 Dec 2026): the other channels of the game playing (alternative
/// coverage, #348), and the other live games with their scores (#334). Each is its own list: the touch player opens
/// each from its own pill, the TV's list switches between them with Left/Right.
nonisolated package enum PlayerListSection: Hashable, Sendable {
    case liveGames, otherChannels

    /// The heading's order, left to right.
    package static let order: [PlayerListSection] = [.liveGames, .otherChannels]
}
