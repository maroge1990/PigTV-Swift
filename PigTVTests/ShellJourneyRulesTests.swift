import SwiftUI
import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import SettingsUI

#if os(tvOS)
/// Sign in and the offline page: what each step shows and what its controls open, on the real pages in a window. Each test
/// names the UI test whose checks it repeats. Where focus lands and Menu stay in PigTVUITests.
@MainActor
final class ShellJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private func signIn(atServer: Bool = false) throws -> HostedScreen {
        let app = AppModel()
        app.injectHomeFixture()
        app.serverText = "http://pigtv.local:3000"
        app.signInAtServer = atServer
        let screen = try HostedScreen(OnboardingView(model: app))
        self.screen = screen
        return screen
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    /// SignInUITests.testWithAKnownServerSignInOffersTheTwoTilesAndChangeGoesBackToTheServer.
    func testAKnownServerOffersTheTwoTilesAndChangeGoesBackToTheServer() async throws {
        let screen = try signIn()
        let pair = try await screen.find("signin.pair"), password = try await screen.find("signin.password")
        XCTAssertEqual(pair.frame.midY, password.frame.midY, accuracy: 20, "side by side (the focused one is lifted)")
        XCTAssertLessThan(pair.frame.maxX, password.frame.minX, "Pair with browser first")
        XCTAssertNil(screen.field("signin.address", "Server address"), "the server is step 1, already done")
        try await press(screen, "signin.server.change")
        try await screen.find(field: "signin.address", "Server address")
        XCTAssertTrue(screen.exists("signin.continue"))
        try await screen.until("the tiles stay") { !screen.exists("signin.pair") }
    }

    /// The same UI test: Username and password opens the two fields.
    func testUsernameAndPasswordOpensItsFields() async throws {
        let screen = try signIn()
        try await press(screen, "signin.password")
        let username = try await screen.find(field: "signin.username", "Username")
        let password = try await screen.find(field: "signin.passwordField", "Password")
        XCTAssertTrue(username.isEnabled, "Username takes no typing") // the field style is another area's
        XCTAssertTrue(password.isEnabled, "Password takes no typing")
    }

    /// SignInUITests.testADifferentServerStartsAtTheServer.
    func testADifferentServerStartsAtTheServer() async throws {
        let screen = try signIn(atServer: true)
        try await screen.find(field: "signin.address", "Server address")
        XCTAssertTrue(screen.exists("signin.continue"))
        XCTAssertFalse(screen.exists("signin.pair"))
    }

    /// OfflineUITests.testTheRingCountsDownAndADifferentServerOpensSignInAtTheServer, without the focus.
    func testOfflineCountsDownAndADifferentServerOpensSignInAtTheServer() async throws {
        let app = AppModel()
        app.injectHomeFixture()
        app.serverText = "http://pigtv.local:3000"
        let screen = try HostedScreen(UnreachableView(model: app, notice: .unreachable, offlineDownloads: .constant(nil))
            .buttonStyle(PigSecondaryButtonStyle()))
        self.screen = screen
        func seconds() -> Int? {
            screen.element("offline.countdown")?.label.split(separator: " ").compactMap { Int($0) }.first
        }
        let countdown = try await screen.find("offline.countdown")
        XCTAssertTrue(countdown.label.hasPrefix("Trying again in "), countdown.label)
        let first = try XCTUnwrap(seconds())
        try await screen.until("the countdown never moved") { (seconds() ?? first) < first }
        XCTAssertTrue(screen.exists("offline.tryNow"))
        try await press(screen, "offline.otherServer")
        try await screen.find(field: "signin.address", "Server address", "Sign in should open at the server")
    }
}
#endif
