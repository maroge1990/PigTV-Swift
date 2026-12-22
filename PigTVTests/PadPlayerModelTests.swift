import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import RecordingsUI
@testable import SportCore

/// App 1.10.0 (SPEC-1.10.0, iPad parity part 3: the players): the iPad card's grid, the lists' row counts (P6), the
/// buttons each card has (P2, P3), the Quality circle (P2) and the tap rules (P1). Pure: `PadPlayerModel.swift`.
final class PadPlayerModelTests: XCTestCase {
    /// The two sizes the spec gives numbers for.
    private let landscape13 = CGSize(width: 1376, height: 1032)
    private let portrait11 = CGSize(width: 820, height: 1180)
    /// The other two (bottom-pinned, same margins, stretched to the width).
    private let portrait13 = CGSize(width: 1032, height: 1376)
    private let landscape11 = CGSize(width: 1180, height: 820)

    // MARK: Card (Layout)

    func testTheCardSitsWhereTheSpecPutsIt() {
        XCTAssertEqual(PadPlayerLayout.card(in: landscape13), CGRect(x: 24, y: 816, width: 1328, height: 192))
        XCTAssertEqual(PadPlayerLayout.card(in: portrait11), CGRect(x: 16, y: 876, width: 788, height: 280))
    }

    func testTheOtherSizesKeepTheMarginsAndStretch() {
        XCTAssertEqual(PadPlayerLayout.card(in: portrait13), CGRect(x: 16, y: 1072, width: 1000, height: 280))
        XCTAssertEqual(PadPlayerLayout.card(in: landscape11), CGRect(x: 24, y: 604, width: 1132, height: 192))
    }

    func testTheCardIsInsideTheScreenEveryWay() {
        for screen in [landscape13, portrait11, portrait13, landscape11] {
            let card = PadPlayerLayout.card(in: screen)
            XCTAssertTrue(CGRect(origin: .zero, size: screen).contains(card), "\(screen): \(card)")
        }
    }

    func testFiveButtonsStartAtX824InTheLandscapeCardAndCentreUpright() {
        let layout = PadPlayerLayout.self
        XCTAssertEqual(layout.buttonLeft(0, of: 5, cardWidth: 1328, .landscape), 824)
        XCTAssertEqual(layout.buttonLeft(4, of: 5, cardWidth: 1328, .landscape), 824 + 4 * 96)
        // Fewer close up to the same right edge.
        XCTAssertEqual(layout.buttonLeft(2, of: 3, cardWidth: 1328, .landscape) + layout.buttonCell, 1288)
        // Upright: centred in the second tier.
        let first = layout.buttonLeft(0, of: 5, cardWidth: 788, .portrait)
        let last = layout.buttonLeft(4, of: 5, cardWidth: 788, .portrait) + layout.buttonCell
        XCTAssertEqual(first, 788 - last)
    }

    func testTheCellsAreTheTVsTightGrid() {
        XCTAssertEqual(PadPlayerLayout.buttonCell, 80)
        XCTAssertEqual(PadPlayerLayout.buttonPitch, 96)
        XCTAssertEqual(PadPlayerLayout.buttonCircle, 52)
        XCTAssertEqual(PadPlayerLayout.buttonLabel, 12)
    }

    func testTheIdentityStopsBeforeTheButtonsInLandscape() {
        XCTAssertEqual(PadPlayerLayout.identity(cardWidth: 1328, .landscape), 24...784)
        XCTAssertEqual(PadPlayerLayout.identity(cardWidth: 788, .portrait), 24...764)
    }

    func testTheSportBarIsWhereTheSpecPutsIt() {
        XCTAssertEqual(PadPlayerLayout.liveProgress(cardWidth: 1328, .landscape, next: false).bar, 144...1160)
        XCTAssertEqual(PadPlayerLayout.liveProgress(cardWidth: 788, .portrait, next: false).bar, 144...644)
    }

    func testTheGeneralRowKeepsNextAtTheRight() throws {
        for (width, way) in [(CGFloat(1328), PadPlayerLayout.Orientation.landscape), (788, .portrait)] {
            let row = PadPlayerLayout.liveProgress(cardWidth: width, way, next: true)
            let next = try XCTUnwrap(row.next)
            XCTAssertEqual(next.upperBound, width - 24)
            XCTAssertLessThan(row.bar.upperBound, row.live.lowerBound)
            XCTAssertLessThan(row.live.upperBound, next.lowerBound)
        }
    }

    func testARecordingsBarIsCentredWithoutSlotsAndKeepsItsLengthWithThem() {
        let plain = PadPlayerLayout.recordingProgress(cardWidth: 1328, .landscape, slots: 0)
        XCTAssertEqual((plain.bar.lowerBound + plain.bar.upperBound) / 2, 664)
        let two = PadPlayerLayout.recordingProgress(cardWidth: 1328, .landscape, slots: 2)
        XCTAssertEqual(two.slots.count, 2)
        XCTAssertEqual(two.slots.last?.upperBound, 1304)
        XCTAssertLessThan(two.remaining.upperBound, two.slots[0].lowerBound)
    }

    func testTheTransportSitsMidPictureOr120AboveItUpright() {
        XCTAssertEqual(PadPlayerLayout.transportCentre(in: landscape13), CGPoint(x: 688, y: 516))
        XCTAssertEqual(PadPlayerLayout.transportCentre(in: portrait11), CGPoint(x: 410, y: 470))
        XCTAssertEqual(PadPlayerLayout.skipSeconds, 10)
    }

    // MARK: Lists (P6)

    func testRowsFromTheHeightAvailable() {
        XCTAssertEqual(PadPlayerList.visibleRows(in: landscape13, count: 20), 5, "13-inch landscape")
        XCTAssertEqual(PadPlayerList.visibleRows(in: portrait11, count: 20), 8, "11-inch upright")
        XCTAssertEqual(PadPlayerList.visibleRows(in: portrait13, count: 20), 8, "capped at 8")
        XCTAssertEqual(PadPlayerList.visibleRows(in: portrait11, count: 3), 3, "fewer when fewer games")
        XCTAssertEqual(PadPlayerList.visibleRows(in: portrait11, count: 0), 0)
        XCTAssertTrue(PadPlayerList.scrolls(in: landscape13, count: 6))
        XCTAssertFalse(PadPlayerList.scrolls(in: landscape13, count: 5))
    }

    func testAListSitsAboveTheCardInsideTheScreenAndItsCaretPointsAtTheButton() {
        for screen in [landscape13, portrait11, portrait13, landscape11] {
            let card = PadPlayerLayout.card(in: screen)
            let way = PadPlayerLayout.orientation(screen)
            for index in 0..<5 {
                let buttonX = card.minX + PadPlayerLayout.buttonLeft(index, of: 5, cardWidth: card.width, way)
                    + PadPlayerLayout.buttonCell / 2
                let frame = PadPlayerList.frame(in: screen, buttonX: buttonX, count: 12)
                XCTAssertTrue(CGRect(origin: .zero, size: screen).contains(frame), "\(screen) button \(index): \(frame)")
                XCTAssertEqual(frame.maxY, card.minY - PadPlayerList.caretGap)
                let transportTop = PadPlayerLayout.transportCentre(in: screen).y - PadPlayerLayout.pauseCircle / 2
                XCTAssertGreaterThanOrEqual(frame.minY, transportTop - 0.5, "\(screen): above the transport's place")
                let caret = frame.minX + PadPlayerList.caretX(listFrame: frame, buttonX: buttonX)
                if buttonX - frame.minX >= PadPlayerList.caret.width / 2 + PadPlayerList.cornerRadius,
                   frame.maxX - buttonX >= PadPlayerList.caret.width / 2 + PadPlayerList.cornerRadius {
                    XCTAssertEqual(caret, buttonX, accuracy: 0.5)
                }
            }
        }
    }

    // MARK: Buttons (P2, P3)

    func testTheSportCardHasNoFavouriteAndTwoListButtons() {
        let buttons = PadPlayerButton.liveSport(tracks: true, lastChannel: true)
        XCTAssertEqual(buttons, [.record, .quality, .tracks, .lastChannel, .liveGames])
        XCTAssertFalse(buttons.contains(.favourite))
        XCTAssertEqual(PadPlayerButton.liveSport(tracks: false, lastChannel: false), [.record, .quality, .liveGames])
        XCTAssertFalse(PadPlayerCard.showsNext(sport: true), "P3: no Next on the sport card")
    }

    func testTheGeneralCardKeepsFavouriteAndNext() {
        XCTAssertEqual(PadPlayerButton.liveGeneral(tracks: true, lastChannel: true),
                       [.tracks, .favourite, .record, .lastChannel, .channels])
        XCTAssertTrue(PadPlayerCard.showsNext(sport: false))
    }

    func testARecordingHasAutoSkipAndTracksOnlyWhenTheyApply() {
        XCTAssertEqual(PadPlayerButton.recording(hasBreaks: true, tracks: true), [.autoSkip, .tracks])
        XCTAssertEqual(PadPlayerButton.recording(hasBreaks: false, tracks: false), [])
    }

    func testOnlyTheListButtonsOpenLists() {
        XCTAssertEqual(Set([PadPlayerButton.tracks, .favourite, .record, .lastChannel, .liveGames, .quality, .channels, .autoSkip]
            .filter(\.opensList)), [.liveGames, .quality, .channels])
    }

    // MARK: Quality circle (P2)

    func testTheQualityCircleSaysWhatIsPlaying() {
        let card = PadPlayerCard.self
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: .uhd), channelName: "Kayo 1", decodedHeight: 0), "4K")
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: .fhd), channelName: "Kayo 1", decodedHeight: 0), "HD")
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: .hd), channelName: "Kayo 1", decodedHeight: 0), "HD")
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: .sd), channelName: "Kayo 1", decodedHeight: 0), "SD")
        // Unmeasured: the name, then the picture.
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Fox Sports 4K", decodedHeight: 0), "4K")
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: nil), channelName: "Seven HD", decodedHeight: 0), "HD")
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Kayo 1", decodedHeight: 1080), "HD")
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Kayo 1", decodedHeight: 2160), "4K")
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Kayo 1", decodedHeight: 576), "SD")
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Kayo 1", decodedHeight: 0), "–")
        XCTAssertEqual(card.qualityCircle(measured: nil, channelName: "Fox Sports 4K", decodedHeight: 720), "HD", "decoded beats the name")
        XCTAssertEqual(card.qualityCircle(measured: MeasuredQuality(label: .uhd), channelName: "Kayo 1", decodedHeight: 720), "HD",
                       "decoded beats the measure")
    }

    func testAQualityRowSaysHowItsFeedDiffers() {
        XCTAssertEqual(PadPlayerCard.feedDetail(measured: MeasuredQuality(label: .uhd, fps: 50), channelName: "x"), "4K · 50 fps")
        XCTAssertEqual(PadPlayerCard.feedDetail(measured: MeasuredQuality(label: .fhd), channelName: "x"), "HD 1080")
        XCTAssertEqual(PadPlayerCard.feedDetail(measured: nil, channelName: "Kayo UHD"), "4K")
        XCTAssertNil(PadPlayerCard.feedDetail(measured: nil, channelName: "Kayo 1"))
    }

    /// 1.12.1 (#399 item 9): the iPad's Quality list reads the server's label for a feed not yet measured, before the name
    /// (as the Record pop-up's list does); it went from measured straight to the name ("Quality unknown" for "Kayo 1").
    func testAQualityRowReadsTheServersLabelBeforeTheName() throws {
        XCTAssertEqual(PadPlayerCard.feedDetail(measured: nil, server: .fhd, channelName: "Kayo 1"), "HD 1080")
        XCTAssertEqual(PadPlayerCard.feedDetail(measured: MeasuredQuality(label: .uhd), server: .fhd, channelName: "Kayo 1"), "4K",
                       "measured first")
        let chrome = try SourceFiles.text("PadPlayerChrome.swift")
        XCTAssertTrue(chrome.contains("server: feed.serverQuality, channelName: feed.name)"), "the list passes the label")
    }

    /// 1.11.1 (items 15, 16). Fail before: `channelListRow` / `qualityListRow` did not exist; the rows were built in the view
    /// with the channel's number in the title and the quality as the sub text.
    func testAChannelListRowIsTheNameAloneWithTheProgrammeBelow() {
        let row = PadPlayerCard.channelListRow(channelName: "Kayo 1", programme: "Test cricket")
        XCTAssertEqual(row.title, "Kayo 1", "no channel number")
        XCTAssertEqual(row.detail, "Test cricket")
        XCTAssertNil(PadPlayerCard.channelListRow(channelName: "Kayo 1", programme: nil).detail)
    }

    func testAQualityListRowLeadsWithTheQualityAndTheChannelIsTheSubText() {
        let feed = PadPlayerCard.feedDetail(measured: MeasuredQuality(label: .uhd, fps: 50), channelName: "Kayo 1")
        let row = PadPlayerCard.qualityListRow(quality: feed, channelName: "Kayo 1")
        XCTAssertEqual(row.title, "4K · 50 fps")
        XCTAssertEqual(row.detail, "Kayo 1")
        XCTAssertEqual(PadPlayerCard.qualityListRow(quality: PadPlayerCard.feedDetail(measured: MeasuredQuality(label: .fhd), channelName: "x"),
                                                    channelName: "x").title, "HD 1080")
        let unknown = PadPlayerCard.qualityListRow(quality: PadPlayerCard.feedDetail(measured: nil, channelName: "Kayo 1"), channelName: "Kayo 1")
        XCTAssertEqual(unknown.title, "Quality unknown", "nothing says the quality")
        XCTAssertEqual(unknown.detail, "Kayo 1")
    }

    func testTheLiveGamesCircleCountsTheOtherGames() {
        XCTAssertEqual(PadPlayerCard.liveGamesCircle(otherLiveGames: 3), "3")
        XCTAssertEqual(PadPlayerCard.liveGamesCircle(otherLiveGames: 0), "0")
    }

    // MARK: Taps (P1, P6)

    func testOneTapShowsEverythingAndASecondHidesIt() {
        var state = PadPlayerChromeState(visible: false)
        state.tapPicture()
        XCTAssertTrue(state.visible)
        XCTAssertTrue(state.showsTransport)
        XCTAssertNil(state.list, "nothing opens on the first tap")
        state.tapPicture()
        XCTAssertFalse(state.visible)
    }

    func testAListOpensFromItsButtonAndClosesFromThePictureOrTheButton() {
        var state = PadPlayerChromeState()
        state.tapListButton(.liveGames)
        XCTAssertEqual(state.list, .liveGames)
        XCTAssertFalse(state.showsTransport, "the transport gives the list its place")
        XCTAssertTrue(state.panelOpen, "the idle timer waits")
        state.tapPicture()
        XCTAssertNil(state.list)
        XCTAssertTrue(state.visible, "closing the list leaves the card")
        state.tapListButton(.quality)
        state.tapListButton(.quality)
        XCTAssertNil(state.list, "the button again closes it")
        state.tapListButton(.channels)
        state.choseRow()
        XCTAssertNil(state.list, "a row switches and closes")
        state.tapListButton(.record)
        XCTAssertNil(state.list, "Record opens no list")
    }

    func testAudioAndSubtitlesClosesFromThePicture() {
        var state = PadPlayerChromeState()
        state.openTracks()
        XCTAssertTrue(state.panelOpen)
        state.tapPicture()
        XCTAssertFalse(state.tracks)
        XCTAssertTrue(state.visible)
    }
}

/// P2 (L4): Live games leaves out the game playing.
@MainActor
final class PadPlayerLiveGamesTests: XCTestCase {
    private static func game(_ id: String) -> [String: Any] {
        ["id": id, "league": "NFL", "title": "Game \(id)", "start": Date().timeIntervalSince1970 * 1000 - 600_000,
         "status": "live", "freshness": "fresh", "progress": ["clock": "5:00", "period": 2], "availability": "matched",
         "broadcastStatus": "on-tv", "channels": [["sourceId": 1, "id": "ch-\(id)", "name": "Channel \(id)"]], "events": [],
         "canWatch": true, "competitors": [["id": "1", "name": "Green Bay Packers"], ["id": "2", "name": "Chicago Bears"]],
         "followed": false, "scores": ["7", "3"]]
    }

    func testLiveGamesExcludesTheGamePlaying() throws {
        let json: [String: Any] = ["now": Date().timeIntervalSince1970 * 1000, "spoilerFree": false, "scores": "fresh",
                                   "sports": [], "follows": [], "rails": [], "games": [Self.game("a"), Self.game("b"), Self.game("c")]]
        let front = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
        let games = PlayerGames.list(front, hidden: false)
        XCTAssertEqual(games.count, 3)
        let playing = PlayerGames.playing(games, eventID: "b", channelID: nil)
        XCTAssertEqual(PadPlayerCard.liveGames(games, playing: playing).map(\.id), ["a", "c"])
        XCTAssertEqual(PadPlayerCard.liveGames(games, playing: nil).map(\.id), ["a", "b", "c"], "nothing playing: all")
    }
}
