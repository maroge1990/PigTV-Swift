import XCTest

#if os(tvOS)
// D-43 (1 Nov): the sport pages, opened from the Apple TV front page's sport chips (sport-followed-redesign, 8 Dec
// 2026: the front page's D-43 banner list and rail headers are gone, and their tests with them), on PigTVTests/Fixtures/sport-front-0427.json (read from the source tree: simulator runs are on the Mac) with its times
// moved to the real clock: Football (EPL with the followed Liverpool live, Champions League), Motorsport (F1 only),
// Basketball (NBA, NBL, nothing on for the account), Tennis (nothing in 72 hours); seven follows. No server.
// Screenshots go to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (T3).
final class SportBannerUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// Every time in the answer moved by the same amount, so "now" is the real clock.
    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if ["now", "start", "end", "observedAt"].contains(key), let number = inner as? Double {
                    dict[key] = number + delta
                } else {
                    dict[key] = shifted(inner, by: delta)
                }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    private func launch() throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0427.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_F1"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.front"].waitForExistence(timeout: 15), "the Sport front page")
        return app
    }

    /// Down from the tab bar to the sport chips, under the banners and the live row, then along them to `sport`'s.
    private func toChip(_ app: XCUIApplication, _ sport: String) {
        let target = "sport.chip.\(sport)"
        for _ in 0..<12 where !focused(app).identifier.hasPrefix("sport.chip.") { XCUIRemote.shared.press(.down) }
        let chip = app.buttons[target]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "\(sport)'s chip")
        for _ in 0..<12 where focused(app).identifier != target {
            XCUIRemote.shared.press(focused(app).frame.midX < chip.frame.midX ? .right : .left)
        }
    }

    @MainActor
    func testASportChipOpensTheSportPageWhoseBannerListsItsLeagues() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Football")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Football")
        XCUIRemote.shared.press(.select)
        let page = any["sport.page.Football"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Football's sport page")
        XCTAssertTrue(any["sport.banner.list"].exists, "two leagues: the list")
        XCTAssertEqual(any["sport.banner.item.0"].label.hasPrefix("EPL"), true, any["sport.banner.item.0"].label)
        XCTAssertTrue(any["sport.banner.item.1"].label.hasPrefix("Champions League"))
        XCTAssertFalse(any["sport.banner.item.2"].exists)
        XCTAssertEqual(any["sport.banner.hero.title"].label, "Liverpool v Man City", "a follow live in this sport")
        XCTAssertTrue(any["sport.page.league.EPL"].waitForExistence(timeout: 5), "opens on the hero's league")
        attach(app, "d43-sport-two-leagues")

        // The other league flips the content below.
        for _ in 0..<10 where focused(app).identifier != "sport.banner.item.1" {
            let id = focused(app).identifier
            XCUIRemote.shared.press(id.hasPrefix("sport.banner.item.") ? .down : id.hasPrefix("sport.banner.") ? .right : .up)
        }
        XCTAssertEqual(focused(app).identifier, "sport.banner.item.1")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.league.Champions League"].waitForExistence(timeout: 5), "the league flipped")
        XCTAssertFalse(any["sport.page.league.EPL"].exists)
        XCTAssertTrue(any["sport.front.game.espn:soccer/uefa.champions:1"].exists, "its games as cards")
        attach(app, "d43-sport-league-flipped")

        // Back to the front page, focus on the header it left from.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !page.exists }, "back on the front page")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.chip.Football" },
                      "focus restored: \(focused(app).identifier)")
    }

    @MainActor
    func testAOneLeagueSportHasAFullWidthBanner() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Motorsport")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Motorsport")
        let width = any["sport.front.banners"].frame.width
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Motorsport"].waitForExistence(timeout: 10), "Motorsport's sport page")
        let banner = any["sport.banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        XCTAssertFalse(any["sport.banner.list"].exists, "no list and no line")
        XCTAssertEqual(banner.frame.width, width, accuracy: 4, "the front page's banner width")
        let title = any["sport.banner.hero.title"]
        XCTAssertGreaterThan(banner.frame.maxX - title.frame.maxX, 0)
        XCTAssertTrue(app.buttons["sport.banner.back"].exists, "back")
        XCTAssertEqual(any["sport.banner.hero.title"].label, "Mexico City Grand Prix", "Piastri's next race")
        XCTAssertTrue(any["sport.page.league.F1"].exists, "the F1 page under the banner")
        XCTAssertTrue(any["f1.standings.drivers"].waitForExistence(timeout: 5), "the F1 page's standings (D-43: drivers and constructors apart)")
        XCTAssertFalse(any["f1.following"].exists, "without its own header")
        XCTAssertFalse(any["f1.weekend"].exists, "and without its own hero")
        attach(app, "d43-sport-one-league")
    }

    @MainActor
    func testAQuietSportShowsTheLeaguesNextGameAndANothingSportItsWords() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Basketball")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Basketball")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Basketball"].waitForExistence(timeout: 10))
        XCTAssertEqual(any["sport.banner.hero.title"].label, "Warriors v Suns", "the league's next game")
        XCTAssertTrue(any["sport.banner.hero.kicker"].label.hasPrefix("NEXT"), any["sport.banner.hero.kicker"].label)
        XCTAssertFalse(app.buttons["sport.banner.hero.remind"].exists, "#345: Remind me is in the hold menu only")
        XCTAssertTrue(app.buttons["sport.banner.hero.record"].exists, "Record")
        attach(app, "d43-sport-quiet")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !any["sport.page.Basketball"].exists })

        toChip(app, "Tennis")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Tennis")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Tennis"].waitForExistence(timeout: 10), "a sport with nothing on has its chip too")
        XCTAssertEqual(any["sport.banner.hero.line"].label, "Nothing in the next three days", "never an empty banner")
        attach(app, "d43-sport-nothing")
    }
}
#endif
