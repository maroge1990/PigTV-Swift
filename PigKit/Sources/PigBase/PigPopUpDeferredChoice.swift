import Foundation

/// 1.12.0 (Codex V1, R2 #8): a pop-up's choice kept for after its close (a player cannot present over the closing card),
/// taken once at the pop-up's dismissal (`afterClose`). A play started from outside (`pigCloseCovers`: a Top Shelf
/// channel, a reminder) drops it, so the close already under way never plays it over that play. It hears the
/// notification itself (as `AppPresenter`), so a test drives it through the dismissal. The Watch/Resume card's choice
/// (`watchAskPopUp`) is one.
@MainActor
final package class PigPopUpDeferredChoice<Choice> {
    /// The choice waiting for the close; nil when none was made or an outside play dropped it.
    private(set) package var choice: Choice?
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?

    package init() {
        observer = NotificationCenter.default.addObserver(forName: .pigCloseCovers, object: nil, queue: nil) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.drop() }
            } else {
                Task { @MainActor in self?.drop() }
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// The viewer chose: kept for the dismissal.
    package func choose(_ choice: Choice) {
        self.choice = choice
    }

    /// An outside play: nothing plays at the dismissal.
    package func drop() {
        choice = nil
    }

    /// The dismissal: the choice, once.
    package func take() -> Choice? {
        defer { choice = nil }
        return choice
    }
}
