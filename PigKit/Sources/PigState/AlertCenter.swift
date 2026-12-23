import Foundation
import Observation
import PigBase
#if os(iOS)
import UIKit
import UserNotifications
#endif

// C-AD: this device's side of PigTV's alerts. It registers the iPhone or iPad with the server once the person has
// switched alerts on here, keeps the account's switches for Settings › Notifications, and hands a tapped alert to the app.
// The Apple TV registers nothing (the server's contract); there only Remind me is sent.

nonisolated package enum AlertPermission: Equatable, Sendable { case notAsked, denied, allowed }

/// What `AlertCenter` needs from the system, so tests can stand in for it.
@MainActor
package protocol AlertSystem: AnyObject {
    /// The device can show alerts (an iPhone or an iPad).
    var supported: Bool { get }
    var platform: String { get }
    var deviceName: String { get }
    func permission() async -> AlertPermission
    func requestPermission() async -> Bool
    /// Asks Apple for this device's address; it arrives at `AlertCenter.registered(token:)`.
    func register()
    func unregister()
    /// An alert of the app's own (a finished download).
    func post(id: String, title: String, body: String, kind: String)
}

@MainActor @Observable
final package class AlertCenter {
    package static let shared = AlertCenter(system: DeviceAlertSystem(), defaults: .standard)

    package static let installKey = "pigtv.alerts.installId"
    /// The account that switched alerts on for this device: another account signing in starts with them off.
    package static let ownerKey = "pigtv.alerts.owner"
    package static let downloadsKey = "pigtv.alerts.downloads"

    /// The account's switches, from the server. Nil until read (or the server can't send any).
    private(set) package var settings: AlertSettings?
    private(set) package var permission: AlertPermission = .notAsked
    /// This device's own switch.
    private(set) package var deviceOn = false
    /// "Download finished": the app's own alert, so its switch stays on this device.
    package var downloadsOn: Bool {
        didSet { defaults.set(downloadsOn, forKey: Self.downloadsKey) }
    }
    /// Why the last change did not happen, or what a test did.
    package var message: String?
    /// A tapped alert, waiting for the app's root to take it (`takeTap`).
    private(set) package var pendingTap: AlertTap?

    /// Settings › Notifications exists: the server can send, and this device can show.
    package var available: Bool { system.supported && settings?.available == true }

    @ObservationIgnored private let system: any AlertSystem
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var client: APIClient?
    @ObservationIgnored private var user: String?
    @ObservationIgnored private var token: String?
    /// Counts sessions, so an answer that arrives after a sign-out changes nothing.
    @ObservationIgnored private var session = 0

    package init(system: any AlertSystem, defaults: UserDefaults) {
        self.system = system
        self.defaults = defaults
        downloadsOn = defaults.object(forKey: Self.downloadsKey) as? Bool ?? true
    }

    package var installID: String {
        if let stored = defaults.string(forKey: Self.installKey), UUID(uuidString: stored) != nil { return stored }
        return newInstallID()
    }

    private func newInstallID() -> String {
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: Self.installKey)
        return id
    }

    // MARK: The session

    /// Signed in (or back in front): reads the switches, and registers again if this device has alerts on, as the
    /// server asks at every launch.
    package func signedIn(_ client: APIClient, user: String) async {
        if client !== self.client { session &+= 1; settings = nil }
        self.client = client
        self.user = user
        message = nil
        guard client.alertsEnabled else { settings = nil; deviceOn = false; return }
        let session = session
        deviceOn = system.supported && defaults.string(forKey: Self.ownerKey) == user
        await refresh()
        guard session == self.session, deviceOn, settings?.available == true else { return }
        let allowed = await system.permission()
        guard session == self.session else { return }
        permission = allowed
        if allowed == .allowed { system.register() }
    }

    /// Reads the switches again. A failure keeps what was read.
    package func refresh() async {
        guard let client, client.alertsEnabled else { return }
        let session = session
        if system.supported {
            let allowed = await system.permission()
            guard session == self.session else { return }
            permission = allowed
        }
        guard let read = try? await client.alertSettings(), session == self.session else { return }
        settings = read
    }

    /// Signing out: the server is told to stop (without waiting), and Apple's address is dropped here in any case.
    package func signedOut() {
        session &+= 1
        if let client, system.supported, defaults.string(forKey: Self.ownerKey) != nil {
            let id = installID
            Task { try? await client.deleteAlertDevice(id) }
            system.unregister()
        }
        client = nil
        user = nil
        settings = nil
        token = nil
        deviceOn = false
        message = nil
        pendingTap = nil
    }

    // MARK: This device

    package func setDevice(on: Bool) async {
        guard system.supported, client != nil, let user else { return }
        message = nil
        let session = session
        if on {
            let allowed = await system.requestPermission()
            guard session == self.session else { return }
            permission = allowed ? .allowed : .denied
            guard allowed else { return }
            deviceOn = true
            defaults.set(user, forKey: Self.ownerKey)
            system.register()
            return
        }
        deviceOn = false
        defaults.removeObject(forKey: Self.ownerKey)
        let id = installID
        do {
            if let token { _ = try await client?.registerAlertDevice(id, device(token, on: false)) }
            else { try await client?.deleteAlertDevice(id) }
        } catch {
            guard session == self.session else { return }
            message = "Your server didn’t answer, so it may still try to send. This device no longer shows them."
        }
        guard session == self.session else { return }
        system.unregister()
    }

    /// Apple gave this device's address.
    package func registered(token data: Data) async {
        token = AlertDevice.hex(data)
        guard deviceOn, let client, client.alertsEnabled, let token else { return }
        let session = session
        do {
            var answer = try await client.registerAlertDevice(installID, device(token, on: true))
            // `newId`: another account's app holds this id at another address.
            if answer == nil, session == self.session, deviceOn {
                answer = try await client.registerAlertDevice(newInstallID(), device(token, on: true))
            }
            guard session == self.session else { return }
            if let answer { settings = answer } else { message = "Your server can’t send alerts to this device." }
        } catch {
            guard session == self.session else { return }
            message = "This device couldn’t be set up for alerts. PigTV tries again when you next open it."
        }
    }

    package func registrationFailed() {
        guard deviceOn else { return }
        message = "Apple didn’t set this device up for alerts. PigTV tries again when you next open it."
    }

    private func device(_ token: String, on: Bool) -> AlertDevice {
        AlertDevice(token: token, platform: system.platform, name: system.deviceName, on: on)
    }

    // MARK: The account's switches

    /// The switches move at once; a refusal puts them back.
    package func set(kinds ids: [String], on: Bool) async {
        await change(AlertSettingsUpdate(kinds: Dictionary(uniqueKeysWithValues: ids.map { ($0, on) }))) { settings in
            for index in settings.kinds.indices where ids.contains(settings.kinds[index].id) { settings.kinds[index].on = on }
        }
    }

    package func set(quiet: AlertSettingsUpdate.Quiet) async {
        await change(AlertSettingsUpdate(quietHours: quiet)) { settings in
            if let on = quiet.on { settings.quietHours.on = on }
            if let from = quiet.from { settings.quietHours.from = from }
            if let to = quiet.to { settings.quietHours.to = to }
        }
    }

    private func change(_ update: AlertSettingsUpdate, shown: (inout AlertSettings) -> Void) async {
        guard let client, let before = settings else { return }
        message = nil
        var next = before
        shown(&next)
        settings = next
        let session = session
        do {
            let answer = try await client.updateAlertSettings(update)
            guard session == self.session else { return }
            settings = answer
        } catch {
            guard session == self.session else { return }
            await refresh()
            if session == self.session { message = "That change didn’t reach your server. Try again." }
        }
    }

    package func sendTest() async {
        guard let client else { return }
        message = nil
        let session = session
        let result = try? await client.testAlertDevice(installID)
        guard session == self.session else { return }
        message = Self.testMessage(result)
        if result?.reason == "registerAgain" { system.register() }
    }

    nonisolated package static func testMessage(_ result: AlertTestResult?) -> String {
        guard let result else { return "The test couldn’t be sent. Try again." }
        if result.sent { return "Sent. It should arrive in a few seconds." }
        switch result.reason {
        case "unavailable": return "Your server has no key for sending alerts."
        case "notReached": return "Your server couldn’t reach Apple, or Apple didn’t accept its key."
        case "registerAgain": return "Apple had an old address for this device. Try again in a moment."
        default: return "Apple refused the test."
        }
    }

    // MARK: Remind me

    /// Remind me for a game still to come, kept by the server for the account. Best effort: the app's own "watch when it
    /// starts" works with or without it.
    package func remind(gameID: String, on: Bool) async {
        guard let client, client.alertsEnabled, settings?.available == true else { return }
        let session = session
        guard let answer = try? await client.setAlertReminder(gameID: gameID, on: on), session == self.session else { return }
        settings = answer
    }

    // MARK: Taps and the app's own alerts

    package func received(_ tap: AlertTap) { pendingTap = tap }

    package func takeTap() -> AlertTap? {
        defer { pendingTap = nil }
        return pendingTap
    }

    /// A download finished. Nothing of the recording is named: a title can give a result away on a locked screen.
    package func downloadFinished(_ key: String, inFront: Bool) {
        guard system.supported, !inFront, downloadsOn, defaults.string(forKey: Self.ownerKey) != nil else { return }
        system.post(id: "download:\(key)", title: "Download finished", body: "It’s ready to watch offline.",
                    kind: "downloadFinished")
    }
}
