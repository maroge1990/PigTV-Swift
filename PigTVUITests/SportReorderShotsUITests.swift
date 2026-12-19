import XCTest

// #438 (1.20.0, Mark's D1): T3 screenshots of My sports' reordering on the offline Settings › Sport fixture
// (PIGTV_UI_TEST_SCREEN=settings-sport, opened as a press would with PIGTV_UI_TEST_SETTINGS_PAGE=sport): the tiles at rest,
// a followed tile lifted over its landing place's well with the others waiting (PIGTV_UI_TEST_SPORT_LIFTED=<sport>, the
// page's hook: a finger can't be held mid-drag while a shot is taken), and the sport pop-up. Apple TV, and the iPad at
// the 13-inch in landscape and the 11-inch upright (run the suite on each simulator). Visual tier only: it asserts little
// and saves each screen to the attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder.
final class SportReorderShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor
    private func launch(lifted: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        if let lifted { app.launchEnvironment["PIGTV_UI_TEST_SPORT_LIFTED"] = lifted }
        app.launch()
        return app
    }

    #if os(tvOS)
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    /// From the menu into the page, then across the tiles by their frames, until `sport`'s tile has focus.
    @MainActor
    private func reachTile(_ app: XCUIApplication, _ sport: String) {
        let target = app.descendants(matching: .any)["settings.sport.tile.\(sport)"]
        for _ in 0..<20 {
            if target.hasFocus { break }
            let now = focused(app)
            let id = now.identifier
            let press: XCUIRemote.Button
            if id == "settings.menu.sport" { press = .select }
            else if id.hasPrefix("settings.menu.") { press = .up }
            else if id.hasPrefix("settings.sport.tile.") {
                let at = now.frame, goal = target.frame
                press = goal.minY > at.maxY ? .down : goal.maxY < at.minY ? .up : goal.midX > at.midX ? .right : .left
            } else { press = .down }
            XCUIRemote.shared.press(press)
            _ = waitUntil(1) { target.hasFocus }
        }
    }

    /// The Apple TV: at rest, a tile lifted and moved one place (the remote's own hold), and the sport pop-up.
    @MainActor
    func testTheTelevisionReorderShots() throws {
        let app = launch()
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 10), app.debugDescription)
        reachTile(app, "Football")
        Thread.sleep(forTimeInterval: 1)
        shot(app, "438-tv-rest")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(waitUntil(5) { football.isSelected }, "the hold did not lift Football")
        Thread.sleep(forTimeInterval: 0.6)
        shot(app, "438-tv-lifted")
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "438-tv-lifted-moved")
        XCUIRemote.shared.press(.menu) // put back, nothing saved
        XCTAssertTrue(waitUntil(5) { !football.isSelected })
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["settings.competitions.following"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        shot(app, "438-tv-popup")
    }
    #endif

    /// The iPad: at rest, a tile lifted over its well (the page's hook), and the sport pop-up.
    @MainActor
    func testTheIPadReorderShots() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        let large = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300
        let device = large ? "ipad-13-landscape" : "ipad-11-portrait"
        XCUIDevice.shared.orientation = large ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let rest = launch()
        let football = rest.descendants(matching: .any)["settings.sport.tile.Football"].firstMatch
        XCTAssertTrue(football.waitForExistence(timeout: 15), rest.debugDescription)
        sleep(2) // the fixture's follows apply after the page appears
        shot(rest, "438-\(device)-rest")
        football.tap()
        XCTAssertTrue(rest.descendants(matching: .any)["settings.competitions.following"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shot(rest, "438-\(device)-popup")
        rest.terminate()

        let lifted = launch(lifted: "Football")
        let well = lifted.descendants(matching: .any)["settings.sport.tile.well"].firstMatch
        XCTAssertTrue(well.waitForExistence(timeout: 15), "the hook did not lift Football: \(lifted.debugDescription)")
        sleep(1)
        shot(lifted, "438-\(device)-lifted")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
