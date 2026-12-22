import XCTest
@testable import GuideCore
@testable import PigBase

/// 1.12.0 (item 8, T3 = Q1 B; Fable review 1): the Apple TV's channel card, a pop-up in the 1120 Record family. Before
/// 1.12.0 the TV pushed the channel page (hero, UP NEXT, the days); the card's view did not exist, so the scans here fail
/// on the old code.
final class GuideTVChannelCardTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func programme(_ title: String, _ start: Date, _ end: Date) -> GuideProgramme {
        GuideProgramme(title: title, description: nil, startTime: start.timeIntervalSince1970 * 1000,
                       endTime: end.timeIntervalSince1970 * 1000)
    }

    func testTheCardIsAFixedHeightWithRows64High() {
        XCTAssertEqual(GuideTVCardMetrics.width, 1120, "the Record pop-up family's width")
        XCTAssertEqual(GuideTVCardMetrics.channelHeight, 900, "a fixed height: the list scrolls inside")
        XCTAssertEqual(GuideTVCardMetrics.row, 64, "N3: rows 64 high")
        XCTAssertGreaterThanOrEqual(GuideTVCardMetrics.timeColumn, 120, "\"10:30 pm\" at 23 pt fits the fixed time column")
    }

    /// On now is its own block; the rest come under "Later today", "Tomorrow", then the next days' headings, in order.
    func testTheListIsLaterTodayThenADayHeadingPerNextDay() {
        let now = date(15, 19, 40)
        let schedule = GuideChannelCardSchedule.make([
            programme("On now", date(15, 19, 30), date(15, 20)),
            programme("Gruen", date(15, 20), date(15, 20, 30)),
            programme("News", date(15, 21), date(15, 21, 30)),
            programme("Overnight", date(16, 1), date(16, 2)),
            programme("Thursday", date(17, 9), date(17, 10)),
        ], now: now, calendar: calendar)
        let rows = GuideTVChannelCardList.rows(schedule)
        XCTAssertEqual(rows, [.heading("Later today"), .programme(schedule.sections[0].programmes[0]),
                              .programme(schedule.sections[0].programmes[1]), .heading("Tomorrow"),
                              .programme(schedule.sections[1].programmes[0]), .heading("Thu 17 Dec"),
                              .programme(schedule.sections[2].programmes[0])])
        XCTAssertFalse(rows.contains(.programme(schedule.onNow!)), "on now is the block above the list, not a row")
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "each row its own identity")
    }

    func testTheBlockOnNowShowsItsProgress() {
        let show = programme("On now", date(15, 19, 30), date(15, 20))
        XCTAssertEqual(GuideTVChannelCardList.progress(show, now: date(15, 19, 45)), 0.5, accuracy: 0.001)
        XCTAssertEqual(GuideTVChannelCardList.progress(show, now: date(15, 19)), 0)
        XCTAssertEqual(GuideTVChannelCardList.progress(show, now: date(15, 21)), 1)
    }

    /// The header's buttons are one width, words only, right of the name; rows keep the times in one column and the rose
    /// mark top-right; the host draws the card for `.channelCard` (Menu is the pop-up cover's).
    func testTheCardsButtonsRowsAndHost() throws {
        let code = try SourceFiles.text("GuideTVCards.swift")
        guard let start = code.range(of: "struct GuideTVChannelCard: View"),
              let end = code.range(of: "\nstruct ", range: start.upperBound..<code.endIndex) else {
            return XCTFail("no GuideTVChannelCard")
        }
        let card = String(code[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(card.contains("PigOneWidthRow(spacing:"), "Watch live · Favourite one width")
        XCTAssertTrue(card.contains("FavouriteButton(model: model, channel: model.asChannel(channel), addTitle: \"Favourite\")"))
        XCTAssertTrue(card.contains("PigOneWidthLabel(ProgrammeActions.watchLive)"))
        XCTAssertFalse(card.contains("Image(systemName"), "words only")
        XCTAssertTrue(card.contains("height: CGFloat(GuideTVCardMetrics.channelHeight)"), "a fixed height")
        XCTAssertTrue(card.contains(".frame(height: CGFloat(GuideTVCardMetrics.row))"), "rows 64 high")
        XCTAssertTrue(card.contains(".frame(width: CGFloat(GuideTVCardMetrics.timeColumn)"), "times in a fixed column")
        XCTAssertTrue(card.contains(".overlay(alignment: .topTrailing) {\n                if set { PigRecordingMark("),
                      "the rose mark top-right of the row (N9)")
        XCTAssertTrue(card.contains("ScrollView"), "the list scrolls inside")
        XCTAssertFalse(card.contains("onExitCommand"), "Menu is the pop-up cover's (its close motion)")
        XCTAssertTrue(code.contains("case .channelCard(let channel, let origin):\n            GuideTVChannelCard("),
                      "the TV's pop-up slot draws the channel card")
    }
}
