import XCTest

// D-85 rollout (APP-STANDARDS-ROLLOUT.md, maroge1990/PigTV#377) and the round 53 TV tabs: before/after screenshots of
// the Guide, the player's Live games list, Recordings and Settings on the offline fixtures. A screenshot suite
// (Tools/test.sh VISUAL): it asserts only that each screen opened. With TEST_RUNNER_PIGTV_SCREENSHOT_DIR (mac-gate
// --shots) the shots are saved to that folder as <platform>-<screen>.png.
final class RolloutShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private static let media = "/private/tmp/pig-deep-media/review.mp4"

    private var platform: String {
        #if os(tvOS)
        "tv"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    private func shoot(_ name: String) {
        Thread.sleep(forTimeInterval: 2)
        let screenshot = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = "\(platform)-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(platform)-\(name).png"))
        }
    }

    private func launch(_ screen: String, _ env: [String: String] = [:]) -> XCUIApplication {
        #if os(iOS)
        XCUIDevice.shared.orientation = .landscapeLeft
        #endif
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    @MainActor
    func testGuide() {
        let app = launch("tab-guide")
        XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 20))
        shoot("guide")
        #if os(tvOS)
        // Into the grid: the focused programme.
        for _ in 0..<3 { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCUIRemote.shared.press(.right)
        shoot("guide-focused")
        #endif
    }

    @MainActor
    func testLiveGamesList() throws {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        let app = launch("player-games", ["PIGTV_UI_TEST_MEDIA": Self.media])
        sleep(6)
        #if os(tvOS)
        XCUIRemote.shared.press(.down)
        #else
        app.tap()
        #endif
        sleep(2)
        shoot("player-live-games")
    }

    @MainActor
    func testRecordings() {
        let app = launch("tab-recordings")
        _ = app.descendants(matching: .any)["recordings.root"].waitForExistence(timeout: 15)
        sleep(2)
        shoot("recordings")
        _ = launch("tab-recordings", ["PIGTV_UI_TEST_RECORDINGS_STATE": "no-recordings"])
        sleep(4)
        shoot("recordings-empty")
    }

    @MainActor
    func testSettings() {
        let app = launch("settings")
        _ = app.buttons["appearance.dark"].waitForExistence(timeout: 5)
        sleep(2)
        shoot("settings")
    }
}
