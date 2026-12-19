import XCTest

#if os(tvOS)
// C-R (#21, D-39, Apple 89): the Sport front page on the server's own answer (PigTVTests/Fixtures/sport-front-0381.json,
// read from the source tree: simulator runs are on the Mac), inside the app's tab bar with no server. The app opens on
// Sport; the tab bar reads Sport · TV Guide · Recordings · Search · Settings (#216, D-44: no TV tab; build 2 D5: Search).
// Screenshots are attached for review (T3). 1.14.0 (SPEC-sport-home.md, Mock 4): the page is the three-column Sport
// home, Catch up, Live now and Coming up, one screen with no scrolling; the banners, the live row and the sport chips
// went (and their tile-opening and banner-panel tests with them). SportHomeUITests has the home's own behaviour.
final class SportFrontUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Focus can be between two targets for a moment while it moves: wait for it to land.
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        change(&json)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launch()
        return app
    }

    /// Moves focus onto `card` with the remote, steering by the frames (along a row first, then up or down a column).
    private func walk(_ app: XCUIApplication, to card: XCUIElement) {
        for _ in 0..<30 where !card.hasFocus {
            let at = focused(app)
            // 1.14.0: at launch focus may still be in the tab bar (y under 140): down into the page first, never sideways
            // along the tabs.
            guard at.exists, at.frame.maxY > 140 else { XCUIRemote.shared.press(.down); usleep(300_000); continue }
            if abs(at.frame.midX - card.frame.midX) > 20 {
                XCUIRemote.shared.press(at.frame.midX < card.frame.midX ? .right : .left)
            } else {
                XCUIRemote.shared.press(at.frame.midY < card.frame.midY ? .down : .up)
            }
            usleep(300_000)
        }
    }

    @MainActor
    func testTheAppOpensOnTheSportHomeAndItsThreeColumns() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the app did not open on the Sport front page")
        // Build 2 (D5): Search is a tab of its own on the Apple TV.
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Sport", "TV Guide", "Recordings", "Search", "Settings"])
        // The Sport tab is the one shown. A tvOS tab item does not always report isSelected, so focus counts too.
        let sportTab = app.tabBars.buttons["Sport"]
        XCTAssertTrue(waitUntil(5) { sportTab.isSelected || sportTab.hasFocus }, "Sport is the selected tab")

        // The columns, nothing of the page before them. 1.19.0 (#426, the sparse home): the fixture has nothing to catch up
        // on, so Catch up has no lane and Live now and Coming up share the page.
        let columns = ["liveNow", "comingUp"].map { any["sport.home.\($0)"] }
        for column in columns { XCTAssertTrue(column.waitForExistence(timeout: 5), "the \(column.identifier) column") }
        XCTAssertFalse(any["sport.home.catchUp"].exists, "#426: no Catch up lane with nothing to catch up on")
        XCTAssertFalse(any["sport.front.banners"].exists, "no banners")
        XCTAssertFalse(any["sport.front.row"].exists, "no Live and starting soon row")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.chip.'")).firstMatch.exists, "no sport chips")
        XCTAssertFalse(app.staticTexts.matching(identifier: "page.header.title")
            .matching(NSPredicate(format: "label == 'Sport'")).firstMatch.exists, "no header row")

        // Live now: the two live games, the followed Packers first; Coming up: the Chiefs and the Mexico City Grand Prix.
        let live = any["sport.home.liveNow"]
        let packers = live.buttons["sport.front.game.espn:football/nfl:401"]
        let nba = live.buttons["sport.front.game.espn:basketball/nba:1"]
        XCTAssertTrue(packers.exists, "the Packers, live, in Live now")
        XCTAssertTrue(nba.exists, "the NBA game, live, in Live now")
        XCTAssertLessThan(packers.frame.minY, nba.frame.minY, "the followed Packers come first (the NBA game started later)")
        let comingUp = any["sport.home.comingUp"]
        XCTAssertTrue(comingUp.buttons["sport.front.game.espn:football/nfl:406"].exists, "the Chiefs, to come, in Coming up")
        XCTAssertTrue(comingUp.buttons["sport.front.game.espn:racing/f1:1"].exists, "the Grand Prix, to come, in Coming up")

        // Focus first lands on the first live game (from the tab bar, the first press down).
        if !waitUntil(3, { packers.hasFocus }) { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(waitUntil(5) { packers.hasFocus }, "first focus on the Packers: \(focused(app).identifier)")
        attach(app, "sport-front")

        // One screen: the columns from under the tab bar (y 140), every card above the bottom safe margin, no scroll
        // view, and moving focus down every column leaves the page where it was.
        for column in columns {
            XCTAssertGreaterThanOrEqual(column.frame.minY, 140 - 1, "\(column.identifier) starts under the tab bar: \(column.frame)")
        }
        XCTAssertEqual(any["sport.front"].scrollViews.count, 0, "nothing on the page scrolls")
        let cards = { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.' OR identifier BEGINSWITH 'sport.home.recording.'"))
            .allElementsBoundByIndex }
        XCTAssertFalse(cards().isEmpty)
        for card in cards() {
            XCTAssertLessThanOrEqual(card.frame.maxY, 1040, "\(card.identifier) on one screen: \(card.frame)")
        }
        let top = packers.frame.minY
        for _ in 0..<4 { XCUIRemote.shared.press(.down); usleep(300_000) }
        XCUIRemote.shared.press(.right); usleep(300_000)
        for _ in 0..<4 { XCUIRemote.shared.press(.down); usleep(300_000) }
        sleep(1)
        XCTAssertEqual(packers.frame.minY, top, accuracy: 12, "the page did not scroll (a focus lift aside)")
        attach(app, "sport-front-moved-down")

        // 1.14.0 (Q5 C): the clock, top right on the tab bar, shown with it.
        let clock = any["page.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the tab bar's clock")
        for _ in 0..<8 where !app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists {
            XCUIRemote.shared.press(.up); usleep(300_000)
        }
        XCTAssertTrue(waitUntil(5) { clock.value as? String == "shown" }, "the clock shows with the tab bar: \(String(describing: clock.value))")
        XCTAssertGreaterThan(clock.frame.minX, 1600, "the clock at the right: \(clock.frame)")
    }

    /// Apple 115 (D-44 point 4; 1.12.1 E/F, Codex R2): a long press on a Sport card offers Record first (no header, no
    /// More options…); Record opens the Record pop-up on that game.
    @MainActor
    func testALongPressOnACardOffersTheRecordMenu() throws {
        let now = Date().timeIntervalSince1970 * 1000
        let id = "espn:football/nfl:401"
        let app = try launch { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == id {
                games[index]["channels"] = [
                    ["sourceId": 1, "id": "espn-hd", "name": "ESPN HD", "start": now + 3_600_000, "end": now + 4 * 3_600_000],
                    ["sourceId": 2, "id": "fox-footy", "name": "Fox Footy", "start": now + 3_600_000, "end": now + 4 * 3_600_000],
                ]
            }
            json["games"] = games
        }
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the Sport front page")
        let card = app.buttons["sport.front.game.\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the Packers card")
        walk(app, to: card)
        XCTAssertTrue(card.hasFocus, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // 1.12.1 (FIXES E/F): two rows, no header: Record (it opens the Record pop-up), then Remind me (this game has no
        // Choose quality: its feeds start in an hour). tvOS 27 draws this short system menu outside the app's accessibility
        // tree, so its rows are checked by what Select does (SportHoldMenuTests covers which rows show) and by the screenshot.
        Thread.sleep(forTimeInterval: 1) // the menu's appearance
        attach(app, "sport-card-record-menu")
        // The system menu starts on its first item (Record) and does not report focus.
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["record.page"].waitForExistence(timeout: 5), "Record did not open the Record pop-up")
        // 1.12.0 (item 12, S17): Quality, not Channel; a game has no plan pills.
        XCTAssertTrue(app.buttons["record.row.quality"].exists, "both feeds: Quality opens their list")
        XCTAssertFalse(app.buttons["record.what.team"].exists, "no Every <team> game")
        attach(app, "sport-card-record-page")
    }

    /// C-R since 0415 (#198; maroge1990/PigTV#200): a card with a recording that loses its clash shows "Set to record"
    /// and "Clashes with …" (the Chiefs game, with spoilers shown or not: it is not a score). 1.14.0: the home card draws
    /// the mark and says it in its label (no mark element of its own).
    @MainActor
    func testACardShowsItsRecordingAndTheClash() throws {
        let id = "espn:football/nfl:406"
        let app = try launch { json in
            var games = json["games"] as? [[String: Any]] ?? []
            for index in games.indices where games[index]["id"] as? String == id {
                games[index]["recording"] = ["scheduleId": 93, "status": "scheduled", "ruleId": 4, "clashesWith": ["Evening Match"]]
            }
            json["games"] = games
        }
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the Sport front page")
        let card = app.buttons["sport.front.game.\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the Chiefs card")
        XCTAssertTrue(card.label.contains("Set to record") && card.label.contains("Clashes with Evening Match"),
                      "the card's recording: \(card.label)")
        XCTAssertFalse(app.buttons["sport.front.game.espn:football/nfl:401"].label.contains("Set to record"), "only the recorded game")
        // Codex 1.4.0 round 2: focused, the card still says its recording and the clash.
        walk(app, to: card)
        XCTAssertTrue(card.hasFocus, "focus: \(focused(app).identifier)")
        XCTAssertTrue(card.label.contains("Set to record") && card.label.contains("Clashes with Evening Match"),
                      "the focused card: \(card.label)")
        attach(app, "sport-front-recording-clash")
    }
}
#endif
