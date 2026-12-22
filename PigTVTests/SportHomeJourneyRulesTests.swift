import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import SportCore
@testable import SportUI

#if os(tvOS)
/// The Sport home and its Coming up list on the real page in a window, on the server's own front answer
/// (sport-front-0381.json), as SportHomeUITests, SportFrontUITests and SportUpcomingUITests open them. Each test names the
/// UI test whose checks it repeats. Focus, holds, Menu, Top Shelf links and the tab bar's clock stay in PigTVUITests.
@MainActor
final class SportHomeJourneyRulesTests: XCTestCase {
    private static let packers = "espn:football/nfl:401", chiefs = "espn:football/nfl:406", f1 = "espn:racing/f1:1"
    private static let qualifying = "espn:racing/f1:9"
    private static let hour = 3_600_000.0
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private func open(recordings: [[String: Any]] = [], _ change: (inout [[String: Any]]) -> Void = { _ in }) async throws -> HostedScreen {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json")) as? [String: Any])
        var games = try XCTUnwrap(json["games"] as? [[String: Any]])
        change(&games)
        json["games"] = games
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        browse.recordings += try JSONDecoder().decode([Recording].self, from: JSONSerialization.data(withJSONObject: recordings))
        browse.sportFront.setFixture(try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json)))
        browse.f1Page.setFixture(F1Page(available: false))
        browse.nflPage.setFixture(NFLPage(available: false))
        let screen = try HostedScreen(SportFrontView(app: app, browse: browse)
            .buttonStyle(PigSecondaryButtonStyle())
            .appPresentations(app.presenter, app: app, browse: browse))
        self.screen = screen
        try await screen.find("sport.home.liveNow", "the Sport home")
        return screen
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private static func channel(_ id: String, _ name: String, _ source: Int, from: Double, to: Double) -> [String: Any] {
        ["sourceId": source, "id": id, "name": name, "start": from, "end": to]
    }

    /// The Chiefs (followed) an hour away on two feeds; the F1 weekend's Practice 1 in two hours and Qualifying a day later.
    private static func toCome(_ games: inout [[String: Any]]) {
        let now = Date().timeIntervalSince1970 * 1000
        for index in games.indices {
            switch games[index]["id"] as? String {
            case chiefs:
                games[index]["followed"] = true
                games[index]["start"] = now + hour
                games[index]["channels"] = [channel("espn-hd", "ESPN HD", 1, from: now + hour, to: now + 4 * hour),
                                            channel("fox-footy", "Fox Footy", 2, from: now + hour, to: now + 4 * hour)]
            case f1:
                var session = games[index]
                for (id, name, start) in [(f1, "Practice 1", now + 2 * hour), (qualifying, "Qualifying", now + 26 * hour)] {
                    session["id"] = id
                    session["session"] = name
                    session["start"] = start
                    session["end"] = start + hour
                    session["channels"] = [channel("fox-sports", "Fox Sports", 3, from: start, to: start + hour)]
                    if id == f1 { games[index] = session } else { games.append(session) }
                }
            default: break
            }
        }
    }

    private func game(_ id: String) -> String { "sport.front.game.\(id)" }

    // MARK: SportFrontUITests

    /// testTheAppOpensOnTheSportHomeAndItsThreeColumns.
    func testTheHomeIsItsColumnsOnOneScreen() async throws {
        let screen = try await open()
        let live = try await screen.find("sport.home.liveNow").frame, coming = try await screen.find("sport.home.comingUp").frame
        XCTAssertFalse(screen.exists("sport.home.catchUp"), "#426: no Catch up lane with nothing to catch up on")
        for retired in ["sport.front.banners", "sport.front.row", "page.header.title"] { XCTAssertFalse(screen.exists(retired), retired) }
        XCTAssertTrue(screen.identifiers(startingWith: "sport.chip.").isEmpty, "no sport chips")

        let liveCards = screen.elements.filter { $0.identifier.hasPrefix("sport.front.game.") && live.contains($0.frame.center) }
        XCTAssertEqual(liveCards.first?.identifier, game(Self.packers), "the followed Packers come first")
        XCTAssertGreaterThan(Set(liveCards.map(\.identifier)).count, 1, "and the other live game")
        for id in [Self.chiefs, Self.f1] {
            let card = try await screen.find(game(id))
            XCTAssertTrue(coming.contains(card.frame.center), "\(id) is in Coming up: \(card.frame)")
        }
        for card in screen.elements where card.identifier.hasPrefix("sport.front.game.") {
            XCTAssertLessThanOrEqual(card.frame.maxY, 1040, "on one screen: \(card)")
        }
    }

    /// testACardShowsItsRecordingAndTheClash, without the focus.
    func testACardSaysItsRecordingAndTheClash() async throws {
        let screen = try await open { games in
            for index in games.indices where games[index]["id"] as? String == Self.chiefs {
                games[index]["recording"] = ["scheduleId": 93, "status": "scheduled", "ruleId": 4, "clashesWith": ["Evening Match"]]
            }
        }
        let label = try await screen.find(game(Self.chiefs)).label
        XCTAssertTrue(label.contains("Set to record") && label.contains("Clashes with Evening Match"), label)
        XCTAssertEqual(screen.element(game(Self.packers))?.label.contains("Set to record"), false, "only the recorded game")
    }

    // MARK: SportHomeUITests

    /// testCatchUpShowsTheRecordingsNewestFirst.
    func testCatchUpShowsTheRecordingsNewestFirst() async throws {
        let now = Date().timeIntervalSince1970 * 1000
        let screen = try await open(recordings: [
            ["id": 901, "title": "Packers v Bears", "status": "completed", "started_at": now - 3 * Self.hour, "duration_sec": 10_800,
             "watched": false, "gameId": "espn:football/nfl:405", "teams": [["name": "Packers"], ["name": "Bears"]]],
            ["id": 902, "title": "Cricket: Australia v England", "status": "completed", "started_at": now - 26 * Self.hour,
             "duration_sec": 7200, "position_sec": 1800, "watched": false, "gameId": "gone:1"],
        ])
        let newer = try await screen.find("sport.home.recording.901"), older = try await screen.find("sport.home.recording.902")
        XCTAssertLessThan(newer.frame.minY, older.frame.minY, "newest first")
        XCTAssertTrue(newer.label.contains("Unwatched") && newer.label.contains("Packers v Bears"), newer.label)
        XCTAssertTrue(older.label.contains("min left"), "its time left: \(older.label)")
        XCTAssertTrue(older.label.contains("Cricket: Australia v England"), "its own title: \(older.label)")
        XCTAssertEqual(screen.element("sport.home.heading.catchUp")?.label, "Catch up, 2")
    }

    /// testTheAllLiveGamesButtonOpensItsListAndMenuReturnsToIt, without the focus.
    func testAllLiveGamesOpensItsList() async throws {
        let screen = try await open()
        let heading = try await screen.find("sport.home.heading.liveNow")
        XCTAssertEqual(heading.label, "Live now, 2")
        XCTAssertFalse(heading.isButton, "A2: the heading is not a way in")
        XCTAssertEqual(screen.element("sport.home.button.liveNow")?.label, "All live games", "A2: no count on the button")
        try await press(screen, "sport.home.button.liveNow")
        let title = try await screen.find("sport.list.heading")
        XCTAssertTrue(title.label.contains("Live now") && title.label.contains("2 games"), title.label)
        try await screen.find("sport.home.list.game.\(Self.packers)", "the list's game tiles")
    }

    /// testAHoldOnAComingUpCardOpensItsMenuAndAPressRecords: the press.
    func testAPressOnAGameToComeOpensRecord() async throws {
        let screen = try await open(Self.toCome)
        try await press(screen, game(Self.chiefs))
        try await screen.find("record.schedule", "the Record pop-up")
        XCTAssertEqual(screen.element("record.row.quality")?.isButton, true, "two feeds: Quality opens their list")
        XCTAssertFalse(screen.exists("record.what.team"), "no Every <team> game")
    }

    // MARK: SportUpcomingUITests

    private func openUpcoming() async throws -> HostedScreen {
        let screen = try await open(Self.toCome)
        try await press(screen, "sport.home.button.comingUp")
        try await screen.find("sport.upcoming.range", "Upcoming")
        return screen
    }

    /// The Upcoming row of a game (its id may carry the weekend's).
    private func row(_ screen: HostedScreen, _ id: String) -> HostedScreen.Element? {
        screen.elements.first { $0.identifier.hasPrefix("sport.upcoming.row.") && $0.identifier.contains(id) && $0.isButton }
    }

    /// testUpcomingOpensWithItsRangeFiltersAndFocusOnTheFirstRow, testAllEventsAndBackKeepTheList.
    func testUpcomingHasItsRangeFiltersAndOneRowForTheWeekend() async throws {
        let screen = try await openUpcoming()
        let range = screen.element("sport.upcoming.range")?.label ?? ""
        XCTAssertTrue(range.hasSuffix(" time"), "the account's zone in words: \(range)")
        XCTAssertFalse(range.contains("14 days"), "never a promised fortnight")
        for control in ["scope.following", "scope.all", "filter.sport", "filter.league", "filter.team"] {
            XCTAssertTrue(screen.exists("sport.upcoming.\(control)"), control)
        }
        XCTAssertNotNil(row(screen, Self.chiefs), "the Chiefs")
        XCTAssertEqual(Set(screen.identifiers(startingWith: "sport.upcoming.row.")).count, 2, "the weekend is one row, not one per session")
        try await press(screen, "sport.upcoming.scope.all")
        try await screen.until("the cards are in All events too") { row(screen, Self.chiefs) != nil }
    }

    /// testTheWeekendOpensTheSessionsPanelAndMenuReturnsToItsRow, without the focus.
    func testTheWeekendOpensItsSessions() async throws {
        let screen = try await openUpcoming()
        let weekend = try XCTUnwrap(screen.elements.first {
            $0.identifier.hasPrefix("sport.upcoming.row.") && !$0.identifier.contains(Self.chiefs)
        }, screen.summary)
        XCTAssertTrue(weekend.press())
        try await screen.find("sport.upcoming.session.\(Self.f1)", "the sessions panel")
        XCTAssertTrue(screen.exists("sport.upcoming.session.\(Self.qualifying)"), "one row per session")
        XCTAssertNil(screen.button("Done"), "no Done")
    }

    /// testAPressOnASingleGameRecordsAndAHoldOpensTheMenu: the press.
    func testAPressOnAnUpcomingGameOpensRecordOverTheList() async throws {
        let screen = try await openUpcoming()
        XCTAssertEqual(row(screen, Self.chiefs)?.press(), true)
        try await screen.find("record.schedule", "the Record pop-up")
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
#endif
