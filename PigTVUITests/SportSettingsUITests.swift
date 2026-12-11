import XCTest

#if os(tvOS)
// #200 (C-U): Settings › Sport on the offline fixture (PIGTV_UI_TEST_SCREEN=settings-sport): the section shows a
// suggestion, the spoiler-free switch and the followed sports, and a sport opens its page with the remote.
// PIGTV_SCREENSHOT_DIR (passed as TEST_RUNNER_PIGTV_SCREENSHOT_DIR) also saves the screenshots there.
final class SportSettingsUITests: XCTestCase {
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let directory = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"] {
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor
    func testTheSectionShowsTheFollowsAndOpensASport() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        // #279 (Apple 201): on the Apple TV a page opens on a press; the fixture opens Sport as a press would.
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        let football = app.buttons["settings.sport.row.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["settings.sport.row.Cricket"].exists)
        XCTAssertTrue(app.buttons["settings.sport.suggestion.add.League Cup"].exists, "the league suggestion offers Add")
        XCTAssertTrue(app.buttons["settings.sport.suggestion.decline.League Cup"].exists, "and No thanks")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'League Cup has Arsenal games too'")).firstMatch.exists)
        let spoilers = app.buttons["settings.sport.spoilerFree"]
        XCTAssertTrue(spoilers.exists)
        XCTAssertEqual(spoilers.value as? String, "On")
        XCTAssertTrue(app.buttons["settings.sport.add"].exists, "Add a sport")

        // D-44 batch 6: the Sport page sits beside the Settings menu; #279 (Apple 201): pressing the menu's Sport item opens
        // it and moves focus inside.
        var reached = false
        for _ in 0..<14 {
            if football.hasFocus { reached = true; break }
            XCUIRemote.shared.press(focused(app).identifier == "settings.menu.sport" ? .select
                                    : focused(app).identifier.hasPrefix("settings.menu.") ? .up : .down)
            _ = waitUntil(1) { football.hasFocus }
        }
        XCTAssertTrue(reached, "focus never reached Football: \(focused(app).identifier)")
        attach(app, "settings-sport-section")
        XCUIRemote.shared.press(.select)

        XCTAssertTrue(app.buttons["settings.sport.stop"].waitForExistence(timeout: 5), "the sport's page did not open")
        XCTAssertFalse(app.buttons["settings.sport.moveUp"].exists, "no Move up / Move down (Mark, 14 Nov 2026)")
        XCTAssertFalse(app.buttons["settings.sport.league.Champions League.up"].exists, "nor on a league")
        XCTAssertTrue(app.buttons["settings.sport.league.Champions League.remove"].exists, "its leagues")
        XCTAssertTrue(app.buttons["settings.sport.addLeague.League Cup"].exists, "Add a league")
        XCTAssertEqual(app.buttons["settings.sport.name.Arsenal.record"].value as? String, "On", "Record every game")
        XCTAssertEqual(app.buttons["settings.sport.name.Liverpool.record"].value as? String, "Off")
        XCTAssertTrue(app.buttons["settings.sport.name.Liverpool.unfollow"].exists)
        XCTAssertTrue(app.buttons["settings.sport.follow"].exists, "Follow a team…")
        attach(app, "settings-sport-football")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(football.waitForExistence(timeout: 5), "Menu goes back to Settings")
    }

    // MARK: Build 2 D10/D14: moving a sport (hold Select, Up/Down, Select drops, Menu cancels)

    /// Opens Settings › Sport on the fixture (Football, then Cricket) and focuses Cricket, the second sport.
    @MainActor
    private func launchOnCricket() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        let football = app.buttons["settings.sport.row.Football"]
        let cricket = app.buttons["settings.sport.row.Cricket"]
        XCTAssertTrue(football.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<16 {
            if cricket.hasFocus { break }
            let id = focused(app).identifier
            XCUIRemote.shared.press(id == "settings.menu.sport" ? .select : id.hasPrefix("settings.menu.") ? .up : .down)
            _ = waitUntil(1) { cricket.hasFocus }
        }
        XCTAssertTrue(cricket.hasFocus, "focus never reached Cricket: \(focused(app).identifier)")
        XCTAssertTrue(label(app, "Football").hasPrefix("1, Football"))
        XCTAssertTrue(label(app, "Cricket").hasPrefix("2, Cricket"))
        XCTAssertTrue(app.staticTexts["settings.sport.reorderHint"].exists, "the grey hint under the list")
        return app
    }

    private func label(_ app: XCUIApplication, _ sport: String) -> String {
        app.buttons["settings.sport.row.\(sport)"].label
    }

    /// Hold Select on the second sport, Up, Select: it is first now, saved, and its page did not open.
    @MainActor
    func testHoldUpAndSelectMovesTheSecondSportFirst() throws {
        continueAfterFailure = false
        let app = launchOnCricket()
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertFalse(app.buttons["settings.sport.stop"].waitForExistence(timeout: 1), "the hold opened the sport's page")
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(3) { self.label(app, "Cricket").hasPrefix("1, Cricket") }, "Up did not move Cricket: \(label(app, "Cricket"))")
        XCTAssertTrue(label(app, "Football").hasPrefix("2, Football"), "the other row renumbers live")
        attach(app, "settings-sport-reorder-lifted")
        XCUIRemote.shared.press(.select)
        XCTAssertFalse(app.buttons["settings.sport.stop"].waitForExistence(timeout: 1), "Select drops the sport, it does not open it")
        XCTAssertTrue(waitUntil(3) { self.label(app, "Cricket").hasPrefix("1, Cricket") }, "the drop did not keep the order")
        XCTAssertTrue(label(app, "Football").hasPrefix("2, Football"))
        XCTAssertTrue(app.buttons["settings.sport.row.Cricket"].hasFocus, "focus stays on the sport moved")
        // Dropped: Down now moves focus, not the sport.
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { app.buttons["settings.sport.row.Football"].hasFocus }, "focus: \(focused(app).identifier)")
        XCTAssertTrue(label(app, "Cricket").hasPrefix("1, Cricket"))
    }

    /// Hold, Up, Menu: the old order comes back and Settings stays open.
    @MainActor
    func testMenuCancelsTheMoveAndStaysInSettings() throws {
        continueAfterFailure = false
        let app = launchOnCricket()
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(3) { self.label(app, "Cricket").hasPrefix("1, Cricket") }, "Up did not move Cricket: \(label(app, "Cricket"))")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(3) { self.label(app, "Cricket").hasPrefix("2, Cricket") }, "Menu did not put Cricket back")
        XCTAssertTrue(label(app, "Football").hasPrefix("1, Football"))
        XCTAssertTrue(app.buttons["settings.sport.row.Cricket"].exists, "Menu left Settings › Sport")
        XCTAssertTrue(app.buttons["settings.sport.row.Cricket"].hasFocus, "focus stays on the sport")
        attach(app, "settings-sport-reorder-cancelled")
    }
}
#endif
