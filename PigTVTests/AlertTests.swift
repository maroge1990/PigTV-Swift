import XCTest
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore
#if os(iOS)
import UserNotifications
#endif

/// C-AD: the app's side of PigTV's alerts: the payload and where it lands, the page's rows, and registering this device.
@MainActor
final class AlertTests: XCTestCase {
    private final class FakeSystem: AlertSystem {
        var supported = true
        var platform = "iPhone"
        var deviceName = "iPhone"
        var allow = true
        private(set) var registrations = 0
        private(set) var unregistrations = 0
        private(set) var posted: [String] = []
        func permission() async -> AlertPermission { allow ? .allowed : .denied }
        func requestPermission() async -> Bool { allow }
        func register() { registrations += 1 }
        func unregister() { unregistrations += 1 }
        private(set) var clears = 0
        func clear() { clears += 1 }
        func post(id: String, title: String, body: String, kind: String) { posted.append(body) }
    }

    private nonisolated static let settings = #"{"available":true,"kinds":[{"id":"gameStarting","group":"sport","on":true},{"id":"providerDown","group":"server","on":false},{"id":"diskLow","group":"server","on":true}],"quietHours":{"on":true,"from":"22:00","to":"07:00"},"devices":[],"reminders":[]}"#

    private func server(deviceStatus: Locked<[Int]> = Locked([])) throws -> LocalHTTPServer {
        try LocalHTTPServer { request in
            if request.method == "PUT", request.path.hasPrefix("/api/alerts/devices/") {
                var waiting = deviceStatus.value
                if !waiting.isEmpty {
                    let status = waiting.removeFirst()
                    deviceStatus.value = waiting
                    return .json(#"{"error":"no","code":"newId"}"#, status: status)
                }
            }
            return .json(Self.settings)
        }
    }

    private func client(_ server: LocalHTTPServer, alerts: Bool = true, account: Int = 1) throws -> APIClient {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"4.17.1","apiVersion":1,"features":{"library":true\#(alerts ? #","alerts":true"# : "")}}"#.utf8))
        return APIClient(address: try ServerAddress(server.baseURL), token: "t", info: info, accountID: account)
    }

    private func defaults() -> UserDefaults {
        let name = "AlertTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    private func devicePuts(_ server: LocalHTTPServer) -> [LocalHTTPServer.Request] {
        server.requests.filter { $0.method == "PUT" && $0.path.hasPrefix("/api/alerts/devices/") }
    }

    /// A cover left up hides the player a tapped alert opens, which is then given up.
    func testTheDownloadsCoversCloseForAPlayFromOutside() throws {
        let downloads = try SourceFiles.text("RecordingDownloadsView.swift")
        let root = try SourceFiles.text("ContentView.swift")
        XCTAssertTrue(downloads.contains(".closesForOutsidePlay { playing = nil }"))
        XCTAssertTrue(root.contains(".closesForOutsidePlay { offlineDownloads = nil }"))
    }

    func testADownloadAfterSigningOutIsNotToldButOneBeforeTheSessionIsBackIs() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let store = defaults()
        let center = AlertCenter(system: system, defaults: store)
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        AlertCenter(system: system, defaults: store).downloadFinished("a", inFront: false) // woken for the download
        XCTAssertEqual(system.posted.count, 1)
        center.signedOut()
        center.downloadFinished("b", inFront: false)
        AlertCenter(system: system, defaults: store).downloadFinished("c", inFront: false)
        XCTAssertEqual(system.posted.count, 1)
    }

    func testAPayloadIsRead() {
        let userInfo: [AnyHashable: Any] = ["pigtv": ["kind": "gameStarting", "gameId": "afl:1+2", "to": "abc"]]
        let tap = AlertTap(userInfo: userInfo, action: .record)
        XCTAssertEqual(tap?.destination, .game("afl:1+2"))
        XCTAssertEqual(tap?.recipient, "abc")
        XCTAssertEqual(tap?.action, .record)
        XCTAssertNil(AlertTap(userInfo: ["aps": [:]]))
    }

    func testOnlyThisRegistrationsAndAccountsAlertsAct() async throws {
        let server = try server()
        defer { server.stop() }
        let center = AlertCenter(system: FakeSystem(), defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let mine = center.installID
        let account = AlertCenter.scope(server: try ServerAddress(server.baseURL).url, account: 1)
        let other = AlertCenter.scope(server: try ServerAddress(server.baseURL).url, account: 2)
        let tap = AlertTap(kind: "recordingReady", recordingID: 1, action: .play, recipient: mine)
        XCTAssertEqual(center.admit(tap, account: account)?.action, .play)
        XCTAssertNil(center.admit(tap, account: other))
        XCTAssertNil(center.admit(AlertTap(kind: "recordingReady", recordingID: 1, action: .play, recipient: "another"), account: account))
        XCTAssertEqual(center.admit(AlertTap(kind: "recordingReady", recordingID: 1, action: .play), account: account)?.action, .open)
        await center.setDevice(on: false)
        XCTAssertNil(center.admit(tap, account: account))
    }

    func testSwitchingOffOrChangingAccountRetiresTheId() async throws {
        let server = try server()
        defer { server.stop() }
        let store = defaults()
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: store)
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let first = center.installID
        await center.setDevice(on: false)
        XCTAssertNotEqual(center.installID, first)
        XCTAssertTrue(server.requests.contains { $0.method == "DELETE" })

        await center.setDevice(on: true)
        let second = center.installID
        await center.signedIn(try client(server, account: 2))
        XCTAssertNotEqual(center.installID, second)
        XCTAssertEqual(store.dictionary(forKey: AlertCenter.staleKey)?[second] as? String,
                       AlertCenter.scope(server: try ServerAddress(server.baseURL).url, account: 1))
    }

    func testAFailedRegistrationLeavesTheDeviceUnreachable() async throws {
        let server = try LocalHTTPServer { request in
            request.method == "PUT" ? .json(#"{"error":"no"}"#, status: 500) : .json(Self.settings)
        }
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        await center.registered(token: Data([1]))
        XCTAssertEqual(system.unregistrations, 1)
        XCTAssertFalse(center.confirmed)
    }

    func testAFailureAfterAnAcceptedRegistrationKeepsItsAlerts() async throws {
        let puts = Locked<[Int]>([200, 500])
        let server = try LocalHTTPServer { request in
            guard request.method == "PUT" else { return .json(Self.settings) }
            var waiting = puts.value
            let status = waiting.isEmpty ? 200 : waiting.removeFirst()
            puts.value = waiting
            return .json(Self.settings, status: status)
        }
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        await center.registered(token: Data([1]))
        await center.registered(token: Data([1]))
        XCTAssertFalse(center.confirmed)
        XCTAssertEqual(system.unregistrations, 0)
    }

    func testSigningOutWhileSwitchingOffStillUnregisters() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let off = Task { await center.setDevice(on: false) }
        await Task.yield()
        center.signedOut()
        XCTAssertGreaterThanOrEqual(system.unregistrations, 1)
        await off.value
    }

    func testACountThatHasFallenBehindCarriesOnFromTheServers() async throws {
        let puts = Locked<Int>(0)
        let ahead = Int(Date().timeIntervalSince1970 * 1000) + 7 * 24 * 60 * 60 * 1000
        let server = try LocalHTTPServer { request in
            guard request.method == "PUT" else { return .json(Self.settings) }
            puts.value += 1
            return puts.value == 1 ? .json(#"{"error":"no","code":"stale","seq":\#(ahead)}"#, status: 409) : .json(Self.settings)
        }
        defer { server.stop() }
        let store = defaults()
        let center = AlertCenter(system: FakeSystem(), defaults: store)
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        await center.registered(token: Data([1]))
        XCTAssertTrue(center.confirmed)
        XCTAssertEqual(devicePuts(server).count, 2)
        XCTAssertGreaterThan(store.integer(forKey: AlertCenter.numberKey), ahead)
    }

    func testAnAbsurdCountIsIgnored() async throws {
        let puts = Locked<Int>(0)
        let server = try LocalHTTPServer { request in
            guard request.method == "PUT" else { return .json(Self.settings) }
            puts.value += 1
            return puts.value == 1 ? .json(#"{"error":"no","code":"stale","seq":9000000000000000}"#, status: 409) : .json(Self.settings)
        }
        defer { server.stop() }
        let store = defaults()
        store.set(Int.max - 5, forKey: AlertCenter.numberKey) // left by an earlier wrong clock
        let center = AlertCenter(system: FakeSystem(), defaults: store)
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        await center.registered(token: Data([1]))
        XCTAssertTrue(center.confirmed)
        XCTAssertLessThan(store.integer(forKey: AlertCenter.numberKey), 9_000_000_000_000)
    }

    func testAHeldAlertWaitsForTheAppAndItsSession() {
        var gate = LinkGate()
        let tap = AlertTap(kind: "diskLow")
        XCTAssertFalse(gate.arrived(tap, session: 1))
        XCTAssertNil(gate.releaseTap(session: 1))
        _ = gate.sceneChanged(active: true, session: 1)
        XCTAssertEqual(gate.releaseTap(session: 1), tap)
        _ = gate.sceneChanged(active: false, session: 1)
        XCTAssertFalse(gate.arrived(tap, session: 1))
        _ = gate.sceneChanged(active: true, session: 2)
        XCTAssertNil(gate.releaseTap(session: 2))
    }

    func testNoRegistrationFollowsTheSignOut() async throws {
        let server = try server()
        defer { server.stop() }
        let center = AlertCenter(system: FakeSystem(), defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let registering = Task { await center.registered(token: Data([1])) }
        await Task.yield()
        center.signedOut()
        await registering.value
        for _ in 0..<200 where !server.requests.contains(where: { $0.method == "DELETE" }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        let writes = server.requests.filter { $0.path.hasPrefix("/api/alerts/devices/") }.map(\.method)
        XCTAssertEqual(writes.last, "DELETE")
    }

    func testSigningOutTakesTheAlertsDownAndChangesTheID() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let before = center.installID
        center.signedOut()
        XCTAssertEqual(system.clears, 1)
        XCTAssertNotEqual(center.installID, before)
    }

    func testTheRefusedRegistrationsCodeDecides() async throws {
        let server = try LocalHTTPServer { _ in .json(#"{"error":"no","code":"unavailable"}"#, status: 409) }
        defer { server.stop() }
        let client = try client(server)
        do {
            _ = try await client.registerAlertDevice(UUID().uuidString, AlertDevice(token: "00", platform: "iPhone", name: "i", on: true))
            XCTFail("only `newId` asks for another id")
        } catch {}
        XCTAssertEqual(server.requests.count, 1)
    }

    func testADevelopersCopyIsToldApart() {
        XCTAssertTrue(DeviceAlertSystem.namesTestService("<key>aps-environment</key>\n\t<string>development</string>"))
        XCTAssertFalse(DeviceAlertSystem.namesTestService("<key>aps-environment</key>\n\t<string>production</string>"))
        XCTAssertFalse(DeviceAlertSystem.namesTestService(""))
    }

    func testWhereEachKindLands() {
        XCTAssertEqual(AlertTap(kind: "recordingReady", recordingID: 7).destination, .recording(7))
        XCTAssertEqual(AlertTap(kind: "recordingReady", recordingID: 7, count: 2).destination, .tab("recordings"))
        XCTAssertEqual(AlertTap(kind: "gameStarting", count: 3).destination, .tab("sport"))
        XCTAssertEqual(AlertTap(kind: "diskLow").destination, .tab("settings"))
        XCTAssertEqual(AlertTap(kind: "recorderOff").destination, .tab("settings"))
        XCTAssertEqual(AlertTap(kind: "updates").destination, .tab("settings"))
        let updates = AlertPageRows.sections([.init(id: "updates", on: true)], downloadsOn: false).flatMap(\.rows)
        XCTAssertTrue(updates.contains { $0.title == "Channel and guide updates" })
        XCTAssertEqual(AlertTap(kind: "gameNoChannel", gameID: "g").destination, .tab("recordings"))
        XCTAssertEqual(AlertTap(kind: "test").destination, .nowhere)
    }

    func testThePageShowsOnlyListedKindsAndOneSwitchForTheServersProblems() {
        let sections = AlertPageRows.sections([.init(id: "gameStarting", on: true), .init(id: "providerDown", on: false),
                                               .init(id: "diskLow", on: true), .init(id: "somethingNew", on: true)],
                                              downloadsOn: false)
        XCTAssertEqual(sections.map(\.title), ["Sport", "Recordings", "Server"])
        XCTAssertEqual(sections[0].rows.map(\.title), ["Game starting"])
        XCTAssertEqual(sections[1].rows.map(\.title), ["Download finished"])
        XCTAssertEqual(sections[2].rows.map(\.kinds), [["providerDown", "diskLow"]])
        XCTAssertEqual(sections[2].rows.map(\.on), [true])
    }

    func testQuietHoursKeepTheirTime() {
        XCTAssertEqual(AlertPageRows.text(AlertPageRows.time("22:05")), "22:05")
        XCTAssertEqual(AlertDevice.hex(Data([0, 15, 255])), "000fff")
    }

    func testNothingIsRegisteredUntilThisDeviceIsSwitchedOn() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        XCTAssertTrue(center.available)
        XCTAssertFalse(center.deviceOn)
        XCTAssertEqual(system.registrations, 0)

        await center.setDevice(on: true)
        XCTAssertEqual(system.registrations, 1)
        await center.registered(token: Data([1, 2]))
        XCTAssertEqual(devicePuts(server).count, 1)
    }

    func testARefusedPermissionLeavesTheSwitchOff() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        system.allow = false
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        XCTAssertFalse(center.deviceOn)
        XCTAssertEqual(center.permission, .denied)
        XCTAssertEqual(system.registrations, 0)
    }

    func testAnIdTakenByAnotherAccountIsReplacedOnce() async throws {
        let server = try server(deviceStatus: Locked([409]))
        defer { server.stop() }
        let center = AlertCenter(system: FakeSystem(), defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        let first = center.installID
        await center.registered(token: Data([1]))
        XCTAssertNotEqual(center.installID, first)
        XCTAssertEqual(devicePuts(server).count, 2)
    }

    func testTheNextLaunchRegistersAgainOnlyForTheSameAccount() async throws {
        let server = try server()
        defer { server.stop() }
        let store = defaults()
        let first = AlertCenter(system: FakeSystem(), defaults: store)
        await first.signedIn(try client(server))
        await first.setDevice(on: true)

        let same = FakeSystem()
        await AlertCenter(system: same, defaults: store).signedIn(try client(server))
        XCTAssertEqual(same.registrations, 1)
        let other = FakeSystem()
        await AlertCenter(system: other, defaults: store).signedIn(try client(server, account: 2))
        XCTAssertEqual(other.registrations, 0)
    }

    func testSigningOutStopsThisDevice() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        center.signedOut()
        XCTAssertEqual(system.unregistrations, 1)
        XCTAssertNil(center.settings)
        for _ in 0..<200 where !server.requests.contains(where: { $0.method == "DELETE" }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(server.requests.contains { $0.method == "DELETE" })
    }

    func testAServerWithoutAlertsIsNeverAsked() async throws {
        let server = try server()
        defer { server.stop() }
        let center = AlertCenter(system: FakeSystem(), defaults: defaults())
        await center.signedIn(try client(server, alerts: false))
        await center.remind(gameID: "g", on: true)
        XCTAssertFalse(center.available)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testAFinishedDownloadIsToldOnlyBehindTheAppWithAlertsOn() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        center.downloadFinished("a", inFront: false)
        await center.signedIn(try client(server))
        await center.setDevice(on: true)
        center.downloadFinished("b", inFront: true)
        center.downloadFinished("c", inFront: false)
        center.downloadsOn = false
        center.downloadFinished("d", inFront: false)
        XCTAssertEqual(system.posted, ["It’s ready to watch offline."])
    }

    // MARK: Remind me: asked once (PigTV#626)

    private func alert(_ game: String?, kind: String = "gameReminder", count: Int = 1) -> AlertTap {
        AlertTap(kind: kind, gameID: game, count: count)
    }

    /// Waiting for `game`, asked about in `minutes`.
    private func waiting(_ game: String, minutes: Double = 10) -> ReminderAlerts<String> {
        var alerts = ReminderAlerts<String>()
        _ = alerts.wait(for: game, asks: true)
        alerts.due(Date().addingTimeInterval(minutes * 60))
        return alerts
    }

    func testAnOpenAppHoldsBackTheAlertOfTheGameItAsksAbout() {
        var none = ReminderAlerts<String>()
        XCTAssertFalse(none.holds(alert("a"), "A"), "nothing is waited for")
        var alerts = waiting("a")
        XCTAssertTrue(alerts.holds(alert("a"), "A"))
        XCTAssertTrue(alerts.holds(alert("a", kind: "gameStarting"), "A"))
        XCTAssertFalse(alerts.holds(alert("b"), "B"), "another game")
        XCTAssertFalse(alerts.holds(alert("a", kind: "gameChanged"), "A"), "news of it")
        XCTAssertFalse(alerts.holds(alert(nil, count: 2), "AB"), "several games in one")
        // The app is left before the start: it can't ask, so the alert shows after all, once.
        XCTAssertEqual(alerts.wait(for: nil, asks: false), "A")
        XCTAssertNil(alerts.wait(for: nil, asks: false))
        XCTAssertFalse(alerts.holds(alert("a"), "A"))
    }

    /// A channel that joins the game an hour late asks then: the alert must not wait for that.
    func testAnAlertLongBeforeTheQuestionShows() {
        var alerts = waiting("a", minutes: 70)
        XCTAssertFalse(alerts.holds(alert("a"), "A"))
    }

    func testAnAlertHeldBackIsKeptUntilTheQuestionIsAnswered() {
        var alerts = waiting("a")
        XCTAssertTrue(alerts.holds(alert("a"), "A"))
        alerts.shown()
        var locked = alerts
        XCTAssertEqual(locked.wait(for: nil, asks: false), "A", "nobody answered before the device was locked")
        alerts.answered()
        XCTAssertTrue(alerts.holds(alert("a"), "later"), "answered already: the broadcast started before play")
        XCTAssertNil(alerts.wait(for: nil, asks: false))
    }

    func testAnAlertHeldForAStartPutBackIsNotShownWithItsOldTime() {
        var alerts = waiting("a")
        XCTAssertTrue(alerts.holds(alert("a"), "7:30"))
        var little = alerts
        little.due(Date().addingTimeInterval(20 * 60))
        XCTAssertEqual(little.wait(for: nil, asks: false), "7:30", "the server does not alert again for a small move")
        alerts.due(Date().addingTimeInterval(130 * 60))
        XCTAssertNil(alerts.wait(for: nil, asks: false))
    }

    /// One wait at a time: the game it leaves has only its alert.
    func testAWaitForAnotherGameShowsTheAlertHeldForTheFirst() {
        var alerts = waiting("a")
        _ = alerts.holds(alert("a"), "A")
        XCTAssertNil(alerts.wait(for: "a", asks: true), "the same game again")
        XCTAssertEqual(alerts.wait(for: "b", asks: true), "A")
        alerts.due(Date())
        XCTAssertTrue(alerts.holds(alert("b"), "B"))
        XCTAssertNil(alerts.wait(for: "b", asks: false), "Watch when it starts, for that game: it has been answered")
        XCTAssertFalse(alerts.holds(alert("b"), "B"), "that one asks nothing")
    }

    #if os(iOS)
    private func request(_ game: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.userInfo = ["pigtv": ["kind": "gameReminder", "gameId": game]]
        return UNNotificationRequest(identifier: "AlertTests", content: content, trigger: nil)
    }

    private func game(in seconds: TimeInterval) -> SportEvent {
        let now = Date().timeIntervalSince1970
        return SportEvent(id: "e", title: "Packers v Bears", league: "NFL", startTime: (now + seconds) * 1000,
                          endTime: (now + 7200) * 1000, channels: [SportEventChannel(sourceId: 1, rawID: "w1", name: "Watch One")])
    }

    /// `AppModel` keeps the gate: Remind me holds its game's alert; "Watch when it starts" and the background do not.
    func testRemindMeHoldsItsGamesAlertBack() async {
        let app = AppModel()
        defer { app.cancelPendingWatch(); ReminderAlertGate.drop() }
        app.remindWhenStarts(game(in: 600), gameID: "nfl:1")
        XCTAssertFalse(ReminderAlertGate.holds(request("nfl:2")))
        XCTAssertTrue(ReminderAlertGate.holds(request("nfl:1")))
        app.watchWhenStarts(game(in: 600), gameID: "nfl:1")
        XCTAssertFalse(ReminderAlertGate.holds(request("nfl:1")))
        app.remindWhenStarts(game(in: 600), gameID: "nfl:1")
        await app.background()
        XCTAssertFalse(ReminderAlertGate.holds(request("nfl:1")), "the app can't ask from the background")
        app.remindWhenStarts(game(in: 3600), gameID: "nfl:1")
        XCTAssertFalse(ReminderAlertGate.holds(request("nfl:1")), "asked about long after the alert")
    }

    /// Asked and answered: the game's alert is still held, and leaving the app then shows none.
    func testAnAnsweredQuestionNeedsNoAlert() async throws {
        let app = AppModel()
        defer { app.cancelPendingWatch(); ReminderAlertGate.drop() }
        app.remindWhenStarts(game(in: 0.2), gameID: "nfl:1")
        for _ in 0..<250 where app.askedWatch == nil { try await Task.sleep(for: .milliseconds(20)) }
        let asked = try XCTUnwrap(app.askedWatch)
        XCTAssertTrue(ReminderAlertGate.holds(request("nfl:1")))
        app.answerWatchReminder(asked, watch: false)
        XCTAssertTrue(ReminderAlertGate.holds(request("nfl:1")))
    }
    #endif
}
