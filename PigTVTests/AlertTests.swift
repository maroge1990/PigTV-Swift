import XCTest
@testable import PigBase
@testable import PigState
@testable import SettingsUI

/// C-AD: the app's side of PigTV's alerts: the payload and its link, the page's rows, and registering this device.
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

    private func client(_ server: LocalHTTPServer, alerts: Bool = true) throws -> APIClient {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"4.17.1","apiVersion":1,"features":{"library":true\#(alerts ? #","alerts":true"# : "")}}"#.utf8))
        return APIClient(address: try ServerAddress(server.baseURL), token: "t", info: info)
    }

    private func defaults() -> UserDefaults {
        let name = "AlertTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    private func devicePuts(_ server: LocalHTTPServer) -> [LocalHTTPServer.Request] {
        server.requests.filter { $0.method == "PUT" && $0.path.hasPrefix("/api/alerts/devices/") }
    }

    func testAPayloadBecomesALinkAndBack() {
        let userInfo: [AnyHashable: Any] = ["pigtv": ["kind": "gameStarting", "gameId": "afl:1+2"]]
        let tap = AlertTap(userInfo: userInfo, action: .record)
        XCTAssertEqual(tap?.destination, .game("afl:1+2"))
        XCTAssertEqual(tap.flatMap { AlertTap(url: $0.url) }, tap)
        XCTAssertNil(AlertTap(userInfo: ["aps": [:]]))
        XCTAssertNil(AlertTap(url: URL(string: "pigtv://play?sourceId=1&id=2")!))
    }

    func testWhereEachKindLands() {
        XCTAssertEqual(AlertTap(kind: "recordingReady", recordingID: 7).destination, .recording(7))
        XCTAssertEqual(AlertTap(kind: "recordingReady", recordingID: 7, count: 2).destination, .tab("recordings"))
        XCTAssertEqual(AlertTap(kind: "gameStarting", count: 3).destination, .tab("sport"))
        XCTAssertEqual(AlertTap(kind: "diskLow").destination, .tab("settings"))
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
        await center.signedIn(try client(server), user: "mark")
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
        await center.signedIn(try client(server), user: "mark")
        await center.setDevice(on: true)
        XCTAssertFalse(center.deviceOn)
        XCTAssertEqual(center.permission, .denied)
        XCTAssertEqual(system.registrations, 0)
    }

    func testAnIdTakenByAnotherAccountIsReplacedOnce() async throws {
        let server = try server(deviceStatus: Locked([409]))
        defer { server.stop() }
        let center = AlertCenter(system: FakeSystem(), defaults: defaults())
        await center.signedIn(try client(server), user: "mark")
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
        await first.signedIn(try client(server), user: "mark")
        await first.setDevice(on: true)

        let same = FakeSystem()
        await AlertCenter(system: same, defaults: store).signedIn(try client(server), user: "mark")
        XCTAssertEqual(same.registrations, 1)
        let other = FakeSystem()
        await AlertCenter(system: other, defaults: store).signedIn(try client(server), user: "sam")
        XCTAssertEqual(other.registrations, 0)
    }

    func testSigningOutStopsThisDevice() async throws {
        let server = try server()
        defer { server.stop() }
        let system = FakeSystem()
        let center = AlertCenter(system: system, defaults: defaults())
        await center.signedIn(try client(server), user: "mark")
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
        await center.signedIn(try client(server, alerts: false), user: "mark")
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
        await center.signedIn(try client(server), user: "mark")
        await center.setDevice(on: true)
        center.downloadFinished("b", inFront: true)
        center.downloadFinished("c", inFront: false)
        center.downloadsOn = false
        center.downloadFinished("d", inFront: false)
        XCTAssertEqual(system.posted, ["It’s ready to watch offline."])
    }
}
