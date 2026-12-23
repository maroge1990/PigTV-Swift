import SwiftUI
import PigBase

// Round 50 (9 Dec 2026): a fixture league (any C-T league, the NFL) on the iPhone's sport page. The strip: the rounds or
// weeks (the server's `periods`, else the answer's own rounds), the selected one tinted; then the round's games, one row
// each; then the league's table, or the NFL's conference by playoff seed with the other conference one row away, its top
// ten and "All N teams ›" (the full-list screen). States on the same page (§3): loading blocks, the pig in the retry
// ring, off-season, scores missing. Rules: SportFixtureSkeletonRules (tests `SportSkeletonTests`).

/// The whole-table screen an "All N teams ›" row opens (rule 51).
nonisolated package struct SportListRoute: Hashable, Sendable {
    package let league: String
    /// M9, M10: the table's group (a league's group, the NFL's conference) the list was opened from.
    package var group: String? = nil

    package init(league: String, kind: Kind, group: String? = nil, event: String? = nil) {
        self.league = league
        self.kind = kind
        self.group = group
        self.event = event
    }
}
