import XCTest
@testable import PigBase
@testable import RecordingsCore
@testable import SportCore

/// PigTV#622: Coming up built every row again at every redraw, on the main thread, with a date formatter for each (a
/// season of 2,430 games: 325 ms in a release build). The rows are kept until something they show changes, and the words are the same.
@MainActor
final class SportScheduleMemoTests: XCTestCase {
    /// Fri 5 Mar 2027 09:00 Sydney.
    private let now = Date(timeIntervalSince1970: 1_804_197_600)
    private var nowMs: Double { now.timeIntervalSince1970 * 1000 }
    private let hour: Double = 3_600_000

    private func decode<T: Decodable>(_ json: Any) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func card(_ id: String, start: Double, channelEnds: Double? = nil, planned: Bool = true) -> [String: Any] {
        ["source": planned ? "schedule" : "scoreboard", "listed": !planned, "id": id, "league": "NFL", "title": "Packers v Bears",
         "start": start, "end": NSNull(), "status": "scheduled", "freshness": "fresh", "progress": [String: Any](),
         "availability": "matched", "broadcastStatus": "listed", "canWatch": false, "events": [Any](), "followed": true, "stage": "Week 5",
         "competitors": [["id": "1", "name": "Packers", "logo": NSNull()], ["id": "2", "name": "Bears", "logo": NSNull()]],
         "channels": channelEnds.map { [["sourceId": 1, "id": "w1", "name": "Watch One", "start": start, "end": $0]] } ?? [Any]()]
    }

    private func front(_ games: [[String: Any]] = [], at time: Double? = nil) throws -> SportFront {
        try decode(["now": time ?? nowMs, "timezone": "Australia/Sydney", "games": games, "sports": [Any](), "follows": [Any]()])
    }

    private func season(_ count: Int = 40) throws -> [SportUpcomingItem] {
        try decode((0..<count).map { card("espn:football/nfl:\($0)", start: nowMs + Double($0 + 1) * 30 * hour) })
    }

    func testARedrawWithNothingChangedBuildsNoRows() throws {
        let memo = SportScheduleMemo()
        let input = SportScheduleMemo.Input(scope: .following, items: try season(), front: try front(), labels: [:])
        let first = memo.rows(input, now: now)
        XCTAssertEqual(first.count, 40)
        for second in 1...20 { XCTAssertEqual(memo.rows(input, now: now.addingTimeInterval(Double(second))), first) }
        XCTAssertEqual(memo.builds, 1)
    }

    func testWhateverTheRowsShowBuildsThemAgain() throws {
        let memo = SportScheduleMemo()
        let items = try season(3)
        var input = SportScheduleMemo.Input(scope: .following, items: items, front: try front(), labels: [:])
        XCTAssertEqual(memo.rows(input, now: now).map(\.mark), [nil, nil, nil])

        input.answers = [items[1].id: .init(basis: nil, rule: 7)]
        XCTAssertEqual(memo.rows(input, now: now).map(\.mark), [nil, .willRecord, nil], "this device's answer")
        input.removing = [PendingRemoval.key(.rule, 7)]
        XCTAssertEqual(memo.rows(input, now: now).map(\.mark), [nil, nil, nil], "that rule being removed")
        input.labels = ["NFL": "American football"]
        XCTAssertEqual(memo.rows(input, now: now).first?.competition, "American football")
        input.items = items + (try season(5)).suffix(2)
        XCTAssertEqual(memo.rows(input, now: now).count, 5, "a page")
        input.items = nil
        XCTAssertEqual(memo.rows(input, now: now), [], "the front page's cards")
        input.front = try front([card("near", start: nowMs + hour, channelEnds: nowMs + 4 * hour, planned: false)])
        XCTAssertEqual(memo.rows(input, now: now).map(\.id), ["near"], "a refresh")
        input.scope = .all
        XCTAssertEqual(memo.rows(input, now: now).map(\.id), ["near"])
        XCTAssertEqual(memo.builds, 8)
    }

    func testASessionThatEndsLeavesItsRowWithNoRefresh() throws {
        let memo = SportScheduleMemo()
        let near = card("near", start: nowMs + hour, channelEnds: nowMs + 2 * hour, planned: false)
        let input = SportScheduleMemo.Input(scope: .all, items: nil, front: try front([near]), labels: [:])
        XCTAssertEqual(memo.rows(input, now: now).first?.sessions.count, 1)
        XCTAssertEqual(memo.rows(input, now: now.addingTimeInterval(7199)).first?.sessions.count, 1)
        XCTAssertEqual(memo.builds, 1)
        XCTAssertEqual(memo.rows(input, now: now.addingTimeInterval(7200)).first?.sessions.count, 0)
        XCTAssertEqual(memo.builds, 2)
    }

    /// The day as the formatter it replaces wrote it: every day of a year, by the hour across a change of clocks, in three zones.
    func testTheDaysWordsAreTheSame() throws {
        for name in ["Australia/Sydney", "America/Los_Angeles", "Asia/Kolkata"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: name))
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_AU")
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "EEE d MMM"
            for step in 0..<800 {
                let start = nowMs + Double(step) * 11 * hour
                let words = formatter.string(from: Date(timeIntervalSince1970: start / 1000)).replacingOccurrences(of: ".", with: "")
                XCTAssertEqual(SportHomeRules.when(start, timed: false, calendar: calendar).day, words, name)
            }
        }
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = try XCTUnwrap(TimeZone(identifier: "Australia/Sydney"))
        XCTAssertEqual(SportHomeRules.when(nowMs, timed: false, calendar: buddhist).day, "Fri 5 Mar")
    }

    func testALeaguesRoundIsStillToldFromAStage() {
        for stage in ["Round 20", "week 5", "ROUND 1"] { XCTAssertTrue(SportHomeRules.leagueRound(stage), stage) }
        for stage in ["Round of 16", "Round", "Round ", "Week 5 - Final", "Rounds 2", "Final 4", "Round  2", " Round 2", ""] {
            XCTAssertFalse(SportHomeRules.leagueRound(stage), stage)
        }
    }
}
