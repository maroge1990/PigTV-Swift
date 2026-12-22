import XCTest
import UIKit
@testable import PigBase
@testable import PigState
@testable import SportCore
@testable import SportUI

// 1.6.0 item 18 (board CC1Chooser B): Choose a channel is a pop-up card over the page it came from, not a pushed page
// (1.12.0 item 12: the iPad's; the TV has no channel choice outside the player). Rows of one height; the quality buttons are words only, one width, in columns; focus opens on the
// recommended row's best quality, and Down or Up into a row lands on its first button.
final class SportChannelCardTests: XCTestCase {
    private typealias Rules = SportChannelCardRules
    private typealias Position = SportChannelCardRules.Position

    private func copy(_ id: String, _ name: String, _ label: MeasuredQuality.Label? = nil, fps: Int? = nil) -> SportEventChannel {
        SportEventChannel(sourceId: 1, rawID: id, name: name, quality: nil,
                          measured: label.map { MeasuredQuality(label: $0, fps: fps) })
    }

    /// 1.12.0 (item 12, Q7 B, Mark): Select on a game plays the best feed at once; no "Choose a channel" pop-up on the
    /// TV, from a card's hold menu or a cricket lead (before: item 18's pop-up card opened from both). iPhone and iPad
    /// keep theirs, and the card stays the iPad's.
    func testTheTVOffersNoChannelChoiceOnTheWatchPath() throws {
        XCTAssertFalse(SportPage.offersChoice(tv: true), "the player's Quality list is the TV's only choice")
        XCTAssertTrue(SportPage.offersChoice(tv: false), "iPhone and iPad keep Choose a channel")
        // The two ways in ask the rule, and the TV's page presentation never draws the card.
        let card = try SourceFiles.text("SportGameCard.swift")
        let cricket = try SourceFiles.text("CricketPageView.swift")
        XCTAssertTrue(card.contains("hold.watchAnother, SportPage.offersChoice"))
        XCTAssertTrue(cricket.contains("SportPage.offersChoice"))
        let pages = try SourceFiles.text("SportPages.swift")
        XCTAssertFalse(pages.contains(".pigPopUpPresentation()"), "the TV's pop-up channel card")
    }

    /// 1.12.0 (item 10, Mark): the sport event page is removed: nothing in the app opened it, only the UI-test screen
    /// "sport-event". Before this change `SportPage.details` existed and both files drew `SportEventDetails`.
    func testTheSportEventPageIsGone() throws {
        XCTAssertNil(SportPage(rawValue: "details"), "Choose a channel is the only Sport page left")
        for name in ["SportPages.swift", "PigTVApp.swift"] {
            let text = try SourceFiles.text(name)
            XCTAssertFalse(text.contains("SportEventDetails"), "\(name): the event page is still drawn")
            XCTAssertFalse(text.contains("\"sport-event\""), "\(name): its UI-test screen is still there")
        }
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
            XCTAssertEqual(Mirror(reflecting: button).children.compactMap(\.label), ["id", "title", "copy", "starts"],
                           "a quality button carries its words only, no icon")
            XCTAssertFalse(button.title.contains("▶"))
        }

        // One width: the widest label's, the same for every button of every row.
        let width = Rules.buttonWidth(widest: 141.3, columns: 3, room: 640, gap: 16)
        XCTAssertEqual(width, 142)
        // More buttons than fit at that width: the width holds (the row scrolls sideways), labels never shrink.
        XCTAssertEqual(Rules.buttonWidth(widest: 141.3, columns: 6, room: 640, gap: 16), 142)
    }

    /// Codex round 1 (item 18): with six qualities on a row, each label got a sixth of the columns' room (about 45 pt)
    /// and "1080 · 50" was cut short even at the smallest scale. The one width never goes below the widest label at
    /// `minimumScale`; that row's buttons then scroll sideways inside the card.
    func testSixQualitiesNeverCutALabelShort() {
        let font = UIFont.systemFont(ofSize: 26, weight: .semibold)
        let widest = ceil(("1080 · 50" as NSString).size(withAttributes: [.font: font]).width)
        // The TV card's label room for six columns: 640 pt less each button's 24 pt padding either side.
        let room: CGFloat = 640 - 6 * 2 * 24
        let width = Rules.buttonWidth(widest: widest, columns: 6, room: room, gap: 16)
        XCTAssertGreaterThanOrEqual(width, widest, "\(width) pt cuts \"1080 · 50\" (\(widest) pt) short")
        let block = Rules.blockWidth(labelWidth: width, count: 6, padding: 24, gap: 16)
        XCTAssertTrue(Rules.overflows(block: block, room: 640), "the six-quality row scrolls sideways")
        XCTAssertFalse(Rules.overflows(block: Rules.blockWidth(labelWidth: width, count: 3, padding: 24, gap: 16), room: 640))
    }

    /// Codex round 1 (item 18): two airings of one channel, quality and action were spoken alike; the start is said
    /// again, as the old picker's chips did.
    func testTwoAiringsAreSpokenApart() {
        let first = Rules.spokenLabel(name: "Fox Cricket", quality: "720p, 50 frames per second", starts: nil,
                                      action: .wait, scheduled: false)
        let later = Rules.spokenLabel(name: "Fox Cricket", quality: "720p, 50 frames per second", starts: "8:30 pm",
                                      action: .wait, scheduled: false)
        XCTAssertNotEqual(first, later)
        XCTAssertTrue(later.hasSuffix(", starts 8:30 pm"), later)
        XCTAssertEqual(Rules.spokenLabel(name: "Fox Cricket", quality: nil, starts: nil, action: .play, scheduled: false),
                       "Watch on Fox Cricket")
    }

    /// More rows than fit: the list shows six and scrolls inside the card (its header stays).
    func testTheListScrollsPastSixRows() {
        XCTAssertEqual(Rules.listHeight(rows: 4, rowHeight: 96, spacing: 12, room: 16), 4 * 96 + 3 * 12 + 32)
        XCTAssertEqual(Rules.listHeight(rows: 9, rowHeight: 96, spacing: 12, room: 16),
                       Rules.listHeight(rows: 6, rowHeight: 96, spacing: 12, room: 16))
    }
}
