import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigState
@testable import PlayerCore

/// 1.12.0 (item 5; Q7 B, Q9 C, S17; Mark 15 Dec 2026): the Apple TV live sport card's Quality button and the list that
/// rises above it. The disc shows the feed playing; each row reads quality first ("4K · 50 fps", "HD 1080", "Quality
/// unknown") with the channel's name under it and no number; ✓ marks the feed playing (Fable review 1, B0 panel 8: not the
/// word "Playing"); a feed chosen there is kept for the game. Fails before: `PlayerQualityList` and `PlayerQualityLayout`
/// did not exist (the TV reached the game's channels only through the switcher's This game pill).
final class PlayerQualityListTests: XCTestCase {
    func testTheDiscShowsTheFeedPlaying() {
        XCTAssertEqual(PlayerQualityList.disc(measured: nil, channelName: "Optus Sport 1", decodedHeight: 2160), "4K")
        XCTAssertEqual(PlayerQualityList.disc(measured: MeasuredQuality(label: .fhd, fps: 50), channelName: "Optus Sport 4K",
                                              decodedHeight: 0), "HD", "the measure beats the name")
        XCTAssertEqual(PlayerQualityList.disc(measured: nil, channelName: "Kayo UHD", decodedHeight: 0), "4K")
    }

    func testARowReadsQualityFirstWithTheChannelUnder() {
        let best = PlayerQualityList.row(measured: MeasuredQuality(label: .uhd, fps: 50), channelName: "Optus Sport 4K", playing: false)
        XCTAssertEqual(best, PlayerQualityList.Row(title: "4K · 50 fps", detail: "Optus Sport 4K", checked: false))
        XCTAssertEqual(PlayerQualityList.row(measured: MeasuredQuality(label: .fhd), channelName: "Optus Sport 1", playing: true),
                       PlayerQualityList.Row(title: "HD 1080", detail: "Optus Sport 1", checked: true))
        XCTAssertEqual(PlayerQualityList.row(measured: MeasuredQuality(label: .hd), channelName: "Backup", playing: false).title,
                       "HD 720")
        let unknown = PlayerQualityList.row(measured: nil, channelName: "Kayo 1", playing: false)
        XCTAssertEqual(unknown.title, "Quality unknown", "nothing says the quality")
        XCTAssertEqual(unknown.detail, "Kayo 1", "the channel's name alone: no number")
    }

    func testOnlyTheFeedPlayingIsTicked() {
        let names = ["Optus Sport 4K", "Optus Sport 1", "Optus Sport 1 Backup"]
        let rows = names.map { PlayerQualityList.row(measured: nil, channelName: $0, playing: $0 == "Optus Sport 1") }
        XCTAssertEqual(rows.map(\.checked), [false, true, false])
        XCTAssertFalse(rows.contains { $0.title == "Playing" || $0.detail.contains("Playing") }, "✓, never the word")
    }

    func testTheFeedsAreTheGamesChannelsAndAFallbackPlayingIsListedFirst() {
        XCTAssertEqual(PlayerQualityList.feeds(["a", "b", "c"], playing: "b") { $0 }, ["a", "b", "c"])
        XCTAssertEqual(PlayerQualityList.feeds(["a", "b"], playing: "z") { $0 }, ["z", "a", "b"], "#348: a fallback is ticked first")
        XCTAssertEqual(PlayerQualityList.feeds([], playing: "z") { $0 }, ["z"], "one feed: the list shows the one playing")
    }

    /// 1.18.1 (#399 item 4, Q6 A: a single feed is not a choice): the Quality button is a choice (focus, a list) only with
    /// more than one feed, on the Apple TV and the iPad; a single feed shows its quality only. Fails before: `isChoice` did
    /// not exist and both players opened a one-row list.
    func testASingleFeedIsNotAChoice() {
        XCTAssertFalse(PlayerQualityList.isChoice(PlayerQualityList.feeds([], playing: "z") { $0 }), "one feed: quality only")
        XCTAssertFalse(PlayerQualityList.isChoice(PlayerQualityList.feeds(["z"], playing: "z") { $0 }))
        XCTAssertTrue(PlayerQualityList.isChoice(PlayerQualityList.feeds(["a", "b"], playing: "a") { $0 }))
        XCTAssertTrue(PlayerQualityList.isChoice(PlayerQualityList.feeds(["a"], playing: "z") { $0 }),
                      "#348: a fallback playing beside the game's feed is two to choose from")
    }

    /// #399 item 4: both players ask the rule above: the TV's card makes Quality inert, the iPad's circle opens nothing.
    /// A scan of its own so it skips where the sources are not (Xcode Cloud, #411).
    func testBothPlayersAskWhetherQualityIsAChoice() throws {
        let tv = try SourceFiles.text("CustomPlayer.swift")
        XCTAssertTrue(tv.contains("qualityChoice: PlayerQualityList.isChoice(qualityFeeds)"), "the TV card's Quality")
        XCTAssertTrue(tv.contains("guard PlayerQualityList.isChoice(qualityFeeds) else { return }"), "the TV opens no list")
        let pad = try SourceFiles.text("PadPlayerChrome.swift")
        XCTAssertTrue(pad.contains("let choice = PlayerQualityList.isChoice(qualityFeeds)"), "the iPad's Quality")
        XCTAssertTrue(pad.contains(".disabled(!choice)"), "the iPad's circle takes no focus or tap")
    }

    func testTheListOpensOnTheFeedPlayingAndStopsAtItsEnds() {
        XCTAssertEqual(PlayerQualityList.openingRow(["a", "b", "c"], playing: "b"), 1)
        XCTAssertEqual(PlayerQualityList.openingRow(["a", "b"], playing: "z"), 0)
        XCTAssertEqual(PlayerQualityList.step(0, by: -1, count: 3), 0)
        XCTAssertEqual(PlayerQualityList.step(2, by: 1, count: 3), 2)
        XCTAssertEqual(PlayerQualityList.step(1, by: 1, count: 3), 2)
    }

    func testALongListShowsFiveRowsWithTheRemotesAmongThem() {
        XCTAssertEqual(PlayerQualityList.window(cursor: 1, count: 3), 0..<3)
        for cursor in 0..<12 {
            let window = PlayerQualityList.window(cursor: cursor, count: 12)
            XCTAssertEqual(window.count, PlayerQualityLayout.maxRows)
            XCTAssertTrue(window.contains(cursor), "\(cursor): \(window)")
            XCTAssertGreaterThanOrEqual(window.lowerBound, 0)
            XCTAssertLessThanOrEqual(window.upperBound, 12)
        }
    }

    /// The list rises above the Quality button: over the card, about the button's centre, inside the card's width.
    func testTheListRisesAboveTheQualityButton() {
        let layout = PlayerQualityLayout.self
        for count in 3...6 {
            let left = layout.left(button: 2, of: count)
            let centre = PlayerInfoGrid.buttonLeft(2, of: count) + PlayerInfoGrid.buttonCell / 2
            XCTAssertLessThanOrEqual(left, centre)
            XCTAssertGreaterThanOrEqual(left + layout.width, centre, "over the button")
            XCTAssertLessThanOrEqual(left + layout.width, PlayerInfoGrid.buttonsRight, "inside the card's right inset")
        }
        XCTAssertLessThan(layout.bottom, PlayerInfoGrid.card.minY, "above the card")
        XCTAssertGreaterThan(layout.bottom - layout.height(rows: layout.maxRows), 60, "five rows stay on the screen")
        XCTAssertGreaterThan(layout.rowDimming, 0.35, "a darker row fill than a switcher peek's")
    }

    /// Codex R1 #8: a feed's row carries the server's label for it, so the player reads as the Record pop-up does (a
    /// plain channel name with a server quality was "Quality unknown" in the player and "HD 1080" in Record).
    func testARowReadsTheServersQualityAsRecordDoes() {
        let row = PlayerQualityList.row(measured: nil, server: .fhd, channelName: "Fox League", playing: false)
        XCTAssertEqual(row.title, "HD 1080")
        XCTAssertEqual(row.title, FeedQualityLabel.lines(measured: nil, server: .fhd, channelName: "Fox League").title,
                       "the Record pop-up's words")
        XCTAssertEqual(PlayerQualityList.row(measured: MeasuredQuality(label: .hd), server: .uhd, channelName: "Kayo UHD",
                                             playing: false).title, "HD 720", "the measure first")
    }

    /// Codex R1 #8: Select on the row already ticked (the feed playing, perhaps one the step-down reached) keeps it for
    /// the game, with no switch. Before, the list closed before saving it.
    func testChoosingTheFeedPlayingStillKeepsIt() {
        var kept: [String: String] = [:]
        XCTAssertFalse(PlayerQualityList.choose("1:702", playing: "1:702", forEvents: ["game-1"], in: &kept), "no switch")
        XCTAssertEqual(kept["game-1"], "1:702", "but the choice is kept")
        XCTAssertTrue(PlayerQualityList.choose("1:701", playing: "1:702", forEvents: ["game-1"], in: &kept), "another feed plays")
        XCTAssertEqual(kept["game-1"], "1:702", "1.12.0 Codex V1: not kept until its switch is accepted")
    }

    /// 1.12.0 Codex V1: another feed is kept only once its switch is accepted. Select on a feed whose airing of the game
    /// has ended is refused (`AppModel.switchFeed`), and the game's kept feed stays as it was, so the next Watch never
    /// plays the refused one. Before, `choose` saved it before the switch was checked.
    func testARefusedFeedIsNeverKept() throws {
        var kept: [String: String] = ["game-1": "1:702"]
        XCTAssertTrue(PlayerQualityList.choose("2:88", playing: "1:702", forEvents: ["game-1", "event-1"], in: &kept))
        XCTAssertEqual(kept, ["game-1": "1:702"], "nothing saved before the switch is checked")
        let player = try SourceFiles.text("CustomPlayer.swift")
        XCTAssertTrue(player.contains("app.switchFeed(to: target) { PlayerQualityList.keep(target.id, forEvents: games, in: &app.chosenFeeds) }"),
                      "the Quality list keeps another feed only when its switch's play is made")
        XCTAssertFalse(player.contains("if app.switchFeed(to: target) {"), "Codex V2: never on the switch being queued")
    }

    /// Q7 B: a choice made in the player's Quality list is kept for that game, under every id the game is known by.
    func testAChosenFeedIsKeptForItsGame() {
        var kept: [String: String] = ["game-2": "1:pos_9"]
        PlayerQualityList.keep("1:pos_4", forEvents: ["game-1", "event-1", ""], in: &kept)
        XCTAssertEqual(kept["game-1"], "1:pos_4")
        XCTAssertEqual(kept["event-1"], "1:pos_4")
        XCTAssertNil(kept[""], "an empty id is never a key")
        XCTAssertEqual(kept["game-2"], "1:pos_9", "another game keeps its own")
        PlayerQualityList.keep("1:pos_3", forEvents: ["game-1"], in: &kept)
        XCTAssertEqual(kept["game-1"], "1:pos_3", "the latest choice wins")
    }

    /// 1.12.0 Codex V3: a Quality switch waiting for Start over's release keeps its feed only when `beginPlayback` took
    /// it (not one the guide now draws as a heading, nor one refused for any other reason). Before, the deferred switch
    /// kept it just before `beginPlayback` checked.
    func testADeferredSwitchKeepsItsFeedOnlyWhenItsPlayIsMade() throws {
        let app = try SourceFiles.text("AppModel.swift")
        XCTAssertEqual(app.components(separatedBy: "app.madeSwitch(to: channel, onSwitch)").count - 1, 2,
                       "both deferred paths keep it after beginPlayback")
        XCTAssertTrue(app.contains("guard currentPlayback?.channel.id == channel.id else { return }"),
                      "only when the switch's channel is the one now playing")
        // Codex V4: each call comes right after its beginPlayback, never before it.
        let after = #"app\.beginPlayback\(channel, origin: origin, airing: airing\)\s*\n\s*app\.madeSwitch\(to: channel, onSwitch\)"#
        XCTAssertEqual(app.ranges(of: try Regex(after)).count, 2, "kept only after beginPlayback has taken the channel")
    }
}
