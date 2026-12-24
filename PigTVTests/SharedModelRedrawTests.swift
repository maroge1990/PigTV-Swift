import SwiftUI
import XCTest
@testable import PigBase
@testable import PigKit

/// maroge1990/PigTV#469: the shared models a view is drawn from, on a real screen: when the model changes, so does the
/// screen. Written before the models moved from `ObservableObject` to `@Observable` and passing on both: the
/// screen still follows the model.
@MainActor
final class SharedModelRedrawTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "pigtv.tests.sharedModelRedraw"

    override func setUp() async throws {
        try await super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    /// C-K: the licence reminder comes when the server's answer does and goes when it is dismissed.
    func testTheLicenceReminderComesAndGoes() async throws {
        let now = Date()
        let expires = Int64((now.timeIntervalSince1970 + 3 * 86_400) * 1000)
        let server = try FakePigTVServer(reminders: #"[{"id":2,"name":"Trex","expiresAt":\#(expires),"daysLeft":3}]"#)
        let reminders = ProviderReminderModel(defaults: defaults, clock: { now }, autoDismiss: .seconds(600))
        let screen = try HostedScreen(VStack { Text("The page"); ProviderReminderBanner(reminders: reminders) })
        defer { screen.close() }
        try await screen.until("the page is drawn") { screen.says("The page") }
        XCTAssertFalse(screen.says("Trex"), screen.summary)

        await reminders.check(client: try server.client(), playing: { false })
        XCTAssertNotNil(reminders.message)
        try await screen.until("the reminder is on screen") { screen.says("Trex") }

        reminders.dismiss()
        try await screen.until("the reminder has gone") { !screen.says("Trex") }
        XCTAssertTrue(screen.says("The page"), screen.summary)
    }

    /// The tab switch measurement's label (`TabSwitchUITests` reads it): it draws the result once the probe has one.
    func testTheTabSwitchLabelFollowsTheProbe() async throws {
        let screen = try HostedScreen(TabSwitchProbeLabel())
        defer { screen.close() }
        try await screen.find("debug.tabSwitch")
        TabSwitchProbe.shared.tabChanged()
        try await screen.until("the label has the result") { screen.says(" longest ") && screen.says(" lost ") }
    }
}
