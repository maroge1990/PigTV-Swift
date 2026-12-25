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

    private var trialBar = false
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
        if trialBar { app.launchEnvironment["PIGTV_TRIAL671"] = "bar" }
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_RECORDINGS_JSON"] = try Self.recordings()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.\(column)"].waitForExistence(timeout: 15), "the Sport home")
        return app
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

    /// Trial only: Recordings asked for in code while the focus is on the bar.
    @MainActor
    func testTrialFromTheBar() throws {
        trialBar = true
        let app = try launch()
        for _ in 0..<8 where !app.tabBars.buttons["Sport"].hasFocus { XCUIRemote.shared.press(.up); usleep(300_000) }
        let corner = app.descendants(matching: .any)["page.cornerMark"].firstMatch
        func say(_ at: String) {
            let bar = app.tabBars.buttons.allElementsBoundByIndex.map { "\($0.label)\($0.hasFocus ? "[focus]" : "")" }
            print("T671 bar \(at): \(bar.joined(separator: " ")) | corner \(corner.label)")
        }
        say("before")
        for second in 0..<10 { sleep(2); say("\(second * 2 + 2)s") }
    }

    /// PigTV#671 (Mark, 25 Dec 2026): All recordings opens Recordings and the bar says so. Fails before: the focus landed on
    /// the bar's Sport, which stayed marked (and here took the page back to Sport).
    @MainActor
    func testAllRecordingsOpensRecordingsWithItsTabChosen() throws {
        let app = try launch()
        _ = toFirstLive(app)
        walk(app, to: app.buttons["sport.home.button.catchUp"])
        XCUIRemote.shared.press(.select)
        let recordings = app.tabBars.buttons["Recordings"], corner = app.descendants(matching: .any)["page.cornerMark"].firstMatch
        XCTAssertTrue(waitUntil(5) { recordings.hasFocus }, "the focus is not on Recordings: \(focused(app).label)")
        // The bar took the page back about half a second after the press.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(recordings.hasFocus, "the focus left Recordings: \(focused(app).label)")
        XCTAssertEqual(corner.label, "Recordings", "the page went back")
        // The bar goes on from there.
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(waitUntil(5) { app.tabBars.buttons["TV Guide"].hasFocus }, "left of Recordings: \(focused(app).label)")
        attach(app, "sport-home-all-recordings")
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
