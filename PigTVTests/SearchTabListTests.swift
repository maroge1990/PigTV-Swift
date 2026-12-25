import XCTest
@testable import PigBase
@testable import SearchCore
@testable import SearchUI
@testable import SportCore

// Build 2 D5/D8: the Apple TV Search tab's pills (counts, a kind with none not focusable, All on arrival and when the
// chosen kind empties), its one ranked list (the name equal to the query, then names starting with it, then live games,
// then Teams, Games, Recordings, Channels, Programmes, the server's order within a kind) and each row's action word.
final class SearchTabListTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var nowMs: Double { now.timeIntervalSince1970 * 1000 }
    private let hour = 3_600_000.0

    private func game(_ id: String, _ title: String, start: Double, end: Double, channels: Bool = true) throws -> SportEvent {
        let channelList = channels ? #"[{"id":"7","sourceId":1,"name":"Seven"}]"# : "[]"
        let json = #"{"id":"\#(id)","title":"\#(title)","league":"EPL","start":\#(Int(start)),"end":\#(Int(end)),"channels":\#(channelList)}"#
        return try JSONDecoder().decode(SportEvent.self, from: Data(json.utf8))
    }

    private func recording(_ id: Int, _ title: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(id),"title":"\#(title)","status":"completed"}"#.utf8))
    }

    private func channel(_ id: String, _ name: String) -> GuideChannel {
        GuideChannel(rawID: id, sourceId: 1, name: name, logo: nil, category: nil, programmes: [], number: nil)
    }

    private func programme(_ title: String, start: Double, end: Double) -> GuideSearchHit {
        GuideSearchHit(channel: channel("9", "Nine"),
                       programme: GuideProgramme(title: title, description: nil, startTime: start, endTime: end))
    }

    /// "arsenal", as the board: two teams, three games (one live), a recording, no channel, a programme.
    private func arsenal() throws -> LibrarySearchResults {
        LibrarySearchResults(
            query: "Arsenal ", source: .server,
            teams: [LibrarySearchTeam(id: "w", name: "Arsenal Women", league: "WSL"),
                    LibrarySearchTeam(id: "a", name: "Arsenal", league: "EPL", followed: true)],
            games: [try game("g1", "Spurs v Arsenal", start: nowMs + 2 * hour, end: nowMs + 4 * hour),
                    try game("g2", "Chelsea v Arsenal", start: nowMs - hour, end: nowMs + hour),
                    try game("g3", "Arsenal v Everton", start: nowMs + 5 * hour, end: nowMs + 7 * hour)],
            programmes: [programme("Arsenal Fan TV", start: nowMs + hour, end: nowMs + 2 * hour)],
            recordings: [try recording(3, "Spurs v Arsenal (2024)")])
    }

    // MARK: Pills

    func testEveryPillCountsItsKindAndAllCountsProgrammesToo() throws {
        let results = try arsenal()
        XCTAssertEqual(SearchTabFilter.allCases.map(\.title), ["All", "Teams", "Games", "Recordings", "Channels"])
        XCTAssertEqual(SearchTabFilter.allCases.map { SearchTabList.pillTitle($0, count: SearchTabList.count($0, in: results)) },
                       ["All · 7", "Teams · 2", "Games · 3", "Recordings · 1", "Channels · 0"])
        XCTAssertEqual(SearchTabList.count(.all, in: nil), 0)
    }

    /// #643: the server sends at most 20 of a kind, and the pill said 20 as if that were all.
    func testACountAtTheServersLimitSaysThereMayBeMore() {
        let full = (0..<LibrarySearchRunner.serverLimit).map { channel("\($0)", "C\($0)") }
        let server = LibrarySearchResults(query: "c", source: .server, teams: [LibrarySearchTeam(id: "1", name: "C", league: "EPL")], channels: full)
        XCTAssertEqual(SearchTabFilter.allCases.map { SearchTabList.pillTitle($0, in: server) },
                       ["All · 21+", "Teams · 1", "Games · 0", "Recordings · 0", "Channels · 20+"])
        XCTAssertEqual(SearchPhoneRules.groups(server).map(\.shown), ["1", "20+"])
        let guide = LibrarySearchResults(query: "c", source: .guide, channels: full)
        XCTAssertEqual(SearchTabList.pillTitle(.channels, in: guide), "Channels · 20", "the guide's search has no limit")
    }

    func testAKindWithNoResultsIsAPillThatCannotBeFocused() throws {
        let results = try arsenal()
        XCTAssertFalse(SearchTabList.isFocusable(.channels, count: SearchTabList.count(.channels, in: results)))
        XCTAssertTrue(SearchTabList.isFocusable(.teams, count: 2))
        XCTAssertTrue(SearchTabList.isFocusable(.all, count: 0), "All can always be focused")
    }

    func testAChosenKindThatEmptiesFallsBackToAll() throws {
        let results = try arsenal()
        XCTAssertEqual(SearchTabList.effective(.teams, in: results), .teams)
        XCTAssertEqual(SearchTabList.effective(.channels, in: results), .all)
        XCTAssertEqual(SearchTabList.effective(.games, in: nil), .all)
    }

    // MARK: Ranking and filter

    func testAllRanksExactThenPrefixThenLiveGamesThenKindOrder() throws {
        let rows = SearchTabList.rows(try arsenal(), filter: .all, now: now)
        XCTAssertEqual(rows.map(\.name), [
            "Arsenal",                // the name is the query (case and the trailing space aside)
            "Arsenal Women",          // starts with it: teams first,
            "Arsenal v Everton",      // then games,
            "Arsenal Fan TV",         // then programmes
            "Chelsea v Arsenal",      // a live game
            "Spurs v Arsenal",        // the rest by kind: games,
            "Spurs v Arsenal (2024)", // recordings
        ])
    }

    func testWithinAKindTheServersOrderIsKept() throws {
        let results = LibrarySearchResults(query: "zz", source: .server,
                                           channels: [channel("3", "Three"), channel("1", "One"), channel("2", "Two")])
        XCTAssertEqual(SearchTabList.rows(results, filter: .all, now: now).map(\.name), ["Three", "One", "Two"])
    }

    func testAFilterShowsOnlyItsKind() throws {
        let results = try arsenal()
        let teams = SearchTabList.rows(results, filter: .teams, now: now)
        XCTAssertEqual(teams.map(\.name), ["Arsenal", "Arsenal Women"])
        XCTAssertTrue(teams.allSatisfy { $0.section == .teams })
        XCTAssertEqual(SearchTabList.rows(results, filter: .games, now: now).map(\.name),
                       ["Arsenal v Everton", "Chelsea v Arsenal", "Spurs v Arsenal"])
        XCTAssertTrue(SearchTabList.rows(results, filter: .channels, now: now).isEmpty)
        XCTAssertFalse(SearchTabList.rows(results, filter: .all, now: now).filter { $0.section == .programmes }.isEmpty,
                       "programmes show under All")
    }

    func testRowIDsAreUniqueAcrossKinds() throws {
        let results = LibrarySearchResults(query: "x", source: .server,
                                           teams: [LibrarySearchTeam(id: "7", name: "Seven FC", league: "A")],
                                           channels: [channel("7", "Seven")])
        let ids = SearchTabList.rows(results, filter: .all, now: now).map(\.id)
        XCTAssertEqual(Set(ids).count, 2, "\(ids)")
    }

    // MARK: Actions

    func testEachRowsActionWord() throws {
        let team = SearchTabItem.team(LibrarySearchTeam(id: "a", name: "Arsenal", league: "EPL"))
        XCTAssertEqual(SearchTabList.action(for: team, now: now, followed: true), .following)
        XCTAssertEqual(SearchTabList.action(for: team, now: now, canFollow: true), .follow)
        XCTAssertNil(SearchTabList.action(for: team, now: now), "no Follow outside a followed league")

        let live = SearchTabItem.game(try game("1", "Live", start: nowMs - hour, end: nowMs + hour))
        let later = SearchTabItem.game(try game("2", "Later", start: nowMs + hour, end: nowMs + 2 * hour))
        let over = SearchTabItem.game(try game("3", "Over", start: nowMs - 3 * hour, end: nowMs - hour))
        let liveNoChannel = SearchTabItem.game(try game("4", "Nowhere", start: nowMs - hour, end: nowMs + hour, channels: false))
        XCTAssertEqual(SearchTabList.action(for: live, now: now), .watch)
        XCTAssertEqual(SearchTabList.action(for: later, now: now), .record)
        XCTAssertNil(SearchTabList.action(for: over, now: now))
        XCTAssertEqual(SearchTabList.action(for: liveNoChannel, now: now), .record, "nothing to watch it on: Record")

        let onNow = SearchTabItem.programme(programme("On", start: nowMs - hour, end: nowMs + hour))
        let soon = SearchTabItem.programme(programme("Soon", start: nowMs + hour, end: nowMs + 2 * hour))
        XCTAssertEqual(SearchTabList.action(for: onNow, now: now), .watch)
        XCTAssertEqual(SearchTabList.action(for: soon, now: now), .record)
        XCTAssertNil(SearchTabList.action(for: soon, now: now, scheduled: true), "already scheduled: the row opens its page")

        XCTAssertEqual(SearchTabList.action(for: .channel(channel("1", "One")), now: now), .watch)
        XCTAssertEqual(SearchTabList.action(for: .recording(try recording(1, "Show")), now: now), .play)
        XCTAssertEqual([SearchTabAction.follow, .following, .watch, .record, .play].map(\.word),
                       ["Follow", "Following", "Watch", "Record", "Play"])
    }
}
