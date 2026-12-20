import XCTest

#if os(tvOS)
// #200 (C-U): Settings › Sport on the offline fixture (PIGTV_UI_TEST_SCREEN=settings-sport): the spoiler-free switch,
// the sport tiles (#436) and the favourites; #438 (1.20.0, D1): a followed sport's tile opens its pop-up with a press and
// lifts to move with a hold.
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
    /// on with their competitions) and My favourites; #438: pressing a followed tile opens its pop-up with focus on
    /// Following, and Menu returns focus to the tile.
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
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(football.value as? String, "On, Premier League, Champions League", "followed, with its competitions")
        XCTAssertEqual(app.descendants(matching: .any)["settings.sport.tile.Cricket"].value as? String, "On, International (men)")
        XCTAssertEqual(app.descendants(matching: .any)["settings.sport.tile.Rugby league"].value as? String, "Off", "every catalogue sport is a tile")
        XCTAssertEqual(app.descendants(matching: .any)["settings.sport.tile.Tennis"].value as? String, "Off")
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
        // #438 (1.20.0, D1): a followed tile's press opens its pop-up: Following first (focused), then its competitions.
        XCUIRemote.shared.press(.select)

        let following = any["settings.competitions.following"]
        XCTAssertTrue(following.waitForExistence(timeout: 5), "the sport pop-up did not open")
        XCTAssertTrue(waitUntil(5) { following.hasFocus }, "focus is not on Following: \(focused(app).identifier)")
        XCTAssertEqual(following.value as? String, "On")
        XCTAssertEqual(any["settings.competitions.Premier League"].value as? String, "On")
        XCTAssertEqual(any["settings.competitions.A-League"].value as? String, "Off")
        XCTAssertFalse(any["settings.competitions.search"].exists, "#438 (D1): no search")
        XCTAssertEqual(football.value as? String, "On, Premier League, Champions League", "the press changed nothing")
        attach(app, "settings-sport-competitions")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { football.hasFocus }, "Menu did not return to Football: \(focused(app).identifier)")
        XCTAssertFalse(following.exists, "the pop-up closed")
    }

    /// Down from the tab bar into the page (Select on the menu's Sport), then across the tiles by their frames, until
    /// `sport`'s tile has focus.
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
        // #447 (1.20.1): the page starts with My sports (the focus arrives on its first tile) and ends with Scores.
        let first = app.descendants(matching: .any)["settings.sport.tile.Football"].firstMatch
        // Hide scores, under the tiles and the favourites (a full-width row that Down always reaches).
        let last = app.descendants(matching: .any)["settings.sport.spoilerFree"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["settings.sport.tile.Football"].waitForExistence(timeout: 10), app.debugDescription)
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

    /// Down from the tab bar into the page (Select on the menu's Sport) until `target` has focus. #447 (1.20.1): Down from
    /// the Settings tab lands on the tile under it (the row's right end), so a tile target is reached by Left along the row.
    @MainActor
    private func walk(_ app: XCUIApplication, to target: XCUIElement) {
        let toTile = target.identifier.hasPrefix("settings.sport.tile.")
        for _ in 0..<24 {
            if target.hasFocus { break }
            let id = focused(app).identifier
            XCUIRemote.shared.press(id == "settings.menu.sport" ? .select : id.hasPrefix("settings.menu.") ? .up
                                    : toTile && id.hasPrefix("settings.sport.tile.") ? .left : .down)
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
        XCTAssertTrue(app.descendants(matching: .any)["settings.sport.tile.Football"].waitForExistence(timeout: 10), app.debugDescription)
        return app
    }

    /// #438 (1.20.0, D1): a tile not followed: a hold does nothing (no lift, no pop-up, still off); a press follows a
    /// one-competition sport with no pop-up; a press on it then opens its pop-up, whose Following off stops following at
    /// once with the Undo toast, no question; Undo brings it back.
    @MainActor
    func testATilesPressFollowsThenOpensItsPopUpWhoseFollowingOffOffersUndo() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let any = app.descendants(matching: .any)
        let rugby = app.descendants(matching: .any)["settings.sport.tile.Rugby league"]
        reachTile(app, "Rugby league")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertFalse(any["settings.competitions"].waitForExistence(timeout: 1), "a hold on a sport not followed opened a pop-up")
        XCTAssertFalse(rugby.isSelected, "a tile not followed can't be lifted")
        XCTAssertEqual(rugby.value as? String, "Off", "the hold did not also press the tile")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "On, NRL" }, "a press did not follow: \(rugby.value ?? "")")
        XCTAssertFalse(any["settings.competitions"].waitForExistence(timeout: 1), "one competition: no pop-up")
        attach(app, "settings-sport-tile-followed")
        XCTAssertTrue(waitUntil(5) { rugby.hasFocus }, "focus left the tile: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let following = any["settings.competitions.following"]
        XCTAssertTrue(following.waitForExistence(timeout: 5), "a followed tile's press did not open its pop-up")
        XCTAssertTrue(waitUntil(5) { following.hasFocus }, "focus is not on Following: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "Off" }, "Following off did not stop following")
        XCTAssertFalse(app.alerts.firstMatch.exists, "no question")
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stopped following Rugby league"].exists)
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo is not focused: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { rugby.value as? String == "On, NRL" }, "Undo did not bring Rugby league back")
    }

    /// #438 (D1): a press on a tile not followed whose sport has more than one competition (Tennis) follows it with its
    /// first competition and opens its pop-up at once, focus on Following; Menu returns to the tile, now the last followed.
    @MainActor
    func testAPressOnASportWithSeveralCompetitionsFollowsItAndOpensThem() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let any = app.descendants(matching: .any)
        let tennis = app.descendants(matching: .any)["settings.sport.tile.Tennis"]
        reachTile(app, "Tennis")
        XCUIRemote.shared.press(.select)
        let following = any["settings.competitions.following"]
        XCTAssertTrue(following.waitForExistence(timeout: 5), "the pop-up did not open after the follow")
        XCTAssertTrue(waitUntil(5) { following.hasFocus }, "focus is not on Following: \(focused(app).identifier)")
        XCTAssertEqual(any["settings.competitions.Grand Slams"].value as? String, "On", "its first competition on")
        XCTAssertEqual(any["settings.competitions.ATP Tour"].value as? String, "Off")
        XCTAssertEqual(tennis.value as? String, "On, Grand Slams")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { tennis.hasFocus }, "Menu did not return to Tennis: \(focused(app).identifier)")
        let rugby = app.descendants(matching: .any)["settings.sport.tile.Rugby league"]
        XCTAssertLessThan(tennis.frame.minX, rugby.frame.minX, "the new follow joins the end of the followed tiles")
    }

    /// #438 (D1): holding a followed tile lifts it (selected, over an empty well); Right moves it one place, past the
    /// other followed tile but never past the unfollowed ones; Select drops it, saved; Back restores the order, unsaved.
    @MainActor
    func testHoldLiftsAFollowedTileThatMovesDropsAndBackRestores() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let any = app.descendants(matching: .any)
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"]
        let cricket = app.descendants(matching: .any)["settings.sport.tile.Cricket"]
        let well = any["settings.sport.tile.well"]
        reachTile(app, "Football")
        XCTAssertLessThan(football.frame.minX, cricket.frame.minX, "the account's order: Football, then Cricket")
        XCTAssertFalse(well.exists)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(waitUntil(5) { football.isSelected }, "the hold did not lift Football")
        XCTAssertTrue(well.exists, "the landing place's well")
        XCTAssertFalse(any["settings.competitions"].exists, "a hold opens no pop-up")
        // Codex (rebase round 1): a waiting tile reads as dimmed; the lifted one stays enabled.
        XCTAssertFalse(cricket.isEnabled, "a waiting tile is disabled")
        XCTAssertTrue(football.isEnabled, "the lifted tile stays enabled")
        attach(app, "settings-sport-tile-lifted")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil(5) { football.frame.minX > cricket.frame.minX }, "Right did not move Football past Cricket")
        XCUIRemote.shared.press(.right)
        Thread.sleep(forTimeInterval: 0.5)
        let rugby = app.descendants(matching: .any)["settings.sport.tile.Rugby league"]
        XCTAssertLessThan(football.frame.minX, rugby.frame.minX, "never past a tile not followed")
        XCTAssertTrue(football.hasFocus, "the focus stays on the lifted tile: \(focused(app).identifier)")
        attach(app, "settings-sport-tile-moved")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { !football.isSelected }, "Select did not drop Football")
        XCTAssertFalse(well.exists)
        XCTAssertGreaterThan(football.frame.minX, cricket.frame.minX, "dropped (saved) after Cricket")
        XCTAssertFalse(any["settings.competitions"].exists, "the drop opens no pop-up")

        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(waitUntil(5) { football.isSelected }, "the hold did not lift Football again")
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil(5) { football.exists && football.frame.minX < cricket.frame.minX }, "Left did not move Football back")
        // 1.20.0 (Mac gate): Left from the first followed place (the waiting tiles disabled) moved the focus to the Settings
        // menu, which closed the page; the menu takes no focus while a tile is lifted.
        XCTAssertTrue(football.hasFocus, "the focus stays on the lifted tile: \(focused(app).identifier)")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !football.isSelected }, "Back did not put Football down")
        XCTAssertTrue(waitUntil(5) { football.frame.minX > cricket.frame.minX }, "Back restores the order before the lift")
        XCTAssertTrue(app.buttons["settings.menu.sport"].exists && football.exists, "Back stayed on the page")
    }

    /// Four tiles to a row, the cards' corner radius: the fixture's four catalogue sports are one row, left to right: the
    /// followed in the account's order (#438), then the others in the catalogue's.
    @MainActor
    func testTheTilesAreFourToARowInTheCataloguesOrder() throws {
        continueAfterFailure = false
        let app = launchOnTiles()
        let tiles = ["Football", "Cricket", "Rugby league", "Tennis"].map { app.descendants(matching: .any)["settings.sport.tile.\($0)"] }
        for tile in tiles { XCTAssertTrue(tile.exists, "missing \(tile)") }
        let rows = Set(tiles.map { Int($0.frame.minY.rounded()) })
        XCTAssertEqual(rows.count, 1, "one row of four: \(tiles.map(\.frame))")
        XCTAssertEqual(tiles.map(\.frame.minX), tiles.map(\.frame.minX).sorted(), "the catalogue's order")
        attach(app, "settings-sport-tiles")
    }
}
#endif
