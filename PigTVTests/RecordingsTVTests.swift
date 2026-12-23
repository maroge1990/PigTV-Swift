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
        // The server's game link classifies first; "A v B" is only the fallback.
        var linked = recording(3, "Six Nations Highlights")
        linked.gameId = "espn:rugby:1"
        XCTAssertTrue(RecordingsTV.isSport(linked))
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

    /// 1.4.3 (item 23): a Coming up row beyond the week said "Mon, 21 Dec 8:05 am" (the system date, with a comma); it is
    /// the house date, "Mon 21 Dec", as everywhere else.
    func testAComingUpTimeBeyondTheWeekUsesTheHouseDate() {
        let now = date(9, 12)
        XCTAssertEqual(RecordingsHome.day(date(21, 8, 5), now: now, calendar: calendar),
                       GuideDayStrip.date(date(21, 8, 5), calendar: calendar))
    }
}
