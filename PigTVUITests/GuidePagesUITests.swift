import XCTest

#if os(tvOS)
// D-44 batch 4 (Apple 106–110): the TV Guide's strip, chips and tools, its long-press menu, and its pages (programme
// details, the channel page; 1.12.0: no Jump to), on the offline guide fixture (PIGTV_UI_TEST_SCREEN=guide; no server).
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
        // 1.2.0 (C-AB): the band starts with the Category button (the categories are in its card, no pills); the day
        // strip replaces Now / Earlier / Later / Jump to… (F3 B); the panel has no button and is never focused (F2 A).
        XCTAssertTrue(app.buttons["guide.category"].exists, "no Category button")
        for name in ["Favourites", "Sport", "Movies", "Sports"] { XCTAssertFalse(app.buttons[name].exists, "a \(name) pill is drawn") }
        for name in ["Earlier", "Later", "Jump to…", "Details"] { XCTAssertFalse(app.buttons[name].exists, "\(name) is still drawn") }
        XCTAssertTrue(app.buttons["guide.day.Now"].exists, "no day strip")
        // Build 2 (D2): no header and no Search pill; the band starts at y 140 under the tab bar.
        XCTAssertFalse(app.buttons["page.header.search"].exists, "the header's Search pill is still drawn")
        // (XCUITest's frame takes in the clear focus ring, 4 pt outside the button.)
        XCTAssertEqual(app.buttons["guide.category"].frame.minY, 140 - 4, accuracy: 4, "the band does not start at y 140")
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

    /// 108 (#49), 1.12.0 (item 8, Q1 B): Select on a later programme opens its card over the grid, not a page: the 1120
    /// #398 item 2: one width, measured with each button unfocused (the focus lift is 6 %, none under Reduce Motion, and
    /// capped per edge), so the check never divides by the lift. `first` is focused; focus ends on it again.
    private func assertOneWidth(_ first: XCUIElement, _ second: XCUIElement, _ row: String) {
        let secondWidth = second.frame.width
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil { second.hasFocus }, "\(row): Right did not move focus to the second button")
        Thread.sleep(forTimeInterval: 0.5) // the lift settling
        XCTAssertEqual(first.frame.width, secondWidth, accuracy: 1, "\(row): one width")
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil { first.hasFocus }, "\(row): Left did not move focus back")
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Record pop-up family, Record · Channel in one row of one width, centred, focus on the first; Menu closes it and
    /// focus is on the programme again.
    @MainActor
    func testSelectOnALaterProgrammeOpensItsCardAndMenuReturnsFocus() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        XCUIRemote.shared.press(.select)
        let card = app.descendants(matching: .any)["guide.card.programme"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no programme card")
        let record = app.buttons["card.record"], channel = app.buttons["card.channel"]
        XCTAssertTrue(waitUntil { record.hasFocus }, "Record, the first button, is not focused: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5) // the card's appearance
        XCTAssertFalse(app.buttons["card.watch"].exists, "a programme to come has no Watch")
        XCTAssertFalse(app.buttons["details.record"].exists, "the programme page is gone")
        XCTAssertEqual(card.frame.width, 1120, accuracy: 2, "the Record pop-up family's width")
        XCTAssertEqual(record.frame.midY, channel.frame.midY, accuracy: 1, "one row")
        XCTAssertEqual((record.frame.minX + channel.frame.maxX) / 2, card.frame.midX, accuracy: 4, "centred under the story")
        assertOneWidth(record, channel, "Record · Channel")
        attach(app, "Programme card")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !card.exists }, "Menu did not close the card")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// 109, 1.12.0 (item 8, T3 = Q1 B): the menu's Channel schedule opens the channel card over the grid, not a page: a
    /// fixed height, Watch live · Favourite one width right of the name (focus on Watch live), the tinted block on now,
    /// rows 64 high under day headings; Menu closes it and focus is on the programme again.
    @MainActor
    func testChannelScheduleOpensTheChannelCard() throws {
        let app = launch()
        enterFirstRow(app)
        let programme = focusedLabel(app)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let schedule = app.buttons["menu.schedule"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 3), "no menu card")
        for _ in 0..<6 where !schedule.hasFocus { XCUIRemote.shared.press(.down) }
        XCUIRemote.shared.press(.select)
        let card = app.descendants(matching: .any)["guide.card.channel"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no channel card")
        let watch = app.buttons["card.watch"], favourite = app.buttons["details.favourite"]
        XCTAssertTrue(waitUntil { watch.hasFocus }, "Watch live is not focused: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5) // the card's appearance
        XCTAssertFalse(app.buttons["channel.watch"].exists, "the channel page is gone")
        XCTAssertEqual(card.frame.width, 1120, accuracy: 2, "the Record pop-up family's width")
        XCTAssertEqual(card.frame.height, 900, accuracy: 2, "a fixed height")
        XCTAssertEqual(watch.frame.midY, favourite.frame.midY, accuracy: 1, "one row")
        assertOneWidth(watch, favourite, "Watch live · Favourite")
        let row = app.buttons.matching(identifier: "card.channel.row").firstMatch
        XCTAssertTrue(row.exists, "no rows to come")
        XCTAssertEqual(row.frame.height, 64, accuracy: 1, "rows are 64 high")
        XCTAssertTrue(app.staticTexts.matching(identifier: "card.channel.day").firstMatch.exists, "no day heading")
        attach(app, "Channel card")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !card.exists }, "Menu did not close the card")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// #398 item 1 (Codex 1.12.1 R1: on the real Guide, not the card fixture): Channel on a programme card opened from the
    /// grid swaps it for the channel card, and the grid never takes focus back during the swap (the presenter is not idle
    /// until the channel card is up); Menu then closes it and focus is on the programme again.
    @MainActor
    func testTheGridKeepsOffFocusWhileTheProgrammeCardSwapsForTheChannelCard() throws {
        let app = launch()
        enterFirstRow(app)
        XCUIRemote.shared.press(.right)
        let programme = focusedLabel(app)
        XCTAssertTrue(programme.hasPrefix("\(tile), "), "no programme focused: \(programme)")
        XCUIRemote.shared.press(.select)
        let programmeCard = app.descendants(matching: .any)["guide.card.programme"]
        let channelCard = app.descendants(matching: .any)["guide.card.channel"]
        XCTAssertTrue(programmeCard.waitForExistence(timeout: 5), "no programme card")
        let channel = app.buttons["card.channel"]
        for _ in 0..<4 where !channel.hasFocus { XCUIRemote.shared.press(.right); Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(channel.hasFocus, "could not focus Channel: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        // Sampled from the press: focus is on the cards (or nowhere, mid-swap), never on a grid cell
        var seen: [String] = []
        let until = Date().addingTimeInterval(3)
        while Date() < until { seen.append(focusedID(app)); Thread.sleep(forTimeInterval: 0.1) }
        let offCards = seen.filter { !($0.hasPrefix("card.") || $0.hasPrefix("details.") || $0 == "<none>") }
        XCTAssertTrue(offCards.isEmpty, "focus went off the cards during the swap: \(seen)")
        XCTAssertTrue(channelCard.exists, "Channel did not open the channel card")
        XCTAssertTrue(app.buttons["card.watch"].hasFocus, "Watch live is not focused: \(focusedID(app))")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil { !channelCard.exists }, "Menu did not close the card")
        XCTAssertTrue(waitUntil { self.focusedLabel(app) == programme }, "focus did not return to the programme: \(focusedLabel(app))")
    }

    /// 1.12.0 (item 8): Channel on the programme card swaps it for the channel card (never both up); a row there swaps
    /// back to that programme's card.
    @MainActor
    func testChannelOnTheProgrammeCardSwapsTheCard() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "programme"
        app.launch()
        let programmeCard = app.descendants(matching: .any)["guide.card.programme"]
        let channelCard = app.descendants(matching: .any)["guide.card.channel"]
        XCTAssertTrue(programmeCard.waitForExistence(timeout: 15), "no programme card")
        let channel = app.buttons["card.channel"]
        for _ in 0..<4 where !channel.hasFocus { XCUIRemote.shared.press(.right); Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(channel.hasFocus, "could not focus Channel: \(focusedID(app))")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(channelCard.waitForExistence(timeout: 5), "Channel did not open the channel card")
        XCTAssertFalse(programmeCard.exists, "the programme card is still up under it (stacked)")
        let row = app.buttons.matching(identifier: "card.channel.row").firstMatch
        moveFocus(app, to: row, "the first row to come")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(programmeCard.waitForExistence(timeout: 5), "a row did not open its programme's card")
        XCTAssertFalse(channelCard.exists, "the channel card is still up under it (stacked)")
    }

    /// 1.12.0 (item 11, Mark 15 Dec 10:50Z): the day strip ends on its last day; Jump to is gone and no Search chip
    /// takes its place (the TV Guide has no way into Search in 1.12.0). Walking right along the strip from the grid
    /// never reaches a Search or Jump to chip.
    @MainActor
    func testTheStripHasNoJumpToAndNoSearchChip() throws {
        let app = launch(search: "Highlights")
        enterFirstRow(app)
        var path: [String] = [focusedID(app)]
        for _ in 0..<4 where !focusedID(app).hasPrefix("guide.day.") {
            XCUIRemote.shared.press(.up); path.append(focusedID(app))
        }
        XCTAssertTrue(focusedID(app).hasPrefix("guide.day."), "could not reach the day strip: \(path)")
        for _ in 0..<30 { XCUIRemote.shared.press(.right); path.append(focusedID(app)) }
        XCTAssertFalse(path.contains("guide.search"), "a Search chip in the strip: \(path)")
        XCTAssertFalse(app.buttons["guide.search"].exists, "a Search chip in the strip")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Jump to")).firstMatch.exists,
                       "Jump to is still in the strip")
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
}
#endif
