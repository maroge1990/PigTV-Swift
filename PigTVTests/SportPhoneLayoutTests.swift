import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

// D-44 (R5-Front-iPhone, Apple 139): the iPhone front page's words from C-R (`sport-front-0427.json`: Liverpool and
// Chelsea live, Piastri and Arsenal next, three follows with nothing in 72 hours; Football, Motorsport and Basketball
// with games). Before Apple 139 the iPhone drew the earlier tiles-and-hero-band page.
final class SportPhoneLayoutTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }

    private func now(_ f: SportFront) -> Date { Date(timeIntervalSince1970: f.now / 1000) }

    /// #254 (Mark, 8 Nov: the short score in the middle): a cricket score filled the iPhone card and squeezed both names.
    func testALongScoreIsShortenedAndTheRestMovesUnderIt() {
        XCTAssertEqual(SportScoreText.split("245/6 (48.2)").main, "245/6")
        XCTAssertEqual(SportScoreText.split("245/6 (48.2)").detail, "48.2 ov")
        XCTAssertEqual(SportScoreText.split("330/4 (90 ov)").detail, "90 ov")
        XCTAssertEqual(SportScoreText.split("9.6 (60)").main, "60", "AFL: the total points")
        XCTAssertEqual(SportScoreText.split("9.6 (60)").detail, "9.6")
        XCTAssertEqual(SportScoreText.split("3").main, "3")
        XCTAssertNil(SportScoreText.split("3").detail)
        // #378: the player's card keeps every innings of both sides and leaves the brackets out.
        XCTAssertEqual(SportScoreText.card("284 & 206 (86.5 ov) – 390 & 314/6d"), "284 & 206 – 390 & 314/6d")
        XCTAssertEqual(SportScoreText.card("99 & 295 (107.1 ov) (f/o) – 429"), "99 & 295 – 429")
        XCTAssertEqual(SportScoreText.card("9.6 (60) – 7.5 (47)"), "60 – 47")
        XCTAssertEqual(SportScoreText.card("2 – 1"), "2 – 1")
        let cricket = SportScoreText.short(["245/6 (48.2)", "180/3 (31.4)"])
        XCTAssertEqual(cricket.main, "245/6–180/3")
        XCTAssertEqual(cricket.detail, "48.2 ov – 31.4 ov")
        XCTAssertEqual(SportScoreText.short(["329", "330/4 (90 ov)"]).detail, "90 ov")
        XCTAssertNil(SportScoreText.short(["2", "1"]).detail)
        XCTAssertEqual(SportScoreText.short(["9.6 (60)", "7.5 (47)"]).main, "60–47")
    }
}
