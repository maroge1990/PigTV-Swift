import XCTest
@testable import PigTV

/// 1.12.1 (FIXES.md items E and F, Mark 17 Dec 2026): a game card's hold menu on the Apple TV and iPad is exactly two
/// rows, no header: Record (Change recording once set) opening the Record pop-up, and Choose quality when more than one
/// feed airs the game now; its pick is kept for the game and Select plays it (`SportFeeds.pick`). Before, the TV showed an
/// unselectable "Record" header, Record this game and More options… (both Record) and no way to pick a feed before playing.
@MainActor
final class SportHoldMenuTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func feed(_ id: String, _ name: String, _ quality: SportQuality?, start: Double = -3600, end: Double = 3600) -> SportEventChannel {
        SportEventChannel(sourceId: 1, rawID: id, name: name, quality: quality,
                          startTime: (now.timeIntervalSince1970 + start) * 1000, endTime: (now.timeIntervalSince1970 + end) * 1000)
    }

    private func event(_ channels: [SportEventChannel]) -> SportEvent {
        SportEvent(id: "e1", title: "Bulls v Lakers", league: "NBA", startTime: (now.timeIntervalSince1970 - 3600) * 1000,
                   endTime: (now.timeIntervalSince1970 + 3600) * 1000, channels: channels)
    }

    func testTheTVAndIPadDrawTwoRowsTheIPhoneKeepsItsMenu() {
        XCTAssertTrue(SportHoldMenu.twoRows(phone: false))
        XCTAssertFalse(SportHoldMenu.twoRows(phone: true))
    }

    func testAGameOnTwoFeedsOffersRecordAndChooseQuality() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        let rows = SportHoldMenu.qualityRows(feeds, event: event(feeds))
        XCTAssertEqual(rows.map(\.title), ["4K", "HD 1080"], "quality first")
        XCTAssertEqual(rows.map(\.channel), ["Kayo 4K", "ESPN HD"], "the channel's name under it")
        let items: [ProgrammeMenuItem] = [.recordThis(game: true), .moreOptions]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: rows), [.record, .chooseQuality])
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: rows).map(\.title), ["Record", "Choose quality"])
    }

    func testASingleFeedOffersRecordOnly() {
        let feeds = [feed("a", "Kayo 4K", .uhd)]
        let rows = SportHoldMenu.qualityRows(feeds, event: event(feeds))
        XCTAssertEqual(SportHoldMenu.rows(recordItems: [.recordThis(game: true), .moreOptions], qualityRows: rows), [.record])
    }

    func testAScheduledGameSaysChangeRecordingOnce() {
        let items: [ProgrammeMenuItem] = [.changeRecording(status: "Recording scheduled"), .moreOptions]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: []), [.changeRecording])
        XCTAssertEqual(SportHoldMenu.Row.changeRecording.title, "Change recording")
    }

    func testNothingToRecordLeavesOnlyTheQualityChoice() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: [], qualityRows: SportHoldMenu.qualityRows(feeds, event: event(feeds))),
                       [.chooseQuality], "ended or being cancelled: no Record row")
    }

    /// Codex 1.12.1 R2: a pick whose feed has gone off air by the time the play starts keeps nothing (the play then does
    /// not start, never on another feed); one still airing is kept for the game and its card id.
    func testAPickIsKeptOnlyWhileItsFeedStillAirs() {
        let ending = feed("a", "Kayo 4K", .uhd, start: -3600, end: 10)
        let feeds = [ending, feed("b", "ESPN HD", .fhd)]
        var chosen: [String: String] = [:]
        XCTAssertFalse(SportHoldMenu.keep(ending, event: event(feeds), gameID: "card1", now: now.addingTimeInterval(20), in: &chosen))
        XCTAssertTrue(chosen.isEmpty, "nothing kept for a feed off air")
        XCTAssertTrue(SportHoldMenu.keep(ending, event: event(feeds), gameID: "card1", now: now, in: &chosen))
        XCTAssertEqual(chosen["e1"], ending.id)
        XCTAssertEqual(chosen["card1"], ending.id)
        // 1.16.0: tf/648 and tf/651 failed here, the Cloud skip read as an empty file
        guard let source = SourceFiles.textIfAvailable("SportHoldMenu.swift") else { return }
        XCTAssertTrue(source.contains("guard SportHoldMenu.keep(feed, event: event, gameID: gameID, now: max(Date(), clock), in: &app.chosenFeeds) else { return }"),
                      "checked again inside the play kept for after the card")
        XCTAssertTrue(source.contains(".focused($focus, equals: feedID)"), "focus follows the feed, not the row position")
        XCTAssertTrue(source.contains("id: \\.feed.id) { item in"), "rows keyed by their feed")
        XCTAssertTrue(source.contains("app.playSportEvent(event, channel: feed, origin: SportFrontView.origin, withinAiring: true)"),
                      "the play names the chosen feed, never another")
    }

    func testOnlyFeedsAiringNowAreListed() {
        let later = feed("c", "Fox 4K", .uhd, start: 1800, end: 7200)
        let feeds = [feed("a", "Kayo HD", .fhd), later]
        XCTAssertEqual(SportHoldMenu.feedsOnAir(event(feeds), now: now).map(\.rawID), ["a"])
    }

    func testThePickIsKeptForTheGameAndSelectPlaysIt() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        let shown = event(feeds)
        XCTAssertEqual(SportHoldMenu.current(feeds, event: shown, kept: nil, now: now), 0, "the ✓ starts on the best")
        var kept: [String: String] = [:]
        PlayerQualityList.keep(feeds[1].id, forEvents: SportHoldMenu.keptIDs(event: shown, gameID: "g1"), in: &kept)
        XCTAssertEqual(kept, ["e1": feeds[1].id, "g1": feeds[1].id])
        XCTAssertEqual(SportFeeds.pick(shown, kept: kept[shown.id], now: now)?.feed.id, feeds[1].id, "Select plays the pick")
        XCTAssertEqual(SportHoldMenu.current(feeds, event: shown, kept: kept[shown.id], now: now), 1, "the ✓ follows it")
        XCTAssertEqual(SportHoldMenu.keptIDs(event: shown, gameID: nil), ["e1"])
    }

    /// The card's menu draws these rows on the TV and iPad with no "Record" section header.
    func testTheCardMenuUsesTheTwoRows() throws {
        let card = try SourceFiles.text("SportGameCard.swift")
        let start = try XCTUnwrap(card.range(of: "struct SportCardMenu: View {")).upperBound
        let end = try XCTUnwrap(card.range(of: "private struct SportListingMenu")).lowerBound
        let menu = String(card[start..<end])
        let two = try XCTUnwrap(menu.range(of: "if let shown, SportHoldMenu.twoRowsHere {"))
        let phone = try XCTUnwrap(menu.range(of: "} else if let shown {"))
        let twoRows = String(menu[two.upperBound..<phone.lowerBound])
        XCTAssertTrue(twoRows.contains("SportHoldMenu.rows(recordItems: items, qualityRows: quality)"))
        XCTAssertTrue(twoRows.contains("flow.record(shown, game: game, team: team, card: card)"), "Record opens the pop-up")
        XCTAssertTrue(twoRows.contains("presenter?.open(shown, .quality"), "Choose quality opens the list")
        XCTAssertFalse(twoRows.contains("Section("), "no header row")
        XCTAssertFalse(twoRows.contains(".channels"), "no channel pop-up")
    }
}
