import XCTest

/// Trial only, never merged: 1.28.0's players over bright pictures, a long list, the button order and the cards.
final class RolloutShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        guard let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func launch(_ screen: String, _ picture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_MEASURED"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_GAME_CHANNELS"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = "/private/tmp/pig-glass/\(picture).mp4"
        app.launch()
        return app
    }

    #if os(tvOS)
    private func press(_ button: XCUIRemote.Button, _ times: Int = 1) {
        for _ in 0..<times { XCUIRemote.shared.press(button); usleep(500_000) }
        sleep(1)
    }

    private func value(_ surface: XCUIElement) -> String { surface.value as? String ?? "" }

    private func card(_ surface: XCUIElement) {
        press(.playPause)
        for _ in 0..<3 where !value(surface).hasPrefix("info") { press(.menu); press(.down) }
    }
    #endif

    @MainActor
    func testShots() {
        for screen in ["recording-resume", "recording-error"] {
            #if os(iOS)
            XCUIDevice.shared.orientation = .landscapeLeft
            #endif
            let app = launch(screen, "bright")
            _ = app.descendants(matching: .any)["player.state"].waitForExistence(timeout: 60)
            sleep(2)
            shoot(screen)
            app.terminate()
        }
        for picture in ["snow", "bright"] {
            #if os(tvOS)
            for screen in ["player", "player-games"] {
                let app = launch(screen, picture)
                let surface = app.buttons["review.livePlayer"]
                XCTAssertTrue(surface.waitForExistence(timeout: 60))
                sleep(4)
                card(surface)
                shoot("\(screen)-\(picture)-card")
                press(.menu)
                press(.up)
                shoot("\(screen)-\(picture)-list")
                press(.down, 4)
                shoot("\(screen)-\(picture)-list-down4")
                press(.down, 6)
                shoot("\(screen)-\(picture)-list-down10")
                print("GLASS \(screen) \(picture): \(value(surface))")
                app.terminate()
            }
            #else
            for (screen, list) in [("player-channels", "player.pad.list.channels"), ("player-games", "player.pad.list.liveGames")] {
                let app = launch(screen, picture)
                let shown = app.descendants(matching: .any)[list]
                _ = shown.waitForExistence(timeout: 60)
                sleep(2)
                shoot("\(screen)-\(picture)-list")
                if screen == "player-channels", shown.exists {
                    shown.swipeUp()
                    sleep(1)
                    shoot("\(screen)-\(picture)-list-scrolled")
                }
                let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25))
                for _ in 0..<3 where !app.buttons["player.playPause"].exists || shown.exists { point.tap(); sleep(1) }
                shoot("\(screen)-\(picture)-card")
                let order = app.buttons.allElementsBoundByIndex.filter { $0.identifier.hasPrefix("player.") }
                    .map { "\($0.identifier)@\(Int($0.frame.minX))" }
                print("GLASS \(screen) \(picture): \(order)")
                app.terminate()
            }
            #endif
        }
    }
}
