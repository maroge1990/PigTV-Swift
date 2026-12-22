import SwiftUI
import Observation


/// Work that must finish once started, even if the app goes to the background meanwhile (an Undo's committed call):
/// it runs as a background task, ended when the work is done or the system's time runs out.
@MainActor
package enum BackgroundWork {
    @MainActor private final class Token { var id = UIBackgroundTaskIdentifier.invalid }

    package static func run(_ name: String, _ work: @escaping @MainActor () async -> Void) {
        let token = Token()
        token.id = UIApplication.shared.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated { end(token) }
        }
        Task { @MainActor in
            await work()
            end(token)
        }
    }

    private static func end(_ token: Token) {
        guard token.id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(token.id)
        token.id = .invalid
    }
}

/// #49 (maroge1990/PigTV#280): something to do once an event has happened (a page has closed, a step has appeared), in
/// place of a guessed wait for it. Pure.
nonisolated package struct PendingUntil<Value: Equatable & Sendable>: Equatable, Sendable {
    private(set) package var value: Value?

    /// Asks for `value` once the event comes (a newer request replaces it).
    mutating package func request(_ value: Value) { self.value = value }

    /// The event came: what was asked for, once.
    mutating package func take() -> Value? {
        defer { value = nil }
        return value
    }

    /// The event for `value` came (a step appeared): true, once, when that is what was asked for.
    mutating package func take(when appeared: Value) -> Bool {
        guard value == appeared else { return false }
        value = nil
        return true
    }

    package init(value: Value? = nil) {
        self.value = value
    }
}
