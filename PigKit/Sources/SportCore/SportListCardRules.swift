import Foundation
import PigBase

/// The order "All live games" (`SportLiveGrid`) draws its games in, and the one it opens on. Pure (tests
/// `SportListCardRulesTests`).
nonisolated package enum SportListCardRules {
    /// The live items first, then the rest, each in the order given (kick-off order).
    package static func ordered<T>(_ items: [T], live: (T) -> Bool) -> [T] {
        items.filter(live) + items.filter { !live($0) }
    }

    /// The grid's rows, filled across: row r holds items r * columns ..< (r + 1) * columns.
    package static func rows<T>(_ items: [T], columns: Int) -> [[T]] {
        guard columns > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
    }

    /// Arrival focus (N4) in the ordered items: the first live one; else the next to start (the earliest `start` among the
    /// ones to come, ties to the first); else the first.
    package static func arrival<T>(_ items: [T], live: (T) -> Bool, upcoming: (T) -> Bool, start: (T) -> Double) -> Int? {
        guard !items.isEmpty else { return nil }
        if let first = items.firstIndex(where: live) { return first }
        var best: Int?
        for index in items.indices where upcoming(items[index]) {
            if best == nil || start(items[index]) < start(items[best!]) { best = index }
        }
        return best ?? 0
    }
}
