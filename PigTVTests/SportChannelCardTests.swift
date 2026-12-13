import XCTest
@testable import PigTV

// 1.6.0 item 18 (board CC1Chooser B): on Apple TV, Choose a channel is a pop-up card over the page it came from, not a
// pushed page. Rows of one height; the quality buttons are words only, one width, in columns; focus opens on the
// recommended row's best quality, and Down or Up into a row lands on its first button.
final class SportChannelCardTests: XCTestCase {
    private typealias Rules = SportChannelCardRules
    private typealias Position = SportChannelCardRules.Position

    private func copy(_ id: String, _ name: String, _ label: MeasuredQuality.Label? = nil, fps: Int? = nil) -> SportEventChannel {
        SportEventChannel(sourceId: 1, rawID: id, name: name, quality: nil,
                          measured: label.map { MeasuredQuality(label: $0, fps: fps) })
    }

    /// Bug (item 18): Choose a channel was a full-screen page pushed over the Sport screen. On the TV it is the pop-up
    /// card; the event page, and the touch apps' picker, stay pages.
    func testChooseAChannelIsAPopUpCardOnTheTVOnly() {
        XCTAssertEqual(SportPage.channels.style(tv: true), .popUp)
        XCTAssertEqual(SportPage.channels.style(tv: false), .page, "iPhone and iPad keep the page")
        XCTAssertEqual(SportPage.details.style(tv: true), .page)
    }

    /// Focus opens on the recommended (first) row's best quality, so Select plays at once.
    func testFocusOpensOnTheRecommendedRowsFirstQuality() {
        XCTAssertEqual(Rules.initial(enabled: [[true, true, true], [true], [true, true]]), Position(row: 0, column: 0))
        // A copy whose airing ended cannot take focus: the next one in the row does.
        XCTAssertEqual(Rules.initial(enabled: [[false, true], [true]]), Position(row: 0, column: 1))
        XCTAssertNil(Rules.initial(enabled: []))
    }

    /// Down from any column lands on the next row's first button (not the nearest one); Up into the recommended row
    /// returns to its best quality; Left and Right stay where they went.
    func testDownFromTheThirdColumnLandsOnTheNextRowsFirstButton() {
        let enabled = [[true, true, true], [true, true, true], [true]]
        XCTAssertEqual(Rules.settle(from: Position(row: 0, column: 2), to: Position(row: 1, column: 2), enabled: enabled),
                       Position(row: 1, column: 0))
        XCTAssertEqual(Rules.settle(from: Position(row: 0, column: 2), to: Position(row: 1, column: 1), enabled: enabled),
                       Position(row: 1, column: 0))
        XCTAssertEqual(Rules.settle(from: Position(row: 1, column: 2), to: Position(row: 0, column: 2), enabled: enabled),
                       Position(row: 0, column: 0), "Up into the recommended row: its best quality")
        XCTAssertEqual(Rules.settle(from: Position(row: 1, column: 0), to: Position(row: 1, column: 1), enabled: enabled),
                       Position(row: 1, column: 1), "Right within a row stays")
        XCTAssertEqual(Rules.settle(from: nil, to: Position(row: 0, column: 0), enabled: enabled), Position(row: 0, column: 0))
    }

    /// The buttons are words only (no ▶ or other icon), best first, "Other" last; a channel in one unknown quality has
    /// one "Watch". Every button of the card has one width, the widest label's.
    func testQualityButtonsAreWordsOnlyAndOneWidth() {
        let groups = ChannelGrouping.group([
            copy("w1", "Willow Cricket", .hd, fps: 25), copy("w2", "Willow Cricket", .hd, fps: 30), copy("w3", "Willow Cricket"),
            copy("x", "Willow Cricket Extra", .hd, fps: 25),
            copy("f", "Fox Cricket"),
        ])
        let rows = groups.map { Rules.buttons($0) }
        XCTAssertEqual(rows.map { $0.map(\.title) }, [["720 · 30", "720 · 25", "Other"], ["720 · 25"], ["Watch"]])
        XCTAssertEqual(rows[0].map(\.copy.rawID), ["w2", "w1", "w3"], "each button acts on its own copy, as the picker's chips")
        for button in rows.joined() {
            XCTAssertEqual(Mirror(reflecting: button).children.compactMap(\.label), ["id", "title", "copy"],
                           "a quality button carries its words only, no icon")
            XCTAssertFalse(button.title.contains("▶"))
        }

        // One width: the widest label's, the same for every button of every row.
        let width = Rules.buttonWidth(widest: 141.3, columns: 3, room: 640, gap: 16)
        XCTAssertEqual(width, 142)
        // More buttons than fit at that width: all shrink to one share together.
        XCTAssertEqual(Rules.buttonWidth(widest: 141.3, columns: 6, room: 640, gap: 16), 93)
    }

    /// More rows than fit: the list shows six and scrolls inside the card (its header stays).
    func testTheListScrollsPastSixRows() {
        XCTAssertEqual(Rules.listHeight(rows: 4, rowHeight: 96, spacing: 12, room: 16), 4 * 96 + 3 * 12 + 32)
        XCTAssertEqual(Rules.listHeight(rows: 9, rowHeight: 96, spacing: 12, room: 16),
                       Rules.listHeight(rows: 6, rowHeight: 96, spacing: 12, room: 16))
    }
}
