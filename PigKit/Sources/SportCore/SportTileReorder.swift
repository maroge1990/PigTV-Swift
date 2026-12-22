import Foundation
import PigBase

/// #438 (1.20.0, Mark's D1): moving a followed sport's tile in Settings › Sport › My sports on the Apple TV and the iPad.
/// The followed tiles lead the grid in the account's order (the Sport home's); holding one lifts it (always on, no edit
/// mode). Apple TV: Left and Right move it one place, Up and Down one row (`move`), Select drops it (`press`: the order to
/// save, nil when it did not change), Back puts it back (`cancel`, nothing saved). iPad: it follows the finger
/// (`place(at:)` with `index(x:y:…)`) and lifting the finger drops it. The landing place is the lifted sport's place in
/// `order`; the other followed tiles make room (a move is a remove and an insert, never a swap). Unfollowed tiles are never
/// in `order`, so they can't be lifted or passed. Releasing the hold is not the drop: the first Select after the lift,
/// before any move, is that release (the TV's Button reports it) and is ignored once. Pure, so the Swift 5 test target
/// drives it; the page owns one while a tile is lifted.
nonisolated package struct SportTileReorder: Equatable, Sendable {
    package enum Step: Equatable, Sendable { case left, right, up, down }

    /// What a Select press did while a tile was lifted.
    package enum Press: Equatable, Sendable {
        /// The release of the hold that lifted it: nothing changes.
        case release
        /// The tile was dropped: the order to save (nil: the order did not change, nothing to save).
        case drop(save: [String]?)
    }

    /// The grid's columns (`SettingsSportHome.tileColumns`): Up and Down move this many places.
    package let columns: Int
    /// The followed sports as shown: the lifted one at its landing place.
    private(set) package var order: [String]
    /// The order before the lift, which Back restores (nil: nothing lifted).
    private(set) package var original: [String]?
    /// The sport lifted (nil: none).
    private(set) package var moving: String?
    /// The hold that lifted the tile may still be released: the next Select, before any move, is that release.
    private(set) package var awaitingRelease = false

    package init(order: [String], columns: Int = SettingsSportHome.tileColumns) {
        self.order = order
        self.columns = max(1, columns)
    }

    package var isMoving: Bool { moving != nil }

    /// The landing place of the lifted sport (nil: none lifted).
    package var landing: Int? { moving.flatMap { order.firstIndex(of: $0) } }

    /// Lifts `sport` (a followed one: in `order`). -> whether it lifted (not while another is lifted).
    @discardableResult
    mutating package func begin(_ sport: String) -> Bool {
        guard moving == nil, order.contains(sport) else { return false }
        original = order
        moving = sport
        awaitingRelease = true
        return true
    }

    /// Where a direction takes the tile at `from` among `count` followed tiles in rows of `columns`: Left and Right one
    /// place (across the end of a row, as the order runs), Up and Down one row; Down onto a shorter last row lands on its
    /// last place. nil: nowhere (an end of the followed tiles).
    package static func target(from: Int, step: Step, count: Int, columns: Int) -> Int? {
        let last = count - 1
        guard (0...max(0, last)).contains(from), count > 0 else { return nil }
        switch step {
        case .left: return from > 0 ? from - 1 : nil
        case .right: return from < last ? from + 1 : nil
        case .up: return from - columns >= 0 ? from - columns : nil
        case .down:
            if from + columns <= last { return from + columns }
            return from / columns < last / columns ? last : nil
        }
    }

    /// Moves the lifted tile one place or one row. -> whether it moved.
    @discardableResult
    mutating package func move(_ step: Step) -> Bool {
        guard let from = landing else { return false }
        awaitingRelease = false
        guard let to = Self.target(from: from, step: step, count: order.count, columns: columns) else { return false }
        return place(at: to)
    }

    /// Puts the lifted tile's landing place at `index` (clamped to the followed tiles); the others make room. -> whether
    /// it moved.
    @discardableResult
    mutating package func place(at index: Int) -> Bool {
        guard let moving, let from = landing, !order.isEmpty else { return false }
        let to = min(max(0, index), order.count - 1)
        guard to != from else { return false }
        awaitingRelease = false
        order.remove(at: from)
        order.insert(moving, at: to)
        return true
    }

    /// A Select press while a tile is lifted: the hold's release once, else the drop.
    mutating package func press() -> Press {
        guard isMoving else { return .drop(save: nil) }
        if awaitingRelease {
            awaitingRelease = false
            return .release
        }
        return .drop(save: drop())
    }

    /// Puts the lifted tile down where it is. -> the order to save, or nil when it is the order before the lift.
    @discardableResult
    mutating package func drop() -> [String]? {
        guard isMoving else { return nil }
        let before = original
        end()
        return order == before ? nil : order
    }

    /// Back: the tile goes back. -> the order before the lift (nothing is saved).
    @discardableResult
    mutating package func cancel() -> [String] {
        if let original { order = original }
        end()
        return order
    }

    private mutating func end() {
        original = nil
        moving = nil
        awaitingRelease = false
    }

    // MARK: The iPad's drag

    /// The place in the grid under a point (the lifted tile's centre, in the grid's own space): its row and column, as a
    /// place among the `count` followed tiles (clamped to them, so an unfollowed tile's place is the followed group's end).
    /// `width`: the grid's width; tiles are `(width - gaps) / columns` wide and `tileHeight` high, `gap` apart.
    package static func index(x: Double, y: Double, width: Double, columns: Int, tileHeight: Double, gap: Double, count: Int) -> Int {
        guard count > 0, columns > 0, width > 0 else { return 0 }
        let tileWidth = (width - gap * Double(columns - 1)) / Double(columns)
        let column = min(columns - 1, max(0, Int((x / (tileWidth + gap)).rounded(.down))))
        let row = max(0, Int((y / (tileHeight + gap)).rounded(.down)))
        return min(count - 1, row * columns + column)
    }

    /// The top-left corner of the place `index` in the grid's space (where the lifted tile rests with no finger on it).
    package static func origin(of index: Int, width: Double, columns: Int, tileHeight: Double, gap: Double) -> (x: Double, y: Double) {
        guard columns > 0 else { return (0, 0) }
        let tileWidth = (width - gap * Double(columns - 1)) / Double(columns)
        return (Double(index % columns) * (tileWidth + gap), Double(index / columns) * (tileHeight + gap))
    }

    /// A tile's width in a grid `width` wide.
    package static func tileWidth(width: Double, columns: Int, gap: Double) -> Double {
        guard columns > 0 else { return width }
        return max(0, (width - gap * Double(columns - 1)) / Double(columns))
    }

    // MARK: VoiceOver and Full Keyboard Access

    /// "Move earlier" / "Move later" on a followed tile: the order with `sport` one place earlier (`by` -1) or later (+1);
    /// nil at an end, or for a sport not in `order`.
    package static func moved(_ order: [String], _ sport: String, by step: Int) -> [String]? {
        guard let from = order.firstIndex(of: sport) else { return nil }
        let to = from + step
        guard order.indices.contains(to), to != from else { return nil }
        var next = order
        next.remove(at: from)
        next.insert(sport, at: to)
        return next
    }
}
