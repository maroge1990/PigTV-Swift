import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigKit
@testable import PigState
@testable import SearchCore
@testable import SearchUI
@testable import SportCore
@testable import SportUI

/// The iPhone's Search: grouped by kind, no buttons on the rows (iPhone design spec, section 7).
final class SearchPhoneTests: XCTestCase {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    /// Friday 15 January 2027, 08:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func channel(_ name: String) -> GuideChannel {
        GuideChannel(rawID: name, sourceId: 1, name: name, logo: nil, category: nil, programmes: [])
    }

    private func hit(_ title: String, from hours: Double) -> GuideSearchHit {
        let start = now.timeIntervalSince1970 + hours * 3600
        return GuideSearchHit(channel: channel("Fox"), programme: GuideProgramme(title: title, description: nil, startTime: start * 1000,
                                                                                endTime: (start + 3600) * 1000))
    }

    private func recording(_ json: String) throws -> Recording { try JSONDecoder().decode(Recording.self, from: Data(json.utf8)) }

    func testTheGroupsComeInTheAgreedOrderWithTheirCounts() throws {
        let results = try LibrarySearchResults(query: "a", source: .server, teams: [LibrarySearchTeam(id: "1", name: "A", league: "EPL")],
                                               programmes: [hit("P", from: 1)], channels: (1...6).map { channel("C\($0)") },
                                               recordings: [recording(#"{"id":1,"title":"R","status":"completed"}"#)])
        let groups = SearchPhoneRules.groups(results)
        XCTAssertEqual(groups.map(\.title), ["Teams", "Recordings", "Programmes", "Channels"], "a kind with nothing has no heading")
        XCTAssertEqual(SearchPhoneRules.order.first, .games)
        XCTAssertEqual(groups.map(\.count), [1, 1, 1, 6])
        XCTAssertEqual(groups.last?.items.count, 4)
        XCTAssertEqual(groups.last?.offersAll, true)
        let open = SearchPhoneRules.groups(results, expanded: [.channels]).last
        XCTAssertEqual(open?.items.count, 6)
        XCTAssertEqual(open?.offersAll, false)
    }

    func testATapPlaysOrOpensAndNeverFollows() throws {
        let team = SearchTabItem.team(LibrarySearchTeam(id: "1", name: "A", league: "EPL"))
        XCTAssertEqual(SearchPhoneRules.tap(team, action: .follow, now: now), .open)
        XCTAssertEqual(SearchPhoneRules.tap(team, action: .following, now: now), .open)
        XCTAssertEqual(SearchPhoneRules.tap(team, action: nil, now: now), .nothing)
        XCTAssertEqual(SearchPhoneRules.tap(.programme(hit("Now", from: -0.5)), action: .watch, now: now), .perform(.watch))
        XCTAssertEqual(SearchPhoneRules.tap(.programme(hit("Later", from: 2)), action: .record, now: now), .open,
                       "a later programme opens its sheet, as in the Guide")
        XCTAssertEqual(SearchPhoneRules.tap(.channel(channel("C")), action: .watch, now: now), .perform(.watch))
        let made = try SearchTabItem.recording(recording(#"{"id":1,"title":"R","status":"completed"}"#))
        XCTAssertEqual(SearchPhoneRules.tap(made, action: .play, now: now), .perform(.play))
        XCTAssertEqual(SearchPhoneRules.tap(made, action: nil, now: now), .nothing, "not ready to watch yet")
    }

    func testTheWordsOnTheRows() throws {
        func words(_ hours: Double) -> String { SearchPhoneRules.when(now.addingTimeInterval(hours * 3600), now: now, calendar: utc) }
        XCTAssertTrue(words(2).hasPrefix("Today "), words(2))
        XCTAssertTrue(words(48).hasPrefix("Sun "), words(48))
        XCTAssertFalse(words(24 * 8).contains(":"), "past a week, the day alone: \(words(24 * 8))")
        XCTAssertTrue(words(24 * 8).contains("23"), words(24 * 8))
        XCTAssertFalse(words(-48).contains(":"), "a day gone by has no time: \(words(-48))")
        XCTAssertEqual(SearchPhoneRules.programmeLine(hit("Now", from: -0.5), now: now, calendar: utc), "On now · Fox")
        XCTAssertEqual(SearchPhoneRules.recordingLine(try recording(#"{"id":1,"title":"R","status":"recording"}"#)), "Recording now")
        XCTAssertTrue(SearchPhoneRules.recordingLine(
            try recording(#"{"id":1,"title":"R","status":"completed","started_at":1800000000000}"#), calendar: utc).hasPrefix("Recorded · Fri"))
    }
}

#if os(iOS)
@MainActor
final class SearchPhoneHostedTests: XCTestCase {
    private var wasPad = false
    private var screen: HostedScreen?
    private var recent: [String]?

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
        recent = UserDefaults.standard.stringArray(forKey: RecentSearches.key)
        RecentSearches().clear()
        setenv("PIGTV_UI_TEST_LIBRARY_SEARCH", "1", 1)
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
        UserDefaults.standard.set(recent, forKey: RecentSearches.key)
        unsetenv("PIGTV_UI_TEST_LIBRARY_SEARCH")
    }

    private func open(_ query: String = "", close: @escaping () -> Void = {}) async throws -> (HostedScreen, AppModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        let search = SearchTouchModel(app: app, browse: browse)
        let shown = try HostedScreen(SearchPhonePage(search, close: close)
            .appPresentations(app.presenter, app: app, browse: browse)
            .pigPopUpHost(PigPopUpHost()), size: CGSize(width: 390, height: 844))
        screen = shown
        try await shown.find("search.done", "the Search page")
        if !query.isEmpty { search.query = query }
        return (shown, app)
    }

    func testResultsAreGroupedFullWidthRows() async throws {
        let (screen, _) = try await open("carlton")
        let teams = try await screen.find("search.group.teams").frame
        let programmes = try await screen.find("search.group.programmes").frame
        XCTAssertLessThan(teams.maxY, programmes.minY)
        let rows = screen.elements.filter { $0.identifier.hasPrefix("search.row.") && $0.isButton }
        XCTAssertGreaterThan(rows.count, 2, screen.summary)
        for row in rows {
            XCTAssertEqual(row.frame.minX, 16, accuracy: 1, row.identifier)
            XCTAssertEqual(row.frame.width, 358, accuracy: 1, row.identifier)
            XCTAssertEqual(row.frame.height, 66, accuracy: 1, row.identifier)
        }
        XCTAssertTrue(screen.identifiers(startingWith: "search.pill.").isEmpty, "no filter")
        XCTAssertTrue(screen.identifiers(startingWith: "search.action.").isEmpty, "no buttons on the rows")
    }

    func testALaterProgrammeOpensItsSheetOverTheResults() async throws {
        let (screen, app) = try await open("carlton special")
        try await screen.until("the programme") { !screen.identifiers(startingWith: "search.row.programmes").isEmpty }
        let row = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("search.row.programmes") && $0.isButton })
        XCTAssertTrue(row.press())
        try await screen.find("pop.sheet", "the programme's sheet")
        app.presenter.dismiss()
        try await screen.until("back to the results") { app.presenter.idle && !screen.exists("pop.sheet") }
        XCTAssertFalse(screen.identifiers(startingWith: "search.row.programmes").isEmpty, "the results are still there")
    }

    func testRecentSearchesShowBeforeTypingAndNoHint() async throws {
        RecentSearches().add("swans")
        var closed = false
        let (screen, _) = try await open { closed = true }
        let again = try XCTUnwrap(screen.button("Search again for swans"), screen.summary)
        XCTAssertFalse(screen.says("Type two letters"))
        XCTAssertFalse(screen.says("Search programmes"))
        XCTAssertTrue(again.press())
        try await screen.until("the search runs") {
            // The list's own name is the scroll view's, which a test inside the app may not see: what it holds instead.
            screen.exists("search.empty.action") || !screen.identifiers(startingWith: "search.row.").isEmpty
        }
        let done = try await screen.find("search.done")
        XCTAssertTrue(done.press())
        XCTAssertTrue(closed)
    }

    /// Fails before the review's fix: a result kept the times and the state the search answered with.
    func testAResultIsActedOnAsTheGuideAndRecordingsHaveItNow() throws {
        let app = AppModel()
        app.injectGuideFixture()
        let browse = try XCTUnwrap(app.browse)
        let search = SearchTouchModel(app: app, browse: browse)
        let channel = browse.guide[0]
        let live = try XCTUnwrap(channel.programmes.first { $0.isLive(at: Date()) })
        let early = GuideProgramme(title: live.title, description: nil, startTime: live.startTime - 600_000, endTime: live.endTime - 600_000)
        guard case .programme(let hit) = search.current(.programme(GuideSearchHit(channel: channel, programme: early))) else {
            return XCTFail("a programme")
        }
        XCTAssertEqual(hit.programme, live)
        func recording(_ status: String) throws -> Recording {
            try JSONDecoder().decode(Recording.self, from: Data(#"{"id":7,"title":"R","status":"\#(status)"}"#.utf8))
        }
        browse.recordings = [try recording("completed")]
        guard case .recording(let made) = search.current(.recording(try recording("recording"))) else { return XCTFail("a recording") }
        XCTAssertEqual(made.status, "completed")
        // Fails before the last review's fix: an older list took back what the search knew had finished.
        browse.recordings = [try recording("recording")]
        guard case .recording(let kept) = search.current(.recording(try recording("completed"))) else { return XCTFail("a recording") }
        XCTAssertEqual(kept.status, "completed")
        // And a programme gone from its slot still tuned the channel, whatever was on it.
        let gone = GuideProgramme(title: "Not in the guide", description: nil, startTime: live.startTime, endTime: live.endTime)
        XCTAssertEqual(search.moved(.programme(GuideSearchHit(channel: channel, programme: gone)))?.id, channel.id)
        XCTAssertNil(search.moved(.programme(GuideSearchHit(channel: channel, programme: live))))
        XCTAssertNil(search.moved(.programme(GuideSearchHit(channel: channel, programme: early))), "moved a little: the same one")
    }

    /// Fails before the last review's fix: a check behind the results that failed left only the guide's.
    func testAFailedCheckBehindTheResultsKeepsThem() async throws {
        final class Server { var down = false }
        let server = Server()
        let runner = LibrarySearchRunner(fetch: { text in
            if server.down { throw URLError(.notConnectedToInternet) }
            return LibrarySearchResponse(q: text)
        }, fallback: { text, failed in LibrarySearchResults(query: text, source: .guide, serverFailed: failed) }, debounce: .zero)
        func settled() async throws { for _ in 0..<100 where runner.busy { try await Task.sleep(for: .milliseconds(20)) } }
        runner.update("news")
        try await settled()
        XCTAssertEqual(runner.results(for: "news")?.serverFailed, false)
        server.down = true
        runner.recheck("news")
        try await settled()
        XCTAssertEqual(runner.results(for: "news")?.serverFailed, false, "kept")
        runner.update("newsroom")
        try await settled()
        XCTAssertEqual(runner.results(for: "newsroom")?.serverFailed, true, "a new search still says so")
    }

    /// Fails before the review's fix: the question waited for an answer no screen could give, and the team stayed followed.
    func testAQuestionAfterSearchClosedAnswersItselfAndKeepsTheRecording() async throws {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let search = SearchTouchModel(app: app, browse: try XCTUnwrap(app.browse))
        let shown = try HostedScreen(SearchPhonePage(search) {}.pigPopUpHost(PigPopUpHost()),
                                     size: CGSize(width: 390, height: 844))
        screen = shown
        try await shown.find("search.done", "the Search page")
        XCTAssertFalse(search.questions.closed)
        shown.close()
        screen = nil
        for _ in 0..<40 where !search.questions.closed { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(search.questions.closed, "the page has gone")
        let keeps = await search.questions.ask(SportFollowLogic.keepRecordingQuestion("Carlton"))
        XCTAssertTrue(keeps)
        XCTAssertNil(search.questions.current)
    }
}
#endif
