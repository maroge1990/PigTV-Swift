import XCTest

#if os(tvOS)
// D-43 (1 Nov) and B2 (8 Dec 2026): the sport pages, opened from the Apple TV front page's sport chips
// (sport-followed-redesign: the front page's D-43 banner list and rail headers are gone; B2: the sport pages' banner is
// gone too, a title and league pills in its place, and its tests with it), on PigTVTests/Fixtures/sport-front-0427.json
// (read from the source tree: simulator runs are on the Mac) with its times
// moved to the real clock: Football (EPL with the followed Liverpool live, Champions League), Motorsport (F1 only),
// Basketball (NBA, NBL, nothing on for the account), Tennis (nothing in 72 hours); seven follows. No server.
// Screenshots go to the test's attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder (T3).
final class SportBannerUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Build 2 (D9/D12): mid-glide of the banner strip nothing may hold focus for a moment; wait for it to land.
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        _ = match.waitForExistence(timeout: 2)
        return match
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

    /// The front page with its follow banners (PigTVTests/Fixtures/sport-front-banners.json, times moved to the real
    /// clock). `swapFeatured`: each banner opens on another tile, so every mark is seen on a chosen and a resting tile.
    private func launchWithBanners(appearance: String, swapFeatured: Bool) throws -> XCUIApplication {
        let read = { (name: String) throws -> [String: Any] in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: UIFixture.url(name))) as? [String: Any])
        }
        let clock = Date().timeIntervalSince1970 * 1000
        let front = try read("sport-front-0427.json")
        var answer = try read("sport-front-banners.json")
        if swapFeatured, var banners = answer["banners"] as? [[String: Any]], banners.count >= 2 {
            banners[0]["featured"] = 2 // Piastri: the set-to-record race chosen, the unwatched one resting
            banners[1]["featured"] = 1 // Arsenal: the partly watched match chosen
            answer["banners"] = banners
        }
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = appearance
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(
            withJSONObject: Self.shifted(front, by: clock - (front["now"] as? Double ?? 0))).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_BANNERS_JSON"] = try JSONSerialization.data(
            withJSONObject: Self.shifted(answer, by: clock - (answer["now"] as? Double ?? 0))).base64EncodedString()
        app.launch()
        return app
    }

    /// Codex round 1 of 487-490 (M2): the banner tiles' recording marks (set to record, recorded not watched, partly
    /// watched) are the shared mark on its dark disc, so neither the tile nor a chosen tile's rose tint shows through.
    /// Screenshots of both banners, chosen and resting tiles, dark and light.
    @MainActor
    func testTheBannerTilesRecordingMarksSitOnTheirDisc() throws {
        for appearance in ["dark", "light"] {
            for swap in [false, true] {
                let app = try launchWithBanners(appearance: appearance, swapFeatured: swap)
                let any = app.descendants(matching: .any)
                let title = any.bannerTitle
                XCTAssertTrue(title.waitForExistence(timeout: 15), "the banner (\(appearance))")
                sleep(2)
                let name = "banner-marks-\(appearance)-\(swap ? "swapped" : "featured")"
                attach(app, "\(name)-1")
                // Into the banner (its buttons, else its tiles: a race still to come has no button).
                for _ in 0..<6 where !focused(app).identifier.hasPrefix("sport.front.banner.") {
                    XCUIRemote.shared.press(.down); usleep(400_000)
                }
                XCTAssertTrue(focused(app).identifier.hasPrefix("sport.front.banner."), "focus: \(focused(app).identifier)")
                // Codex validation of 492: Right along Piastri's races (each one it reaches becomes the chosen one) and
                // past the last, until Arsenal's panel is the one shown, opened on the expected match: the live one,
                // or (swapped) the partly watched one.
                let expected = swap ? (index: 1, title: "Arsenal v Brentford") : (index: 2, title: "Arsenal v Real Madrid")
                let arsenal = any["sport.front.banner.panel.Arsenal"]
                for _ in 0..<14 where !(arsenal.exists && title.label == expected.title) {
                    XCUIRemote.shared.press(.right); usleep(500_000)
                }
                XCTAssertTrue(arsenal.waitForExistence(timeout: 5), "Arsenal's banner: \(title.label)")
                XCTAssertTrue(waitUntil(5) { title.label == expected.title }, "Arsenal's chosen match: \(title.label)")
                let chosen = arsenal.descendants(matching: .any)["sport.front.banner.event.\(expected.index)"]
                XCTAssertTrue(chosen.waitForExistence(timeout: 5), "Arsenal's tile \(expected.index)")
                XCTAssertEqual(chosen.value as? String, "Selected", "the chosen tile is \(expected.title)")
                sleep(1)
                attach(app, "\(name)-2")
                app.terminate()
            }
        }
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
    func testASportChipOpensTheSportPageWithItsLeaguePills() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Football")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Football")
        XCUIRemote.shared.press(.select)
        let page = any["sport.page.Football"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Football's sport page")
        // B2 (8 Dec 2026): no banner; the sport's title with its leagues as pills, in the order sent.
        XCTAssertFalse(any["sport.banner"].exists, "no banner")
        XCTAssertEqual(any["sport.page.title"].label, "Football")
        XCTAssertTrue(any["sport.page.pill.0"].label.hasPrefix("EPL"), any["sport.page.pill.0"].label)
        XCTAssertTrue(any["sport.page.pill.0"].label.hasSuffix("live"), "a league playing now: \(any["sport.page.pill.0"].label)")
        XCTAssertTrue(any["sport.page.pill.1"].label.hasPrefix("Champions League"))
        XCTAssertFalse(any["sport.page.pill.2"].exists)
        XCTAssertTrue(any["sport.page.league.EPL"].waitForExistence(timeout: 5), "opens on the league of the follow live")
        // Round 50 (rule 11): focus opens on the live game, not the pills.
        XCTAssertTrue(waitUntil(5) { !self.focused(app).identifier.hasPrefix("sport.page.pill.") }, focused(app).identifier)
        attach(app, "b2-sport-two-leagues")

        // The other pill flips the content below.
        for _ in 0..<8 where !focused(app).identifier.hasPrefix("sport.page.pill.") { XCUIRemote.shared.press(.up) }
        for _ in 0..<3 where focused(app).identifier != "sport.page.pill.1" { XCUIRemote.shared.press(.right) }
        XCTAssertEqual(focused(app).identifier, "sport.page.pill.1")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.league.Champions League"].waitForExistence(timeout: 5), "the league flipped")
        XCTAssertFalse(any["sport.page.league.EPL"].exists)
        XCTAssertTrue(any["sport.front.game.espn:soccer/uefa.champions:1"].exists, "its games as cards")
        attach(app, "b2-sport-league-flipped")

        // Back to the front page, focus on the chip it left from.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !page.exists }, "back on the front page")
        XCTAssertTrue(waitUntil(5) { self.focused(app).identifier == "sport.chip.Football" },
                      "focus restored: \(focused(app).identifier)")
    }

    @MainActor
    func testAOneLeagueSportHasItsTitleAndNoPills() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Motorsport")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Motorsport")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Motorsport"].waitForExistence(timeout: 10), "Motorsport's sport page")
        // Round 50 (Mark): the catalogue has five motorsport leagues, so the sport's name even with F1 alone.
        XCTAssertEqual(any["sport.page.title"].label, "Motorsport")
        XCTAssertTrue(any["sport.page.pill.0"].exists, "round 50: one league, one pill")
        XCTAssertFalse(any["sport.page.pill.1"].exists)
        XCTAssertFalse(any["sport.banner"].exists, "no banner")
        XCTAssertTrue(any["sport.page.league.F1"].exists, "the F1 page under the title")
        XCTAssertTrue(any["f1.standings.drivers"].waitForExistence(timeout: 5), "the F1 page's standings (D-43: drivers and constructors apart)")
        XCTAssertTrue(any["f1.weekend"].exists, "the weekend's name heads its sessions")
        XCTAssertFalse(any["f1.following"].exists, "without its own header")
        attach(app, "b2-sport-one-league")
    }

    @MainActor
    func testAQuietSportShowsItsGamesAndATennisPageItsOwnContent() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        toChip(app, "Basketball")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Basketball")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Basketball"].waitForExistence(timeout: 10))
        XCTAssertTrue(any["sport.page.league.NBA"].waitForExistence(timeout: 5), "opens on the league with the next game")
        XCTAssertTrue(any["sport.front.game.espn:basketball/nba:2"].exists, "the league's next game, as a card")
        attach(app, "b2-sport-quiet")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !any["sport.page.Basketball"].exists })

        toChip(app, "Tennis")
        XCTAssertEqual(focused(app).identifier, "sport.chip.Tennis")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.page.Tennis"].waitForExistence(timeout: 10), "a sport with nothing on has its chip too")
        // The page draws the league's own content (C-V's events, `sport.events.*`, or its games), or the off-season words
        // when the sport has nothing; never a blank page. Which of them is SportPageTests' (unit).
        let own = NSPredicate(format: "identifier BEGINSWITH 'sport.events.' OR identifier BEGINSWITH 'sport.page.league.' OR identifier == 'sport.page.offSeason' OR identifier == 'sport.league.empty'")
        let found = any.matching(own).firstMatch.waitForExistence(timeout: 10)
        if !found {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "tennis-page-tree"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(found, "the tennis page's own content")
        attach(app, "b2-sport-events")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitUntil(5) { !any["sport.page.Tennis"].exists }, "back on the front page")
    }
}
#endif
