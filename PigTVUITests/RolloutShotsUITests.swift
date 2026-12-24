import XCTest

/// Trial only, never merged: the players' glass over two pictures at several strengths of the dark layer under it.
final class RolloutShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        guard let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    @MainActor
    func testGlass() {
        #if os(tvOS)
        let today = "0.35"
        #else
        let today = "0.2"
        XCUIDevice.shared.orientation = .landscapeLeft
        #endif
        for picture in ["snow", "bright"] {
            for (name, panel, pill) in [("today", "0", today), ("p30", "0.3", "0.35"), ("p45", "0.45", "0.45"),
                                        ("p55", "0.55", "0.5"), ("p72", "0.72", "0.6")] where picture == "snow" || name == "today" {
                let app = XCUIApplication()
                app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "player-games"
                app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
                app.launchEnvironment["PIGTV_UI_TEST_MEASURED"] = "1"
                app.launchEnvironment["PIGTV_UI_TEST_GAME_CHANNELS"] = "1"
                app.launchEnvironment["PIGTV_UI_TEST_MEDIA"] = "/private/tmp/pig-glass/\(picture).mp4"
                app.launchEnvironment["PIGTV_TRIAL_PANEL"] = panel
                app.launchEnvironment["PIGTV_TRIAL_PILL"] = pill
                app.launch()
                let tag = "\(picture)-\(name)"
                #if os(tvOS)
                let surface = app.buttons["review.livePlayer"]
                XCTAssertTrue(surface.waitForExistence(timeout: 60), tag)
                sleep(4)
                XCUIRemote.shared.press(.playPause)
                sleep(2)
                // The card may have hidden before the press: from the strip, back to the picture, then Down opens it.
                for _ in 0..<3 where !(surface.value as? String ?? "").hasPrefix("info") {
                    XCUIRemote.shared.press(.menu)
                    sleep(1)
                    XCUIRemote.shared.press(.down)
                    sleep(2)
                }
                shoot("tv-\(tag)-card")
                XCUIRemote.shared.press(.menu)
                sleep(1)
                XCUIRemote.shared.press(.up)
                sleep(2)
                shoot("tv-\(tag)-list")
                XCUIRemote.shared.press(.menu)
                sleep(1)
                XCUIRemote.shared.press(.right)
                sleep(2)
                shoot("tv-\(tag)-scrub")
                print("GLASS \(tag): \(surface.value as? String ?? "")")
                #else
                let list = app.descendants(matching: .any)["player.pad.list.liveGames"]
                _ = list.waitForExistence(timeout: 60)
                sleep(3)
                shoot("pad-\(tag)-list")
                let picturePoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25))
                picturePoint.tap()
                sleep(1)
                shoot("pad-\(tag)-card")
                if !app.buttons["player.playPause"].exists {
                    picturePoint.tap()
                    sleep(1)
                    shoot("pad-\(tag)-card")
                }
                print("GLASS \(tag): \(app.buttons["player.playPause"].exists)")
                #endif
                app.terminate()
            }
        }
    }
}
