import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

/// Round 53, F4 B (R53TvRecordings): the Apple TV Recordings tab's lists and words. Before build 471 the TV had the
/// featured card, a "Ready to watch" rail and a slim Coming up strip.
final class RecordingsTVTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func recording(_ id: Int, _ title: String, status: String = "completed", started: Date? = nil) -> Recording {
        Recording(id: id, title: title, channel_name: "ABC TV", started_at: started.map { $0.timeIntervalSince1970 * 1000 },
                  status: status, file_size_bytes: nil, duration_sec: 3600, is_partial: nil, ad_detect_status: nil,
                  compress_status: nil, native_status: nil, native_error: nil)
    }

    func testThePillsSplitGamesFromShows() {
        let items = [recording(1, "Fulham v Arsenal"), recording(2, "Gardening Australia")]
        XCTAssertEqual(RecordingsTV.filtered(items, .all).map(\.id), [1, 2])
        XCTAssertEqual(RecordingsTV.filtered(items, .sport).map(\.id), [1])
        XCTAssertEqual(RecordingsTV.filtered(items, .shows).map(\.id), [2])
        XCTAssertEqual(RecordingsTV.Filter.allCases.map(\.title), ["All", "Sport", "Shows"])
        // The server's game link classifies first; "A v B" is only the fallback.
        var linked = recording(3, "Six Nations Highlights")
        linked.gameId = "espn:rugby:1"
        XCTAssertTrue(RecordingsTV.isSport(linked))
        XCTAssertEqual(RecordingsTV.filtered(items + [linked], .shows).map(\.id), [2])
    }

    private func schedule(_ json: String) throws -> ScheduledRecording {
        try JSONDecoder().decode(ScheduledRecording.self, from: Data(json.utf8))
    }

    /// 1.4.3 (item 21, Mark 07:05Z): Shows' Coming up still listed the games (Arsenal v Bournemouth, Bulls v Rockets,
    /// Cardinals v Jets). Coming up goes through the same pill as Latest, by the same rule.
    func testComingUpGoesThroughThePillToo() throws {
        let linked = try schedule(#"{"id":1,"title":"Six Nations","program_start":1000,"program_end":2000,"status":"scheduled","gameId":"espn:rugby:1"}"#)
        let byTitle = try schedule(#"{"id":2,"title":"Bulls v Rockets","program_start":2000,"program_end":3000,"status":"scheduled"}"#)
        let show = try schedule(#"{"id":3,"title":"Gardening Australia","program_start":3000,"program_end":4000,"status":"scheduled"}"#)
        let byRule = try schedule(#"{"id":4,"title":"Super Rugby Pacific","program_start":4000,"program_end":5000,"status":"scheduled","rule_id":7}"#)
        let series = try schedule(#"{"id":5,"title":"Grand Designs","program_start":5000,"program_end":6000,"status":"scheduled","rule_id":8}"#)
        let rules = try JSONDecoder().decode([RecordingRule].self, from: Data(
            #"[{"id":7,"kind":"team","match":"Brumbies"},{"id":8,"kind":"series","match":"Grand Designs"}]"#.utf8))
        let gameRule = try JSONDecoder().decode(RecordingRule.self, from: Data(
            #"{"id":9,"kind":"game","match":"Arsenal v AFC Bournemouth","gameId":"espn:soccer:9"}"#.utf8))
        let waiting = try XCTUnwrap(PendingGames.row(gameRule, start: 7000))
        let items = [linked, byTitle, show, byRule, series, waiting]
        XCTAssertEqual(RecordingsTV.comingUp(items, .all, rules: rules).map(\.id), [1, 2, 3, 4, 5, -9])
        XCTAssertEqual(RecordingsTV.comingUp(items, .sport, rules: rules).map(\.id), [1, 2, 4, -9])
        XCTAssertEqual(RecordingsTV.comingUp(items, .shows, rules: rules).map(\.id), [3, 5],
                       "Shows lists no game: linked, waiting for a channel, made by a sport rule, or \"A v B\"")
        XCTAssertEqual(RecordingsTV.comingUp(items, .shows, rules: rules).count, 2, "All N scheduled counts what is shown")
    }

    /// Codex round 1 (1.4.3 items 21, 22): with nothing recorded the tab dropped its pills and listed every schedule.
    /// With schedules the pills stay and Coming up goes through the pill; with none, no pills.
    func testNothingRecordedKeepsThePillsAndFiltersComingUp() throws {
        let game = try schedule(#"{"id":1,"title":"Bulls v Rockets","program_start":1000,"program_end":2000,"status":"scheduled"}"#)
        let show = try schedule(#"{"id":2,"title":"Gardening Australia","program_start":2000,"program_end":3000,"status":"scheduled"}"#)
        let sport = RecordingsTV.emptyPage(comingUp: [game, show], filter: .sport)
        XCTAssertTrue(sport.showsPills)
        XCTAssertEqual(sport.filter, .sport)
        XCTAssertEqual(sport.comingUp.map(\.id), [1], "only the sport schedules under Sport")
        XCTAssertEqual(RecordingsTV.emptyPage(comingUp: [game, show], filter: .shows).comingUp.map(\.id), [2])
        let nothing = RecordingsTV.emptyPage(comingUp: [], filter: .sport)
        XCTAssertFalse(nothing.showsPills, "nothing scheduled either: the tab's own empty page")
        XCTAssertEqual(nothing.filter, .all)
    }

    /// 1.4.3 (item 22): Shows with no recordings was a blank Latest over "All 0 recordings ›". With nothing in the pill
    /// there is no "All 0" row (nor "All 0 scheduled"); the pill's empty state stands in the hero's place.
    func testNothingInThePillIsAnEmptyStateNotAnAll0Row() {
        XCTAssertNil(RecordingsTV.allRecordingsTitle(0))
        XCTAssertEqual(RecordingsTV.allRecordingsTitle(1), "All 1 recording")
        XCTAssertEqual(RecordingsTV.allRecordingsTitle(3), "All 3 recordings")
        XCTAssertNil(RecordingsTV.allScheduledTitle(0))
        XCTAssertEqual(RecordingsTV.allScheduledTitle(2), "All 2 scheduled")
        XCTAssertEqual(RecordingsTV.emptyTitle(.shows), "No shows recorded")
        XCTAssertEqual(RecordingsTV.emptyTitle(.sport), "No sport recorded")
        XCTAssertNil(RecordingsTV.emptyTitle(.all), "All with nothing is the tab's own empty page")
        XCTAssertNotNil(RecordingsTV.emptyText(.shows))
        XCTAssertNotNil(RecordingsTV.emptyText(.sport))
        XCTAssertTrue(RecordingsTV.filtered([recording(1, "Fulham v Arsenal")], .shows).isEmpty)
    }

    func testTheStatusColumnAndTheMark() {
        let now = date(9, 12)
        let fresh = RecordingProgress(fraction: nil, watched: false)
        let watched = RecordingProgress(fraction: nil, watched: true)
        let live = recording(1, "Australia v England", status: "recording", started: date(9, 10))
        XCTAssertTrue(RecordingsTV.status(live, progress: fresh, now: now, calendar: calendar) == ("Recording", "ABC TV"))
        XCTAssertEqual(RecordingsTV.mark(live, progress: fresh), .recording)
        let old = recording(2, "Gardening Australia", started: date(4, 19))
        XCTAssertTrue(RecordingsTV.status(old, progress: fresh, now: now, calendar: calendar) == ("Fri 4 Dec", "ABC TV"))
        XCTAssertTrue(RecordingsTV.status(old, progress: fresh, league: "Premier League", now: now, calendar: calendar)
                      == ("Fri 4 Dec", "Premier League"), "R53: the league when known")
        XCTAssertEqual(RecordingsTV.mark(old, progress: fresh), .recorded)
        XCTAssertTrue(RecordingsTV.status(old, progress: watched, now: now, calendar: calendar) == ("Watched", "Fri 4 Dec"))
        XCTAssertNil(RecordingsTV.mark(old, progress: watched), "no mark once watched")
        XCTAssertEqual(RecordingsTV.mark(old, progress: RecordingProgress(fraction: 0.4, watched: false)), .partlyWatched)
    }

    func testTheHeadingsAndTheTimes() {
        let items = [recording(1, "A v B", status: "recording"), recording(2, "C"), recording(3, "D")]
        XCTAssertEqual(RecordingsTV.latestSummary(items) { $0.id == 3 ? RecordingProgress(fraction: nil, watched: true)
                                                                       : RecordingProgress(fraction: nil, watched: false) },
                       "1 recording now · 1 not watched")
        XCTAssertNil(RecordingsTV.latestSummary([]) { _ in RecordingProgress(fraction: nil, watched: false) })
        let now = date(9, 12)
        XCTAssertEqual(RecordingsTV.time(date(9, 19, 30), now: now, calendar: calendar), "7:30 pm")
        XCTAssertEqual(RecordingsTV.time(date(10, 19, 30), now: now, calendar: calendar), "Thu 7:30 pm")
        let continuing = recording(4, "Sydney FC v Melbourne City", started: date(6, 19))
        XCTAssertEqual(RecordingsTV.kicker(continuing, progress: RecordingProgress(fraction: 0.3, watched: false), now: now, calendar: calendar),
                       "Continue · Sun 6 Dec")
        XCTAssertEqual(RecordingsTV.monogram("Sydney FC"), "SYD")
        XCTAssertEqual(RecordingsTV.latestCount, 5)
        XCTAssertEqual(RecordingsTVMetrics.rowHeight, 116)
        XCTAssertEqual(RecordingsTVMetrics.statusWidth, 196)
        XCTAssertEqual(RecordingsTVMetrics.comingUpRowHeight, 84)
    }

    /// 1.4.3 (item 23): a Coming up row beyond the week said "Mon, 21 Dec 8:05 am" (the system date, with a comma); it is
    /// the house date, "Mon 21 Dec", as everywhere else.
    func testAComingUpTimeBeyondTheWeekUsesTheHouseDate() {
        let now = date(9, 12)
        XCTAssertEqual(RecordingsTV.time(date(21, 8, 5), now: now, calendar: calendar), "Mon 21 Dec 8:05 am")
        XCTAssertEqual(RecordingsHome.day(date(21, 8, 5), now: now, calendar: calendar),
                       GuideDayStrip.date(date(21, 8, 5), calendar: calendar))
    }

    /// 1.3.1: a game row's two stacked team discs and their gap fit the row's height inside its inset. Before, two 60 pt
    /// discs and the gap (126 pt) overflowed the 116 pt row and the logos were cut off.
    func testAGameRowsTwoDiscsFitTheRow() {
        let usable = RecordingsTVMetrics.rowHeight - 2 * RecordingsTVMetrics.rowInset
        XCTAssertLessThanOrEqual(2 * RecordingsTVMetrics.disc + RecordingsTVMetrics.discGap, usable)
        XCTAssertGreaterThan(2 * (RecordingsTVMetrics.disc + 1) + RecordingsTVMetrics.discGap, usable, "the largest disc that fits")
        #if os(tvOS)
        XCTAssertEqual(RecordingsTVMetrics.disc, 49)
        #endif
    }
}
