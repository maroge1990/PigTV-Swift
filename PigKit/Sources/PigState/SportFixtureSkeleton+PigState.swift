import SwiftUI
import PigBase

// Round 50 (9 Dec 2026, boards R50TvFootball, R52bTvNFL, R52bTvNFLAll): a fixture league (any C-T league, the NFL) in the
// sport skeleton. The strip: the rounds or weeks (the server's `periods`, else the answer's own rounds), the selected
// one tinted. The main area: the round's games as 116 pt rows in two columns of five; past ten, nine of them (followed,
// live, next, latest; kick-off order) and "All 16 games ›", which opens the full-list screen (6 + 6 + 4 across the
// main and side columns). The side: the league's table, or the NFL's conference by playoff seed with the other
// conference one row away. States in the same skeleton (§3): loading blocks, the pig in the retry ring, off-season,
// scores missing. Rules: SportFixtureSkeletonRules (tests `SportSkeletonTests`).

/// The full-list screen a "All N ›" row opens (rule 51).
nonisolated package struct SportListRoute: Hashable, Sendable {
    package enum Kind: String, Hashable, Sendable { case games, players, drivers, grid, matches, bouts, table }
    package let league: String
    package let kind: Kind
    /// M9, M10: the table's group (a league's group, the NFL's conference) the list was opened from; M6: a tennis
    /// round's key.
    package var group: String? = nil
    /// M6: the event the list was opened from (tennis).
    package var event: String? = nil

    package init(league: String, kind: Kind, group: String? = nil, event: String? = nil) {
        self.league = league
        self.kind = kind
        self.group = group
        self.event = event
    }
}
