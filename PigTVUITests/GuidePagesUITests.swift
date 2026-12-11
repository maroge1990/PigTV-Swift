import XCTest

#if os(tvOS)
// D-44 batch 4 (Apple 106–110): the TV Guide's strip, chips and tools, its long-press menu, and its pages (programme
// details, the channel page, Search with Jump to), on the offline guide fixture (PIGTV_UI_TEST_SCREEN=guide; no server).
final class GuidePagesUITests: XCTestCase {
    private let tile = "Sky Sports Main Event"
    /// The channel tile's own label: its number, then its name, as a current server's guide reads (the fixture numbers it 501).
    private let tileLabel = "501 Sky Sports Main Event"

    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func focusedLabel(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.label : "<none>"
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ screen: String = "guide", search: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        if let search { app.launchEnvironment["PIGTV_UI_TEST_SEARCH"] = search }
        app.launch()
        XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 10), "guide grid not shown")
        return app
    }

    /// Down into the grid, then Right onto a later programme in the first row.
    private func enterFirstRow(_ app: XCUIApplication) {
        for _ in 0..<8 where focusedLabel(app) != tileLabel && !focusedLabel(app).contains(", ") {
            XCUIRemote.shared.press(.down)
        }
        if focusedLabel(app) == tileLabel { XCUIRemote.shared.press(.right) }
    }

    /// Round 53, F2 A: the focused programme's display-only panel (it was the strip).
    private func strip(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["guide.panel"]
    }

    private func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    /// 106: the slim strip reads the focused programme (title, then times, channel, status, description), says how to
    /// reach the options, and the chips and tools share one row.
    @MainActor
    func testTheStripReadsTheFocusedProgramme() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        let title = String(programme.dropFirst(tile.count + 2))
        XCTAssertTrue(waitUntil { self.strip(app).exists && self.strip(app).label == title },
                      "the strip does not read the focused programme: \(strip(app).exists ? strip(app).label : "<no strip>") vs \(title)")
        XCTAssertTrue((strip(app).value as? String)?.contains(tile) == true, "the strip names no channel: \(strip(app).value ?? "")")
        XCTAssertFalse(app.staticTexts["Long press for options"].exists, "#341: no hint under the strip")
        // A17 (TestFlight 504): the category pills are one line (build 2, D2: the page's first row, no header); the
        // day strip replaces Now / Earlier / Later / Jump to… (F3 B); the panel has no button and is never focused (F2 A).
        for name in ["All", "Favourites", "Sport", "Movies"] {
            XCTAssertTrue(app.buttons[name].exists, "no \(name) in the header pills")
        }
        for name in ["Earlier", "Later", "Jump to…", "Details"] { XCTAssertFalse(app.buttons[name].exists, "\(name) is still drawn") }
        XCTAssertTrue(app.buttons["guide.day.Now"].exists, "no day strip")
        XCTAssertFalse(app.buttons["Sports"].exists, "the lone sport category is listed twice")
        // Build 2 (D2): no header and no Search pill above the pills; the line starts at y 140 under the tab bar.
        XCTAssertFalse(app.buttons["page.header.search"].exists, "the header's Search pill is still drawn")
        XCTAssertEqual(app.buttons["Favourites"].frame.minY, 140, accuracy: 2, "the category line does not start at y 140")
        XCTAssertGreaterThan(strip(app).frame.minX, app.buttons["guide.day.Now"].frame.maxX, "the panel is right of the strip")
        XCUIRemote.shared.press(.down)
        let below = focusedLabel(app)
        let belowTitle = below.components(separatedBy: ", ").dropFirst().joined(separator: ", ")
        XCTAssertTrue(waitUntil { self.strip(app).label == belowTitle },
                      "the strip did not follow focus down: \(strip(app).label) vs \(below)")
        attach(app, "Guide strip")
    }

    /// 107: a long press opens PigTV's menu card beside the programme (not the system menu), RECORD first with focus on
    /// Record this programme; Back closes it and focus is on the programme again.
    @MainActor
    func testLongPressOpensTheMenuCardBesideTheProgramme() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        let cell = focused(app).frame
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let record = app.buttons["menu.recordThis"]
        XCTAssertTrue(record.waitForExistence(timeout: 3), "no menu card")
        XCTAssertTrue(waitUntil { record.hasFocus }, "focus is not on Record this programme: \(focusedLabel(app))")
        let order = ["menu.recordThis", "menu.moreOptions", "menu.details", "menu.schedule", "menu.favourite"]
        let tops = order.map { app.buttons[$0].frame.minY }
        XCTAssertEqual(tops, tops.sorted(), "the menu is out of order: \(order) at \(tops)")
        XCTAssertFalse(record.frame.intersects(cell), "the card covers the programme")
        XCTAssertTrue(app.staticTexts["Record"].exists)
        attach(app, "Guide menu card")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !record.exists }, "Back did not close the card")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// 114: the menu's More options… opens the record page (not the old Record sheet): What, When it stops, focus on
    /// Record programme; Back closes it.
    @MainActor
    func testMoreOptionsOpensTheRecordPage() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let more = app.buttons["menu.moreOptions"]
        XCTAssertTrue(more.waitForExistence(timeout: 3), "no menu card")
        for _ in 0..<4 where !more.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(more.hasFocus, "focus: \(focusedLabel(app))")
        XCUIRemote.shared.press(.select)
        let page = app.descendants(matching: .any)["record.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "no record page")
        XCTAssertTrue(app.buttons["record.what.this"].exists && app.buttons["record.row.extra"].exists)
        XCTAssertTrue(waitUntil { app.buttons["record.schedule"].hasFocus }, "focus: \(focusedLabel(app))")
        attach(app, "Guide record page")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !page.exists }, "Back did not close the page")
    }

    /// 108 (#49): Select on a later programme pushes its page (hero, Record as the primary, Also on <channel>); Back
    /// pops it and focus is on the programme again, with no timed retries.
    @MainActor
    func testProgrammeDetailsIsAPageAndBackReturnsFocusToTheProgramme() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        XCUIRemote.shared.press(.select)
        let record = app.buttons["details.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 5), "no programme page")
        XCTAssertTrue(waitUntil { record.hasFocus }, "Record is not focused: \(focusedLabel(app))")
        // Round 53 (R53TvProgramme): "Later on <channel>" is the column right of the hero, ending on Full schedule (no
        // Channel schedule button).
        let laterOn = app.staticTexts["Later on \(tile)"]
        XCTAssertTrue(laterOn.exists, "no Later on \(tile) column")
        XCTAssertFalse(app.buttons["Channel schedule"].exists, "README 4: Full schedule replaces it")
        // #243 (Apple 170): one ProgrammeHero on both pages, its actions inside the card
        let hero = app.descendants(matching: .any)["programme.hero"]
        XCTAssertTrue(hero.exists, "the programme page's hero")
        XCTAssertTrue(hero.frame.contains(record.frame), "Record sits inside the hero card")
        XCTAssertGreaterThan(laterOn.frame.minX, hero.frame.maxX, "the column is right of the hero")
        attach(app, "Programme page")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !record.exists }, "Back did not leave the page")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// 109: the menu's Channel schedule pushes the one channel page (hero with Watch live and the favourite, UP NEXT,
    /// then the days); "Channel and favourites" is gone; Back returns focus to the programme.
    @MainActor
    func testChannelScheduleOpensTheChannelPage() throws {
        let app = launch()
        enterFirstRow(app)
        let programme = focusedLabel(app)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let schedule = app.buttons["menu.schedule"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 3), "no menu card")
        for _ in 0..<6 where !schedule.hasFocus { XCUIRemote.shared.press(.down) }
        XCUIRemote.shared.press(.select)
        let watch = app.buttons["channel.watch"]
        XCTAssertTrue(watch.waitForExistence(timeout: 5), "no channel page")
        XCTAssertTrue(waitUntil { watch.hasFocus }, "Watch live is not focused: \(focusedLabel(app))")
        XCTAssertTrue(app.staticTexts["UP NEXT"].exists, "no Up next")
        let hero = app.descendants(matching: .any)["programme.hero"]
        XCTAssertTrue(hero.exists && hero.frame.contains(watch.frame) && hero.frame.contains(app.staticTexts["UP NEXT"].frame),
                      "the same hero as the programme page, Watch live inside, Up next beside")
        XCTAssertTrue(app.buttons["details.favourite"].exists, "no favourite on the channel page")
        XCTAssertTrue(app.staticTexts["Today"].exists || app.staticTexts["Tomorrow"].exists, "no days list")
        XCTAssertFalse(app.buttons["Channel and favourites"].exists)
        attach(app, "Channel page")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !watch.exists }, "Back did not leave the page")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// 110 (#57's Apple half): Search and Jump to are one page, side by side; a search finds programmes in the loaded
    /// guide, and a result opens that programme's page (Back returns to the search).
    @MainActor
    func testSearchAndJumpToShareOnePageAndAResultOpensItsProgramme() throws {
        try XCTSkipIf(true, "build 2 (D2, D5): the header's Search pill is gone; Search is a tab (re-point this at it)")
        let app = launch(search: "Highlights")
        enterFirstRow(app)
        // Round 53: up past the day strip to the header, then right to its Search pill.
        var upPath: [String] = [focusedID(app)]
        // The header row is one focus section: Up lands in it (on a pill or on Search).
        for _ in 0..<4 where !focusedID(app).hasPrefix("guide.filter.") && focusedID(app) != "page.header.search" {
            XCUIRemote.shared.press(.up); upPath.append(focusedID(app))
        }
        for _ in 0..<14 where focusedID(app) != "page.header.search" { XCUIRemote.shared.press(.right); upPath.append(focusedID(app)) }
        XCTAssertEqual(focusedID(app), "page.header.search", "could not reach Search: \(upPath)")
        XCUIRemote.shared.press(.select)
        let field = app.descendants(matching: .any)["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search page")
        let show = app.buttons["Show guide"]
        XCTAssertTrue(show.exists, "Jump to is not on the search page")
        XCTAssertLessThan(field.frame.maxX, show.frame.minX, "Search and Jump to are not side by side")
        let heading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Programmes · next 24 hours · ")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "no programme results")
        XCTAssertNotEqual(heading.label, "Programmes · next 24 hours · 0")
        attach(app, "Search page")
        var path: [String] = []
        for _ in 0..<6 where !focusedLabel(app).hasPrefix("Highlights") { XCUIRemote.shared.press(.down); path.append(focusedLabel(app)) }
        let result = focusedLabel(app)
        XCTAssertTrue(result.hasPrefix("Highlights"), "could not reach a result: \(path)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil { app.buttons["details.record"].exists || app.buttons["Watch live"].exists }, "the result did not open its page")
        XCTAssertTrue(app.staticTexts[String(result.prefix { $0 != "," })].exists, "the page is not the result's programme")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { field.exists && self.focusedLabel(app) == result }, "Back did not return to the result: \(focusedLabel(app))")
    }

    /// Codex round 1, M1: Jump to's Show guide on the Search page (opened from the header's Search pill) moves the Guide
    /// to the chosen day and hour. It waited for focus to return to a tool the round 53 header no longer has, and the
    /// chosen time was dropped.
    @MainActor
    func testShowGuideFromTheHeadersSearchMovesTheGuide() throws {
        try XCTSkipIf(true, "build 2 (D2, D5): the header's Search pill is gone; Search is a tab (re-point this at it)")
        let app = launch()
        enterFirstRow(app)
        let heading = app.descendants(matching: .any)["guide.days.heading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertTrue(heading.label.hasPrefix("Today"), heading.label)
        // Review of 481: Right from a pill that is not the last moves to the next pill, not to Search.
        moveFocus(app, to: app.buttons["guide.filter.all"], "All")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil { self.focusedID(app) == "guide.filter.favourites" }, "Right from All went to \(focusedID(app))")
        moveFocus(app, to: app.buttons["page.header.search"], "Search")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["search.field"].waitForExistence(timeout: 5), "no search page")
        // Two days on (Jump to's third day chip), at 9 pm.
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: Date()))!
        let chip = app.buttons[day.formatted(.dateTime.weekday(.abbreviated).day())]
        moveFocus(app, to: chip, "the day chip")
        XCUIRemote.shared.press(.select)
        let nine = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day)!.formatted(.dateTime.hour())
        moveFocus(app, to: app.buttons[nine], "the 9 pm button")
        XCUIRemote.shared.press(.select)
        moveFocus(app, to: app.buttons["Show guide"], "Show guide")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 5), "Show guide did not return to the Guide")
        let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day) - 1]
        XCTAssertTrue(waitUntil { heading.label.hasPrefix(weekday) }, "the Guide did not move to \(weekday): \(heading.label)")
        XCTAssertTrue(app.buttons["guide.day.\(weekday)"].isSelected, "the strip does not choose \(weekday)")
        // The exact hour: the grid publishes its committed viewport (ISO time) as its value.
        let grid = app.collectionViews["guide.grid"]
        let nineISO = ISO8601DateFormatter().string(from: calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day)!)
        XCTAssertTrue(waitUntil { (grid.value as? String) == nineISO }, "the grid is not at 9 pm: \((grid.value as? String) ?? "<none>")")
        // Review of 480: focus goes into the grid once the pop has restored it (not left on Search).
        XCTAssertTrue(waitUntil { grid.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true")).exists },
                      "a grid cell does not have focus: \(focusedID(app)) \(focusedLabel(app))")
    }

    /// Moves focus onto `target` by its frame (as BrandDepthUITests does).
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement, _ name: String) {
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no \(name)")
        for _ in 0..<20 {
            if target.hasFocus { return }
            let a = focused(app).frame, b = target.frame
            if abs(a.midY - b.midY) > max(25, b.height / 2) {
                XCUIRemote.shared.press(a.midY < b.midY ? .down : .up)
            } else { XCUIRemote.shared.press(a.midX < b.midX ? .right : .left) }
            for _ in 0..<15 where !target.hasFocus { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(target.hasFocus, "could not focus \(name) (focus on \(focusedID(app)) \(focusedLabel(app)))")
    }

    /// Codex review of 478 and validation of 479 (finding A): Later on is a sibling column whose focus section spans the
    /// hero's height, so Right alone (no Up) moves from the hero's last action into it, with six later rows under a short
    /// hero and with none (only its heading and Full schedule); the remote then reaches Full schedule and the page
    /// scrolls it on screen.
    @MainActor
    func testRightFromTheLastHeroActionReachesLaterOnWithSixRows() throws {
        rightReachesLaterOn(["PIGTV_UI_TEST_SHORT_DESCRIPTION": "1"], rows: true, shot: "Programme page, short hero")
    }

    @MainActor
    func testRightFromTheLastHeroActionReachesLaterOnWithNoRows() throws {
        rightReachesLaterOn(["PIGTV_UI_TEST_LATER": "none"], rows: false, shot: "Programme page, nothing later")
    }

    private func rightReachesLaterOn(_ environment: [String: String], rows: Bool, shot: String) {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "programme"
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launch()
        let full = app.buttons["details.fullSchedule"]
        XCTAssertTrue(full.waitForExistence(timeout: 15), "no Full schedule on the programme page")
        let row = app.buttons["details.later.row"].firstMatch
        XCTAssertEqual(row.exists, rows, rows ? "no Later on rows" : "the fixture still lists later rows")
        let hero = app.descendants(matching: .any)["programme.hero"]
        XCTAssertTrue(waitUntil { self.focused(app).exists && hero.frame.contains(self.focused(app).frame) },
                      "focus does not start on a hero action: \(focusedID(app))")
        let layout = "hero \(hero.frame), first row \(row.exists ? row.frame : .zero), Full schedule \(full.frame)"
        let column: Set<String> = ["details.later.row", "details.fullSchedule"]
        // Right only: across the hero's actions, then from the last one into the column.
        var path: [String] = [focusedID(app)]
        var last = ""
        for _ in 0..<8 where !column.contains(focusedID(app)) {
            last = focusedID(app)
            XCUIRemote.shared.press(.right)
            _ = waitUntil(1) { self.focusedID(app) != last }
            path.append(focusedID(app))
        }
        XCTAssertTrue(column.contains(focusedID(app)), "Right never left the hero for Later on: \(path); \(layout)")
        XCTAssertEqual(last, "details.favourite", "Favourite, the hero's last action, had the focus before the Right press: \(path)")
        for _ in 0..<10 where !full.hasFocus { XCUIRemote.shared.press(.down); path.append(focusedID(app)) }
        XCTAssertTrue(waitUntil { full.hasFocus }, "the remote did not reach Full schedule: \(path); \(layout)")
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(waitUntil { screen.contains(full.frame) }, "Full schedule is focused but off screen: \(full.frame) in \(screen)")
        attach(app, shot)
    }
}
#endif
