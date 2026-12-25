import Foundation
import PigBase

// #489 (Mark, 22 Dec 2026: "there should be no empty columns"): what keeps the Sport home's columns full and still.
// `SportHomeRules.lanes` shares the page out; here, Coming up's top-up from the season's later games, the pause before
// the columns move under someone using the page, and where focus goes when its card has gone. Pure (SportHomeColumnsTests).

/// Coming up past the near window: `/front` holds the next 72 hours; when that leaves slots free, the followed teams'
/// next games from Upcoming (C-AC) fill them.
nonisolated package struct SportHomeTopUp: Equatable, Sendable {
    /// Upcoming is asked while the near window holds fewer cards than the fullest page shows (12, on a four-row iPad).
    package static let slots = 3 * 4
    /// The near window's own followed cards come first in Upcoming's answer (at most `slots`), so ask for them too.
    package static let query = SportUpcomingQuery(scope: .following, limit: 2 * slots)
    /// A good answer is used this long (the seasons are read once a day); a failed ask is repeated with each `/front`.
    package static let maxAge: TimeInterval = 15 * 60

    /// The season's planned cards (no listing yet), soonest first: the last good answer's.
    package private(set) var items: [SportUpcomingItem] = []
    /// Upcoming has answered or failed at least once (or is not there to ask).
    package private(set) var heard = false
    /// The last answer leaves open whether there are more games later (the ask failed, or a season could not be read).
    package private(set) var unsure = false
    /// The follows the answer was for ("NFL|Packers"), and when a complete one came.
    private var follows: Set<String> = []
    private var at: Date?

    package init() {}

    /// Whether to ask now: slots free, and no good answer for these follows younger than `maxAge`.
    package func due(near: Int, follows: [SportFront.Follow], now: Date) -> Bool {
        guard near < Self.slots else { return false }
        guard let at, self.follows == Self.keys(follows) else { return true }
        return now.timeIntervalSince(at) >= Self.maxAge
    }

    /// Upcoming's answer. A failure keeps the last good answer for the same follows (never an unfollowed team's games).
    package mutating func hear(_ answer: SportUpcomingPaging.ProbeAnswer, follows: [SportFront.Follow], now: Date) {
        heard = true
        let keys = Self.keys(follows)
        if self.follows != keys { items = [] }
        self.follows = keys
        switch answer {
        case .page(let page):
            let planned = page.items.filter(\.planned)
            // Nothing read and not complete says nothing about later games: what was held stays.
            if page.complete || !planned.isEmpty { items = planned }
            at = page.complete ? now : nil
            unsure = !page.complete
        case .missing:
            items = []
            at = now
            unsure = false
        case .failed:
            at = nil
            unsure = true
        }
    }

    private static func keys(_ follows: [SportFront.Follow]) -> Set<String> {
        Set(follows.map { "\($0.league)|\($0.name)" })
    }

    /// A server with no Upcoming (`sportUpcoming` off): the near window is all there is.
    package mutating func unavailable() {
        self = SportHomeTopUp()
        heard = true
    }

    /// The later games that go after the near window's cards. Left out: one that has started, and one the front page
    /// already has (its own card always wins: by id, else the same league, start and a shared side).
    package func later(in front: SportFront) -> [SportUpcomingItem] {
        items.filter { item in
            guard item.game.start >= front.now else { return false }
            return !front.games.contains { game in
                // A quiet league's next round is not one of Coming up's cards, so it does not hide the later one.
                guard game.nextRound != true else { return false }
                if game.id == item.game.id { return true }
                guard game.league == item.game.league, game.start == item.game.start else { return false }
                let names = Set(game.competitors.map(\.name))
                return names.isEmpty ? game.title == item.game.title
                    : item.game.competitors.contains { names.contains($0.name) }
            }
        }
        .sorted { ($0.game.start, $0.id) < ($1.game.start, $1.id) }
    }

    /// Coming up's cards: the near window's, then the later games. A near window that fills the page takes none.
    package func comingUp(near: [SportsGame], front: SportFront) -> [SportsGame] {
        guard near.count < Self.slots else { return near }
        let later = later(in: front).prefix(Self.slots - near.count).map(\.game)
        // PigTV#652: an overdue game stays last, after these too.
        let first = near.prefix { !SportHomeRules.overdue($0, at: front.now) }
        return first + later + near.dropFirst(first.count)
    }

    /// The planned card with this id: a press opens All coming up at it (there is nothing to record or watch yet).
    package func planned(_ id: String) -> SportUpcomingItem? { items.first { $0.id == id } }

    /// Coming up's count: the near window's games, or the cards shown when later games filled it up.
    package static func count(near: Int, total: Int, limit: Int) -> Int { max(near, min(total, limit)) }
}

/// The columns on screen stay put while the page is in use: a new share-out waits until nothing has been pressed or
/// moved for `quiet`. Opening the page, turning the iPad, and a page with nothing left at all are taken at once.
nonisolated package struct SportHomeSteady: Equatable, Sendable {
    /// Seconds without a focus move (Apple TV) or a touch (iPad) before the columns move.
    package static let quiet: TimeInterval = 10

    /// What the share-out was made for: another shape (the iPad turned, a resized window) is never held.
    package struct Shape: Hashable, Sendable {
        package let rows: Int
        package let stacked: Bool
        package init(rows: Int, stacked: Bool) {
            self.rows = rows
            self.stacked = stacked
        }
    }

    private var held: [SportHomeRules.Lane] = []
    private var shape: Shape?

    package init() {}

    /// The columns to draw for the ones `wanted` now.
    package func lanes(_ wanted: [SportHomeRules.Lane], shape: Shape) -> [SportHomeRules.Lane] {
        waits(wanted, shape: shape) ? held : wanted
    }

    /// Whether the columns on screen differ from the ones wanted, and hold until the page is quiet.
    package func waits(_ wanted: [SportHomeRules.Lane], shape: Shape) -> Bool {
        !held.isEmpty && !wanted.isEmpty && self.shape == shape && held != wanted
    }

    package mutating func take(_ wanted: [SportHomeRules.Lane], shape: Shape) {
        held = wanted
        self.shape = shape
    }

    /// The page has gone: the next opening takes what is wanted then.
    package mutating func release() { self = SportHomeSteady() }

    /// How long the columns still hold: since the last move or touch, and never less than zero.
    package static func wait(since last: Date?, now: Date) -> TimeInterval {
        guard let last else { return 0 }
        return min(quiet, max(0, quiet - now.timeIntervalSince(last)))
    }
}

extension SportHomeRules {
    /// A column as drawn: its cards' ids in order, and whether it has its button.
    nonisolated package struct Drawn: Equatable, Sendable {
        package let column: Column
        package let ids: [String]
        package let button: Bool
        package init(column: Column, ids: [String], button: Bool = true) {
            self.column = column
            self.ids = ids
            self.button = button
        }
    }

    /// Where focus goes when the focused card or column button (`focus`) is no longer drawn; nil to leave it (still
    /// drawn, or neither). A card: the same game in another column (it went live), else the nearest card in the same
    /// column. Then, as for a button: the first card of the next column (or the one before), never the tab bar while a
    /// card is left.
    package static func focusAfter(_ focus: String?, before: [Drawn], after: [Drawn]) -> String? {
        guard let focus else { return nil }
        func has(_ drawn: Drawn) -> Bool { drawn.ids.contains { cardID(drawn.column, $0) == focus } }
        func firstCard(near column: Column) -> String? {
            let order = Column.allCases
            let from = order.firstIndex(of: column) ?? 0
            let nearest = Array(order[from...]) + order[..<from].reversed()
            for column in nearest {
                if let first = after.first(where: { $0.column == column })?.ids.first { return cardID(column, first) }
            }
            return nil
        }
        if let was = before.first(where: { $0.button && buttonID($0.column) == focus }) {
            return after.contains { $0.column == was.column && $0.button } ? nil : firstCard(near: was.column)
        }
        guard !after.contains(where: has), let was = before.first(where: has),
              let index = was.ids.firstIndex(where: { cardID(was.column, $0) == focus }) else { return nil }
        let id = was.ids[index]
        // A game's column changes only between Live now and Coming up (a recording's id is never a game's).
        if was.column != .catchUp, let moved = after.first(where: { $0.column != .catchUp && $0.ids.contains(id) }) {
            return cardID(moved.column, id)
        }
        if let same = after.first(where: { $0.column == was.column }), !same.ids.isEmpty {
            return cardID(same.column, same.ids[min(index, same.ids.count - 1)])
        }
        return firstCard(near: was.column)
    }
}
