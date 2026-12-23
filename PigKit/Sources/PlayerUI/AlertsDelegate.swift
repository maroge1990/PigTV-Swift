#if os(iOS)
import UIKit
import PigState

/// C-AD: Apple's answer to `registerForRemoteNotifications`.
extension PigTVAppDelegate {
    package func application(_ application: UIApplication,
                             didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await AlertCenter.shared.registered(token: deviceToken) }
    }

    package func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AlertCenter.shared.registrationFailed()
    }
}
#endif
