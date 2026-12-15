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
        #if os(tvOS)
        XCUIRemote.shared.press(.menu)
        sleep(1)
        XCUIRemote.shared.press(.up)
        shoot("player-games-switcher")
        #endif
    }

    #if os(tvOS)
    /// #378: the sport card with the longest score there is (a Test match): both sides whole, the names beside it.
    @MainActor
    func testPlayerLongScore() throws {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        _ = launch("player-games", ["PIGTV_UI_TEST_MEDIA": Self.media, "PIGTV_UI_TEST_LONG_SCORE": "1"])
        sleep(6)
        XCUIRemote.shared.press(.down)
        shoot("player-long-score")
    }

    /// #378: the player's general card at its fullest (quality badge, title, episode, two lines of description).
    @MainActor
    func testPlayerGeneralCard() throws {
        guard FileManager.default.fileExists(atPath: Self.media) else {
            throw XCTSkip("Generate local review media with Tools/generate-brand-review-media.sh first.")
        }
        let app = launch("player", ["PIGTV_UI_TEST_MEDIA": Self.media, "PIGTV_UI_TEST_PLAYER_EPISODE": "1",
                                    "PIGTV_UI_TEST_MEASURED": "1"])
        XCTAssertTrue(app.buttons["review.livePlayer"].waitForExistence(timeout: 20))
        sleep(2)
        XCUIRemote.shared.press(.playPause) // paused, the card stays
        shoot("player-general-card")
    }
    #endif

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

    #if os(tvOS)
    /// Round 53: the TV pages compared with the R53 mocks (Settings summary, Record, Programme, Recording).
    @MainActor
    func testRound53Pages() {
        var app = launch("tab-settings")
        sleep(4)
        for _ in 0..<2 { XCUIRemote.shared.press(.down); usleep(500_000) }
        sleep(1)
        shoot("settings-summary")
        app = launch("record")
        _ = app.buttons["record.schedule"].waitForExistence(timeout: 10)
        sleep(1)
        shoot("record")
        app = launch("guide")
        _ = app.collectionViews["guide.grid"].waitForExistence(timeout: 20)
        for _ in 0..<3 { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCUIRemote.shared.press(.right); usleep(400_000)
        XCUIRemote.shared.press(.right); usleep(400_000)
        XCUIRemote.shared.press(.select)
        // Codex R1 #15: 1.12.0 (item 8) opens the programme card (a pop-up), not the details page whose `details.record`
        // is gone; the shot is taken only once the card is up, never of whatever screen is showing.
        let card = app.descendants(matching: .any)["guide.card.programme"]
        guard card.waitForExistence(timeout: 5) || app.buttons["card.record"].waitForExistence(timeout: 1) else {
            XCTFail("the programme card did not open; no programme shot")
            return
        }
        sleep(1)
        shoot("programme")
        // The game recording opened straight (pressing through the Recordings page landed on Delete).
        app = launch("recording-game")
        _ = app.descendants(matching: .any)["recording.view"].waitForExistence(timeout: 10)
        sleep(1)
        shoot("recording")
    }
    #endif
}
