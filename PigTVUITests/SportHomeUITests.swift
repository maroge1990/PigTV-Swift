import XCTest

#if os(tvOS)
// 1.14.0 (SPEC-sport-home.md, Mock 4, Mock 5 B): the Apple TV Sport home's behaviour, on the server's own answer
// (PigTVTests/Fixtures/sport-front-0381.json, read from the source tree: simulator runs are on the Mac) and two sport
// recordings (PIGTV_UI_TEST_RECORDINGS_JSON, the `GET /api/recordings` rows) for Catch up, no server. Focus first lands on
// the first live game; Catch up is newest first and says what is left; Live now's "All live games" button (1.19.0, #432
// A2: under the cards, the heading no longer a target) opens All live games, which holds focus until Menu returns it to
// the button; a hold on a card opens its menu where a press acts; the tab bar's
// clock shows on every tab. #412: a Top Shelf game link (PIGTV_UI_TEST_GAME_LINK, sent by a Darwin notification) lands
// on its card, or opens All live games on it, replacing a list already open. Screenshots (sport-home-*) go to the
// attachments (T3).
final class SportHomeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private static let packers = "espn:football/nfl:401"
    private static let chiefs = "espn:football/nfl:406"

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

    /// Two completed sport recordings: 901 (the Packers v Bears, unwatched, the newer) and 902 (a cricket match whose
    /// game has left the answer, 30 of its 120 minutes watched).
    private static func recordings() throws -> String {
        let now = Date().timeIntervalSince1970 * 1000
        let rows: [[String: Any]] = [
            ["id": 901, "title": "Packers v Bears", "status": "completed", "started_at": now - 3 * 3_600_000,
             "duration_sec": 10_800, "watched": false, "gameId": "espn:football/nfl:405",
             "teams": [["name": "Packers"], ["name": "Bears"]]],
            ["id": 902, "title": "Cricket: Australia v England", "status": "completed", "started_at": now - 26 * 3_600_000,
             "duration_sec": 7200, "position_sec": 1800, "watched": false, "gameId": "gone:1"],
        ]
        return try JSONSerialization.data(withJSONObject: rows).base64EncodedString()
    }

    /// `link` (#412): the game a Top Shelf link names, delivered each time the test calls `sendGameLink()`.
    /// `next` (#489): the answer `sendNextFront()` replaces it with. `column`: the one the page must open with.
    private func launch(link: String? = nil, next: ((inout [String: Any]) -> Void)? = nil, waitFor column: String = "liveNow",
                        _ change: (inout [String: Any]) -> Void = { _ in }) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        change(&json)
        let app = XCUIApplication()
        if let link { app.launchEnvironment["PIGTV_UI_TEST_GAME_LINK"] = link }
        if let next {
            var after = json
            next(&after)
            app.launchEnvironment["PIGTV_UI_TEST_FRONT_NEXT_JSON"] = try JSONSerialization.data(withJSONObject: after).base64EncodedString()
        }
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try Self.recordings()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.\(column)"].waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// The Chiefs game on two feeds an hour from now (the real clock: a press records, the game has not started).
    private func chiefsToCome(_ json: inout [String: Any]) {
        let now = Date().timeIntervalSince1970 * 1000
        var games = json["games"] as? [[String: Any]] ?? []
        for index in games.indices where games[index]["id"] as? String == Self.chiefs {
            games[index]["channels"] = [
                ["sourceId": 1, "id": "espn-hd", "name": "ESPN HD", "start": now + 3_600_000, "end": now + 4 * 3_600_000],
                ["sourceId": 2, "id": "fox-footy", "name": "Fox Footy", "start": now + 3_600_000, "end": now + 4 * 3_600_000],
            ]
        }
        json["games"] = games
    }

    /// Focus onto the first live game (it is first focus; from the tab bar, the first press down).
    private func toFirstLive(_ app: XCUIApplication) -> XCUIElement {
        let packers = app.buttons["sport.front.game.\(Self.packers)"]
        if !waitUntil(3, { packers.hasFocus }) { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(waitUntil(5) { packers.hasFocus }, "focus on the Packers: \(focused(app).identifier)")
        return packers
    }

    /// Moves focus onto `card` with the remote, steering by the frames (along a row first, then up or down a column).
    private func walk(_ app: XCUIApplication, to card: XCUIElement) {
        for _ in 0..<30 where !card.hasFocus {
            let at = focused(app)
            guard at.exists else { XCUIRemote.shared.press(.down); continue }
            if abs(at.frame.midX - card.frame.midX) > 20 {
                XCUIRemote.shared.press(at.frame.midX < card.frame.midX ? .right : .left)
            } else {
                XCUIRemote.shared.press(at.frame.midY < card.frame.midY ? .down : .up)
            }
            usleep(300_000)
        }
        XCTAssertTrue(card.hasFocus, "focus on \(card.identifier): \(focused(app).identifier)")
    }

    /// All live games: SportTVListCard (`sport.list.card`).
    private func listCard(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'sport.list.card'")).firstMatch
    }

    /// Q2: focus first lands on the first live game (the followed Packers), not on Catch up's first card.
    @MainActor
    func testFocusArrivesOnTheFirstLiveGame() throws {
        let app = try launch()
        let packers = toFirstLive(app)
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.liveNow"].buttons[packers.identifier].exists,
                      "the focused card is in Live now")
        attach(app, "sport-home-first-focus")
    }

    /// Catch up: both recordings, newest first; an unwatched one says "Unwatched", a part-watched one the time left.
    @MainActor
    func testCatchUpShowsTheRecordingsNewestFirst() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        let catchUp = any["sport.home.catchUp"]
        let newer = catchUp.buttons["sport.home.recording.901"]
        let older = catchUp.buttons["sport.home.recording.902"]
        XCTAssertTrue(newer.waitForExistence(timeout: 5), "the Packers v Bears recording in Catch up")
        XCTAssertTrue(older.exists, "the cricket recording in Catch up (its game gone from the answer)")
        XCTAssertLessThan(newer.frame.minY, older.frame.minY, "newest first: 901 above 902")
        XCTAssertTrue(newer.label.contains("Unwatched"), "901 is unwatched: \(newer.label)")
        XCTAssertTrue(newer.label.contains("Packers v Bears"), "901's two sides: \(newer.label)")
        XCTAssertTrue(older.label.contains("min left"), "902 is part watched, its time left: \(older.label)")
        XCTAssertTrue(older.label.contains("Cricket: Australia v England"), "902's own title: \(older.label)")
        XCTAssertEqual(any["sport.home.heading.catchUp"].label, "Catch up, 2", "the heading's count")
        attach(app, "sport-home-catch-up")
    }

    /// Mock 5 B, #432 A2: Live now's "All live games" button (under its cards) opens All live games (its two games); the
    /// heading is no longer a focus target; focus stays inside the card whatever is pressed, and Menu closes it with
    /// focus back on the button.
    @MainActor
    func testTheAllLiveGamesButtonOpensItsListAndMenuReturnsToIt() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        _ = toFirstLive(app)
        let heading = any["sport.home.heading.liveNow"].firstMatch
        XCTAssertTrue(heading.exists, "the Live now heading")
        XCTAssertEqual(heading.label, "Live now, 2", "the heading's count")
        // A2: the heading is no longer a button (one way into each list: cards -> button).
        XCTAssertFalse(app.buttons["sport.home.heading.liveNow"].exists, "the heading is not a focus target")
        let button = any["sport.home.button.liveNow"].firstMatch
        XCTAssertTrue(button.exists, "the All live games button")
        XCTAssertEqual(button.label, "All live games", "A2: no count on the button")
        let onHeading = { self.focused(app).identifier == "sport.home.button.liveNow" || button.hasFocus }
        for _ in 0..<4 where !onHeading() { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(waitUntil(3, onHeading), "Down from the live games reaches the button: \(focused(app).identifier)")
        attach(app, "sport-home-button-focused")
        XCUIRemote.shared.press(.select)

        let card = listCard(app)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "All live games opened")
        let title = any["sport.list.heading"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "the list's heading")
        XCTAssertTrue(title.label.contains("Live now") && title.label.contains("2 games"), "the list's heading: \(title.label)")
        XCTAssertTrue(any.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.home.list.game.'")).firstMatch.exists,
                      "the list's game tiles")
        sleep(1)
        attach(app, "sport-home-live-list")

        // Focus is held by the card: nothing on the page under it (its cards, headings, the tab bar) takes it.
        let bounds = card.frame.insetBy(dx: -24, dy: -24)
        var presses = [XCUIRemote.Button](repeating: .left, count: 4)
        presses += [XCUIRemote.Button](repeating: .right, count: 6)
        presses += [XCUIRemote.Button](repeating: .down, count: 6)
        presses += [XCUIRemote.Button](repeating: .left, count: 4)
        for (step, button) in presses.enumerated() {
            XCUIRemote.shared.press(button)
            usleep(300_000)
            let at = focused(app)
            XCTAssertTrue(at.exists, "step \(step): something holds focus")
            XCTAssertFalse(at.identifier.hasPrefix("sport.front.game.") || at.identifier.hasPrefix("sport.home.button.")
                           || at.identifier.hasPrefix("sport.home.recording."), "step \(step): focus left the card for \(at.identifier)")
            XCTAssertFalse(app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists,
                           "step \(step): focus left the card for the tab bar")
            XCTAssertTrue(bounds.contains(at.frame), "step \(step): \(at.identifier) \(at.frame) outside the card \(card.frame)")
        }
        attach(app, "sport-home-live-list-moved")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Menu closes All live games")
        XCTAssertTrue(waitUntil(5, onHeading), "focus back on the All live games button: \(focused(app).identifier)")
        XCTAssertTrue(any["sport.front"].exists, "still on the Sport home")
        attach(app, "sport-home-live-list-closed")
    }

    /// A card is one target: a hold opens its menu (Record first: it opens the Record pop-up); a press acts by the
    /// game's context, for a game to come with a listing the Record pop-up at once.
    @MainActor
    func testAHoldOnAComingUpCardOpensItsMenuAndAPressRecords() throws {
        var app = try launch(chiefsToCome)
        var chiefs = app.descendants(matching: .any)["sport.home.comingUp"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(chiefs.waitForExistence(timeout: 5), "the Chiefs in Coming up")
        _ = toFirstLive(app)
        walk(app, to: chiefs)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // tvOS 27 draws the short system menu outside the app's accessibility tree: its first row (Record) is judged by
        // what Select does, and by the screenshot.
        Thread.sleep(forTimeInterval: 1)
        attach(app, "sport-home-hold-menu")
        XCTAssertFalse(app.descendants(matching: .any)["record.page"].exists, "a hold opens the menu, not Record itself")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["record.page"].waitForExistence(timeout: 5),
                      "the menu's Record opened the Record pop-up")
        attach(app, "sport-home-hold-record")
        app.terminate()

        // A short press: the Record pop-up directly.
        app = try launch(chiefsToCome)
        chiefs = app.descendants(matching: .any)["sport.home.comingUp"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(chiefs.waitForExistence(timeout: 5), "the Chiefs in Coming up")
        _ = toFirstLive(app)
        walk(app, to: chiefs)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["record.page"].waitForExistence(timeout: 5),
                      "a press on a game to come opened the Record pop-up")
        attach(app, "sport-home-press-record")
    }

    /// Q5 C: the clock is the tab bar's, so it shows on Sport and still on the TV Guide.
    @MainActor
    func testTheClockShowsOnSportAndOnTheGuide() throws {
        let app = try launch()
        let any = app.descendants(matching: .any)
        let clock = any["page.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the clock on the Sport tab")
        XCTAssertGreaterThan(clock.frame.minX, 1600, "top right: \(clock.frame)")
        XCTAssertFalse(clock.label.isEmpty, "the clock tells the time")
        attach(app, "sport-home-clock-sport")
        // Up into the tab bar, then right to the TV Guide.
        let barFocus = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !barFocus.exists { XCUIRemote.shared.press(.up); usleep(300_000) }
        XCTAssertTrue(barFocus.exists, "focus in the tab bar: \(focused(app).identifier)")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(any["page.top.guide"].waitForExistence(timeout: 10), "the TV Guide")
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the clock on the TV Guide tab")
        XCTAssertTrue(waitUntil(5) { clock.value as? String == "shown" }, "shown with the tab bar: \(String(describing: clock.value))")
        XCTAssertGreaterThan(clock.frame.minX, 1600, "still top right: \(clock.frame)")
        attach(app, "sport-home-clock-guide")
    }

    // MARK: Top Shelf links (maroge1990/PigTV#412)

    private static let nba = "espn:basketball/nba:1"

    /// The extra live games `moreLive` adds, in Live now's order after the fixture's two (the followed Packers, then the
    /// NBA game): index 0 is the third live game, 1 the fourth.
    private static func extraLive(_ index: Int) -> String { "espn:basketball/nba:\(100 + index)" }

    /// `count` more live games: copies of the fixture's NBA game, unfollowed, each a minute earlier than the one before,
    /// so Live now (followed first, then the latest start first) lists them after it in `extraLive` order.
    private static func moreLive(_ count: Int) -> (inout [String: Any]) -> Void {
        { json in
            var games = json["games"] as? [[String: Any]] ?? []
            guard let nba = games.first(where: { $0["id"] as? String == SportHomeUITests.nba }),
                  let start = (nba["start"] as? NSNumber)?.doubleValue else { return }
            for index in 0..<count {
                var game = nba
                game["id"] = SportHomeUITests.extraLive(index)
                game["start"] = start - Double(index + 1) * 60_000
                game["followed"] = false
                games.append(game)
            }
            json["games"] = games
        }
    }

    /// The Top Shelf link the app was launched with (`launch(link:)`), delivered now as the carousel's game button does
    /// (`UITestGameLink`, a Darwin notification the app's DEBUG build observes).
    private func sendGameLink() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("au.markrogers.PigTV.uiTest.gameLink" as CFString), nil, nil, true)
    }

    /// Down from a card of `column` to its button under the cards (focus can report on the button or its label).
    private func toLaneButton(_ app: XCUIApplication, _ column: String) {
        let button = app.descendants(matching: .any)["sport.home.button.\(column)"].firstMatch
        let onButton = { self.focused(app).identifier == "sport.home.button.\(column)" || button.hasFocus }
        for _ in 0..<6 where !onButton() { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(waitUntil(3, onButton), "focus on the \(column) button: \(focused(app).identifier)")
    }

    /// The All live games list is showing, focused on `game`'s tile, which is inside the card (scrolled into view).
    private func assertLiveListFocused(on game: String, _ app: XCUIApplication, _ why: String) {
        let card = listCard(app)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "\(why): All live games opened")
        let heading = app.descendants(matching: .any)["sport.list.heading"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "\(why): the list's heading")
        XCTAssertTrue(heading.label.contains("Live now"), "\(why): the Live now list: \(heading.label)")
        let tile = app.buttons["sport.home.list.game.\(game)"]
        XCTAssertTrue(waitUntil(8) { tile.hasFocus }, "\(why): focus on \(game): \(focused(app).identifier)")
        XCTAssertTrue(card.frame.insetBy(dx: -24, dy: -24).contains(tile.frame),
                      "\(why): the tile \(tile.frame) is on screen inside the card \(card.frame)")
    }

    /// #412 (1): a link to Live now's second card, sent while the TV Guide is up: Sport comes back with focus on that
    /// card. The link outranks the first arrival's move to the first live game (SportHomeRules.arrivalFocus).
    @MainActor
    func testATopShelfLinkToTheSecondLiveCardFromAnotherTabFocusesIt() throws {
        let app = try launch(link: Self.nba)
        let any = app.descendants(matching: .any)
        let card = any["sport.home.liveNow"].buttons["sport.front.game.\(Self.nba)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the NBA game is a Live now card")
        let packers = toFirstLive(app)
        XCTAssertLessThan(packers.frame.minY, card.frame.minY, "the NBA game is the second live card")
        let barFocus = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !barFocus.exists { XCUIRemote.shared.press(.up); usleep(300_000) }
        XCTAssertTrue(barFocus.exists, "focus in the tab bar: \(focused(app).identifier)")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(any["page.top.guide"].waitForExistence(timeout: 10), "the TV Guide")

        sendGameLink()
        XCTAssertTrue(waitUntil(10) { card.hasFocus }, "back on Sport, focus on the linked card: \(focused(app).identifier)")
        XCTAssertFalse(packers.hasFocus, "not moved on to the first live game")
        XCTAssertFalse(listCard(app).exists, "no list opened for a card the home shows")
        attach(app, "sport-home-link-card")
    }

    /// #412 (2): a link to the fourth live game (past Live now's three cards): All live games opens, focused on it.
    @MainActor
    func testATopShelfLinkToTheFourthLiveGameOpensAllLiveGamesOnIt() throws {
        let fourth = Self.extraLive(1)
        let app = try launch(link: fourth, Self.moreLive(2))
        _ = toFirstLive(app)
        let liveNow = app.descendants(matching: .any)["sport.home.liveNow"]
        XCTAssertTrue(liveNow.buttons["sport.front.game.\(Self.extraLive(0))"].exists, "the third live game is a card")
        XCTAssertFalse(app.buttons["sport.front.game.\(fourth)"].exists, "the fourth live game has no card on the home")

        sendGameLink()
        assertLiveListFocused(on: fourth, app, "a link to the fourth live game")
        attach(app, "sport-home-link-list")
    }

    /// #412 (3): a link to a Live now game while Coming up's list (Upcoming) is open: that list is replaced by All live
    /// games, focused on the game.
    @MainActor
    func testATopShelfLinkWhileComingUpIsOpenReplacesItWithAllLiveGames() throws {
        let fourth = Self.extraLive(1)
        let app = try launch(link: fourth, Self.moreLive(2))
        let any = app.descendants(matching: .any)
        _ = toFirstLive(app)
        let chiefs = any["sport.home.comingUp"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(chiefs.waitForExistence(timeout: 5), "the Chiefs in Coming up")
        walk(app, to: chiefs)
        toLaneButton(app, "comingUp")
        XCUIRemote.shared.press(.select)
        let upcoming = any["sport.upcoming"].firstMatch
        XCTAssertTrue(upcoming.waitForExistence(timeout: 5), "Coming up's list is open")

        sendGameLink()
        XCTAssertTrue(upcoming.waitForNonExistence(timeout: 5), "the Coming up list was replaced")
        assertLiveListFocused(on: fourth, app, "a link while Coming up is open")
        attach(app, "sport-home-link-replaces-list")
    }

    /// #412 (4): a link to a Live now game off screen in All live games while that list is already open: focus moves
    /// to it, scrolled into view.
    @MainActor
    func testATopShelfLinkToAnOffScreenGameWhileAllLiveGamesIsOpenFocusesIt() throws {
        let last = Self.extraLive(29)
        let app = try launch(link: last, Self.moreLive(30))
        _ = toFirstLive(app)
        toLaneButton(app, "liveNow")
        XCUIRemote.shared.press(.select)
        let card = listCard(app)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "All live games opened")
        sleep(1)
        let tile = app.buttons["sport.home.list.game.\(last)"]
        XCTAssertFalse(tile.exists && card.frame.contains(tile.frame), "the last live game starts off screen: \(tile.frame)")

        sendGameLink()
        assertLiveListFocused(on: last, app, "a link while All live games is open")
        attach(app, "sport-home-link-open-list")
    }

    // MARK: No empty columns (#489)

    private static func sendNextFront() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("au.markrogers.PigTV.uiTest.frontNext" as CFString), nil, nil, true)
    }

    /// Nothing live: every game on now leaves the answer.
    private static func nothingLive(_ json: inout [String: Any]) {
        json["games"] = (json["games"] as? [[String: Any]] ?? []).filter { ["scheduled", "finished"].contains($0["status"] as? String ?? "") }
    }

    /// The Chiefs game goes live: the Packers' live card with the Chiefs game's id and sides.
    private static func chiefsLive(_ json: inout [String: Any]) {
        var games = json["games"] as? [[String: Any]] ?? []
        guard var live = games.first(where: { $0["id"] as? String == packers }),
              let index = games.firstIndex(where: { $0["id"] as? String == chiefs }) else { return }
        live["id"] = chiefs
        live["competitors"] = games[index]["competitors"]
        live["title"] = games[index]["title"]
        games[index] = live
        json["games"] = games
    }

    /// Mark's third case: recordings and nothing live: Catch up one column, Coming up two, no Live now. Fails before
    /// #489: Live now kept an empty column ("Nothing live right now").
    @MainActor
    func testNothingLiveWithRecordingsLeavesNoEmptyColumn() throws {
        let app = try launch(waitFor: "comingUp", Self.nothingLive)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.home.catchUp"].waitForExistence(timeout: 5), "Catch up")
        XCTAssertFalse(any["sport.home.liveNow"].exists, "no Live now column")
        let catchUp = any["sport.home.button.catchUp"].firstMatch.frame.width
        let comingUp = any["sport.home.button.comingUp"].firstMatch.frame.width
        XCTAssertGreaterThan(comingUp, 1.9 * catchUp, "Coming up is two columns wide: \(comingUp) beside \(catchUp)")
        attach(app, "sport-home-nothing-live")
    }

    /// A focused game that goes live keeps focus in Live now.
    @MainActor
    func testFocusFollowsAGameThatGoesLive() throws {
        let app = try launch(next: Self.chiefsLive)
        let any = app.descendants(matching: .any)
        _ = toFirstLive(app)
        let toCome = any["sport.home.comingUp"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(toCome.waitForExistence(timeout: 5), "the Chiefs in Coming up")
        walk(app, to: toCome)
        Self.sendNextFront()
        let live = any["sport.home.liveNow"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(live.waitForExistence(timeout: 5), "the Chiefs in Live now")
        XCTAssertTrue(waitUntil(5) { live.hasFocus }, "focus went with the game: \(focused(app).identifier)")
    }

    /// The last live games end under a viewer on a Coming up card: the columns hold, then the empty one goes and focus is
    /// still on the same card.
    @MainActor
    func testTheColumnsMoveOnlyOnceThePageIsQuietAndFocusStays() throws {
        let app = try launch(next: Self.nothingLive)
        let any = app.descendants(matching: .any)
        _ = toFirstLive(app)
        let card = any["sport.home.comingUp"].buttons["sport.front.game.\(Self.chiefs)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "the Chiefs in Coming up")
        walk(app, to: card)
        let before = card.frame.minX
        Self.sendNextFront()
        XCTAssertTrue(any["sport.home.liveNow.empty"].firstMatch.waitForExistence(timeout: 5), "Live now holds its place, emptied")
        XCTAssertEqual(card.frame.minX, before, accuracy: 2, "nothing moved under the viewer")
        XCTAssertTrue(any["sport.home.liveNow"].waitForNonExistence(timeout: 20), "then the empty column goes")
        XCTAssertTrue(waitUntil(5) { card.hasFocus }, "focus is on the same card: \(focused(app).identifier)")
        attach(app, "sport-home-last-live-ended")
    }
}
#endif
