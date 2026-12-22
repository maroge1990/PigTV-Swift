import XCTest
@testable import GuideCore
@testable import PigBase
@testable import RecordingsUI

/// Round 53 (R53TvProgramme, R53TvRecording): the TV programme page's kicker, line and "Later on" list, and the
/// recording page's sentence-case kicker. Before build 474 the TV programme page listed "Also on … tonight" under the
/// hero and had a Channel schedule button; the recording page's eyebrow was upper case.
final class DetailPagesR53Tests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()
    private func ms(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Double {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!.timeIntervalSince1970 * 1000
    }

    func testTheProgrammeKickerAndLine() throws {
        // The kicker's day word (DetailText.day) reads Calendar.current, not the calendar given, so the device's zone is set
        // to the test's for this test: Xcode Cloud's simulator is not in Sydney, and there 7:30 pm Sydney was "Tomorrow"
        // (tf/502, #377). Restored after.
        let zone = NSTimeZone.default
        NSTimeZone.default = calendar.timeZone
        defer { NSTimeZone.default = zone }
        XCTAssertEqual(Calendar.current.timeZone.identifier, "Australia/Sydney", "the device zone is the test's")
        let game = GuideProgramme(title: "A-League Men: Sydney FC v Melbourne Victory", description: nil,
                                  startTime: ms(9, 19, 30), endTime: ms(9, 21, 45))
        let now = Date(timeIntervalSince1970: ms(9, 12, 40) / 1000)
        XCTAssertEqual(ProgrammeLaterOn.kicker(game, now: now, live: false, scheduled: true, calendar: calendar),
                       "Today · 7:30 pm · set to record")
        XCTAssertEqual(ProgrammeLaterOn.kicker(game, now: now, live: true, scheduled: false, calendar: calendar), "On now")
        XCTAssertEqual(ProgrammeLaterOn.meta(game, calendar: calendar), "Ends 9:45 pm · 2 h 15 min")
    }

    func testLaterOnIsTheNextSix() {
        let first = GuideProgramme(title: "A", description: nil, startTime: ms(9, 19), endTime: ms(9, 20))
        let rest = (0..<8).map { GuideProgramme(title: "P\($0)", description: nil, startTime: ms(9, 20 + $0 / 2, ($0 % 2) * 30),
                                                endTime: ms(9, 20 + ($0 + 1) / 2, (($0 + 1) % 2) * 30)) }
        let earlier = GuideProgramme(title: "E", description: nil, startTime: ms(9, 18), endTime: ms(9, 19))
        XCTAssertEqual(ProgrammeLaterOn.programmes(after: first, in: [earlier, first] + rest.reversed()).map(\.title),
                       ["P0", "P1", "P2", "P3", "P4", "P5"])
        // A slot the guide lists twice is one row.
        XCTAssertEqual(ProgrammeLaterOn.programmes(after: first, in: rest + rest).map(\.title),
                       ["P0", "P1", "P2", "P3", "P4", "P5"])
    }

    func testTheRecordingKicker() {
        let live = Recording(id: 1, title: "Australia v England", channel_name: "Fox Cricket", started_at: ms(9, 11),
                             status: "recording", file_size_bytes: nil, duration_sec: 6000, is_partial: nil,
                             ad_detect_status: nil, compress_status: nil, native_status: nil, native_error: nil)
        XCTAssertEqual(RecordingFacts.tvKicker(live, calendar: calendar), "Recording · Wed 9 Dec · 11:00 am")
    }
}
