import XCTest

// 1.11.0 R9 (iPad Settings), on the offline Settings › Sport fixture (PIGTV_UI_TEST_SCREEN=settings-sport): the right side
// is the live page, edited in place; a deeper step replaces it with "‹ Sport" above it and the tab bar stays; the menu rows
// each have a value line; TV Guide lists the categories in two columns. Runs at the 13-inch in landscape and the 11-inch
// upright (the orientation follows the simulator).
final class IPadSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(iOS)
    private var large: Bool { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 }
    private var device: String { large ? "ipad-13-landscape" : "ipad-11-portrait" }

    /// The fixture on `page`: the 13-inch in landscape, the 11-inch upright.
    private func launch(page: String, environment: [String: String] = [:]) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = large ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "settings-sport"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_SETTINGS_PAGE"] = page
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }

    /// The tab bar is on screen with its tabs (it stays on every Settings step).
    private func assertTheTabBarShows(_ app: XCUIApplication, _ step: String) {
        for tab in ["TV Guide", "Recordings"] {
            let button = app.buttons[tab].firstMatch
            XCTAssertTrue(button.exists && button.isHittable, "\(step): the tab bar's \(tab) is not on screen")
        }
    }
    #endif

    /// R9: the menu rows, each with a value line (no Diagnostics); Score delay changes on the right side, in place.
    @MainActor
    func testTheSportPageIsEditedInPlace() throws {
        #if os(iOS)
        let app = try launch(page: "sport")
        let any = app.descendants(matching: .any)
        let value = any["settings.sport.delay.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 15), "Score delay is on the Sport page itself")
        XCTAssertTrue(waitUntil(5) { value.label.contains("30 seconds") }, value.label)

        for (id, line) in [("sport", "2 sports"), ("tvGuide", "categories shown"), ("account", "tester"), ("appearance", ""),
                           ("labs", ""), ("about", "App ")] {
            let row = app.buttons["settings.menu.\(id)"]
            XCTAssertTrue(row.exists, "the menu's \(id) row")
            XCTAssertTrue(row.label.contains(", "), "\(id): its value line under the name: \(row.label)")
            if !line.isEmpty { XCTAssertTrue(row.label.contains(line), "\(id): \(row.label)") }
        }
        XCTAssertFalse(app.buttons["settings.menu.diagnostics"].exists, "Diagnostics is on the Apple TV only")
        attach(app, "r9-sport-\(device)")

        // #447 (1.20.1): My sports, My favourites, then Scores at the bottom.
        let mySports = any["settings.sport.heading.competitions"].firstMatch
        let favourites = any["settings.sport.heading.favourites"].firstMatch
        let scores = any["settings.sport.heading.scores"].firstMatch
        XCTAssertTrue(mySports.exists && favourites.exists && scores.exists, app.debugDescription)
        XCTAssertLessThan(mySports.frame.maxY, favourites.frame.minY, "My sports first, then My favourites")
        XCTAssertLessThan(favourites.frame.maxY, scores.frame.minY, "Scores at the bottom")
        let more = app.buttons["settings.sport.delay.more"]
        for _ in 0..<6 where !(more.exists && more.isHittable) { app.swipeUp() }
        more.tap()
        XCTAssertTrue(waitUntil(5) { value.label.contains("40 seconds") }, "+10 changed the delay in place: \(value.label)")
        XCTAssertFalse(app.buttons["settings.back"].exists, "no other page opened")
        // 1.19.0 (#405): Hide scores is the app-drawn switch, a toggle to accessibility (not a button or a system switch).
        XCTAssertTrue(app.descendants(matching: .any)["settings.sport.spoilerFree"].firstMatch.exists, "still the Sport page")
        XCTAssertFalse(app.buttons["settings.sport.delay"].exists, "no Score delay row that opens a page")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// #447 (1.20.1): on the 13-inch in landscape Settings › Sport fills the detail column: the four tiles of a row span
    /// well past the 680 every page had, and My favourites is four across (Arsenal, Liverpool, Australia and + Add
    /// favourite on one row). The 11-inch upright is narrower than 680, so its favourites stay three across. Fails on
    /// 1.20.0 at the 13-inch: the page was capped at 680 and the favourites were three across.
    @MainActor
    func testTheSportPageFillsTheLandscapeWidth() throws {
        #if os(iOS)
        let app = try launch(page: "sport")
        let any = app.descendants(matching: .any)
        let football = any["settings.sport.tile.Football"].firstMatch, tennis = any["settings.sport.tile.Tennis"].firstMatch
        XCTAssertTrue(football.waitForExistence(timeout: 15), app.debugDescription)
        sleep(2) // the fixture's follows apply after the page appears
        let arsenal = any["settings.sport.favourite.Football.Arsenal"].firstMatch
        let add = app.buttons["settings.sport.favourite.add"].firstMatch
        for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
        attach(app, "447-sport-width-\(device)")
        let span = tennis.frame.maxX - football.frame.minX
        print(String(format: "SPORT WIDTH %@ tiles %.0f", device, span))
        if large {
            XCTAssertGreaterThan(span, 900, "the tiles fill the landscape detail column: \(football.frame) … \(tennis.frame)")
            XCTAssertEqual(add.frame.minY, arsenal.frame.minY, accuracy: 2, "My favourites is four across")
        } else {
            XCTAssertGreaterThan(add.frame.minY, arsenal.frame.maxY, "upright on the 11-inch: three across")
        }
        XCTAssertEqual(tennis.frame.minY, football.frame.minY, accuracy: 2, "the tiles stay four to a row")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R9: a deeper step replaces the right side, with "‹ Sport" above; the tab bar stays. 1.16.0 (Mock 8): a sport opens
    /// Choose competitions (a pop-up). 1.19.0 (#436, Board D2): no Add a sport (every sport is a tile), so the page's one
    /// step is an older server's name picker, from "+ Add favourite" after the choice of sport.
    @MainActor
    func testADeeperStepShowsBackAndKeepsTheTabBar() throws {
        #if os(iOS)
        let app = try launch(page: "sport", environment: ["PIGTV_UI_TEST_NO_TEAM_IDS": "1"])
        let football = app.descendants(matching: .any)["settings.sport.tile.Football"].firstMatch
        XCTAssertTrue(football.waitForExistence(timeout: 15), "the sport tiles")
        sleep(2) // the fixture's follows apply after the page appears
        let back = app.buttons["settings.back"]

        let add = app.buttons["settings.sport.favourite.add"]
        let chosen = app.buttons["settings.chooseSport.Football"]
        func openTheStep() {
            for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
            add.tap()
            XCTAssertTrue(chosen.waitForExistence(timeout: 5), "an older server's Add favourite asks for the sport first")
            chosen.tap()
        }
        openTheStep()
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.label == "Back to Sport", "the name picker is a step")
        XCTAssertGreaterThan(back.frame.minX, app.buttons["settings.menu.sport"].frame.maxX, "on the right side, beside the menu")
        assertTheTabBarShows(app, "Football's names")
        attach(app, "r9-step-follow-\(device)")
        back.tap()
        XCTAssertTrue(football.waitForExistence(timeout: 5), "back on the Sport page")
        XCTAssertFalse(back.exists, "no back link on the page itself")
        openTheStep()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the step again")
        app.buttons["settings.menu.account"].tap()
        XCTAssertTrue(waitUntil(5) { !back.exists }, "a menu row opens its page at its top")
        // Account shows the user and the server (the fixture is signed in to 127.0.0.1).
        // A LabeledContent row may read as one element: its name as the label, the value as its value.
        func shows(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
                .matching(NSPredicate(format: "NOT (identifier BEGINSWITH 'settings.menu.')")).firstMatch
        }
        XCTAssertTrue(shows("tester").waitForExistence(timeout: 5), "Signed in as")
        XCTAssertTrue(shows("127.0.0.1").exists, "the server")
        attach(app, "r9-account-\(device)")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// R9: Settings › TV Guide lists the categories in two columns (down the left, then the right), each with ≡ and a switch.
    @MainActor
    func testTheTVGuideListsTheCategoriesInTwoColumns() throws {
        #if os(iOS)
        let app = try launch(page: "tvGuide")
        let any = app.descendants(matching: .any)
        let sports = any["settings.categories.row.1:sports"], movies = any["settings.categories.row.1:movies"]
        let news = any["settings.categories.row.1:news"], kids = any["settings.categories.row.1:kids"]
        XCTAssertTrue(sports.waitForExistence(timeout: 15), app.debugDescription)
        Thread.sleep(forTimeInterval: 1)
        attach(app, "r9-tvguide-\(device)")
        XCTAssertEqual(news.frame.minY, sports.frame.minY, accuracy: 2, "News heads the right column, level with Sports")
        XCTAssertGreaterThan(news.frame.minX, sports.frame.maxX - 1, "two columns: \(sports.frame) \(news.frame)")
        XCTAssertGreaterThan(movies.frame.minY, sports.frame.minY + 20, "Movies under Sports")
        XCTAssertEqual(movies.frame.minX, sports.frame.minX, accuracy: 2)
        XCTAssertEqual(kids.frame.minX, news.frame.minX, accuracy: 2)
        for id in ["sports", "movies", "news", "kids"] {
            XCTAssertTrue(any["settings.categories.handle.1:\(id)"].exists, "\(id): its ≡")
        }
        XCTAssertGreaterThan(sports.frame.minX, app.buttons["settings.menu.tvGuide"].frame.maxX, "beside the menu")
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}
