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
        XCTAssertEqual(app.descendants(matching: .any)["settings.sport.name.Arsenal.record"].value as? String, "On", "Record every game")
        XCTAssertEqual(app.descendants(matching: .any)["settings.sport.name.Liverpool.record"].value as? String, "Off")
        // 1.12.0 (item 12, Q5b C): the row is the switch; no Unfollow button (hold Select), no star.
        XCTAssertFalse(app.buttons["settings.sport.name.Liverpool.unfollow"].exists, "Unfollow is hold Select, not a button")
        XCTAssertFalse(app.descendants(matching: .any)["settings.sport.name.Arsenal.record"].label.contains("★"), "no star in the team row")
        XCTAssertTrue(app.buttons["settings.sport.follow"].exists, "Follow a team…")
        attach(app, "settings-sport-football")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(football.waitForExistence(timeout: 5), "Menu goes back to Settings")
    }

    /// 1.3.1 (Mark's photo): with a full account the page scrolls, and the tab bar stays on screen over it: nothing of the
    /// page shows behind or above the bar (the pixels down to the bar's foot are those from before the scroll), and the menu and
    /// the rows stay inside the side edges.
    @MainActor
    func testAFullPageScrollsUnderTheTabBarUnseen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_SPORT_STATE"] = "many"
        app.launch()
        let first = app.buttons["settings.sport.spoilerFree"]
        let last = app.buttons["settings.sport.row.Golf"]
        XCTAssertTrue(app.buttons["settings.sport.row.Football"].waitForExistence(timeout: 10), app.debugDescription)
        walk(app, to: first)
        Thread.sleep(forTimeInterval: 1) // the focus move settles
        attach(app, "settings-sport-many-top")
        let top = first.frame.minY
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.exists && bar.frame.midY > 0 && bar.frame.midY < Self.barFoot, "the tab bar is on screen: \(bar.frame)")
        let before = try XCTUnwrap(band(app))
        walk(app, to: last)
        Thread.sleep(forTimeInterval: 1)
        attach(app, "settings-sport-many-scrolled")
        XCTAssertLessThan(first.frame.minY, top - 50, "the page did not scroll, so this proves nothing")
        XCTAssertTrue(bar.exists && bar.frame.midY > 0 && bar.frame.midY < Self.barFoot, "the tab bar stays: \(bar.frame)")
        // Drawn again, a few pixels round differently; a row behind the bar changes thousands (its card, text and switch).
        let after = try XCTUnwrap(band(app))
        XCTAssertEqual(after.count, before.count)
        let changed = zip(after, before).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 8 ? 1 : 0) }
        XCTAssertLessThan(changed, 400, "the page shows behind or above the tab bar (\(changed) of \(before.count) values changed)")
        XCTAssertGreaterThanOrEqual(app.buttons["settings.menu.sport"].frame.minX, 80, "the menu is cut at the left")
        XCTAssertLessThanOrEqual(last.frame.maxX, app.frame.maxX - 80, "the rows run off the right")
    }

    /// Down from the tab bar into the page (Select on the menu's Sport) until `target` has focus.
    @MainActor
    private func walk(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { break }
            let id = focused(app).identifier
            XCUIRemote.shared.press(id == "settings.menu.sport" ? .select : id.hasPrefix("settings.menu.") ? .up : .down)
            _ = waitUntil(1) { target.hasFocus }
        }
        XCTAssertTrue(target.hasFocus, "focus never reached \(target.identifier): \(focused(app).identifier)")
    }

    /// The tab bar's lower edge (its pill ends at 113; the page fades in from 118).
    private static let barFoot: CGFloat = 114

    /// The pixels from the screen's top to the tab bar's foot (full width), four bytes each.
    @MainActor
    private func band(_ app: XCUIApplication) -> [UInt8]? {
        let image = app.screenshot().image
        guard let cg = image.cgImage else { return nil }
        let scale = CGFloat(cg.width) / image.size.width
        let height = Int(Self.barFoot * scale)
        // 1.14.0: the tab bar's clock (top right, every tab) ticks over between the two shots; the band stops before it.
        let clock = app.descendants(matching: .any)["page.clock"]
        let width = clock.exists && clock.frame.minX > 0 ? min(cg.width, Int(clock.frame.minX * scale)) : cg.width
        guard let crop = cg.cropping(to: CGRect(x: 0, y: 0, width: width, height: height)) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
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
        XCTAssertFalse(app.staticTexts["settings.sport.reorderHint"].exists, "1.4.2 (item 11): no hint under the list")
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
