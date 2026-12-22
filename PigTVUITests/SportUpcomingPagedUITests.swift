import XCTest

// #437 (1.20.0, server C-AC `sportUpcoming`): Upcoming to the end of each followed season, offline. On the server's own
// front answer (sport-front-0381.json: the Green Bay Packers and Oscar Piastri followed) with Upcoming's pages given in
// PIGTV_UI_TEST_UPCOMING_JSON: Following's first page holds the near window (the Chiefs an hour away, the F1 race) and a
// Packers game two weeks ahead; its second page (loaded as the list's end comes into view) a Packers game four weeks
// ahead and Monaco, a later race weekend (a `calendar` card). The Packers' own pages (`team=Green Bay Packers`) add a game
// nine weeks ahead whose time is to be decided. Screenshots (sport-upcoming-paged-*) go to the attachments (T3).
enum UpcomingPagesFixture {
    static let chiefs = "espn:football/nfl:406"
    static let f1 = "espn:racing/f1:1"
    static let twoWeeks = "espn:football/nfl:9101"
    static let fourWeeks = "espn:football/nfl:9102"
    static let nineWeeks = "espn:football/nfl:9103"
    static let monaco = "cal:F1:700"

    private static let hour = 3_600_000.0
    private static let day = 24 * hour

    /// The front answer with the Chiefs (followed) an hour away on ESPN HD and the F1 race in two hours on Fox Sports.
    /// #437 (Codex R1, high): `nothingComingUp`, neither: the near window holds nothing to come (only the live games), so
    /// Following's first page is the season's schedule alone.
    static func front(now: Double, nothingComingUp: Bool = false) throws -> [String: Any] {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        var games = json["games"] as? [[String: Any]] ?? []
        for index in games.indices {
            switch games[index]["id"] as? String {
            case chiefs:
                games[index]["followed"] = true
                games[index]["start"] = now + hour
                games[index]["channels"] = [["sourceId": 1, "id": "espn-hd", "name": "ESPN HD", "start": now + hour, "end": now + 4 * hour]]
            case f1:
                games[index]["start"] = now + 2 * hour
                games[index]["end"] = now + 3 * hour
                games[index]["channels"] = [["sourceId": 3, "id": "fox-sports", "name": "Fox Sports", "quality": "FHD",
                                             "start": now + 2 * hour, "end": now + 3 * hour]]
            default:
                break
            }
        }
        if nothingComingUp { games.removeAll { [chiefs, f1].contains($0["id"] as? String ?? "") } }
        json["games"] = games
        return json
    }

    private static func packers(_ id: String, start: Double, against: String, timeValid: Bool = true) -> [String: Any] {
        ["source": "schedule", "listed": false, "timeValid": timeValid, "id": id, "league": "NFL", "start": start,
         "end": NSNull(), "status": "scheduled", "freshness": "unavailable", "title": "Packers v \(against)",
         "competitors": [["name": "Packers", "abbreviation": "GB", "logo": "/api/logo/espn-gb", "homeAway": "home"],
                         ["name": against, "logo": NSNull(), "homeAway": "away"]],
         "venue": NSNull(), "followed": true, "followedSides": [0], "competitionLogo": NSNull(), "channels": [Any]()]
    }

    /// PIGTV_UI_TEST_UPCOMING_JSON's pages (base64), the near window's cards taken from `front`.
    static func pages(front: [String: Any], now: Double) throws -> String {
        let games = front["games"] as? [[String: Any]] ?? []
        let near = games.filter { [chiefs, f1].contains($0["id"] as? String ?? "") }.map { game -> [String: Any] in
            var item = game
            item["source"] = "scoreboard"
            item["listed"] = true
            return item
        }
        let monacoCard: [String: Any] = [
            "source": "calendar", "listed": false, "id": monaco, "league": "F1", "title": "Monaco Grand Prix",
            "start": now + 35 * day, "end": now + 37 * day, "status": "scheduled", "competitors": [Any](),
            "venue": NSNull(), "followed": true, "competitionLogo": NSNull(), "channels": [Any](),
        ]
        let two = packers(twoWeeks, start: now + 14 * day, against: "Lions")
        let four = packers(fourWeeks, start: now + 28 * day, against: "Bears")
        let nine = packers(nineWeeks, start: now + 63 * day, against: "Vikings", timeValid: false)
        let all: [String: Any] = [
            "following": [
                ["now": now, "timezone": front["timezone"] ?? NSNull(), "spoilerFree": false, "horizon": now + 72 * hour,
                 "complete": true, "items": near + [two], "nextCursor": "1"],
                ["now": now, "complete": false, "items": [four, monacoCard], "nextCursor": NSNull()],
            ],
            "following|team:Green Bay Packers": [
                ["now": now, "complete": true, "items": [two, four, nine], "nextCursor": NSNull()],
            ],
        ]
        return try JSONSerialization.data(withJSONObject: all).base64EncodedString()
    }
}

#if os(tvOS)
final class SportUpcomingPagedUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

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
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func launch(team: String? = nil, nothingComingUp: Bool = false) throws -> XCUIApplication {
        let now = Date().timeIntervalSince1970 * 1000
        let front = try UpcomingPagesFixture.front(now: now, nothingComingUp: nothingComingUp)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: front).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_JSON"] = try UpcomingPagesFixture.pages(front: front, now: now)
        if let team { app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_TEAM"] = team }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sport.home.comingUp"].waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// Steers focus onto `target` by the frames (as SportUpcomingUITests).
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

    /// Opens Upcoming from Coming up's "All coming up" button (as SportUpcomingUITests).
    private func openUpcoming(_ app: XCUIApplication) {
        let any = app.descendants(matching: .any)
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the All coming up button")
        let first = any["sport.home.comingUp"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).element(boundBy: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 5), "Coming up's first card")
        walk(app, to: first) { first.hasFocus }
        let onButton = { self.focused(app).identifier == "sport.home.button.comingUp" || button.hasFocus }
        for _ in 0..<5 where !onButton() { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(waitUntil(3, onButton), "Down from Coming up's cards reaches its button: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.upcoming"].firstMatch.waitForExistence(timeout: 5), "Upcoming opened")
    }

    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)["sport.upcoming.row.\(id)"].firstMatch
    }

    /// Following lists the near window, then the season: a followed team's game weeks ahead, and (from the second page,
    /// loaded at the list's end) a later race weekend of the followed driver's series.
    @MainActor
    func testFollowingReachesLaterRaceWeekendsAndGamesWeeksAhead() throws {
        let app = try launch()
        openUpcoming(app)
        XCTAssertTrue(row(app, UpcomingPagesFixture.chiefs).waitForExistence(timeout: 5), "the near window's game")
        XCTAssertTrue(row(app, UpcomingPagesFixture.twoWeeks).waitForExistence(timeout: 5), "a game two weeks ahead")
        let monaco = row(app, UpcomingPagesFixture.monaco)
        for _ in 0..<8 where !monaco.exists { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(monaco.waitForExistence(timeout: 10), "the next page's race weekend")
        XCTAssertTrue(monaco.label.contains("Monaco Grand Prix"), monaco.label)
        XCTAssertTrue(row(app, UpcomingPagesFixture.fourWeeks).exists, "the next page's game four weeks ahead")
        sleep(1)
        attach(app, "sport-upcoming-paged-f1")
    }

    /// The team filter asks the server for the team's own pages: every remaining game, nine weeks ahead included (only
    /// the team's pages hold it), and nothing of another team's.
    @MainActor
    func testTheTeamFilterShowsEveryRemainingGameOfTheTeam() throws {
        let app = try launch(team: "Packers")
        openUpcoming(app)
        let nine = row(app, UpcomingPagesFixture.nineWeeks)
        for _ in 0..<8 where !nine.exists { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(nine.waitForExistence(timeout: 10), "the team's game nine weeks ahead")
        XCTAssertTrue(row(app, UpcomingPagesFixture.twoWeeks).exists, "and two weeks ahead")
        XCTAssertFalse(row(app, UpcomingPagesFixture.chiefs).exists, "no other team's game")
        // The pill's words: the text inside it (in the heading, not a row), or, since #451 (1.21.0) made the TV pill a
        // plain button, the button's own label.
        let heading = app.descendants(matching: .any)["sport.upcoming.heading"]
        let chosen = heading.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Packers'"))
        let pill = app.descendants(matching: .any)["sport.upcoming.filter.team"]
        XCTAssertTrue(pill.exists && (chosen.count > 0 || pill.label.contains("Packers")),
                      "the team filter shows the team: \(heading.staticTexts.allElementsBoundByIndex.map(\.label)), \(pill.label)")
        sleep(1)
        attach(app, "sport-upcoming-paged-team")
    }

    /// #437 (Codex R1, high): nothing coming up in the near window (between race weekends) but games later in the season:
    /// Coming up stays, with its empty words and its button, and the button opens Upcoming on the season's games.
    @MainActor
    func testAnEmptyNearWindowStillOpensUpcoming() throws {
        let app = try launch(nothingComingUp: true)
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.home.comingUp.empty"].firstMatch.waitForExistence(timeout: 5), "the lane's empty words")
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "the All coming up button")
        walk(app, to: button) { button.hasFocus || self.focused(app).identifier == "sport.home.button.comingUp" }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["sport.upcoming"].firstMatch.waitForExistence(timeout: 5), "Upcoming opened")
        XCTAssertTrue(row(app, UpcomingPagesFixture.twoWeeks).waitForExistence(timeout: 5), "a game two weeks ahead")
        sleep(1)
        attach(app, "sport-upcoming-paged-empty-window")
    }

    /// PigTV#540: a season game's press opens Record over the list (Record when it's listed), Menu goes back to its row, and a
    /// later race weekend's press says why it can't be recorded yet. Before, both presses did nothing.
    @MainActor
    func testAPressOnALaterGameOpensRecordAndOnARaceWeekendSaysWhyNot() throws {
        let app = try launch()
        openUpcoming(app)
        let any = app.descendants(matching: .any)
        let game = row(app, UpcomingPagesFixture.twoWeeks), monaco = row(app, UpcomingPagesFixture.monaco)
        for _ in 0..<8 where !game.hasFocus { XCUIRemote.shared.press(.down); usleep(400_000) }
        XCTAssertTrue(game.hasFocus, "on the game two weeks ahead: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(any["record.page"].waitForExistence(timeout: 5), "the press opened Record")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'when it'")).firstMatch.exists, "Record when it's listed")
        sleep(1)
        attach(app, "540-sport-upcoming-later-record")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(any["record.page"].waitForNonExistence(timeout: 5), "Menu closes Record")
        XCTAssertTrue(waitUntil(5) { game.hasFocus }, "back on the game: \(focused(app).identifier)")
        for _ in 0..<8 where !monaco.hasFocus { XCUIRemote.shared.press(.down); usleep(600_000) }
        XCTAssertTrue(monaco.hasFocus, "on the race weekend: \(focused(app).identifier)")
        XCUIRemote.shared.press(.select)
        let words = app.staticTexts["You can record this event closer to the day, once it's on the Sport page."]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "it says why not")
        sleep(1)
        attach(app, "540-sport-upcoming-not-yet")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(words.waitForNonExistence(timeout: 5), "OK closes it")
        XCTAssertTrue(waitUntil(5) { monaco.hasFocus }, "back on the race weekend: \(focused(app).identifier)")
    }
}
#endif

#if os(iOS)
final class IPadSportUpcomingPagedUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let image = app.screenshot()
        let shot = XCTAttachment(screenshot: image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func open(team: String? = nil, nothingComingUp: Bool = false) throws -> XCUIApplication {
        let now = Date().timeIntervalSince1970 * 1000
        let front = try UpcomingPagesFixture.front(now: now, nothingComingUp: nothingComingUp)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: front).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_JSON"] = try UpcomingPagesFixture.pages(front: front, now: now)
        if let team { app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_TEAM"] = team }
        app.launch()
        let any = app.descendants(matching: .any)
        let button = any["sport.home.button.comingUp"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "the All coming up button")
        button.tap()
        XCTAssertTrue(any["sport.upcoming.range"].firstMatch.waitForExistence(timeout: 5), "Upcoming opened")
        return app
    }

    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)["sport.upcoming.row.\(id)"].firstMatch
    }

    /// Scrolls the list until `element` is there (the next page loads at the list's end).
    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        let list = app.descendants(matching: .any)["sport.upcoming.scroll"].firstMatch
        for _ in 0..<6 where !element.exists {
            if list.exists { list.swipeUp() }
            _ = element.waitForExistence(timeout: 1)
        }
    }

    @MainActor
    func testFollowingReachesLaterRaceWeekendsAndGamesWeeksAhead() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try open()
        XCTAssertTrue(row(app, UpcomingPagesFixture.twoWeeks).waitForExistence(timeout: 5), "a game two weeks ahead")
        let monaco = row(app, UpcomingPagesFixture.monaco)
        scroll(app, to: monaco)
        XCTAssertTrue(monaco.waitForExistence(timeout: 10), "the next page's race weekend")
        sleep(1)
        attach(app, "sport-upcoming-paged-ipad-f1")
    }

    @MainActor
    func testTheTeamFilterShowsEveryRemainingGameOfTheTeam() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try open(team: "Packers")
        let nine = row(app, UpcomingPagesFixture.nineWeeks)
        scroll(app, to: nine)
        XCTAssertTrue(nine.waitForExistence(timeout: 10), "the team's game nine weeks ahead")
        XCTAssertFalse(row(app, UpcomingPagesFixture.chiefs).exists, "no other team's game")
        sleep(1)
        attach(app, "sport-upcoming-paged-ipad-team")
    }

    /// #437 (Codex R1, high): nothing coming up in the near window but games later in the season: the empty Coming up lane
    /// keeps its words and its button, which opens Upcoming on the season's games.
    @MainActor
    func testAnEmptyNearWindowStillOpensUpcoming() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try open(nothingComingUp: true)
        XCTAssertTrue(row(app, UpcomingPagesFixture.twoWeeks).waitForExistence(timeout: 5), "a game two weeks ahead")
        sleep(1)
        attach(app, "sport-upcoming-paged-ipad-empty-window")
    }

    /// PigTV#540: as on the Apple TV: a season game's tap opens Record, a later race weekend's says why not.
    @MainActor
    func testATapOnALaterGameOpensRecordAndOnARaceWeekendSaysWhyNot() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = try open()
        let monaco = row(app, UpcomingPagesFixture.monaco)
        scroll(app, to: monaco)
        XCTAssertTrue(monaco.waitForExistence(timeout: 10), "the race weekend")
        monaco.tap()
        let words = app.staticTexts["You can record this event closer to the day, once it's on the Sport page."]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "it says why not")
        attach(app, "540-sport-upcoming-ipad-not-yet")
        app.alerts.buttons["OK"].firstMatch.tap()
        XCTAssertTrue(words.waitForNonExistence(timeout: 5), "OK closes it")
        row(app, UpcomingPagesFixture.twoWeeks).tap()
        XCTAssertTrue(app.descendants(matching: .any)["record.page"].waitForExistence(timeout: 5), "the tap opened Record")
        sleep(1)
        attach(app, "540-sport-upcoming-ipad-later-record")
    }
}
#endif
