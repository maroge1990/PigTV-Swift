import XCTest

#if os(tvOS)
// C-R (#21, D-39, Apple 89): the Sport front page on the server's own answer (PigTVTests/Fixtures/sport-front-0381.json,
// read from the source tree: simulator runs are on the Mac), inside the app's tab bar with no server. The app opens on
// Sport; the tab bar reads Sport · TV Guide · Recordings · Settings (#216, D-44: no TV tab); the page shows the banner (the hero and the
// follows, D-43) and a rail per followed sport; selecting the other follow flips the hero. Screenshots are attached for
// review (T3). sport-followed-redesign (8 Dec 2026): the page is the banner carousel, the live row and the sport chips;
// the hero's Record test went with the hero (the record page's channel list is the long press's More options… below).
final class SportFrontUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        // Build 2 (D9/D12): mid-glide of the banner strip nothing may hold focus for a moment; wait for it to land.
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

    @MainActor
    func testTheAppOpensOnTheFrontPageAndMovesBetweenFollows() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front"].waitForExistence(timeout: 15), "the app did not open on the Sport front page")
        #if os(tvOS)
        // Build 2 (D5): Search is a tab of its own on the Apple TV.
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Sport", "TV Guide", "Recordings", "Search", "Settings"])
        #else
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Sport", "TV Guide", "Recordings", "Settings"])
        #endif
        // The Sport tab is the one shown: its page header, and (focus starts in the tab bar) its tab item. A tvOS tab item
        // does not always report isSelected, so focus counts too.
        let sportTab = app.tabBars.buttons["Sport"]
        XCTAssertTrue(waitUntil(5) { sportTab.isSelected || sportTab.hasFocus }, "Sport is the selected tab")
        // sport-followed-redesign: the banners (built from C-R's follows: this fixture has no C-Z), the live row with the
        // two live games first, and a chip per followed sport.
        XCTAssertTrue(any["sport.front.banners"].waitForExistence(timeout: 5), "the banners")
        XCTAssertTrue(any["sport.front.row"].exists, "Live and starting soon")
        XCTAssertTrue(app.buttons["sport.front.game.espn:football/nfl:401"].exists, "the Packers, live")
        XCTAssertTrue(app.buttons["sport.front.game.espn:basketball/nba:1"].exists, "the NBA game, live")
        for sport in ["F1", "NFL", "NBA", "Cricket"] {
            XCTAssertTrue(app.buttons["sport.chip.\(sport)"].exists, "the \(sport) chip")
        }
        let title = any.bannerTitle
        XCTAssertTrue(title.waitForExistence(timeout: 5), "the banner's title")
        XCTAssertEqual(title.label, "Mexico City Grand Prix", "the first follow (Oscar Piastri): his next race")
        attach(app, "sport-front")

        // Into the banner (its Record button), then right past it: the next follow, the Packers, live.
        for _ in 0..<4 where !focused(app).identifier.hasPrefix("sport.front.banner.") { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(focused(app).identifier.hasPrefix("sport.front.banner."), "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(waitUntil(5) { title.label == "Packers v Bears" }, "the next follow: \(title.label)")
        attach(app, "sport-front-next-follow")
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil(5) { title.label == "Mexico City Grand Prix" }, "back to the first: \(title.label)")

        // The page fits one screen: down to the chips, the banner stays where it was (no scroll). Before the fix the
        // page's bottom padding made it taller than the screen, and the banner's title slid under the header.
        let top = title.frame.minY
        let chip = app.buttons["sport.chip.F1"]
        for _ in 0..<8 where !focused(app).identifier.hasPrefix("sport.chip.") { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(focused(app).identifier.hasPrefix("sport.chip."), "focus: \(focused(app).identifier)")
        sleep(1)
        XCTAssertEqual(title.frame.minY, top, accuracy: 2, "the page did not scroll")
        XCTAssertLessThanOrEqual(chip.frame.maxY, app.frame.maxY, "the chips on the screen")

        // Build 2 (D2, D6, D7): no header row, Scores or Search pill; the banner from the top of the page; ONE row (its
        // label, 170 pt tiles, the most recent live start first); 90 pt sport buttons clear of the bottom safe margin.
        XCTAssertFalse(app.staticTexts.matching(identifier: "page.header.title")
            .matching(NSPredicate(format: "label == 'Sport'")).firstMatch.exists, "no header row")
        XCTAssertFalse(any["sport.front.scores"].exists, "no Scores pill")
        XCTAssertFalse(app.buttons["page.header.search"].exists, "no Search pill (Search is a tab)")
        XCTAssertTrue(any["sport.front.row.label"].exists, "the row's label")
        XCTAssertFalse(any["sport.front.row.label"].label.contains("then starting soon"), any["sport.front.row.label"].label)
        let banners = any["sport.front.banners"].frame
        XCTAssertLessThanOrEqual(banners.minY, 160, "the banner starts under the tab bar (y 140): \(banners)")
        let nba = app.buttons["sport.front.game.espn:basketball/nba:1"].frame
        let packers = app.buttons["sport.front.game.espn:football/nfl:401"].frame
        XCTAssertLessThan(nba.minX, packers.minX, "the NBA game started later: it comes first")
        XCTAssertEqual(packers.height, 170 + 8, accuracy: 1, "tiles 170 high (and the clear focus ring's 4 pt each side)")
        // An unfocused one (the focused one lifts), with its clear focus ring's 4 pt each side.
        let rest = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.chip.' AND hasFocus == false")).firstMatch
        XCTAssertEqual(rest.frame.height, 90 + 8, accuracy: 1, "sport buttons 90 high")
        XCTAssertLessThanOrEqual(chip.frame.maxY, 1020, "the sport buttons clear the bottom safe margin")
        XCTAssertGreaterThan(chip.frame.minY, packers.maxY, "the sport buttons under the row")
    }

    /// 1.4.0 (D1, T1 option A; replaces build 2's D13 here): focusing a game tile opens it in place to 580 wide (the
    /// 504/510 width), the tiles at rest stay 236, the tiles after it slide right clear of it, and nothing inside the open
    /// tile reaches past it (504 item 36). Screenshots of each step are attached (T3).
    @MainActor
    func testFocusingAGameTileOpensItInPlace() throws {
        let app = try launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.front.row"].waitForExistence(timeout: 15), "the row")
        let tiles = { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).allElementsBoundByIndex }
        func measure() -> [(id: String, frame: CGRect)] {
            tiles().map { ($0.identifier, $0.frame) }.sorted { $0.frame.minX < $1.frame.minX }
        }
        for _ in 0..<6 where !focused(app).identifier.hasPrefix("sport.front.game.") { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(focused(app).identifier.hasPrefix("sport.front.game."), "focus: \(focused(app).identifier)")
        attach(app, "d1-tile-rest-and-open-0")
        for step in 0..<3 {
            sleep(1)
            let lit = focused(app).identifier
            let now = measure()
            XCTAssertGreaterThanOrEqual(now.count, 2)
            // A tile's frame as XCUITest reports it takes in its focus ring's place (4 pt outside the tile), so a tile
            // at rest reads 244 x 178, the open one about 588 (and its lift, capped at 10 pt an edge).
            for tile in now where tile.id != lit {
                XCTAssertEqual(tile.frame.width, 236 + 8, accuracy: 1, "\(tile.id) at rest (step \(step))")
                XCTAssertEqual(tile.frame.height, 170 + 8, accuracy: 1, "\(tile.id) at rest (step \(step))")
            }
            if let index = now.firstIndex(where: { $0.id == lit }) {
                let open = now[index].frame
                XCTAssertGreaterThanOrEqual(open.width, 580 + 8 - 1, "\(lit) opens to 580 (step \(step))")
                XCTAssertLessThanOrEqual(open.width, 580 + 8 + 2 * 10 + 1, "\(lit) no wider than 580 and its lift")
                if index + 1 < now.count {
                    XCTAssertGreaterThan(now[index + 1].frame.minX, open.maxX - 12, "the next tile slid right, clear of \(lit)")
                }
                for part in app.buttons[lit].descendants(matching: .any).allElementsBoundByIndex where !part.frame.isEmpty {
                    XCTAssertTrue(open.insetBy(dx: -1, dy: -1).contains(part.frame), "\(part.identifier) leaves \(lit)")
                }
            }
            attach(app, "d1-tile-open-\(step)")
            XCUIRemote.shared.press(.right)
        }
    }

    /// Codex round 1 (high): a panel with nothing to act on (here built from C-R, its follow with no game) is left with
    /// Right: its title area takes focus. Before the fix focus could not enter it, or stayed there.
    @MainActor
    func testAPanelWithNothingToActOnCanBeLeft() throws {
        let app = try launch { json in
            var follows = json["follows"] as? [[String: Any]] ?? []
            if !follows.isEmpty { follows[0]["gameId"] = NSNull() }
            json["follows"] = follows
        }
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.banners"].waitForExistence(timeout: 15), "the banners")
        for _ in 0..<4 where focused(app).identifier != "sport.front.banner.focus" { XCUIRemote.shared.press(.down) }
        XCTAssertEqual(focused(app).identifier, "sport.front.banner.focus", "the first panel's title area takes focus")
        XCUIRemote.shared.press(.right)
        let title = any.bannerTitle
        XCTAssertTrue(waitUntil(5) { title.exists && title.label == "Packers v Bears" }, "the next follow")
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil(5) { focused(app).identifier == "sport.front.banner.focus" }, "back to the first")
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
        for _ in 0..<30 where !card.hasFocus {
            let at = focused(app)
            guard at.exists else { XCUIRemote.shared.press(.down); continue }
            if abs(at.frame.midY - card.frame.midY) < 20 {
                XCUIRemote.shared.press(at.frame.midX < card.frame.midX ? .right : .left)
            } else {
                XCUIRemote.shared.press(at.frame.midY < card.frame.midY ? .down : .up)
            }
        }
        XCTAssertTrue(card.hasFocus, "focus: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // The system menu's items are "Other" elements on tvOS.
        // 1.12.1 (FIXES E/F): two rows, no header: Record (it opens the Record pop-up) and Choose quality, which this game
        // has not (its feeds start in an hour, none on air); Remind me below. No Record this game or More options… now.
        let record = app.otherElements.matching(NSPredicate(format: "label == 'Record'")).firstMatch
        let remind = app.otherElements.matching(NSPredicate(format: "label BEGINSWITH 'Remind me'")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5), "no Record in the card's menu")
        XCTAssertFalse(app.otherElements.matching(NSPredicate(format: "label BEGINSWITH 'Record this game'")).firstMatch.exists)
        XCTAssertFalse(app.otherElements.matching(NSPredicate(format: "label BEGINSWITH 'More options'")).firstMatch.exists)
        XCTAssertFalse(app.otherElements.matching(NSPredicate(format: "label == 'Choose quality'")).firstMatch.exists,
                       "no feed on air: no choice")
        XCTAssertTrue(remind.exists, "no Remind me under Record (feeds start in an hour)")
        XCTAssertLessThan(record.frame.minY, remind.frame.minY, "Record first")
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
    /// and "Clashes with …" (the Chiefs game, with spoilers shown or not: it is not a score).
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
        let card = any["sport.front.game.\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the Chiefs card")
        let mark = any["sport.card.recording.\(id)"]
        let shown = mark.exists ? mark.label : card.label
        XCTAssertTrue(shown.contains("Set to record") && shown.contains("Clashes with Evening Match"), "the card's recording: \(shown)")
        XCTAssertFalse(any["sport.front.game.espn:football/nfl:401"].label.contains("Set to record"), "only the recorded game")
        for _ in 0..<12 where focused(app).identifier != "sport.front.game.\(id)" {
            let current = focused(app).identifier
            // build 2 (D6): one row, the live games (any sport) before the Chiefs game to come
            XCUIRemote.shared.press(current.hasPrefix("sport.front.game.") ? .right : .down)
        }
        // Codex 1.4.0 round 2: open, the tile still says its recording and the clash
        let open = any["sport.front.game.\(id)"].label
        XCTAssertTrue(open.contains("Set to record") && open.contains("Clashes with Evening Match"), "the open tile: \(open)")
        attach(app, "sport-front-recording-clash")
    }
}
#endif
