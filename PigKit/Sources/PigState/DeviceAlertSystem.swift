import Foundation
import PigBase
#if os(iOS)
import UIKit
import UserNotifications
#endif

/// The real iPhone and iPad; on the Apple TV nothing is supported.
@MainActor
final package class DeviceAlertSystem: AlertSystem {
    package init() {}

    nonisolated package static func namesTestService(_ profile: String) -> Bool {
        guard let key = profile.range(of: "<key>aps-environment</key>") else { return false }
        return profile[key.upperBound...].drop { $0.isWhitespace }.hasPrefix("<string>development</string>")
    }

    #if os(iOS)
    /// Not on a copy installed from Xcode: Apple gives it a test address, which the server's sender can't use.
    package let supported = !DeviceAlertSystem.installedByDeveloper
    package var platform: String { PadIdiom.isPad ? "iPad" : "iPhone" }
    package var deviceName: String { UIDevice.current.name }

    package func permission() async -> AlertPermission {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { @Sendable settings in
                let answer: AlertPermission = switch settings.authorizationStatus {
                case .notDetermined: .notAsked
                case .denied: .denied
                default: .allowed
                }
                continuation.resume(returning: answer)
            }
        }
    }

    package func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    package func register() { UIApplication.shared.registerForRemoteNotifications() }
    package func unregister() { UIApplication.shared.unregisterForRemoteNotifications() }

    package func clear() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    /// A TestFlight or App Store copy carries no profile; a developer's carries one naming Apple's test service.
    nonisolated private static var installedByDeveloper: Bool {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1) else { return false }
        return namesTestService(text)
    }

    package func post(id: String, title: String, body: String, kind: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["pigtv": ["kind": kind]]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
    #else
    package var supported: Bool { false }
    package var platform: String { "" }
    package var deviceName: String { "" }
    package func permission() async -> AlertPermission { .denied }
    package func requestPermission() async -> Bool { false }
    package func register() {}
    package func unregister() {}
    package func clear() {}
    package func post(id: String, title: String, body: String, kind: String) {}
    #endif
}

#if os(iOS)
/// The buttons on each `category` of alert, and what a tap or a button asks for.
nonisolated package enum AlertButtons {
    /// category → its buttons, in order.
    package static let categories: [String: [AlertTap.Action]] = [
        "GAME_WATCH_RECORD": [.watch, .record],
        "GAME_WATCH": [.watch],
        "RECORDING_READY": [.play],
    ]

    package static func title(_ action: AlertTap.Action) -> String {
        switch action {
        case .watch: "Watch"
        case .record: "Record"
        case .play: "Play"
        case .open: "Open"
        }
    }
}

/// The system's delegate for alerts, set at launch so a tap that opens the app is heard.
final package nonisolated class AlertResponses: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private static let shared = AlertResponses()

    @MainActor package static func activate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = shared
        center.setNotificationCategories(Set(AlertButtons.categories.map { id, actions in
            UNNotificationCategory(identifier: id, actions: actions.map {
                UNNotificationAction(identifier: $0.rawValue, title: AlertButtons.title($0), options: [.foreground])
            }, intentIdentifiers: [])
        }))
    }

    /// Shown while the app is open too, but for a game the app itself is about to ask about (`ReminderAlerts`).
    package func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(ReminderAlertGate.holds(notification.request) ? [] : [.banner, .list, .sound])
    }

    package func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                        withCompletionHandler completionHandler: @escaping () -> Void) {
        let identifier = response.actionIdentifier
        if identifier != UNNotificationDismissActionIdentifier,
           let tap = AlertTap(userInfo: response.notification.request.content.userInfo,
                              action: AlertTap.Action(rawValue: identifier) ?? .open) {
            Task { @MainActor in AlertCenter.shared.received(tap) }
        }
        completionHandler()
    }
}
#endif
