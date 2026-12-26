import XCTest

// PigTV#544: Coming up, All events, a competition chosen: its whole season, on the Apple TV, the iPad and the iPhone, offline.
// On the server's front answer (sport-front-0381.json: the NBA is followed and has nothing to come in it), All events' own
// pages hold only the near window, and the NBA's (`league=NBA`) two pages, the last game four months ahead. The NBA's first
// page takes `wait` seconds and fails the first time: the spinner, Try again, the spinner again, then the season.
final class SportSeasonUITests: XCTestCase {
    private static let next = "espn:basketball/nba:9201"
    private static let last = "espn:basketball/nba:9202"
    /// Long enough for a slow Mac to see the spinner.
    private static let wait = 6.0

    override func setUp() { continueAfterFailure = false }

    private func game(_ id: String, start: Double, against: String) -> [String: Any] {
        ["source": "schedule", "listed": false, "timeValid": true, "id": id, "league": "NBA", "start": start,
         "end": NSNull(), "status": "scheduled", "freshness": "unavailable", "title": "Lakers v \(against)",
         "competitors": [["name": "Lakers", "logo": NSNull(), "homeAway": "home"], ["name": against, "logo": NSNull(), "homeAway": "away"]],
         "venue": NSNull(), "followed": false, "competitionLogo": NSNull(), "channels": [Any]()]
    }

    private func launch() throws -> XCUIApplication {
        let now = Date().timeIntervalSince1970 * 1000, day = 86_400_000.0
        let front = try UpcomingPagesFixture.front(now: now)
        let near = (front["games"] as? [[String: Any]] ?? [])
            .filter { [UpcomingPagesFixture.chiefs, UpcomingPagesFixture.f1].contains($0["id"] as? String ?? "") }
            .map { game -> [String: Any] in
                var item = game
                item["source"] = "scoreboard"
                item["listed"] = true
                return item
            }
        func page(_ items: [[String: Any]], next: String? = nil) -> [String: Any] {
            ["now": now, "complete": true, "items": items, "nextCursor": next.map { $0 as Any } ?? NSNull()]
        }
        let pages: [String: Any] = [
            "following": [page(near)],
            "all": [page(near)],
            "all|league:NBA": [page([game(Self.next, start: now + 20 * day, against: "Celtics")], next: "1"),
                               page([game(Self.last, start: now + 120 * day, against: "Knicks")])],
        ]
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: front).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_JSON"] = try JSONSerialization.data(withJSONObject: pages).base64EncodedString()
        app.launchEnvironment["PIGTV_UI_TEST_UPCOMING_LEAGUE_WAIT"] = "\(Self.wait)"
        app.launch()
        XCTAssertTrue(find(app, "sport.home.button.comingUp").waitForExistence(timeout: 20), "the All coming up button")
        return app
    }

    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func attachPicture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Fails before: the league menu listed only the competitions with rows, so the NBA could not be chosen at all, and one
    /// that could be listed only the next days.
    @MainActor
    func testAChosenCompetitionWaitsOffersTryAgainAndListsItsWholeSeason() throws {
        let app = try launch()
        openAllEvents(app)
        XCTAssertTrue(find(app, "sport.upcoming.row.\(UpcomingPagesFixture.chiefs)").waitForExistence(timeout: 5), "All events' near window")
        chooseNBA(app)

        let spinner = find(app, "sport.upcoming.loading"), retry = find(app, "sport.upcoming.retry")
        XCTAssertTrue(spinner.waitForExistence(timeout: 5), "the spinner while the season is on its way")
        XCTAssertFalse(find(app, "sport.upcoming.empty").exists, "never Nothing coming up meanwhile")
        XCTAssertTrue(retry.waitForExistence(timeout: Self.wait + 10), "a failure offers Try again")
        XCTAssertFalse(find(app, "sport.upcoming.empty").exists, "nor after a failure")
        attachPicture(app, "544-try-again")
        #if os(iOS) // the Apple TV's widths are fixed (`SportListFilterTests`), and a focused filter is drawn larger there
        let filters = ["sport", "league", "team"].map { find(app, "sport.upcoming.filter.\($0)") }
        let short = filters.map(\.frame.width)
        #endif
        press(app, retry)
        XCTAssertTrue(spinner.waitForExistence(timeout: 5), "the spinner again")

        XCTAssertTrue(find(app, "sport.upcoming.row.\(Self.next)").waitForExistence(timeout: Self.wait + 10), "the season's next game")
        toListEnd(app)
        let last = find(app, "sport.upcoming.row.\(Self.last)")
        XCTAssertTrue(last.waitForExistence(timeout: 10), "its last game, four months ahead")
        XCTAssertFalse(find(app, "sport.upcoming.row.\(UpcomingPagesFixture.chiefs)").exists, "the NBA's games alone")
        #if os(iOS)
        // PigTV#672, the upright iPad: beside a short range the filters were cut to a letter; under the title they are whole.
        for (filter, before) in zip(filters, short) {
            XCTAssertEqual(filter.frame.width, before, accuracy: 2, "\(filter.identifier) keeps its width")
        }
        #endif
        attachPicture(app, "544-season")
    }

    #if os(tvOS)
    private func openAllEvents(_ app: XCUIApplication) {
        openUpcoming(app)
        walk(app, to: find(app, "sport.upcoming.scope.all"))
        XCUIRemote.shared.press(.select)
    }

    private func chooseNBA(_ app: XCUIApplication) {
        walk(app, to: find(app, "sport.upcoming.filter.league"))
        XCUIRemote.shared.press(.select)
        walk(app, to: find(app, "sport.filter.option.value:NBA"))
        XCUIRemote.shared.press(.select)
    }

    private func press(_ app: XCUIApplication, _ button: XCUIElement) {
        walk(app, to: button)
        XCUIRemote.shared.press(.select)
    }

    private func toListEnd(_ app: XCUIApplication) {
        walk(app, to: find(app, "sport.upcoming.row.\(Self.next)"))
    }
    #else
    private func openAllEvents(_ app: XCUIApplication) {
        let button = find(app, "sport.home.button.comingUp")
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
        let all = find(app, "sport.upcoming.scope.all")
        XCTAssertTrue(all.waitForExistence(timeout: 5), "Coming up opened")
        all.tap()
    }

    /// The iPhone lists the choices in a sheet, the iPad in the system's menu.
    private func chooseNBA(_ app: XCUIApplication) {
        find(app, "sport.upcoming.filter.league").tap()
        let choice = UIDevice.current.userInterfaceIdiom == .pad
            ? app.buttons["NBA"].firstMatch : find(app, "sport.filter.option.value:NBA")
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "a followed competition with no rows yet is offered")
        choice.tap()
    }

    private func press(_ app: XCUIApplication, _ button: XCUIElement) { button.tap() }

    private func toListEnd(_ app: XCUIApplication) {}
    #endif
}

#if os(tvOS)
extension SportSeasonUITests: TVJourney {}
#endif
