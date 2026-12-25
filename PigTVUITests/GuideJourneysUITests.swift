import XCTest

#if os(tvOS)
/// The TV Guide by the remote (TV1, TV2, TV3, TV6 and TV7 in the map of screen tests).
final class GuideJourneysUITests: XCTestCase, TVJourney {
    override func setUp() { continueAfterFailure = false }

    private let tile = "Sky Sports Main Event"
    private let tileLabel = "501 Sky Sports Main Event"

    /// A failed run may leave the Guide on another category for the next suite; a passing one puts All back itself.
    override func tearDown() {
        if testRun?.hasSucceeded == false {
            let app = XCUIApplication()
            app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
            app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = "all"
            app.launch()
            _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
            app.terminate()
        }
        super.tearDown()
    }

    // MARK: The grid

    private func launchGrid() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "guide"
        app.launch()
        XCTAssertTrue(app.collectionViews["guide.grid"].waitForExistence(timeout: 10), "the guide grid")
        enterFirstRow(app)
        return app
    }

    private func enterFirstRow(_ app: XCUIApplication) {
        for _ in 0..<8 where focusedLabel(app) != tileLabel && !focusedLabel(app).contains(", ") { press(.down) }
        if focusedLabel(app) == tileLabel { press(.right) }
        XCTAssertTrue(waitUntil(2) { onFirstRow(app) }, "no programme of the first row focused: \(focusedLabel(app))")
    }

    private func onFirstRow(_ app: XCUIApplication) -> Bool { focusedLabel(app).hasPrefix("\(tile), ") }

    /// The time at the grid's left edge.
    private func viewport(_ app: XCUIApplication) -> String {
        (app.collectionViews["guide.grid"].value as? String) ?? "<none>"
    }

    private func currentHalfHour() -> String {
        let half = (Date().timeIntervalSince1970 / 1800).rounded(.down) * 1800
        return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: half))
    }

    /// The live baseline moves on at each :00 and :30: a run that compares with it starts clear of the next one.
    private func startClearOfTheHalfHour(margin: TimeInterval = 120) {
        let now = Date().timeIntervalSince1970
        let next = (floor(now / 1800) + 1) * 1800
        if next - now < margin { Thread.sleep(forTimeInterval: next - now + 3) }
    }

    /// TV1: the strip follows the focus; up and down stay in one time column inside the grid; right moves through the day
    /// and left comes back to the tile at now; right goes on past midnight.
    @MainActor
    func testTheRemoteMovesThroughTheGrid() throws {
        startClearOfTheHalfHour()
        let app = launchGrid()
        let baseline = viewport(app)
        let strip = element(app, "guide.panel")
        press(.right)
        let title = String(focusedLabel(app).dropFirst(tile.count + 2))
        XCTAssertTrue(waitUntil { strip.exists && strip.label == title }, "the strip does not read \(title)")

        press(.right, 2)
        let start = focusedLabel(app), column = focused(app).frame, sideways = viewport(app)
        let grid = app.collectionViews["guide.grid"].frame
        for (step, button) in ([XCUIRemote.Button](repeating: .down, count: 8) + [XCUIRemote.Button](repeating: .up, count: 8)).enumerated() {
            press(button)
            let label = focusedLabel(app), frame = focused(app).frame
            XCTAssertTrue(label.contains(", "), "step \(step): left the programmes for \(label)")
            if step == 0 { XCTAssertNotEqual(label, start, "Down did not move") }
            XCTAssertTrue(frame.maxX > column.minX && frame.minX < column.maxX, "step \(step): \(label) \(frame) is not under \(column)")
            XCTAssertTrue(frame.minY >= grid.minY - 1 && frame.maxY <= grid.maxY + 1, "step \(step): \(label) \(frame) is outside the grid \(grid)")
            XCTAssertEqual(viewport(app), sideways, "step \(step): the grid moved sideways")
        }
        XCTAssertEqual(focusedLabel(app), start, "Up did not come back to the programme")

        var labels = [start]
        for _ in 0..<9 { press(.right); labels.append(focusedLabel(app)) }
        XCTAssertGreaterThanOrEqual(Set(labels).count, 7, "the focus stalled: \(labels)")
        XCTAssertNotEqual(viewport(app), baseline, "the grid did not scroll")
        for _ in 0..<20 where focusedLabel(app).contains(", ") { press(.left) }
        XCTAssertEqual(focusedLabel(app), tileLabel, "Left did not reach the channel's tile")
        XCTAssertEqual(viewport(app), baseline, "Left did not come back to now")

        let iso = ISO8601DateFormatter()
        let nextDay = try XCTUnwrap(iso.date(from: baseline)).addingTimeInterval(24 * 3600)
        labels = []
        for _ in 0..<60 {
            press(.right)
            labels.append(focusedLabel(app))
            XCTAssertTrue(onFirstRow(app), "the focus left the row: \(labels.suffix(5))")
            if let now = iso.date(from: viewport(app)), now >= nextDay { break }
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(iso.date(from: viewport(app))), nextDay, "the grid stops before the next day: \(labels.suffix(10))")
        XCTAssertGreaterThanOrEqual(Set(labels.suffix(20)).count, 4, "the focus stalled near the end: \(labels.suffix(20))")
    }

    /// TV2: a day chip moves the grid and keeps the focus; Play/Pause and Now both come back to now; Down returns to the grid.
    @MainActor
    func testTheDayStripAndTheWaysBackToNow() throws {
        let app = launchGrid()
        let baseline = viewport(app)
        press(.up)
        XCTAssertTrue(waitUntil(2) { focusedID(app) == "guide.day.Now" }, "Up did not reach Now: \(focusedID(app))")
        var seen = [baseline]
        for _ in 0..<2 {
            press(.right)
            let chip = focusedID(app), before = viewport(app)
            XCTAssertTrue(chip.hasPrefix("guide.day."), "Right left the strip: \(chip)")
            press(.select)
            XCTAssertTrue(waitUntil(5) { viewport(app) != before }, "\(chip) did not move the grid")
            XCTAssertEqual(focusedID(app), chip, "the chip lost the focus")
            seen.append(viewport(app))
        }
        XCTAssertEqual(Set(seen).count, 3, "each chip moved the grid: \(seen)")
        let iso = ISO8601DateFormatter()
        let first = try XCTUnwrap(iso.date(from: seen[0])), last = try XCTUnwrap(iso.date(from: seen[2]))
        XCTAssertGreaterThan(last.timeIntervalSince(first), 6 * 3600, "the grid is not on a later day: \(seen)")

        // Now is the half hour at the press, which may have moved on during the run.
        let atNow = { [baseline, self.currentHalfHour()].contains(self.viewport(app)) }
        press(.playPause)
        XCTAssertTrue(waitUntil(5, atNow), "Play/Pause did not come back to now: \(viewport(app))")
        enterFirstRow(app)

        press(.right, 6)
        let later = focusedLabel(app)
        XCTAssertFalse(atNow(), "the grid did not scroll")
        press(.up)
        XCTAssertTrue(waitUntil(2) { focusedID(app) == "guide.day.Now" }, "Up did not reach Now: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { atNow() && onFirstRow(app) }, "Now: \(focusedLabel(app)) at \(viewport(app))")
        XCTAssertNotEqual(focusedLabel(app), later, "the focus did not follow the grid")
        press(.left)
        XCTAssertEqual(focusedLabel(app), tileLabel, "the focus was not on the programme on now")
    }

    /// #642: back on the Guide's tab after hours away: at now, also when a later day was being looked at.
    @MainActor
    func testTheGuideComesBackAtNowWhateverDayWasShown() throws {
        startClearOfTheHalfHour()
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_AWAY"] = "3"
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["TV Guide"].waitForExistence(timeout: 15))
        let grid = app.collectionViews["guide.grid"]
        let onBar = { app.tabBars.buttons["TV Guide"].hasFocus || app.tabBars.buttons["Recordings"].hasFocus || app.tabBars.buttons["Sport"].hasFocus }
        func tab(_ name: String) {
            for _ in 0..<6 where !onBar() { press(.up) }
            for _ in 0..<4 where !app.tabBars.buttons[name].hasFocus {
                press(name == "Recordings" || app.tabBars.buttons["Sport"].hasFocus ? .right : .left)
            }
            XCTAssertTrue(app.tabBars.buttons[name].hasFocus, "\(name): \(focusedLabel(app))")
        }
        tab("TV Guide")
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let iso = ISO8601DateFormatter()
        let atNow = { self.viewport(app) == self.currentHalfHour() }
        XCTAssertTrue(waitUntil(5, atNow))
        /// Down to the day buttons, along to the one `steps` right of Now, and Select.
        func choose(_ steps: Int) {
            for _ in 0..<6 where !focusedID(app).hasPrefix("guide.day.") { press(.down) }
            for _ in 0..<8 where focusedID(app) != "guide.day.Now" { press(.left) }
            press(.right, steps)
            XCTAssertTrue(focusedID(app).hasPrefix("guide.day."), focusedID(app))
            let before = viewport(app)
            press(.select)
            XCTAssertTrue(waitUntil(5) { viewport(app) != before }, "the grid did not move")
            Thread.sleep(forTimeInterval: 1)
        }
        func leaveAndComeBack() {
            tab("Recordings")
            XCTAssertTrue(waitUntil(10) { !grid.exists || !grid.isHittable }, "the Guide did not go")
            tab("TV Guide")
            XCTAssertTrue(waitUntil(10, atNow), "back at now, not \(viewport(app))")
        }
        choose(1)
        leaveAndComeBack()
        choose(3)
        let later = viewport(app)
        XCTAssertFalse(Calendar.current.isDateInToday(try XCTUnwrap(iso.date(from: later))), "not a later day: \(later)")
        leaveAndComeBack()
    }

    /// TV3: the programme's card swaps for its channel's without the grid taking the focus; the hold menu opens on Record
    /// and each of its pages closes with Menu back onto the programme.
    @MainActor
    func testAProgrammesCardAndHoldMenuGiveTheFocusBack() throws {
        let app = launchGrid()
        press(.right)
        XCTAssertTrue(waitUntil(2) { onFirstRow(app) }, "no programme focused: \(focusedLabel(app))")
        let programme = focusedLabel(app)
        let programmeCard = element(app, "guide.card.programme"), channelCard = element(app, "guide.card.channel")
        func closes(_ page: XCUIElement, _ what: String) {
            Thread.sleep(forTimeInterval: 0.5) // the end of the appearance: a Menu press during it is ignored
            press(.menu)
            XCTAssertTrue(page.waitForNonExistence(timeout: 5), "Menu did not close \(what)")
            XCTAssertTrue(waitUntil(5) { focusedLabel(app) == programme }, "\(what): the focus did not come back: \(focusedLabel(app))")
        }

        press(.select)
        XCTAssertTrue(programmeCard.waitForExistence(timeout: 5), "no programme card")
        XCTAssertTrue(waitUntil { app.buttons["card.record"].hasFocus }, "Record is not focused: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5)
        press(.right)
        XCTAssertTrue(waitUntil { app.buttons["card.channel"].hasFocus }, "Channel is not focused: \(focusedID(app))")
        press(.select)
        var seen: [String] = []
        let until = Date().addingTimeInterval(3)
        while Date() < until { seen.append(focusedID(app)); Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertTrue(seen.allSatisfy { $0.hasPrefix("card.") || $0.hasPrefix("details.") || $0 == "<none>" },
                      "the grid took the focus during the swap: \(seen)")
        XCTAssertTrue(waitUntil(5) { channelCard.exists && app.buttons["card.watch"].hasFocus }, "the channel's card on Watch live: \(focusedID(app))")
        closes(channelCard, "the channel's card")

        let record = app.buttons["menu.recordThis"]
        func holdMenu() {
            XCUIRemote.shared.press(.select, forDuration: 1.5)
            XCTAssertTrue(record.waitForExistence(timeout: 3), "a hold opened no menu")
            XCTAssertTrue(waitUntil { record.hasFocus }, "the menu is not on Record this programme: \(focusedID(app))")
        }
        holdMenu()
        closes(record, "the hold menu")
        for (row, page, focus) in [("menu.moreOptions", element(app, "record.page"), "record.schedule"),
                                   ("menu.details", programmeCard, "card."),
                                   ("menu.schedule", channelCard, "card.")] {
            holdMenu()
            XCTAssertTrue(press(app, .down, upTo: 6) { focusedID(app) == row }, "Down never reached \(row): \(focusedID(app))")
            press(.select)
            XCTAssertTrue(page.waitForExistence(timeout: 5), "\(row) opened nothing")
            XCTAssertTrue(waitUntil { focusedID(app).hasPrefix(focus) }, "\(row): the focus is on \(focusedID(app))")
            closes(page, row)
        }
    }

    // MARK: The categories

    /// The Guide reached from the tab bar, the focus on its Category button.
    private func launchBand(filter: String = "all", many: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_GUIDE_FILTER"] = filter
        if many {
            app.launchEnvironment["PIGTV_UI_TEST_LONG_CATEGORIES"] = "1"
            app.launchEnvironment["PIGTV_UI_TEST_VERY_LONG_CATEGORY"] = "1"
            app.launchEnvironment["PIGTV_UI_TEST_MANY_CATEGORIES"] = "1"
        }
        app.launch()
        let tab = app.tabBars.buttons["TV Guide"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "the tab bar")
        XCTAssertTrue(press(app, .right, upTo: 3) { tab.hasFocus }, "could not reach the TV Guide's tab")
        toCategoryButton(app)
        return app
    }

    /// Down from the tab bar lands by the tab's place, which can be a day chip first.
    private func toCategoryButton(_ app: XCUIApplication) {
        let button = app.buttons["guide.category"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no Category button")
        XCTAssertTrue(press(app, .down, upTo: 6) { button.hasFocus }, "Down never reached the Category button: \(focusedID(app))")
    }

    private func openCategories(_ app: XCUIApplication, on row: String) {
        press(.select)
        XCTAssertTrue(element(app, "guide.categories").waitForExistence(timeout: 5), "the categories did not open")
        XCTAssertTrue(waitUntil(3) { focusedID(app) == row }, "they opened on \(focusedID(app)), not \(row)")
    }

    /// TV6: the list opens on the chosen category, however far down; Menu changes nothing; a choice closes it onto the
    /// button; Up always reaches the tabs, Favourites included.
    @MainActor
    func testTheCategoryList() {
        let app = launchBand(filter: "1:extra-40", many: true)
        let button = app.buttons["guide.category"], tab = app.tabBars.buttons["TV Guide"]
        openCategories(app, on: "guide.filter.1:extra-40")
        let row = focused(app).frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(CGPoint(x: row.midX, y: row.midY)), "the chosen row is off screen: \(row)")
        press(.down)
        press(.menu)
        XCTAssertTrue(waitUntil(3) { button.hasFocus }, "Menu did not close onto the button: \(focusedID(app))")
        XCTAssertEqual(button.label, "Extra Category 40", "Menu changed the category")
        press(.menu)
        XCTAssertTrue(waitUntil(3) { tab.hasFocus }, "Menu from the button did not reach the tab bar: \(focusedID(app))")

        toCategoryButton(app)
        openCategories(app, on: "guide.filter.1:extra-40")
        for _ in 0..<10 where focusedID(app) != "guide.filter.all" { XCUIRemote.shared.press(.up, forDuration: 2) }
        XCTAssertEqual(focusedID(app), "guide.filter.all", "Up never reached the top")
        press(.down)
        XCTAssertTrue(waitUntil(2) { focusedID(app) == "guide.filter.favourites" }, "Down: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(3) { !element(app, "guide.categories").exists && button.hasFocus }, "the choice did not close onto the button: \(focusedID(app))")
        XCTAssertEqual(button.label, "Favourites")

        press(.down)
        XCTAssertTrue(waitUntil(2) { focusedID(app).hasPrefix("guide.day.") }, "Down did not reach the days: \(focusedID(app))")
        press(.up)
        XCTAssertTrue(waitUntil(2) { button.hasFocus }, "Up from the days: \(focusedID(app))")
        press(.up)
        XCTAssertTrue(waitUntil(3) { tab.hasFocus }, "Up from the button on Favourites: \(focusedID(app))")

        toCategoryButton(app)
        openCategories(app, on: "guide.filter.favourites")
        press(.up)
        XCTAssertTrue(waitUntil(2) { focusedID(app) == "guide.filter.all" }, "Up: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(3) { button.hasFocus && button.label == "All" }, "All was not chosen: \(button.label)")
    }

    /// TV7: Edit categories opens Settings › TV Guide; a hold moves a category and Menu puts one back; a hidden category
    /// leaves the Guide's list.
    @MainActor
    func testEditCategories() throws {
        let app = launchBand()
        openCategories(app, on: "guide.filter.all")
        XCTAssertTrue(press(app, .down, upTo: 12) { focusedID(app) == "guide.categories.edit" }, "could not reach Edit categories: \(focusedID(app))")
        press(.select)
        let movies = app.buttons["settings.categories.row.1:movies"], news = app.buttons["settings.categories.row.1:news"]
        XCTAssertTrue(movies.waitForExistence(timeout: 8), "Settings › TV Guide did not open")
        let place = { (row: XCUIElement) in row.label.split(separator: ",").first.flatMap { Int($0) } }
        let above = try XCTUnwrap(place(movies), movies.label), below = try XCTUnwrap(place(news), news.label)
        XCTAssertEqual(below, above + 1, "News does not follow Movies")
        let onRows = { (id: String) in id.hasPrefix("settings.") }

        walk(app, to: movies, onPage: onRows)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        press(.down)
        press(.select)
        XCTAssertTrue(waitUntil(3) { place(movies) == below && place(news) == above }, "the move did not land: \(movies.label) / \(news.label)")
        press(.menu)
        XCTAssertTrue(waitUntil(3) { focusedID(app) == "settings.menu.tvGuide" }, "Menu did not go back to the menu: \(focusedID(app))")
        press(.select)
        XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("settings.categories.row.") }, "the page did not take the focus: \(focusedID(app))")
        XCTAssertTrue(place(movies) == below && place(news) == above, "the move was not kept: \(movies.label) / \(news.label)")
        walk(app, to: news, onPage: onRows)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        press(.down)
        press(.menu)
        XCTAssertTrue(waitUntil(3) { place(news) == above && place(movies) == below }, "Menu did not put the row back: \(news.label) / \(movies.label)")

        walk(app, to: movies, onPage: onRows)
        press(.select)
        XCTAssertTrue(waitUntil(3) { (movies.value as? String) == "Off" }, "Select did not hide Movies")
        XCTAssertTrue(press(app, .menu, upTo: 4) { onTabBar(app) }, "Menu did not reach the tab bar: \(focusedID(app))")
        let tab = app.tabBars.buttons["TV Guide"]
        XCTAssertTrue(press(app, .left, upTo: 6) { tab.hasFocus }, "Left did not reach the TV Guide's tab")
        toCategoryButton(app)
        openCategories(app, on: "guide.filter.all")
        XCTAssertFalse(app.buttons["guide.filter.1:movies"].exists, "a hidden category is still in the list")
        XCTAssertTrue(app.buttons["guide.filter.1:news"].exists, "News left the list too")
    }
}
#endif
