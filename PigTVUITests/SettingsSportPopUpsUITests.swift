import XCTest

// 1.16.0 (SPEC-sport-home.md Mocks 9-11, Q4): Settings › Sport's pop-ups on the offline fixture (PIGTV_UI_TEST_SCREEN=
// settings-sport, opened as a press would with PIGTV_UI_TEST_SETTINGS_PAGE=sport). The fixture follows Football (Premier
// League, Champions League: Arsenal with its ESPN id and a Record all games rule with a booked game, Liverpool) and Cricket
// (one competition: Australia), and its server keeps team ids (Add favourite shows).

#if os(tvOS)
/// The Apple TV: focus arrives on each pop-up's first row and goes back to the row or card that opened it on Menu; an action
/// that offers Undo closes the pop-up first, then the toast's Undo has the focus.
final class SettingsSportPopUpsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        XCTAssertTrue(app.buttons["settings.sport.row.Football"].waitForExistence(timeout: 10), app.debugDescription)
        return app
    }

    /// From the menu into the page, then about the page until `target` has focus (Down through the rows, then across the
    /// favourites' grid by its frames).
    @MainActor
    private func reach(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<30 {
            if target.hasFocus { return }
            let now = focused(app)
            let id = now.identifier
            let press: XCUIRemote.Button
            if id == "settings.menu.sport" { press = .select }
            else if id.hasPrefix("settings.menu.") { press = .up }
            else if id.hasPrefix("settings.sport.favourite.") {
                let at = now.frame, goal = target.frame
                press = goal.minY > at.maxY ? .down : goal.maxY < at.minY ? .up : goal.midX > at.midX ? .right : .left
            } else { press = .down }
            XCUIRemote.shared.press(press)
            _ = waitUntil(1) { target.hasFocus }
        }
        XCTAssertTrue(target.hasFocus, "focus never reached \(target.identifier): \(focused(app).identifier)")
    }

    @MainActor
    func testATeamOpensWithFocusOnFavouriteAndMenuReturnsToItsCard() throws {
        let app = launch()
        let any = app.descendants(matching: .any)
        let arsenal = any["settings.sport.favourite.Football.Arsenal"]
        XCTAssertEqual(arsenal.value as? String, "Records every game", "Q1: the rose ring on a team recorded every game")
        XCTAssertEqual(any["settings.sport.favourite.Football.Liverpool"].value as? String ?? "", "")
        reach(arsenal, in: app)
        XCUIRemote.shared.press(.select)
        let favourite = any["settings.team.favourite"]
        XCTAssertTrue(favourite.waitForExistence(timeout: 5), "the team pop-up did not open")
        XCTAssertTrue(waitUntil(5) { favourite.hasFocus }, "focus is not on Favourite: \(focused(app).identifier)")
        XCTAssertEqual(favourite.value as? String, "On")
        XCTAssertEqual(any["settings.team.record"].value as? String, "On", "Record all games")
        XCTAssertTrue(any["settings.team.next"].exists, "Next recording: the rule's booked game")
        XCTAssertFalse(app.buttons["Done"].exists, "no Done")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { arsenal.hasFocus }, "Menu did not return to Arsenal's card: \(focused(app).identifier)")
        XCTAssertFalse(favourite.exists)
    }

    /// Q4: Favourite off unfollows at once, no question: the card goes, the toast's Undo has the focus, Undo brings it back.
    @MainActor
    func testFavouriteOffUnfollowsAtOnceWithUndo() throws {
        let app = launch()
        let any = app.descendants(matching: .any)
        let liverpool = any["settings.sport.favourite.Football.Liverpool"]
        reach(liverpool, in: app)
        XCUIRemote.shared.press(.select)
        let favourite = any["settings.team.favourite"]
        XCTAssertTrue(waitUntil(5) { favourite.hasFocus }, "focus is not on Favourite: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(app.alerts.count + app.sheets.count, 0, "no confirmation")
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo toast")
        XCTAssertTrue(app.staticTexts["Unfollowed Liverpool"].exists, "the toast says what happened")
        XCTAssertTrue(waitUntil(5) { !liverpool.exists }, "Liverpool is still a favourite")
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo is not focused: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(liverpool.waitForExistence(timeout: 5), "Undo did not bring Liverpool back")
    }

    /// Record all games: on at once (Liverpool), off at once with Undo (Arsenal, Q4), the ring following it.
    @MainActor
    func testRecordAllGamesFlipsAndOffOffersUndo() throws {
        let app = launch()
        let any = app.descendants(matching: .any)
        let liverpool = any["settings.sport.favourite.Football.Liverpool"]
        reach(liverpool, in: app)
        XCUIRemote.shared.press(.select)
        let record = any["settings.team.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertEqual(record.value as? String, "Off")
        XCTAssertFalse(any["settings.team.next"].exists, "nothing booked: no Next recording")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(5) { record.hasFocus }, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { record.value as? String == "On" }, "Record all games did not turn on")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { liverpool.hasFocus })
        XCTAssertTrue(waitUntil(5) { liverpool.value as? String == "Records every game" }, "the ring")

        let arsenal = any["settings.sport.favourite.Football.Arsenal"]
        reach(arsenal, in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(5) { record.hasFocus }, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Record all games off offers Undo")
        XCTAssertTrue(app.staticTexts["Stopped recording Arsenal games"].exists)
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo is not focused: \(focused(app).identifier)")
        XCTAssertTrue(waitUntil(5) { (arsenal.value as? String ?? "") == "" }, "the ring stays after the rule went")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { arsenal.value as? String == "Records every game" }, "Undo did not bring the rule back")
    }

    /// Mock 10: a competition's switch saves at once; the last one off stops following the sport (row gone, pop-up closed).
    @MainActor
    func testTheLastCompetitionOffRemovesTheSport() throws {
        let app = launch()
        let any = app.descendants(matching: .any)
        let cricket = app.buttons["settings.sport.row.Cricket"]
        reach(cricket, in: app)
        XCUIRemote.shared.press(.select)
        let only = any["settings.competitions.Cricket"]
        XCTAssertTrue(waitUntil(5) { only.hasFocus }, "focus is not on the first competition: \(focused(app).identifier)")
        XCTAssertEqual(only.value as? String, "On")
        XCTAssertEqual(any["settings.competitions.BBL"].value as? String, "Off")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(5) { any["settings.competitions.BBL"].hasFocus })
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { any["settings.competitions.BBL"].value as? String == "On" }, "BBL was not added")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { any["settings.competitions.BBL"].value as? String == "Off" }, "BBL was not removed")
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(waitUntil(5) { only.hasFocus })
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(5) { !cricket.exists }, "the sport's last competition off did not remove Cricket")
        XCTAssertFalse(only.exists, "the pop-up closed")
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stopped following Cricket"].exists)
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo is not focused: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(cricket.waitForExistence(timeout: 5), "Undo did not bring Cricket back")
    }

    /// Mock 11: Add favourite opens with focus on its search, and Menu returns to its card.
    @MainActor
    func testAddFavouriteOpensOnItsSearchAndMenuReturns() throws {
        let app = launch()
        let any = app.descendants(matching: .any)
        let add = app.buttons["settings.sport.favourite.add"]
        // (first Mac run) from the middle card of a full row, one Down reaches + Add favourite alone on the next row
        let liverpool = any["settings.sport.favourite.Football.Liverpool"].firstMatch
        reach(liverpool, in: app)
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(waitUntil(3) { add.hasFocus }, "Down from Liverpool: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let search = any["settings.addFavourite.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "Add favourite did not open")
        XCTAssertTrue(waitUntil(5) { search.hasFocus }, "focus is not on the search: \(focused(app).identifier)")
        XCTAssertTrue(app.staticTexts["Add favourite"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { add.hasFocus }, "Menu did not return to + Add favourite: \(focused(app).identifier)")
    }

    /// Codex R1 (M6): without the server's team ids there is no names search, but "+ Add favourite" stays: it asks which
    /// followed sport (focus on the first), then opens that sport's own name picker.
    @MainActor
    func testAnOlderServersAddFavouriteChoosesASportThenItsNames() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launchEnvironment["PIGTV_UI_TEST_NO_TEAM_IDS"] = "1"
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["settings.sport.favourite.Football.Arsenal"].waitForExistence(timeout: 10), app.debugDescription)
        let add = app.buttons["settings.sport.favourite.add"]
        XCTAssertTrue(add.exists, "an older server keeps + Add favourite")
        reach(add, in: app)
        XCUIRemote.shared.press(.select)
        let football = any["settings.chooseSport.Football"]
        XCTAssertTrue(football.waitForExistence(timeout: 5), "the sport choice did not open")
        XCTAssertTrue(any["settings.chooseSport.Cricket"].exists)
        XCTAssertTrue(waitUntil(5) { football.hasFocus }, "focus is not on the first sport: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["settings.sport.search.field"].waitForExistence(timeout: 5), "Football's name picker did not open")
    }
}
#endif

/// The iPad: a tap outside closes a pop-up; the toggles flip with a tap; Add favourite searches across sports.
final class IPadSettingsSportPopUpsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    #if os(iOS)
    private func launch() throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = "sport"
        app.launch()
        XCTAssertTrue(app.buttons["settings.sport.row.Football"].waitForExistence(timeout: 15), app.debugDescription)
        sleep(2) // the fixture's follows apply after the page appears
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func tapOutside(_ app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    }

    private func visible(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<6 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }
    #endif

    @MainActor
    func testATeamPopUpClosesOnATapOutsideAndFavouriteOffOffersUndo() throws {
        #if os(iOS)
        let app = try launch()
        let liverpool = element(app, "settings.sport.favourite.Football.Liverpool")
        visible(app, liverpool)
        liverpool.tap()
        let favourite = element(app, "settings.team.favourite")
        XCTAssertTrue(favourite.waitForExistence(timeout: 5), "the team pop-up did not open")
        XCTAssertEqual(favourite.value as? String, "1", "Favourite is on")
        tapOutside(app)
        XCTAssertTrue(waitUntil(5) { !favourite.exists }, "a tap outside did not close the pop-up")

        liverpool.tap()
        XCTAssertTrue(favourite.waitForExistence(timeout: 5))
        if favourite.switches.firstMatch.exists { favourite.switches.firstMatch.tap() } else { favourite.tap() }
        XCTAssertTrue(element(app, "undo.toast").waitForExistence(timeout: 5), "no Undo toast")
        XCTAssertTrue(waitUntil(5) { !liverpool.exists }, "Liverpool is still a favourite")
        app.buttons["undo.toast.undo"].tap()
        XCTAssertTrue(liverpool.waitForExistence(timeout: 5), "Undo did not bring Liverpool back")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Mock 11: two Sydney FCs (A-League, League Cup) are two rows; each switch is its own favourite.
    @MainActor
    func testAddFavouriteFindsTheSameNameInTwoCompetitions() throws {
        #if os(iOS)
        let app = try launch()
        let add = element(app, "settings.sport.favourite.add")
        visible(app, add)
        add.tap()
        let search = app.textFields["settings.addFavourite.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "Add favourite did not open")
        search.tap()
        search.typeText("Sydney")
        let aLeague = element(app, "settings.addFavourite.result.A-League.Sydney FC")
        let cup = element(app, "settings.addFavourite.result.League Cup.Sydney FC")
        XCTAssertTrue(aLeague.waitForExistence(timeout: 5), "no results")
        XCTAssertTrue(cup.exists, "the same name in another competition is its own row")
        XCTAssertEqual(aLeague.value as? String, "0")
        if aLeague.switches.firstMatch.exists { aLeague.switches.firstMatch.tap() } else { aLeague.tap() }
        XCTAssertTrue(waitUntil(5) { aLeague.value as? String == "1" }, "the A-League Sydney FC did not turn on")
        XCTAssertEqual(cup.value as? String, "0", "the League Cup one is another favourite")
        tapOutside(app)
        XCTAssertTrue(waitUntil(5) { !search.exists }, "a tap outside did not close Add favourite")
        XCTAssertTrue(element(app, "settings.sport.favourite.Football.Sydney FC").waitForExistence(timeout: 5), "the new favourite's card")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
