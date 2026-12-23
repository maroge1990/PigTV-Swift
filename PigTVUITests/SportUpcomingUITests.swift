import XCTest

#if os(tvOS)
// 1.15.0 (SPEC-sport-home.md › Upcoming (Mock 6), Sessions panel (Mock 7), Q3 A): on the server's own answer
// (sport-front-0381.json) with the Chiefs on two feeds an hour away and the F1 race as a weekend of two sessions to come.
// Coming up's "All coming up" button (1.19.0, #432 A2) opens Upcoming with focus on its first row; a press on a single game opens the Record pop-up and a
// hold its menu; a press on the weekend opens the sessions panel, and Menu closes the panel with focus back on its row
// (the pop-up stays). Search's game rows carry no Watch or Record word. Screenshots (sport-upcoming-*) go to the
// attachments (T3: compare with mock6/M6Upcoming-popup-AppleTV.png and mock7/M7Sessions-F1-AppleTV.png).
final class SportUpcomingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private static let packers = "espn:football/nfl:401"
    private static let chiefs = "espn:football/nfl:406"
    private static let f1 = "espn:racing/f1:1"
    private static let qualifying = "espn:racing/f1:9"

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let image = app.screenshot()
        let shot = XCTAttachment(screenshot: image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        // With TEST_RUNNER_PIGTV_SCREENSHOT_DIR, also to that folder (mac-gate --shots: the T3 comparison with the mocks).
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// The Chiefs (followed) an hour away on two feeds; the F1 race card becomes Practice 1 in two hours, and a second card of the
    /// same weekend, Qualifying, a day later (both on Fox Sports).
    private static func toCome(_ json: inout [String: Any]) {
        let now = Date().timeIntervalSince1970 * 1000
        let hour = 3_600_000.0
        var games = json["games"] as? [[String: Any]] ?? []
        for index in games.indices {
            switch games[index]["id"] as? String {
            case chiefs:
                // #423 (1.19.0): Following lists only followed teams' games, so the Chiefs are followed here.
                games[index]["followed"] = true
                games[index]["start"] = now + hour
                games[index]["channels"] = [
                    ["sourceId": 1, "id": "espn-hd", "name": "ESPN HD", "start": now + hour, "end": now + 4 * hour],
                    ["sourceId": 2, "id": "fox-footy", "name": "Fox Footy", "start": now + hour, "end": now + 4 * hour],
                ]
            case f1:
                games[index]["start"] = now + 2 * hour
                games[index]["end"] = now + 3 * hour
                games[index]["session"] = "Practice 1"
                games[index]["channels"] = [["sourceId": 3, "id": "fox-sports", "name": "Fox Sports", "quality": "FHD",
                                             "start": now + 2 * hour, "end": now + 3 * hour]]
                var copy = games[index]
                copy["id"] = Self.qualifying
                copy["session"] = "Qualifying"
                copy["start"] = now + 26 * hour
                copy["end"] = now + 27 * hour
                copy["channels"] = [["sourceId": 3, "id": "fox-sports", "name": "Fox Sports", "quality": "FHD",
                                           "start": now + 26 * hour, "end": now + 27 * hour]]
                games.append(copy)
            default:
                break
            }
        }
        json["games"] = games
    }

    private func launch() throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        Self.toCome(&json)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.comingUp"].waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// Steers focus onto `target` by the frames: onto its row first (up or down), then along it.
    private func walk(_ app: XCUIApplication, to target: XCUIElement, isOn: () -> Bool) {
        for _ in 0..<30 where !isOn() {
            let at = focused(app)
            guard at.exists else { XCUIRemote.shared.press(.down); continue }
            if at.frame.maxY <= target.frame.minY || at.frame.minY >= target.frame.maxY {
                XCUIRemote.shared.press(at.frame.midY < target.frame.midY ? .down : .up)
            } else {
                XCUIRemote.shared.press(at.frame.midX < target.frame.midX ? .right : .left)
            }
            usleep(300_000)
        }
        XCTAssertTrue(isOn(), "focus on \(target.identifier): \(focused(app).identifier)")
    }

    /// Opens Upcoming from Coming up's "All coming up" button (#432 A2: under the lane's cards).
    private func openUpcoming(_ app: XCUIApplication) -> XCUIElement {
        let any = app.descendants(matching: .any)
        let packers = app.buttons["sport.front.game.\(Self.packers)"]
        if !waitUntil(3, { packers.hasFocus }) { XCUIRemote.shared.press(.down) }
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the All coming up button")
        // The button is reached from Coming up's first card, then Down past the lane's cards.
        let first = any["sport.home.comingUp"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).element(boundBy: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 5), "Coming up's first card")
        walk(app, to: first) { first.hasFocus }
        let onHeading = { self.focused(app).identifier == "sport.home.button.comingUp" || button.hasFocus }
        for _ in 0..<5 where !onHeading() { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(waitUntil(3, onHeading), "Down from Coming up's cards reaches its button: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let card = any["sport.upcoming"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Upcoming opened")
        return card
    }

    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)["sport.upcoming.row.\(id)"].firstMatch
    }

    /// #521: after the hold menu the next press on the same row acts, whether Record was chosen in it or it was left with Menu.
    @MainActor
    func testAPressAfterTheHoldMenuRecords() throws {
        let app = try launch()
        _ = openUpcoming(app)
        let record = app.descendants(matching: .any)["record.page"]
        for chosen in [true, false] {
            let how = chosen ? "Record in the menu" : "leaving the menu"
            XCTAssertTrue(waitUntil(5) { self.row(app, Self.chiefs).hasFocus }, "\(how): on the Chiefs: \(focused(app).identifier)")
            XCUIRemote.shared.press(.select, forDuration: 1.5)
            Thread.sleep(forTimeInterval: 1) // the system menu is outside the accessibility tree
            XCTAssertFalse(record.exists, "a hold opens the menu, not Record itself")
            if chosen {
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(record.waitForExistence(timeout: 5), "the menu's Record opened Record")
                sleep(1)
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(record.waitForNonExistence(timeout: 5), "\(how): Record is closed")
            XCTAssertTrue(waitUntil(5) { self.row(app, Self.chiefs).hasFocus }, "\(how): back on the row: \(focused(app).identifier)")
            sleep(1)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(record.waitForExistence(timeout: 5), "\(how): the next press opened Record")
            sleep(1)
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(record.waitForNonExistence(timeout: 5), "\(how): Menu closes Record")
        }
    }

    /// The split by area (Codex, 22 Dec): Record over the list keeps what was chosen in it. Its page is drawn by the app's
    /// root through a hook the list's cover calls (`AppPopUpPages`), so a redraw of the page under it must not start it again:
    /// the feed chosen stays through a minute's clock change, Back returns inside Record first, then to the list's row.
    @MainActor
    func testRecordOverUpcomingKeepsTheChosenFeed() throws {
        let app = try launch()
        _ = openUpcoming(app)
        XCTAssertTrue(waitUntil(5) { self.row(app, Self.chiefs).hasFocus }, "on the Chiefs")
        XCUIRemote.shared.press(.select)
        let any = app.descendants(matching: .any)
        let quality = app.buttons["record.row.quality"]
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "two feeds: Record has its Quality row")
        let first = quality.label
        for _ in 0..<6 where !quality.hasFocus { XCUIRemote.shared.press(.up); _ = waitUntil(1) { quality.hasFocus } }
        for _ in 0..<6 where !quality.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { quality.hasFocus } }
        XCTAssertTrue(quality.hasFocus, "on Quality: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let other = app.buttons["record.feed.1"]
        XCTAssertTrue(other.waitForExistence(timeout: 5), "the second feed")
        for _ in 0..<3 where !other.hasFocus { XCUIRemote.shared.press(.down); _ = waitUntil(1) { other.hasFocus } }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "choosing returns to Record's main page")
        let chosen = quality.label
        XCTAssertNotEqual(chosen, first, "the second feed is chosen")
        Thread.sleep(forTimeInterval: 65) // the page under it redraws with the clock
        XCTAssertTrue(quality.exists, "Record is still up")
        XCTAssertEqual(quality.label, chosen, "the choice stays")
        attach(app, "split-upcoming-record-draft")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(other.waitForExistence(timeout: 5), "the feeds again")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "Menu goes back inside Record")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["record.page"].waitForNonExistence(timeout: 5), "Menu closes Record")
        XCTAssertTrue(waitUntil(5) { self.row(app, Self.chiefs).hasFocus }, "back on the Chiefs' row: \(focused(app).identifier)")
    }
}

/// Q3 A: Search's game rows are the Upcoming row, with no Watch or Record word.
final class SearchGameRowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testSearchGameRowsHaveNoActionWords() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launchEnvironment["PIGTV_UI_TEST_LIBRARY_SEARCH"] = "1"
        app.launch()
        let search = app.tabBars.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15), "the Search tab")
        for _ in 0..<6 where !(search.isSelected || search.hasFocus) {
            XCUIRemote.shared.press(.right)
            _ = waitUntil(1) { search.isSelected || search.hasFocus }
        }
        XCUIRemote.shared.press(.down)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the search field")
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("carlton")
        let games = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search.row.games.'"))
        XCTAssertTrue(waitUntil(10) { games.count > 0 }, "a game row")
        let game = games.firstMatch
        XCTAssertFalse(game.label.hasSuffix("Watch") || game.label.hasSuffix("Record"), "no action word: \(game.label)")
        XCTAssertEqual(game.buttons.count, 0, "no Watch or Record button inside the row")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "search-game-row"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
#endif
