import XCTest

#if os(tvOS)
/// What the Apple TV journeys share: the remote, the focus, screenshots and the Sport home's fixture. A journey walks one
/// area from a single launch and keeps only what needs a simulator (focus, holds, Menu, pop-ups over pages); what a page
/// says and where it draws it is held by the unit tests (`*JourneyRulesTests`). A protocol, not a base class: the tools that
/// pick suites (Tools/test-impact.py) know one by its `: XCTestCase`.
protocol TVJourney: XCTestCase {}

/// The Sport home fixture's games.
enum JourneyGame {
    static let packers = "espn:football/nfl:401"
    static let chiefs = "espn:football/nfl:406"
    static let nba = "espn:basketball/nba:1"
    static let f1 = "espn:racing/f1:1"
    static let qualifying = "espn:racing/f1:9"
    static func extraLive(_ index: Int) -> String { "espn:basketball/nba:\(100 + index)" }
}

extension TVJourney {
    // MARK: Focus

    func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    func focusedID(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.identifier : "<none>"
    }

    func focusedLabel(_ app: XCUIApplication) -> String {
        let element = focused(app)
        return element.exists ? element.label : "<none>"
    }

    func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func onTabBar(_ app: XCUIApplication) -> Bool {
        app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists
    }

    // MARK: The remote

    func press(_ button: XCUIRemote.Button, _ times: Int = 1) {
        for _ in 0..<times { XCUIRemote.shared.press(button) }
    }

    /// What has the focus now, in one query; nil when nothing does.
    func focus(_ app: XCUIApplication) -> (id: String, label: String, frame: CGRect)? {
        guard let now = try? focused(app).snapshot() else { return nil }
        return (now.identifier, now.label, now.frame)
    }

    /// One press, then on as soon as the focus has moved (a press that moves nothing takes the whole `timeout`).
    func step(_ app: XCUIApplication, _ button: XCUIRemote.Button, timeout: TimeInterval = 1) {
        let before = focus(app)
        XCUIRemote.shared.press(button)
        _ = waitUntil(timeout) {
            let now = focus(app)
            return now?.id != before?.id || now?.label != before?.label
        }
    }

    /// Presses `button` until `condition` holds, at most `times`.
    @discardableResult
    func press(_ app: XCUIApplication, _ button: XCUIRemote.Button, upTo times: Int, until condition: () -> Bool) -> Bool {
        for _ in 0..<times {
            if condition() { return true }
            step(app, button)
        }
        return waitUntil(1, condition)
    }

    /// Moves the focus to `target` by where the two are drawn. `onPage` says which identifiers belong to the page: from
    /// anywhere else (the tab bar, nothing focused yet) the way in is Down.
    func walk(_ app: XCUIApplication, to target: XCUIElement, onPage: (String) -> Bool = { _ in true },
              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(target.waitForExistence(timeout: 10), "no \(target)", file: file, line: line)
        var last = "", stuck = false
        for _ in 0..<40 where !target.hasFocus {
            guard let at = focus(app), onPage(at.id) else {
                step(app, .down)
                continue
            }
            // A vertical press that went nowhere: go sideways once, then try again.
            stuck = !stuck && at.id == last
            last = at.id
            let a = at.frame, b = target.frame
            let apart = a.maxY <= b.minY + 8 || a.minY >= b.maxY - 8
            if apart && !stuck {
                step(app, a.midY < b.midY ? .down : .up)
            } else {
                step(app, a.midX < b.midX ? .right : .left)
            }
        }
        XCTAssertTrue(waitUntil(1) { target.hasFocus }, "focus never reached \(target): \(focusedID(app))", file: file, line: line)
    }

    /// The Undo toast takes the focus.
    func undoWithFocus(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let undo = app.buttons["undo.toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo toast", file: file, line: line)
        XCTAssertTrue(waitUntil(5) { undo.hasFocus }, "Undo has no focus: \(focusedID(app))", file: file, line: line)
        return undo
    }

    // MARK: Pictures

    func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: The Sport home

    func launchSportHome(link: String? = nil, _ change: (inout [[String: Any]], Double) -> Void = { _, _ in }) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-front-0381.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        var games = try XCTUnwrap(json["games"] as? [[String: Any]])
        change(&games, Date().timeIntervalSince1970 * 1000)
        json["games"] = games
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: json).base64EncodedString()
        if let link { app.launchEnvironment["PIGTV_UI_TEST_GAME_LINK"] = link }
        app.launch()
        XCTAssertTrue(element(app, "sport.home.liveNow").waitForExistence(timeout: 15), "the Sport home")
        return app
    }

    /// The Chiefs start in an hour, on two channels: a press on their card records.
    static func chiefsToCome(_ games: inout [[String: Any]], _ now: Double) {
        let hour = 3_600_000.0
        for index in games.indices where games[index]["id"] as? String == JourneyGame.chiefs {
            games[index]["followed"] = true
            games[index]["start"] = now + hour
            games[index]["channels"] = [
                ["sourceId": 1, "id": "espn-hd", "name": "ESPN HD", "start": now + hour, "end": now + 4 * hour],
                ["sourceId": 2, "id": "fox-footy", "name": "Fox Footy", "start": now + hour, "end": now + 4 * hour],
            ]
        }
    }

    /// The first press down from the tab bar lands on the first live game.
    @discardableResult
    func toFirstLive(_ app: XCUIApplication) -> XCUIElement {
        let packers = app.buttons["sport.front.game.\(JourneyGame.packers)"]
        if !waitUntil(3, { packers.hasFocus }) { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(waitUntil(5) { packers.hasFocus }, "the focus arrives on the first live game: \(focusedID(app))")
        return packers
    }

    /// Down from a lane's cards to its button.
    func toLaneButton(_ app: XCUIApplication, _ lane: String) {
        let id = "sport.home.button.\(lane)"
        XCTAssertTrue(press(app, .down, upTo: 6) { focusedID(app) == id }, "Down never reached \(id): \(focusedID(app))")
    }

    /// Opens Upcoming from the home: Coming up's first card, down to its button, Select.
    func openUpcoming(_ app: XCUIApplication) {
        toFirstLive(app)
        let first = element(app, "sport.home.comingUp").buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sport.front.game.'")).element(boundBy: 0)
        walk(app, to: first)
        toLaneButton(app, "comingUp")
        press(.select)
        XCTAssertTrue(element(app, "sport.upcoming").waitForExistence(timeout: 5), "Upcoming did not open")
    }
}
#endif
