import XCTest

#if os(tvOS)
// #200 (C-U): Settings › Sport on the offline fixture (PIGTV_UI_TEST_SCREEN=settings-sport): the spoiler-free switch,
// the sport tiles (#436) and the favourites; a followed sport's tile opens its competitions with a hold.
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

    /// 1.16.0 (Mock 8, Mock 10), 1.19.0 (#436, Board D2): Scores, My sports (a tile per catalogue sport, followed ones
    /// on with their competitions) and My favourites; holding a followed tile opens Choose competitions with focus on a
    /// competition, and Menu returns focus to the tile.
    @MainActor
    func testTheSectionShowsTheFollowsAndOpensASport() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        // #279 (Apple 201): on the Apple TV a page opens on a press; the fixture opens Sport as a press would.
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        let any = app.descendants(matching: .any)
        let football = app.toggles["settings.sport.tile.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(football.value as? String, "On, Premier League, Champions League", "followed, with its competitions")
        XCTAssertEqual(app.toggles["settings.sport.tile.Cricket"].value as? String, "On, International (men)")
        XCTAssertEqual(app.toggles["settings.sport.tile.Rugby league"].value as? String, "Off", "every catalogue sport is a tile")
        XCTAssertEqual(app.toggles["settings.sport.tile.Tennis"].value as? String, "Off")
        XCTAssertFalse(app.buttons["settings.sport.add"].exists, "#436: no + Add sport")
        XCTAssertFalse(app.buttons["settings.sport.row.Football"].exists, "#436: no sport rows")
        XCTAssertFalse(app.buttons["settings.sport.suggestion.add.League Cup"].exists, "1.16.0: no suggestions on this page")
        let spoilers = app.descendants(matching: .any)["settings.sport.spoilerFree"].firstMatch
        XCTAssertTrue(spoilers.exists)
        XCTAssertEqual(spoilers.value as? String, "On")
        for id in ["Football.Arsenal", "Football.Liverpool", "Cricket.Australia"] {
            XCTAssertTrue(any["settings.sport.favourite.\(id)"].exists, "the favourite \(id)")
        }
        XCTAssertTrue(app.buttons["settings.sport.favourite.add"].exists, "+ Add favourite (the fixture's server keeps team ids)")
        XCTAssertFalse(app.buttons["settings.menu.recording"].exists, "no Recording item")

        // D-44 batch 6: the Sport page sits beside the Settings menu; #279 (Apple 201): pressing the menu's Sport item opens
        // it and moves focus inside.
        reachTile(app, "Football")
        attach(app, "settings-sport-section")
        XCUIRemote.shared.press(.select, forDuration: 1.2)

        let first = any["settings.competitions.Premier League"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), "Choose competitions did not open")
        XCTAssertTrue(waitUntil(5) { first.hasFocus }, "focus is not on the first competition: \(focused(app).identifier)")
        XCTAssertEqual(first.value as? String, "On")
        XCTAssertEqual(any["settings.competitions.A-League"].value as? String, "Off")
        XCTAssertTrue(any["settings.competitions.search"].exists, "Search competitions")
        XCTAssertEqual(football.value as? String, "On, Premier League, Champions League", "the hold did not also press the tile")
        attach(app, "settings-sport-competitions")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { football.hasFocus }, "Menu did not return to Football: \(focused(app).identifier)")
        XCTAssertFalse(first.exists, "the pop-up closed")
    }

    /// Down from the tab bar into the page (Select on the menu's Sport), then across the tiles by their frames, until
    /// `sport`'s tile has focus.
    @MainActor
    private func reachTile(_ app: XCUIApplication, _ sport: String) {
        let target = app.toggles["settings.sport.tile.\(sport)"]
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
        XCTAssertTrue(target.hasFocus, "focus never reached \(sport): \(focused(app).identifier)")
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
        let first = app.descendants(matching: .any)["settings.sport.spoilerFree"].firstMatch
        // #436: the page's last control is My favourites' "+ Add favourite", under the tiles and the favourites.
        let last = app.buttons["settings.sport.favourite.add"]
        XCTAssertTrue(app.toggles["settings.sport.tile.Football"].waitForExistence(timeout: 10), app.debugDescription)
        walk(app, to: first)
        Thread.sleep(forTimeInterval: 1) // the focus move settles
        attach(app, "settings-sport-many-top")
        let top = first.frame.minY
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.exists && bar.frame.midY > 0 && bar.frame.midY < Self.barFoot, "the tab bar is on screen: \(bar.frame)")
        // tf/706 (Xcode Cloud): the clock's width can change between the shots (a minute ticks over), so both bands stop
        // where the first one does, and the two are the same size.
        let clock = app.descendants(matching: .any)["page.clock"]
        let stop: CGFloat? = clock.exists && clock.frame.minX > 0 ? clock.frame.minX : nil
        let before = try XCTUnwrap(band(app, stop: stop))
        walk(app, to: last)
        Thread.sleep(forTimeInterval: 1)
        attach(app, "settings-sport-many-scrolled")
        XCTAssertLessThan(first.frame.minY, top - 50, "the page did not scroll, so this proves nothing")
        XCTAssertTrue(bar.exists && bar.frame.midY > 0 && bar.frame.midY < Self.barFoot, "the tab bar stays: \(bar.frame)")
        // Drawn again, a few pixels round differently; a row behind the bar changes thousands (its card, text and switch).
        let after = try XCTUnwrap(band(app, stop: stop))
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
    private func band(_ app: XCUIApplication, stop: CGFloat?) -> [UInt8]? {
        let image = app.screenshot().image
        guard let cg = image.cgImage else { return nil }
        let scale = CGFloat(cg.width) / image.size.width
        let height = Int(Self.barFoot * scale)
        // 1.14.0: the tab bar's clock (top right, every tab) ticks over between the two shots; the band stops before it,
        // at `stop` (points), the same for both shots.
        let width = stop.map { min(cg.width, Int($0 * scale)) } ?? cg.width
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

    // MARK: #436 (Board D2): the sport tiles (a press follows or stops, a hold opens a followed sport's competitions)

    @MainActor
    private func launchOnTiles() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        XCTAssertTrue(app.toggles["settings.sport.tile.Football"].waitForExistence(timeout: 10), app.debugDescription)
        return app
    }

    /// A tile not followed: a hold does nothing (no pop-up, still off); a press follows it with its first competition;
    /// a press again stops following at once with the Undo toast, no question; Undo brings it back.
    @MainActor
    func testATilesPressFollowsAndStopsWithUndoAndItsHoldDoesNothingWhenNotFollowed() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let rugby = app.toggles["settings.sport.tile.Rugby league"]
        reachTile(app, "Rugby league")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertFalse(app.descendants(matching: .any)["settings.competitions"].waitForExistence(timeout: 1),
                       "a hold on a sport not followed opened Choose competitions")
        XCTAssertEqual(rugby.value as? String, "Off", "the hold did not also press the tile")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "On, NRL" }, "a press did not follow: \(rugby.value ?? "")")
        attach(app, "settings-sport-tile-followed")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "Off" }, "a press did not stop following")
        XCTAssertFalse(app.alerts.firstMatch.exists, "no question")
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stopped following Rugby league"].exists)
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo is not focused: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "On, NRL" }, "Undo did not bring Rugby league back")
    }

    /// Four tiles to a row, the cards' corner radius: the fixture's four catalogue sports are one row, left to right in
    /// the catalogue's order.
    @MainActor
    func testTheTilesAreFourToARowInTheCataloguesOrder() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let tiles = ["Football", "Cricket", "Rugby league", "Tennis"].map { app.toggles["settings.sport.tile.\($0)"] }
        for tile in tiles { XCTAssertTrue(tile.exists, "missing \(tile)") }
        let rows = Set(tiles.map { Int($0.frame.minY.rounded()) })
        XCTAssertEqual(rows.count, 1, "one row of four: \(tiles.map(\.frame))")
        XCTAssertEqual(tiles.map(\.frame.minX), tiles.map(\.frame.minX).sorted(), "the catalogue's order")
        attach(app, "settings-sport-tiles")
    }
}
#endif
