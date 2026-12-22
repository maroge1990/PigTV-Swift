import Foundation

/// Mac gate (1.18.1, Codex check of 660): where focus goes on the TV when a page's Undo toast ends. The toast takes focus
/// when it appears; when it goes, the focus engine falls to the tab bar unless the page puts it back. A page saves, at the
/// removal, which toast it was, what was removed and the neighbour chosen; at the toast's end it puts focus back only for
/// its own toast and only when the toast's Undo still had focus (the viewer had not moved on): on the item Undo brought
/// back, else the neighbour, else the nearest item still shown.
nonisolated package enum FocusAfterToast {
    package struct Saved: Equatable, Sendable {
        package let toast: UUID
        package let removed: String
        /// The neighbour chosen at the removal; nil when nothing else was left.
        package let target: String?
        /// The items in order when it was removed.
        package let order: [String]

        package init(toast: UUID, removed: String, target: String?, order: [String]) {
            self.toast = toast
            self.removed = removed
            self.target = target
            self.order = order
        }
    }

    /// nil: leave focus where it is. After Undo: the item it brought back, else the neighbour; else the neighbour; else
    /// the nearest item still shown (around the first choice), else the first shown.
    package static func target(_ saved: Saved?, toast: UUID, undone: Bool, hadFocus: Bool, shown: [String]) -> String? {
        guard let saved, saved.toast == toast, hadFocus, !shown.isEmpty else { return nil }
        let choices = (undone ? [saved.removed, saved.target] : [saved.target]).compactMap { $0 }
        if let chosen = choices.first(where: shown.contains) { return chosen }
        let want = choices.first ?? saved.removed
        let present = Set(shown)
        if let index = saved.order.firstIndex(of: want) {
            if let next = saved.order[(index + 1)...].first(where: present.contains) { return next }
            if let previous = saved.order[..<index].last(where: present.contains) { return previous }
        }
        return shown.first
    }
}
