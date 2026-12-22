import Foundation
import PigBase

/// Build 2 D10/D14 (M4 option A): moving a sport in Apple TV Settings › Sport › Your sport. Hold Select on a sport and it
/// lifts (`begin`); Up and Down move it one place (`move`, stopping at the ends); Select drops it (`press`/`drop`: the
/// order to save, nil when it did not change); Menu cancels (`cancel`: the order before the move). Releasing the hold is
/// not the drop: the first Select after the lift, before any move, is that release (a Button may report it) and is
/// ignored once. Pure, so the Swift 5 test target can drive it; the view owns one while a sport is lifted.
nonisolated package struct SportReorder: Equatable, Sendable {
    package enum Step: Equatable, Sendable { case up, down }

    /// What a Select press did while a sport was lifted.
    package enum Press: Equatable, Sendable {
        /// The release of the hold that lifted it: nothing changes.
        case release
        /// The sport was dropped: the order to save (nil: the order did not change, nothing to save).
        case drop(save: [String]?)
    }

    /// How long Select is held before the sport lifts.
    package static let holdSeconds: Double = 0.5

    /// The order shown: the sport lifted is at its current place, the others renumbered around it.
    private(set) package var order: [String]
    /// The order before the move, which Menu restores (nil: nothing lifted).
    private(set) package var original: [String]?
    /// The sport lifted (nil: none).
    private(set) package var moving: String?
    /// The hold that lifted the sport may still be released: the next Select, before any move, is that release.
    private(set) package var awaitingRelease = false

    package init(order: [String]) { self.order = order }

    package var isMoving: Bool { moving != nil }

    /// Lifts the sport at `index`. -> whether it lifted (not when one is lifted already, or `index` is not a row).
    @discardableResult
    mutating package func begin(_ index: Int) -> Bool {
        guard moving == nil, order.indices.contains(index) else { return false }
        original = order
        moving = order[index]
        awaitingRelease = true
        return true
    }

    /// Moves the lifted sport one place. -> whether it moved (not past the first or the last row).
    @discardableResult
    mutating package func move(_ step: Step) -> Bool {
        guard let moving, let from = order.firstIndex(of: moving) else { return false }
        awaitingRelease = false
        let to = step == .up ? from - 1 : from + 1
        guard order.indices.contains(to) else { return false }
        order.swapAt(from, to)
        return true
    }

    /// A Select press while a sport is lifted: the hold's release once, else the drop.
    mutating package func press() -> Press {
        guard isMoving else { return .drop(save: nil) }
        if awaitingRelease {
            awaitingRelease = false
            return .release
        }
        return .drop(save: drop())
    }

    /// Puts the lifted sport down where it is. -> the order to save, or nil when it is the order before the move.
    @discardableResult
    mutating package func drop() -> [String]? {
        guard isMoving else { return nil }
        let before = original
        end()
        return order == before ? nil : order
    }

    /// Menu: the sport goes back. -> the order before the move (the order shown when nothing was lifted).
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
}
