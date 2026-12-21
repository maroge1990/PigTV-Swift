import XCTest

// Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): the snapshot baseline. Every offline fixture
// screen (PIGTV_UI_TEST_SCREEN), in light and dark, launched alone and shot once it stops changing. Run on pinned 1.21.0
// it is the baseline the move and each rebuilt area must match (Tools/snapshots.sh capture/compare); the comparison is
// Tools/snapshot-diff.swift. A screenshot suite (Tools/test.sh VISUAL): it asserts only that each screen launched.
// Attachments are named <device>-<screen>-<appearance>[-unsettled]; with PIGTV_SCREENSHOT_DIR also saved as PNGs there.
final class SnapshotBaselineUITests: XCTestCase {
    /// Every fixture screen PigTVApp.root opens (keep in step with it and DesignTestScreen.screens).
    static let screens = [
        "home", "guide", "settings", "settings-sport", "tab-guide", "tab-recordings", "tab-search", "tab-settings",
        "front", "player", "player-starting", "player-tuning", "player-games", "topshelf-cards",
        "programme", "programme-later", "record", "record-change", "record-sport", "schedule", "channel", "recording",
        "search", "unreachable", "onboarding", "sport-channels", "recording-player", "recording-player-golive",
        "recordings", "recording-game", "pairing", "recording-loading", "recording-preparing", "recording-error",
        "recording-resume", "signin-server", "sport-picker-qualities", "sport-picker-qualities-later", "record-qualities",
    ]

    override func setUp() { continueAfterFailure = true }

    private var device: String {
        #if os(tvOS)
        "tv"
        #else
        UIDevice.current.userInterfaceIdiom == .pad
            ? (max(XCUIScreen.main.screenshot().image.size.width, XCUIScreen.main.screenshot().image.size.height) > 1300 ? "ipad13" : "ipad11")
            : "iphone"
        #endif
    }

    /// A shot once two in a row are the same (up to `timeout`); `settled` false when the screen kept changing.
    private func settledShot(timeout: TimeInterval = 12) -> (XCUIScreenshot, Bool) {
        var last = XCUIScreen.main.screenshot()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.8)
            let next = XCUIScreen.main.screenshot()
            if next.pngRepresentation == last.pngRepresentation { return (next, true) }
            last = next
        }
        return (last, false)
    }

    private func shoot(_ screen: String, appearance: String, device: String) {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = appearance
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "\(screen) did not launch")
        Thread.sleep(forTimeInterval: 1.5)
        let (shot, settled) = settledShot()
        let name = "\(device)-\(screen)-\(appearance)" + (settled ? "" : "-unsettled")
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        app.terminate()
    }

    @MainActor
    func testEveryFixtureScreenLight() { every("light") }

    @MainActor
    func testEveryFixtureScreenDark() { every("dark") }

    private func every(_ appearance: String) {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let device = device
        for screen in Self.screens { shoot(screen, appearance: appearance, device: device) }
    }
}
