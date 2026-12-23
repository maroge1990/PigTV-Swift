import XCTest

// D-44 batch 4 (Apple 106–110): screenshots of the TV Guide and its pages on the offline library fixture (no server),
// for the before/after evidence: the guide, the long-press menu, programme details, the channel page and Search.
// 1.12.0: no Jump to. tvOS, iPad and iPhone (upright and sideways for the guide). A screenshot suite (Tools/test.sh VISUAL): it
// asserts only that each screen opened. With TEST_RUNNER_PIGTV_SCREENSHOT_DIR the shots are also saved to that folder,
// named <platform>-<screen>.png.
final class GuideScreensUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private var platform: String {
        #if os(tvOS)
        "tv"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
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

    private func launch(_ screen: String, search: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let search { app.launchEnvironment["PIGTV_UI_TEST_SEARCH"] = search }
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        return app
    }

    private func focusedLabel(_ app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
        return element.exists ? element.label : "<none>"
    }

    @MainActor
    func testGuideAndMenu() throws {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let app = launch("tab-guide")
        _ = app.collectionViews["guide.grid"].waitForExistence(timeout: 15)
        #if os(tvOS)
        // Into the grid, onto a later programme in the first row.
        for _ in 0..<8 where !focusedLabel(app).contains(", ") { XCUIRemote.shared.press(.down); usleep(300_000) }
        XCUIRemote.shared.press(.right)
        shoot(app, "guide")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        shoot(app, "menu")
        #else
        shoot(app, "guide")
        let grid = app.collectionViews["guide.grid"]
        if grid.exists {
            grid.cells.element(boundBy: 3).press(forDuration: 1.2)
        } else {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guide.onNow.row.'")).element(boundBy: 1).press(forDuration: 1.2)
        }
        shoot(app, "menu")
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.terminate()
            XCUIDevice.shared.orientation = .landscapeLeft
            let wide = launch("tab-guide")
            _ = wide.collectionViews["guide.grid"].waitForExistence(timeout: 15)
            shoot(wide, "guide-sideways")
            XCUIDevice.shared.orientation = .portrait
        }
        #endif
    }

    /// #372: the guide with divider channels (PIGTV_UI_TEST_GUIDE_SHAPE=headings): its top (a heading on the first row),
    /// then further down, where a heading sits under the channel with no programmes (TCM). The iPhone upright shows its
    /// On now list, then the grid sideways.
    @MainActor
    func testGuideWithHeadings() throws {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "tab-guide"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_SHAPE"] = "headings"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launch()
        let grid = app.collectionViews["guide.grid"]
        _ = grid.waitForExistence(timeout: 15)
        shoot(app, "guide-headings")
        #if os(tvOS)
        for _ in 0..<8 where !focusedLabel(app).contains(", ") { XCUIRemote.shared.press(.down); usleep(300_000) }
        for _ in 0..<14 where !focusedLabel(app).hasPrefix("BBC News") { XCUIRemote.shared.press(.down); usleep(350_000) }
        shoot(app, "guide-headings-no-programmes")
        #else
        if grid.exists {
            grid.swipeUp(velocity: .slow)
            shoot(app, "guide-headings-no-programmes")
        } else {
            app.swipeUp(velocity: .slow)
            shoot(app, "guide-headings-no-programmes")
        }
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.terminate()
            XCUIDevice.shared.orientation = .landscapeLeft
            app.launch()
            _ = app.collectionViews["guide.grid"].waitForExistence(timeout: 15)
            shoot(app, "guide-headings-sideways")
            app.collectionViews["guide.grid"].swipeUp(velocity: .slow)
            shoot(app, "guide-headings-sideways-no-programmes")
            XCUIDevice.shared.orientation = .portrait
        }
        #endif
    }

    @MainActor
    func testPages() throws {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        for screen in ["programme", "programme-later", "channel", "search"] {
            let app = launch(screen, search: screen == "search" ? "news" : nil)
            Thread.sleep(forTimeInterval: 2)
            #if os(iOS)
            if screen == "search", UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.row.'")).firstMatch
                    .waitForExistence(timeout: 10), "the search has results")
            }
            #endif
            shoot(app, screen)
            app.terminate()
        }
    }
}
