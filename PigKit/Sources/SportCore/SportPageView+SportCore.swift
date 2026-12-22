import SwiftUI
import Combine
import PigBase

// D-43 (1 Nov) and B2 (8 Dec 2026, Mark's agreed sport pages): a sport's page, reached from the front page's sport chips,
// a live game's sport or a follow. No banner (B2): the sport's title with its followed leagues as pills beside it (C-R
// `sports[]` entries of that `sport`, in the order sent; the selected one tinted, no bar), 48 pt of room, then the
// selected league's D-43 module laid out with more room: Formula 1's weekend (SportMotorViews), a fixture league's round
// in two columns of rows and its table (the NFL and C-T, SportFixtureView), the selected cricket league's scoreboard,
// tour and Also today (CricketPageView with its scope), a C-V league's events (SportEventsViews), MotoGP's and
// Supercars' cards; without a page's server flag the league's games from C-R as cards. A league with nothing in the
// answer says so (off-season) with See all sports. The page opens on the league of the game D-43's hero picked (a follow
// live, a league game live, your next game, the league's next). Data: the front page's own answer (`SportFrontModel`);
// rules `SportPageRules` (tests `SportPageTests`).

/// A sport page in the front page's navigation stack.
package struct SportRoute: Hashable, Sendable {
    package let sport: String
    /// The iPhone's league page (#177): the league's own content, pushed from its sport's page.
    package var league: String? = nil
    /// Round 50 (rule 51): the full-list screen an "All N ›" row opens: the same header, title and pills, one list.
    package var list: SportListRoute? = nil

    package init(sport: String, league: String? = nil, list: SportListRoute? = nil) {
        self.sport = sport
        self.league = league
        self.list = list
    }
}

/// #214 (Apple 103): the Sport tab's navigation path, held by the session (`BrowseModel.sportNavigation`) rather than
/// by the view, so the tab bar can return it to the front page: selecting Sport again while on a sport page, or coming
/// back to Sport from another tab, shows the front page (LibraryView's selection binding, `LibraryView.tabSelected`).
@MainActor
final package class SportNavigation: ObservableObject {
    @Published package var path: [SportRoute] = []
    /// Round 50: each sport's chosen league pill (shared by its page and its full-list screen).
    @Published package var leagues: [String: String] = [:]
    /// Round 50: each league's chosen strip period (shared by its page and its full-list screen).
    @Published package var periods: [String: String] = [:]

    /// Back to the front page (publishes nothing when already there).
    package func showFront() { if !path.isEmpty { path = [] } }

    package init() {}
}
