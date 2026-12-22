import Foundation
import PigBase

/// 1.12.0 Codex V2: the close of the Guide's long-press menu and the item's next step waiting behind it. Every close
/// plays the shared close first (`ProgrammeMenu.dismiss`); an item that worked queues its next step (a card, a page, a
/// play) to run once that close has played. An outside play (a Top Shelf link, a timer) during the close drops that step:
/// the outside play is what happens next. Before, the step was held by the close's own task, so the outside play's
/// close (already under way, so it did nothing) could not stop it opening a card or page over the new play.
@MainActor
final package class ProgrammeMenuClose {
    /// A close is playing (or has played): no other close and no other item.
    private(set) package var closing = false
    private var next: (@MainActor () -> Void)?

    /// Starts the close with the step to run after it. False when a close is already playing (that one wins: `then`
    /// is not kept).
    package func begin(then: (@MainActor () -> Void)?) -> Bool {
        guard !closing else { return false }
        closing = true
        next = then
        return true
    }

    /// An outside play: the queued step never runs.
    package func dropPending() {
        next = nil
    }

    /// The close has played: the queued step, at most once.
    package func finish() -> (@MainActor () -> Void)? {
        defer { next = nil }
        return next
    }

    package init() {}
}
