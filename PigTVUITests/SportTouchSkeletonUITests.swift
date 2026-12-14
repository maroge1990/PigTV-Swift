import XCTest

#if os(iOS)
// Round 50 phase 3 (boards R50IPadL*, R50IPadP*, R50Phone*, R52bIPad*NFL*, R52bPhoneNFL, FrontIPad*, FrontPhone*): the
// sport skeleton on touch screens, on PigTVTests/Fixtures/sport-pages-d43.json and nfl-page-0379.json (times moved to the
// clock). An iPad in landscape and portrait: nothing scrolls, ten games and "All 16 games ›" below them (1.8.0 C8),
// the full list 8 + 8 in portrait with the rose chevron and title as its back control. The iPhone: one scrolling column with every game, the
// table's top ten and "All 20 teams ›". Screenshots go to the attachments and, with PIGTV_SCREENSHOT_DIR, that folder.
final class SportTouchSkeletonUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    /// The NFL's current week made sixteen games (two more), for nine and "All 16 games".
    private static func sixteenGames(_ data: Data) throws -> Data {
        var nfl = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var weeks = try XCTUnwrap(nfl["weeks"] as? [[String: Any]])
        let index = try XCTUnwrap(weeks.firstIndex { $0["current"] as? Bool == true })
        var games = try XCTUnwrap(weeks[index]["games"] as? [[String: Any]])
        for n in 0..<2 {
            var extra = games[games.count - 1 - n]
            extra["id"] = "extra\(n)"
            games.append(extra)
        }
        weeks[index]["games"] = games
        nfl["weeks"] = weeks
        return try JSONSerialization.data(withJSONObject: nfl)
    }

    private func launch(_ idiom: UIUserInterfaceIdiom, sport: String?, landscape: Bool = false, list: String? = nil,
                        shortPage: Int? = nil) throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == idiom else { throw XCTSkip("\(idiom == .pad ? "iPad" : "iPhone") only") }
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let fixtures = try UIFixture.folder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixtures.appendingPathComponent("sport-pages-d43.json")))
            as? [String: Any])
        if var front = json["front"] as? [String: Any], var sports = front["sports"] as? [[String: Any]] {
            sports.append(["league": "NFL", "sport": "American football", "live": 0, "line": "next"])
            front["sports"] = sports
            json["front"] = front
        }
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        if let sport { app.launchEnvironment["PIGTV_UI_TEST_OPEN_SPORT"] = sport }
        if let list { app.launchEnvironment["PIGTV_UI_TEST_OPEN_LIST"] = list }
        if let shortPage { app.launchEnvironment["PIGTV_UI_TEST_SHORT_PAGE"] = String(shortPage) }
        let nfl = try Data(contentsOf: fixtures.appendingPathComponent("nfl-page-0379.json"))
        app.launchEnvironment["PIGTV_UI_TEST_NFL_JSON"] = try Self.sixteenGames(nfl).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        // The screen, not the app: in landscape the app's own capture comes back turned and cut.
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func games(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.game.'"))
    }

    /// The iPad, both ways round: the front (rule 48), football, the NFL's nine and "All 16 games", its full list (8 + 8
    /// in portrait) and back by the title, and golf; nothing past the window's foot.
    @MainActor
    /// Codex round 2 M5 (validation): in a short iPad window a fight night's full list of 7 bouts (under 17) scrolls in
    /// its bounds and the last bout can be reached.
    func testAShortIPadWindowScrollsAShortFullListToItsLastRow() throws {
        let app = try launch(.pad, sport: "Combat", landscape: true, list: "UFC|bouts|espn:mma/ufc:600061420", shortPage: 420)
        func any() -> XCUIElementQuery { app.descendants(matching: .any) }
        XCTAssertTrue(any()["sport.list.heading"].waitForExistence(timeout: 15), "the bouts' full list")
        let bouts = any().matching(NSPredicate(format: "identifier BEGINSWITH 'sport.bout.'")).allElementsBoundByIndex
        XCTAssertEqual(bouts.count, 7, "fewer than 17")
        let scroll = any()["sport.list.scroll"]
        XCTAssertTrue(scroll.exists, "bounded by the height, not the count")
        let last = try XCTUnwrap(bouts.max { $0.frame.maxY < $1.frame.maxY })
        for _ in 0..<6 where !last.isHittable { scroll.swipeUp() }
        XCTAssertTrue(last.isHittable, "the last bout is reached")
        shot(app, "r50-ipadl-short-bouts")
    }

    func testTheIPadSportPagesInBothOrientations() throws {
        for landscape in [true, false] {
            let tag = landscape ? "l" : "p"
            var app = try launch(.pad, sport: nil, landscape: landscape)
            let any = { app.descendants(matching: .any) }
            XCTAssertTrue(any()["sport.front"].waitForExistence(timeout: 15), "the front page")
            shot(app, "r50-ipad\(tag)-front")
            app.terminate()

            app = try launch(.pad, sport: "Football", landscape: landscape)
            XCTAssertTrue(any()["sport.strip"].waitForExistence(timeout: 15), "football's strip")
            // Round 2 M4: an accessible Back in both orientations.
            let back = app.buttons["sport.page.back"].firstMatch
            XCTAssertTrue(back.exists && back.isHittable, "Back to Sport (landscape: \(landscape))")
            XCTAssertEqual(back.label, "Back to Sport")
            XCTAssertTrue(waitUntil(8) { self.games(app).count >= 10 }, "the round's ten games")
            let window = app.windows.firstMatch.frame
            let table = any().matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.table.'")).firstMatch
            XCTAssertTrue(table.exists, "the table")
            XCTAssertLessThanOrEqual(table.frame.maxY, window.maxY + 1, "no scrolling: the table ends on screen (\(table.frame) in \(window))")
            let row = games(app).firstMatch.frame
            // 1.8.0 (C3): 72 pt rows on the iPad (92 before), two columns of five with 8 between.
            XCTAssertEqual(row.height, 72, accuracy: 2, "72 pt rows")
            if !landscape {
                XCTAssertGreaterThan(table.frame.minY, row.maxY, "portrait: the side below the main area")
            }
            shot(app, "r50-ipad\(tag)-football")
            app.terminate()

            app = try launch(.pad, sport: "American football", landscape: landscape)
            XCTAssertTrue(any()["sport.fixture.all"].waitForExistence(timeout: 15), "All 16 games")
            // 1.8.0 (C3, C8): two columns of five, every slot a game; "All 16 games ›" sits below them, not in a slot.
            XCTAssertEqual(games(app).count, 10, "ten games")
            XCTAssertTrue(any()["sport.fixture.all"].label.contains("All 16 games"), any()["sport.fixture.all"].label)
            XCTAssertEqual(any()["sport.page.title"].label, "NFL", "a one-league sport is titled by its league")
            shot(app, "r50-ipad\(tag)-nfl")
            any()["sport.fixture.all"].tap()
            // 1.8.0 C8, A2: the full list is a centred card, closed by a tap outside it.
            XCTAssertTrue(any()["sport.pad.list.card"].waitForExistence(timeout: 5), "the full list card")
            let listCard = any()["sport.pad.list.card"]
            let inCard = listCard.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sport.fixture.game.'"))
            XCTAssertTrue(waitUntil(5) { inCard.count == 16 }, "all sixteen (\(inCard.count) in the card)")
            if !landscape {
                let xs = Set(inCard.allElementsBoundByIndex.map { Int($0.frame.minX.rounded()) })
                XCTAssertEqual(xs.count, 2, "portrait: two columns (8 + 8)")
                let left = inCard.allElementsBoundByIndex.filter { Int($0.frame.minX.rounded()) == xs.min() }
                XCTAssertEqual(left.count, 8)
            }
            shot(app, "r50-ipad\(tag)-nfl-all")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil(5) { !any()["sport.pad.list.card"].exists }, "back on the page")
            app.terminate()

            app = try launch(.pad, sport: "Golf", landscape: landscape)
            XCTAssertTrue(any()["sport.golf.heading"].waitForExistence(timeout: 15), "golf's leaderboard")
            shot(app, "r50-ipad\(tag)-golf")
            app.terminate()
        }
    }

    /// The iPhone: one scrolling column; every game (no nine), chips at least 124 pt; the table's top ten and
    /// "All 20 teams ›".
    @MainActor
    func testTheIPhoneSportPagesAreOneColumnWithEveryGame() throws {
        var app = try launch(.phone, sport: nil)
        let any = { app.descendants(matching: .any) }
        XCTAssertTrue(any()["sport.front"].waitForExistence(timeout: 15), "the front page")
        shot(app, "r50-iphone-front")
        app.terminate()

        app = try launch(.phone, sport: "Football")
        XCTAssertTrue(any()["sport.strip"].waitForExistence(timeout: 15))
        for chip in any().matching(NSPredicate(format: "identifier BEGINSWITH 'sport.strip.chip.'")).allElementsBoundByIndex {
            XCTAssertGreaterThanOrEqual(chip.frame.width, 123.5, "\(chip.identifier) at least 124 pt")
        }
        XCTAssertEqual(games(app).count, 10, "every game")
        let xs = Set(games(app).allElementsBoundByIndex.map { Int($0.frame.minX.rounded()) })
        XCTAssertEqual(xs.count, 1, "one column")
        shot(app, "r50-iphone-football")
        // The button and its label share the id, so look for the words, then check the id is there.
        let all = any().matching(NSPredicate(format: "label CONTAINS %@", "All 20 teams")).firstMatch
        for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeUp() }
        XCTAssertTrue(all.exists, "All 20 teams")
        XCTAssertTrue(any()["sport.fixture.table.all"].firstMatch.exists)
        shot(app, "r50-iphone-football-table")
        app.terminate()

        app = try launch(.phone, sport: "American football")
        XCTAssertTrue(any()["sport.strip"].waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(8) { self.games(app).count == 16 }, "all sixteen games, no All row")
        XCTAssertFalse(any()["sport.fixture.all"].exists)
        shot(app, "r50-iphone-nfl")
        app.swipeUp()
        shot(app, "r50-iphone-nfl-all")
        app.terminate()

        app = try launch(.phone, sport: "Golf")
        XCTAssertTrue(any()["sport.golf.heading"].waitForExistence(timeout: 15))
        shot(app, "r50-iphone-golf")
    }

    /// 1.8.0 (SPEC-1.8.0 E, A1, C1-C7): every sport page on the fixture, both ways round on this iPad: the title shows,
    /// nothing on the page scrolls, and nothing sits past the window's foot. One screenshot each, named by size and
    /// orientation, for the four-size review.
    @MainActor
    func testEveryIPadSportPageIsOneScreen() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        continueAfterFailure = true
        let size = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "13" : "11"
        let sports = ["Motorsport", "Australian football", "Cricket", "Combat", "Tennis", "Golf", "Football", "American football"]
        for landscape in [true, false] {
            for sport in sports {
                let app = try launch(.pad, sport: sport, landscape: landscape)
                let tag = "\(sport) \(landscape ? "landscape" : "portrait")"
                XCTAssertTrue(app.descendants(matching: .any)["sport.page.title"].waitForExistence(timeout: 15), "\(tag): the page")
                Thread.sleep(forTimeInterval: 1)
                shot(app, "180-ipad\(size)-\(landscape ? "L" : "P")-\(sport.replacingOccurrences(of: " ", with: "-").lowercased())")
                let title = app.descendants(matching: .any)["sport.page.title"]
                let before = title.frame
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
                Thread.sleep(forTimeInterval: 0.6)
                XCTAssertEqual(title.frame.minY, before.minY, accuracy: 1, "\(tag): A1, the page does not scroll")
                let window = app.windows.firstMatch.frame
                let parts = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "sport.")).allElementsBoundByIndex
                for part in parts where part.frame.height > 0 && part.frame.height < window.height {
                    XCTAssertLessThanOrEqual(part.frame.maxY, window.maxY + 1, "\(tag): \(part.identifier) past the foot (\(part.frame.maxY))")
                }
                app.terminate()
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return condition()
    }
}
#endif
