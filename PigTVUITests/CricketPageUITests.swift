import XCTest

#if os(tvOS)
// C-S (#21, Apple 90): the Cricket page on the server's own answer (PigTVTests/Fixtures/cricket-page-0387-live.json, read
// from the source tree: simulator runs are on the Mac) with no server, opened from the Sport front page's Cricket rail
// chip (PigTVTests/Fixtures/sport-front-0381.json; Cricket's sport page, B2: its one league's page under the title). The lead's best channel is moved to air now, so "Watch live" is offered
// and focused; pressing it reaches the player, which tunes (its resolve goes to a TEST-NET address). Screenshots are
// attached for review against the mock-up (T3).
final class CricketPageUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch() throws -> XCUIApplication {
        let fixtures = try UIFixture.folder()
        // The lead's Fox Cricket airing around now (the answer was made on 31 Oct 2026 at 01:56 UTC).
        var cricket = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: fixtures.appendingPathComponent("cricket-page-0387-live.json"))) as? [String: Any])
        var lead = try XCTUnwrap(cricket["lead"] as? [String: Any])
        var channels = try XCTUnwrap(lead["channels"] as? [[String: Any]])
        let now = Date().timeIntervalSince1970 * 1000
        channels[0]["start"] = now - 3_600_000
        channels[0]["end"] = now + 3 * 3_600_000
        lead["channels"] = channels
        cricket["lead"] = lead
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try Data(contentsOf: fixtures.appendingPathComponent("sport-front-0381.json")).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_CRICKET_JSON"] = try JSONSerialization.data(withJSONObject: cricket).base64EncodedString()
        app.launch()
        return app
    }

    @MainActor
    func testTheCricketChipOpensThePageAndWatchLivePlays() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the app did not open on the Sport front page")
        // sport-followed-redesign: the Cricket chip, under the banners and the live row.
        let chip = app.buttons["sport.chip.Cricket"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "the Cricket chip")
        for _ in 0..<12 where !focused(app).identifier.hasPrefix("sport.chip.") { XCUIRemote.shared.press(.down) }
        for _ in 0..<12 where focused(app).identifier != "sport.chip.Cricket" {
            XCUIRemote.shared.press(focused(app).frame.midX < chip.frame.midX ? .right : .left)
        }
        XCTAssertEqual(focused(app).identifier, "sport.chip.Cricket")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Cricket"].waitForExistence(timeout: 10), "Cricket's sport page")
        XCTAssertFalse(any["sport.banner"].exists, "B2: no banner")
        XCTAssertTrue(any["sport.page.pill.0"].exists, "round 50: one league, one pill")
        XCTAssertFalse(any["sport.page.pill.1"].exists)

        XCTAssertTrue(any["sport.page.league.Cricket"].waitForExistence(timeout: 10), "the Cricket page did not open")
        let title = any["cricket.lead.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // D-43 (Apple 99), B2: under the pills the lead is headed by the match and its place.
        XCTAssertTrue(title.label.hasPrefix("3rd Test"), title.label)
        // Round 50: the Test's days are the strip's chips; the live day is red "Live".
        XCTAssertTrue(any["sport.strip.chip.day4"].label.contains("Live"), any["sport.strip.chip.day4"].label)
        let innings = any["cricket.lead.score.0"]
        XCTAssertTrue(innings.label.contains("329") && innings.label.contains("294/5"), "South Africa's innings, by column: \(innings.label)")
        XCTAssertTrue(app.staticTexts["Rickelton 101* · Mulder 115*"].exists, "the crease")
        XCTAssertFalse(any["cricket.following"].exists, "on the sport page: no header of its own (D-43)")
        XCTAssertTrue(any["sport.strip.chip.day4"].exists && any["sport.strip.chip.day5"].exists, "the day chips")
        XCTAssertTrue(any["cricket.series.1525661"].exists, "the series, the current match")
        let watch = app.buttons["cricket.action.watch"]
        XCTAssertTrue(watch.waitForExistence(timeout: 5), "Watch live")
        // 1.12.0 (item 12, Q7 B): no Other channels on Apple TV (Watch plays the best feed; the player's Quality list).
        XCTAssertFalse(app.buttons["cricket.action.channels"].exists, "Other channels")
        attach(app, "cricket-live")

        for _ in 0..<6 where focused(app).identifier != "cricket.action.watch" {
            let id = focused(app).identifier
            XCUIRemote.shared.press(id.hasPrefix("cricket.action.") ? .left : id.hasPrefix("cricket.other.") ? .up : .down)
        }
        XCTAssertEqual(focused(app).identifier, "cricket.action.watch")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Tuning…"].waitForExistence(timeout: 10), "Watch live reached the player")
    }
}
#endif
