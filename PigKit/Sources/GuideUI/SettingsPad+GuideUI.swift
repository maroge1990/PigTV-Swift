import SwiftUI

/// R9: Settings › TV Guide on the iPad: the categories in two columns. The left column takes the first half (one more when
/// odd), the right the rest, each top to bottom, so the order reads down the left and then down the right. Pure.
nonisolated package enum GuideCategoryColumns {
    package static func split<T>(_ items: [T]) -> (left: [T], right: [T]) {
        let half = (items.count + 1) / 2
        return (Array(items.prefix(half)), Array(items.dropFirst(half)))
    }

    /// A drag of the shown category `moving` onto the shown category `target`: it takes the target's place (the others
    /// close up). Hidden ones are not in `order` and never move.
    package static func moved(_ order: [String], moving: String, onto target: String) -> [String] {
        guard moving != target, let from = order.firstIndex(of: moving), let to = order.firstIndex(of: target) else { return order }
        var next = order
        next.remove(at: from)
        next.insert(moving, at: to)
        return next
    }
}

/// Codex r1: one ≡ drag in Settings › TV Guide on the iPad: the category it carries and the order previewed while it moves.
/// Only a drag this editor started moves or saves anything, and its end (a drop elsewhere, a cancel) clears the preview,
/// so no stale order is left on screen or saved by a later drop. Pure.
nonisolated package struct GuideCategoryDrag: Equatable, Sendable {
    /// The category this editor's drag carries (nil: none under way).
    private(set) package var item: String?
    /// The shown categories' order while it moves (nil: the account's order is drawn).
    private(set) package var order: [String]?

    /// The ≡ of the shown category `id` is lifted; `shown` is the shown categories' order.
    mutating package func begin(_ id: String, shown: [String]) {
        item = id
        order = shown
    }

    /// The drag passes over the shown category `target`: the dragged one takes its place.
    mutating package func entered(_ target: String, shown: [String]) {
        guard let item else { return }
        order = GuideCategoryColumns.moved(order ?? shown, moving: item, onto: target)
    }

    /// Whether a drop here is this editor's drag under way (any other drop is refused).
    package var accepts: Bool { item != nil }

    /// The drop: the order to save (nil: unchanged, or not this editor's drag). The drag is over either way.
    mutating package func drop(shown: [String]) -> [String]? {
        defer { self = Self() }
        guard item != nil, let order, order != shown else { return nil }
        return order
    }

    /// The drag of `id` ended without a drop here (released outside the editor, or cancelled): the preview goes.
    mutating package func end(_ id: String) {
        guard item == id else { return }
        self = Self()
    }

    package init(item: String? = nil, order: [String]? = nil) {
        self.item = item
        self.order = order
    }
}
