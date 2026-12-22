import XCTest

#if os(tvOS)
/// The Sport home and its lists by the remote (TV11, TV12 and TV13 in the map of screen tests).
final class SportJourneysUITests: XCTestCase, TVJourney {
    override func setUp() { continueAfterFailure = false }

    /// TV11: the home opens on the first live game; All live games holds the focus and Menu returns to its button; a hold
    /// on a game to come opens its menu (Record first) and a press records; none of it scrolls the page.
    @MainActor
    func testTheHomeItsLiveListAndRecording() throws {
        let app = try launchSportHome(Self.chiefsToCome)
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Sport", "TV Guide", "Recordings", "Search", "Settings"])
        let packers = toFirstLive(app)
        let top = packers.frame.minY

        toLaneButton(app, "liveNow")
        press(.select)
        let card = element(app, "sport.list.card")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "All live games did not open")
        XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("sport.home.list.") }, "the focus is not in the list: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5) // the end of the appearance
        let bounds = card.frame.insetBy(dx: -24, dy: -24)
        for button in [XCUIRemote.Button.left, .left, .right, .right, .right, .down, .down, .down, .left, .left, .up, .up, .up] {
            press(button)
            Thread.sleep(forTimeInterval: 0.3)
            let at = focused(app)
            XCTAssertTrue(at.exists && bounds.contains(at.frame) && !onTabBar(app), "the focus left the list: \(focusedID(app))")
            XCTAssertFalse(at.identifier.hasPrefix("sport.front.game.") || at.identifier.hasPrefix("sport.home.button."),
                           "the focus went to the page under the list: \(at.identifier)")
        }
        press(.menu)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Menu did not close the list")
        XCTAssertTrue(waitUntil(5) { focusedID(app) == "sport.home.button.liveNow" }, "the focus is not back on the button: \(focusedID(app))")

        let chiefs = element(app, "sport.home.comingUp").buttons["sport.front.game.\(JourneyGame.chiefs)"]
        let record = element(app, "record.page")
        walk(app, to: chiefs)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // tvOS draws this short system menu outside the app's accessibility tree: its first row is judged by what Select does.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(record.exists, "a hold recorded instead of opening the menu")
        attach(app, "journey-sport-hold-menu")
        press(.select)
        XCTAssertTrue(record.waitForExistence(timeout: 5), "the menu's Record did not open the Record pop-up")
        XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("record.") }, "the focus is not in the pop-up: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5)
        press(.menu)
        XCTAssertTrue(record.waitForNonExistence(timeout: 5), "Menu did not close Record")
        walk(app, to: chiefs)
        press(.select)
        XCTAssertTrue(record.waitForExistence(timeout: 5), "a press on a game to come did not open the Record pop-up")
        XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("record.") }, "the focus is not in the pop-up: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5)
        press(.menu)
        XCTAssertTrue(record.waitForNonExistence(timeout: 5), "Menu did not close Record")

        XCTAssertEqual(packers.frame.minY, top, accuracy: 12, "the page scrolled (a focus lift aside)")
        XCTAssertTrue(press(app, .up, upTo: 8) { onTabBar(app) }, "Up never reached the tab bar: \(focusedID(app))")
        let clock = element(app, "page.clock")
        XCTAssertTrue(waitUntil(5) { clock.exists && clock.value as? String == "shown" }, "the clock shows with the tab bar")
    }

    private func sendGameLink() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("au.markrogers.PigTV.uiTest.gameLink" as CFString), nil, nil, true)
    }

    /// TV12: a Top Shelf link to a game with a card on the home, sent from another tab, focuses that card.
    @MainActor
    func testATopShelfLinkFromAnotherTabFocusesItsCard() throws {
        let app = try launchSportHome(link: JourneyGame.nba)
        let card = element(app, "sport.home.liveNow").buttons["sport.front.game.\(JourneyGame.nba)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the NBA game is not a Live now card")
        toFirstLive(app)
        XCTAssertTrue(press(app, .up, upTo: 8) { onTabBar(app) }, "Up never reached the tab bar: \(focusedID(app))")
        press(.right)
        XCTAssertTrue(element(app, "page.top.guide").waitForExistence(timeout: 10), "the TV Guide")
        sendGameLink()
        XCTAssertTrue(waitUntil(10) { card.hasFocus }, "the focus is not on the linked card: \(focusedID(app))")
        XCTAssertFalse(element(app, "sport.list.card").exists, "a list opened for a card the home shows")
    }

    /// TV12: a link to a live game with no card on the home opens All live games on it, scrolled into view: from the home,
    /// with that list already open elsewhere, and over Upcoming.
    @MainActor
    func testATopShelfLinkOpensAllLiveGamesOnItsGame() throws {
        let last = JourneyGame.extraLive(29)
        let app = try launchSportHome(link: last) { games, now in
            Self.chiefsToCome(&games, now)
            guard let nba = games.first(where: { $0["id"] as? String == JourneyGame.nba }),
                  let start = (nba["start"] as? NSNumber)?.doubleValue else { return }
            for index in 0..<30 {
                var game = nba
                game["id"] = JourneyGame.extraLive(index)
                game["start"] = start - Double(index + 1) * 60_000
                game["followed"] = false
                games.append(game)
            }
        }
        toFirstLive(app)
        let card = element(app, "sport.list.card")
        let tile = app.buttons["sport.home.list.game.\(last)"]
        let inView = { tile.exists && card.frame.insetBy(dx: -24, dy: -24).contains(tile.frame) }
        func assertFocused(_ from: String) {
            XCTAssertTrue(card.waitForExistence(timeout: 5), "\(from): All live games did not open")
            XCTAssertTrue(waitUntil(8) { tile.hasFocus }, "\(from): the focus is not on the game: \(focusedID(app))")
            XCTAssertTrue(waitUntil(3, inView), "\(from): the game \(tile.frame) is not in view in \(card.frame)")
            XCTAssertTrue(element(app, "sport.list.heading").label.contains("Live now"), "\(from): another list")
        }

        sendGameLink()
        assertFocused("from the home")

        for _ in 0..<8 where inView() { XCUIRemote.shared.press(.up, forDuration: 1.5) }
        XCTAssertFalse(inView(), "the list did not scroll away from its last game")
        sendGameLink()
        assertFocused("with the list open")

        Thread.sleep(forTimeInterval: 0.5)
        press(.menu)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Menu did not close the list")
        walk(app, to: element(app, "sport.home.comingUp").buttons["sport.front.game.\(JourneyGame.chiefs)"])
        toLaneButton(app, "comingUp")
        press(.select)
        let upcoming = element(app, "sport.upcoming")
        XCTAssertTrue(upcoming.waitForExistence(timeout: 5), "Upcoming did not open")
        sendGameLink()
        XCTAssertTrue(upcoming.waitForNonExistence(timeout: 5), "Upcoming was not replaced")
        assertFocused("over Upcoming")
    }

    /// TV13: Upcoming opens on its first row; a press and the hold menu record over it and Menu returns to the row; a
    /// race weekend opens its sessions and Menu returns to the weekend. (More games on scroll: SportUpcomingPagedUITests.)
    @MainActor
    func testUpcomingRecordsOverItselfAndTheWeekendOpensItsSessions() throws {
        let app = try launchSportHome { games, now in
            Self.chiefsToCome(&games, now)
            let hour = 3_600_000.0
            guard let index = games.firstIndex(where: { $0["id"] as? String == JourneyGame.f1 }) else { return }
            func session(_ id: String, _ name: String, at start: Double) -> [String: Any] {
                var game = games[index]
                game["id"] = id
                game["session"] = name
                game["start"] = start
                game["end"] = start + hour
                game["channels"] = [["sourceId": 3, "id": "fox-sports", "name": "Fox Sports", "quality": "FHD", "start": start, "end": start + hour]]
                return game
            }
            let practice = session(JourneyGame.f1, "Practice 1", at: now + 2 * hour)
            let qualifying = session(JourneyGame.qualifying, "Qualifying", at: now + 26 * hour)
            games[index] = practice
            games.append(qualifying)
        }
        openUpcoming(app)
        let chiefs = element(app, "sport.upcoming.row.\(JourneyGame.chiefs)")
        let weekend = element(app, "sport.upcoming.row.\(JourneyGame.f1)")
        let record = element(app, "record.page")
        XCTAssertTrue(waitUntil(5) { chiefs.hasFocus }, "Upcoming did not open on its first row: \(focusedID(app))")

        func recordsOverUpcoming(_ how: String) {
            press(.select)
            XCTAssertTrue(record.waitForExistence(timeout: 5), "\(how) did not open the Record pop-up")
            XCTAssertTrue(waitUntil(5) { focusedID(app).hasPrefix("record.") }, "\(how): the focus is not in the pop-up: \(focusedID(app))")
            Thread.sleep(forTimeInterval: 0.5)
            press(.menu)
            XCTAssertTrue(record.waitForNonExistence(timeout: 5), "\(how): Menu did not close Record")
            XCTAssertTrue(waitUntil(5) { chiefs.hasFocus }, "\(how): the focus is not back on the row: \(focusedID(app))")
            Thread.sleep(forTimeInterval: 1) // the end of the close
        }
        recordsOverUpcoming("a press")

        press(.down)
        XCTAssertTrue(waitUntil(5) { weekend.hasFocus }, "Down did not reach the weekend: \(focusedID(app))")
        press(.select)
        let panel = element(app, "sport.upcoming.sessions")
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "the weekend did not open its sessions")
        XCTAssertTrue(waitUntil(5) { element(app, "sport.upcoming.session.\(JourneyGame.f1)").hasFocus }, "the focus is not on the first session: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 0.5)
        press(.menu)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "Menu did not close the sessions")
        XCTAssertTrue(element(app, "sport.upcoming").exists, "Menu closed Upcoming too")
        XCTAssertTrue(waitUntil(5) { weekend.hasFocus }, "the focus is not back on the weekend: \(focusedID(app))")
        Thread.sleep(forTimeInterval: 1) // the end of the close

        // The hold is last: in the simulator the list ignores the next press after Record from a hold's menu
        // (maroge1990/PigTV#521; a real Apple TV does not).
        press(.up)
        XCTAssertTrue(waitUntil(5) { chiefs.hasFocus }, "Up did not reach the first row: \(focusedID(app))")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        Thread.sleep(forTimeInterval: 1) // the system menu, outside the accessibility tree
        XCTAssertFalse(record.exists, "a hold recorded instead of opening the menu")
        recordsOverUpcoming("the hold menu")
    }
}
#endif
