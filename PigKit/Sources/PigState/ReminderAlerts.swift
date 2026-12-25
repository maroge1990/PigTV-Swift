import Foundation
import PigBase
#if os(iOS)
import os
import UserNotifications
#endif

// PigTV#626 with C-AD: a "Remind me" asks in the app when the game starts, and the server alerts this device 10 minutes
// before. With the app open one of them is enough: the question.

/// Which game this device asks about by itself, and the alert held back for it until that is answered.
nonisolated package struct ReminderAlerts<Alert> {
    private enum Question { case due(Date), shown, answered }
    private var game: String?
    private var question = Question.answered
    private var held: Alert?

    /// An alert waits at most this long for the question: a channel that joins the game late asks too late to be the only one.
    package static var window: TimeInterval { 15 * 60 }
    /// A start put back by this much is alerted again by the server.
    package static var again: TimeInterval { 30 * 60 }

    package init() {}

    /// A wait for `game` (its C-R card's id) replaces the one before it; `asks`: a "Remind me", not "Watch when it
    /// starts". Nil: none any more. Returns the alert held for another game, or for one never asked about: nothing else
    /// tells of it now.
    package mutating func wait(for game: String?, asks: Bool) -> Alert? {
        let same = game != nil && game == self.game, alert = held
        self = Self()
        if asks {
            self.game = game
            question = .shown // until `due` says when: nothing is lost in between
            if same { held = alert }
        }
        return same ? nil : alert
    }

    /// The question comes then. An alert held for a start since put back would name the old time.
    package mutating func due(_ date: Date) {
        if case .due(let before) = question, date.timeIntervalSince(before) >= Self.again { held = nil }
        question = .due(date)
    }

    /// It is on screen: until it is answered, an alert held back may still be needed (the device locked, nobody there).
    package mutating func shown() { question = .shown }

    package mutating func answered() {
        question = .answered
        held = nil
    }

    /// An alert that arrives with the app open: true, it is not shown. Broadcasts often start well before play, so one for
    /// a game already asked about is not shown either.
    package mutating func holds(_ tap: AlertTap, _ alert: Alert, now: Date = Date()) -> Bool {
        guard let game, tap.gameID == game, tap.count <= 1, ["gameReminder", "gameStarting"].contains(tap.kind) else { return false }
        switch question {
        case .due(let date) where date.timeIntervalSince(now) > Self.window: return false
        case .due, .shown: held = alert
        case .answered: break
        }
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
        // Its words name the start's time. Without the picture: its file is the first showing's.
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return }
        content.attachments = []
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil))
    }

    /// Nothing is waited for, and an alert held back is not wanted either: signed out, the game plays or is off.
    package static func drop() { state.withLockUnchecked { $0 = ReminderAlerts() } }

    package static func due(_ date: Date) { state.withLockUnchecked { $0.due(date) } }
    package static func shown() { state.withLockUnchecked { $0.shown() } }
    package static func answered() { state.withLockUnchecked { $0.answered() } }

    package static func holds(_ request: UNNotificationRequest) -> Bool {
        guard let tap = AlertTap(userInfo: request.content.userInfo) else { return false }
        return state.withLockUnchecked { $0.holds(tap, request) }
    }
    #else
    package static func wait(for game: String?, asks: Bool) {}
    package static func drop() {}
    package static func due(_ date: Date) {}
    package static func shown() {}
    package static func answered() {}
    #endif
}
