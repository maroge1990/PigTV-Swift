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
    /// Takes down this app's alerts, shown and waiting.
    func clear()
    /// An alert of the app's own (a finished download).
    func post(id: String, title: String, body: String, kind: String)
}

@MainActor @Observable
final package class AlertCenter {
    package static let shared = AlertCenter(system: DeviceAlertSystem(), defaults: .standard)

    package static let installKey = "pigtv.alerts.installId"
    /// The account (server and account number) that switched alerts on for this device: any other starts with them off.
    package static let ownerKey = "pigtv.alerts.owner"
    package static let downloadsKey = "pigtv.alerts.downloads"
    /// Registrations the server has not yet confirmed removing: install id to account. Sent again when it signs in.
    package static let staleKey = "pigtv.alerts.stale"
    /// The account whose registration the server has accepted and not since been told to drop.
    package static let registeredKey = "pigtv.alerts.registered"
    /// The number of the last write of this device's registration; the server refuses an older one than it has seen.
    package static let numberKey = "pigtv.alerts.number"
    /// Whose sign-in this device holds (none after a sign-out), for what happens before the session is restored.
    package static let sessionKey = "pigtv.alerts.session"

    /// The account's switches, from the server. Nil until read (or the server can't send any).
    private(set) package var settings: AlertSettings?
    private(set) package var permission: AlertPermission = .notAsked
    /// This device's own switch.
    private(set) package var deviceOn = false
    /// The server has accepted this device's registration in this session.
    private(set) package var confirmed = false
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
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var token: String?
    /// Counts sessions, so an answer that arrives after a sign-out changes nothing.
    @ObservationIgnored private var session = 0
    /// The last of the writes to the server: each waits for the one before, so they arrive in the order made.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    /// The server's last word on the switches, and how many changes of them are still on their way.
    @ObservationIgnored private var read: AlertSettings?
    @ObservationIgnored private var unsent = 0
    @ObservationIgnored private var changes = 0
    /// Counts this device's switch going on or off, so an answer for an earlier registration confirms nothing.
    @ObservationIgnored private var switching = 0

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

    private var stale: [String: String] {
        get { defaults.dictionary(forKey: Self.staleKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.staleKey) }
    }

    nonisolated package static func scope(server: URL, account: Int) -> String { "\(server.absoluteString)#\(account)" }

    /// Each write's number: the time in milliseconds, and always above the last.
    private func nextNumber() -> Int {
        let now = Self.milliseconds, stored = defaults.integer(forKey: Self.numberKey)
        // One left far ahead (the clock was once years out, or a wrong answer) starts again from the clock.
        let number = stored < Self.furthest(from: now) ? max(stored + 1, now) : now
        defaults.set(number, forKey: Self.numberKey)
        return number
    }

    /// The server has seen a higher number than this device's: the count goes on from there.
    private func raiseNumber(to seen: Int) {
        if seen > defaults.integer(forKey: Self.numberKey), seen < Self.furthest(from: Self.milliseconds) { defaults.set(seen, forKey: Self.numberKey) }
    }

    private static var milliseconds: Int { Int(Date().timeIntervalSince1970 * 1000) }
    /// Ten years on: no count is further ahead than this (the server refuses one that is).
    private static func furthest(from now: Int) -> Int { now + 10 * 365 * 24 * 60 * 60 * 1000 }

    /// This registration's id is used no more: written down as one for the server to remove before anything is sent,
    /// so closing the app part way loses nothing. The next registration has a new id.
    @discardableResult
    private func retire() -> String? {
        guard let id = defaults.string(forKey: Self.installKey) else { return nil }
        if let account = defaults.string(forKey: Self.ownerKey) ?? owner { stale[id] = account }
        defaults.removeObject(forKey: Self.installKey)
        defaults.removeObject(forKey: Self.registeredKey)
        return id
    }

    private func queued<T: Sendable>(_ work: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let before = lastWrite
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        lastWrite = Task { _ = await task.value }
        return task
    }

    // MARK: The session

    /// Signed in: reads the switches, and registers again if this device has alerts on, as the server asks at every
    /// launch.
    package func signedIn(_ client: APIClient) async {
        if client !== self.client { newSession() }
        self.client = client
        owner = client.accountID.map { Self.scope(server: client.address.url, account: $0) }
        defaults.set(owner, forKey: Self.sessionKey)
        message = nil
        // Another account or server than the one that switched alerts on: that registration ends here.
        if system.supported, let held = defaults.string(forKey: Self.ownerKey), held != owner, retire() != nil {
            system.unregister()
            system.clear()
        }
        guard client.alertsEnabled, let owner else { settings = nil; deviceOn = false; return }
        deviceOn = system.supported && defaults.string(forKey: Self.ownerKey) == owner
        for (id, account) in stale where account == owner { _ = queued { await self.remove(id, with: client) } }
        await refresh()
    }

    /// Reads the switches again (at sign-in and each time the app comes to the front), and registers this device if
    /// its alerts are on and the server has not accepted it yet. A failure keeps what was read.
    package func refresh() async {
        guard let client, client.alertsEnabled else { return }
        let session = session
        if system.supported {
            let allowed = await system.permission()
            guard session == self.session else { return }
            permission = allowed
            if allowed != .allowed { confirmed = false }
        }
        let before = changes
        let quiet = unsent == 0
        let answer = try? await client.alertSettings()
        guard session == self.session else { return }
        // A read that crossed a change of the switches says nothing about it.
        if let answer, quiet, unsent == 0, before == changes { take(answer) }
        if deviceOn, !confirmed, permission == .allowed, settings?.available == true { system.register() }
    }

    private func take(_ answer: AlertSettings) {
        read = answer
        if unsent == 0 { settings = answer }
    }

    private func newSession() {
        session &+= 1
        settings = nil
        read = nil
        unsent = 0
        confirmed = false
    }

    /// The session ends (Sign out, or the server refusing the saved sign-in): the server is told to stop, without
    /// waiting, and in any case Apple's address is dropped, the alerts on screen are taken down and the next
    /// registration has a new id, so nothing sent for this one does anything afterwards.
    package func signedOut() {
        let client = client
        newSession()
        if system.supported {
            if let id = retire(), let client, stale[id] == owner { _ = queued { await self.remove(id, with: client) } }
            system.unregister() // whether or not there was an id left to retire
            system.clear()
        }
        self.client = nil
        owner = nil
        defaults.removeObject(forKey: Self.sessionKey)
        token = nil
        deviceOn = false
        message = nil
        pendingTap = nil
    }

    private func remove(_ id: String, with client: APIClient) async {
        do { try await client.deleteAlertDevice(id, number: nextNumber()) }
        catch PigTVError.http(404) {}
        catch { return }
        stale[id] = nil
    }

    // MARK: This device

    package func setDevice(on: Bool) async {
        guard system.supported, let client, let owner else { return }
        message = nil
        let session = session
        if on {
            let allowed = await system.requestPermission()
            guard session == self.session else { return }
            permission = allowed ? .allowed : .denied
            guard allowed else { return }
            switching &+= 1
            deviceOn = true
            confirmed = false
            defaults.set(owner, forKey: Self.ownerKey)
            _ = installID // made now, so a sign-out before Apple answers still retires it
            system.register()
            return
        }
        switching &+= 1
        let off = switching
        deviceOn = false
        confirmed = false
        let id = retire()
        defaults.removeObject(forKey: Self.ownerKey)
        system.unregister() // at once: a sign-out while the server is being told must not leave it registered
        var told = true
        if let id {
            told = await queued { () -> Bool in
                await self.remove(id, with: client)
                return self.stale[id] == nil
            }.value
        }
        guard session == self.session, off == switching else { return }
        if !told { message = "Your server didn’t answer, so it may still try to send. This device no longer shows them." }
    }

    /// Apple gave this device's address.
    package func registered(token data: Data) async {
        token = AlertDevice.hex(data)
        guard deviceOn, let client, client.alertsEnabled, let token else { return }
        let session = session
        let switched = switching
        let plain = device(token, on: true)
        let result = await queued { () -> Result<AlertSettings?, any Error>? in
            // Checked as it is sent: a sign-out or the switch going off meanwhile sends nothing.
            guard session == self.session, switched == self.switching, self.deviceOn else { return nil }
            var device = plain
            var id = self.installID
            do {
                // Once more for each of the two things the server can ask to be put right.
                for _ in 0..<3 {
                    device.number = self.nextNumber()
                    switch try await client.registerAlertDevice(id, device) {
                    case .registered(let settings): return .success(settings)
                    case .idTaken: id = self.newInstallID() // another account's app holds it, at another address
                    case .behind(let seen): self.raiseNumber(to: seen)
                    }
                    guard session == self.session, switched == self.switching, self.deviceOn else { return nil }
                }
                return .success(nil)
            } catch { return .failure(error) }
        }.value
        guard let result, session == self.session, switched == switching, deviceOn else { return }
        switch result {
        case .success(let answer?):
            confirmed = true
            defaults.set(owner, forKey: Self.registeredKey)
            take(answer)
        case .success(nil):
            confirmed = false
            message = "Your server can’t send alerts to this device."
        case .failure:
            confirmed = false
            // Until a registration of this account's has arrived, the server may still hold this address for one that
            // has left the phone: the device is not reachable meanwhile. One that has arrived replaced that, so a
            // later failure (a server restarting) leaves its alerts coming.
            if defaults.string(forKey: Self.registeredKey) != owner { system.unregister() }
            message = "This device couldn’t be set up for alerts. PigTV tries again when you next open it."
        }
    }

    package func registrationFailed() {
        guard deviceOn else { return }
        confirmed = false
        message = "Apple didn’t set this device up for alerts. PigTV tries again when you next open it."
    }

    private func device(_ token: String, on: Bool) -> AlertDevice {
        AlertDevice(token: token, platform: system.platform, name: system.deviceName, on: on)
    }

    // MARK: The account's switches

    /// The switches move at once; a refusal puts them back to what the server last said.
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
        guard let client, var next = settings else { return }
        message = nil
        shown(&next)
        settings = next
        let session = session
        unsent += 1
        changes += 1
        let result = await queued { () -> Result<AlertSettings, any Error>? in
            guard session == self.session else { return nil }
            do { return .success(try await client.updateAlertSettings(update)) } catch { return .failure(error) }
        }.value
        guard let result, session == self.session else { return }
        unsent -= 1
        switch result {
        case .success(let answer):
            take(answer)
        case .failure:
            message = "That change didn’t reach your server. Try again."
            guard unsent == 0 else { return }
            settings = read
            await refresh()
        }
    }

    package func sendTest() async {
        guard let client else { return }
        message = nil
        let session = session
        let switched = switching
        let result = try? await client.testAlertDevice(installID)
        guard session == self.session, switched == switching else { return }
        message = Self.testMessage(result)
        if result?.reason == "registerAgain" { confirmed = false; system.register() }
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

    /// The server sends this account alerts (the Apple TV reads this too, for Remind me on the account's phones).
    package var serverSends: Bool { settings?.available == true }

    /// The server may send them: it has alerts and has not said it can't (its switches may not be read yet).
    package var serverMaySend: Bool { client?.alertsEnabled == true && settings?.available != false }

    /// Remind me for a game still to come, kept by the server for the account. False: the server may send alerts and did
    /// not save this one. The app's own "watch when it starts" works with or without it.
    @discardableResult
    package func remind(gameID: String, on: Bool) async -> Bool {
        guard let client, client.alertsEnabled else { return true }
        let session = session
        let result = await queued { () -> Result<AlertSettings, any Error>? in
            guard session == self.session else { return nil }
            do { return .success(try await client.setAlertReminder(gameID: gameID, on: on)) } catch { return .failure(error) }
        }.value
        guard let result, session == self.session else { return true }
        switch result {
        case .success(let answer): take(answer); return true
        case .failure: return !serverMaySend
        }
    }

    // MARK: Taps and the app's own alerts

    package func received(_ tap: AlertTap) { pendingTap = tap }

    /// What a tapped alert may do for the account now signed in (`account`, `scope`). One sent to another registration
    /// of this device, or for another account or server than switched alerts on, does nothing; one that names no
    /// registration only opens a page.
    package func admit(_ tap: AlertTap, account: String) -> AlertTap? {
        guard let recipient = tap.recipient else {
            var open = tap
            open.action = .open
            return open
        }
        return recipient == defaults.string(forKey: Self.installKey)
            && account == defaults.string(forKey: Self.ownerKey) ? tap : nil
    }

    package func takeTap() -> AlertTap? {
        defer { pendingTap = nil }
        return pendingTap
    }

    /// A download finished. Nothing of the recording is named: a title can give a result away on a locked screen.
    package func downloadFinished(_ key: String, inFront: Bool) {
        guard system.supported, !inFront, downloadsOn, let held = defaults.string(forKey: Self.ownerKey),
              defaults.string(forKey: Self.sessionKey) == held else { return }
        system.post(id: "download:\(key)", title: "Download finished", body: "It’s ready to watch offline.",
                    kind: "downloadFinished")
    }
}
