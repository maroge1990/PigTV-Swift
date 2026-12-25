import Foundation
import PigBase
#if os(iOS)
import os
import UserNotifications
#endif

// PigTV#626 with C-AD: a "Remind me" asks in the app when the game starts, and the server alerts this device 10 minutes
// before. With the app open one of them is enough: the question.

/// Which game this device asks about by itself, and the alert held back for it meanwhile.
nonisolated package struct ReminderAlerts<Alert> {
    private var game: String?
    private var asked = false
    private var held: Alert?

    package init() {}

    /// A wait for `game` (its C-R card's id) replaces the one before it; `asks`: a "Remind me", not "Watch when it
    /// starts". Nil: none any more. Returns the alert held for another game: nothing else tells of that one now.
    package mutating func wait(for game: String?, asks: Bool) -> Alert? {
        let same = game != nil && game == self.game, alert = held
        self = Self()
        if asks {
            self.game = game
            if same { held = alert }
        }
        return same ? nil : alert
    }

    /// The question has been asked (or there is nothing to ask), or it waits for a new start.
    package mutating func asked(_ asked: Bool) {
        self.asked = asked
        if asked { held = nil }
    }

    /// An alert that arrives with the app open: true, it is not shown. Broadcasts often start well before play, so one for
    /// a game already asked about is not shown either.
    package mutating func holds(_ tap: AlertTap, _ alert: Alert) -> Bool {
        guard let game, tap.gameID == game, tap.count <= 1, ["gameReminder", "gameStarting"].contains(tap.kind) else { return false }
        if !asked { held = alert }
        return true
    }
}

/// The device's own: `AppModel` says what it waits for, the system's delegate (on any thread) asks. Nothing on the Apple TV,
/// which gets no alerts.
nonisolated package enum ReminderAlertGate {
    #if os(iOS)
    private static let state = OSAllocatedUnfairLock(uncheckedState: ReminderAlerts<UNNotificationRequest>())

    package static func wait(for game: String?, asks: Bool) {
        guard let request = state.withLockUnchecked({ $0.wait(for: game, asks: asks) }) else { return }
        // Its words name the start's time, so they still hold. Without the picture: its file is the first showing's.
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return }
        content.attachments = []
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil))
    }

    /// Nothing is waited for, and an alert held back is not wanted either (signed out, or the game is playing).
    package static func drop() { state.withLockUnchecked { $0 = ReminderAlerts() } }

    package static func asked(_ asked: Bool) { state.withLockUnchecked { $0.asked(asked) } }

    package static func holds(_ request: UNNotificationRequest) -> Bool {
        guard let tap = AlertTap(userInfo: request.content.userInfo) else { return false }
        return state.withLockUnchecked { $0.holds(tap, request) }
    }
    #else
    package static func wait(for game: String?, asks: Bool) {}
    package static func drop() {}
    package static func asked(_ asked: Bool) {}
    #endif
}
