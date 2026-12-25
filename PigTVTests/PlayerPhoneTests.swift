#if os(iOS)
import SwiftUI
import XCTest
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI
@testable import SportCore

/// The iPhone's slim card (iPhone design spec, section 5; `iphone-design/6-player`, B1 and B2): its numbers.
final class PlayerPhoneLayoutTests: XCTestCase {
    private let layout = PlayerPhoneLayout.self
    /// The board's phone, sideways.
    private let phone = CGSize(width: 844, height: 390)
    private let safe = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
    /// The other iPhones PigTV runs on, sideways, with their safe areas.
    private var phones: [(CGSize, EdgeInsets)] {
        [(phone, safe), (CGSize(width: 956, height: 440), EdgeInsets(top: 20, leading: 62, bottom: 21, trailing: 62)),
         (CGSize(width: 874, height: 402), EdgeInsets(top: 20, leading: 62, bottom: 21, trailing: 62)),
         (CGSize(width: 667, height: 375), EdgeInsets())]
    }

    func testTheCardIsTheBoards() {
        XCTAssertEqual(layout.card(in: phone, safe: safe), CGRect(x: 59, y: 256, width: 726, height: 113))
        XCTAssertEqual(layout.transportCentre(in: phone, card: layout.card(in: phone, safe: safe)), CGPoint(x: 422, y: 165))
        XCTAssertEqual(layout.pillTop(safe: safe), 16)
        XCTAssertEqual(layout.cell(cardWidth: 726, count: 5), 58)
    }

    /// The notch is on one side: the card stays in the middle whichever way the phone is turned.
    func testTheCardIsTheSameBothWaysRound() {
        let left = layout.card(in: phone, safe: EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 0))
        let right = layout.card(in: phone, safe: EdgeInsets(top: 0, leading: 0, bottom: 21, trailing: 59))
        XCTAssertEqual(left, right)
        XCTAssertEqual(left.midX, 422)
    }

    func testFourRowsShowAboveTheCardOnEveryIPhone() {
        XCTAssertEqual(layout.listHeight(count: 9), layout.listHeight(count: 4), "the fifth game scrolls")
        XCTAssertLessThan(layout.listHeight(count: 2), layout.listHeight(count: 3))
        XCTAssertEqual(layout.tracksHeight(rows: 20, sections: 2), layout.listHeight(count: 4), "many subtitles scroll too")
        for (size, safe) in phones {
            let card = layout.card(in: size, safe: safe)
            let list = layout.list(card: card, height: layout.listHeight(count: 9), safe: safe)
            XCTAssertGreaterThanOrEqual(list.minY, 0, "\(size)")
            XCTAssertLessThan(list.maxY, card.minY, "\(size)")
            XCTAssertLessThan(list.maxX, card.maxX, "\(size)")
            XCTAssertEqual(list.width, 330, "\(size)")
        }
    }

    func testTheTransportIsClearOfThePillsAndTheCard() {
        let look = PlayerControlLook.phone()
        for (size, safe) in phones {
            let card = layout.card(in: size, safe: safe)
            let y = layout.transportCentre(in: size, card: card).y
            XCTAssertGreaterThanOrEqual(y - look.pauseCircle / 2, layout.pillTop(safe: safe) + look.pillHeight, "\(size)")
            XCTAssertLessThan(y + look.pauseCircle / 2, card.minY, "\(size)")
        }
    }

    /// An iPad window too narrow for the iPad's card: who is playing over the buttons, all five inside it.
    func testANarrowWindowHasTwoTiersAndFitsFiveButtons() {
        for width: CGFloat in [320, 375, 507] {
            let card = layout.card(in: CGSize(width: width, height: 1000), safe: EdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0))
            XCTAssertEqual(layout.tiers(cardWidth: card.width), 2)
            let cell = layout.cell(cardWidth: card.width, count: 5)
            XCTAssertGreaterThanOrEqual(cell, 44, "\(width)")
            XCTAssertLessThanOrEqual(cell * 5 + layout.buttonGap * 4 + layout.inset * 2, card.width, "\(width)")
            let bar = layout.recordingBar(cardWidth: card.width, slots: 1)
            XCTAssertGreaterThan(bar.upperBound - bar.lowerBound, 40, "\(width): a bar to drag")
        }
        XCTAssertEqual(layout.tiers(cardWidth: 635), 1, "the smallest iPhone, sideways, has one")
    }

    /// Fails before the review's fix: a break beginning or ending mid-drag changed the narrow card's bar.
    func testTheNarrowCardHoldsOnePlaceWhateverTheBreaksDo() {
        let kinds: [PlayerButton] = [.skipBreak, .goLive]
        XCTAssertEqual(layout.slots(kinds, inBreak: true, cardWidth: 360), [.skipBreak])
        XCTAssertEqual(layout.slots(kinds, inBreak: false, cardWidth: 360), [.goLive])
        XCTAssertEqual(layout.slots([.skipBreak], inBreak: false, cardWidth: 360), [.skipBreak], "held empty between breaks")
        XCTAssertEqual(layout.slots([], inBreak: false, cardWidth: 360), [])
        XCTAssertEqual(layout.slots(kinds, inBreak: false, cardWidth: 726), kinds, "a wide card has both")
    }

    /// Fails before the review's fix: Back to hid while Audio & subtitles was open, and its eight seconds ran out unseen.
    func testBackToIsClearOfTheOpenList() {
        let screens = [(CGSize(width: 844, height: 390), EdgeInsets(top: 0, leading: 47, bottom: 21, trailing: 47)),
                       (CGSize(width: 667, height: 375), EdgeInsets()),
                       (CGSize(width: 500, height: 420), EdgeInsets()), // a short iPad window: Back to was off its top
                       (CGSize(width: 390, height: 844), EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))]
        for (size, safe) in screens {
            let card = layout.card(in: size, safe: safe)
            let list = layout.list(card: card, height: layout.tracksHeight(rows: 4, sections: 2), safe: safe, noticeAbove: true)
            let notice = layout.notice(card: card, list: list)
            XCTAssertFalse(notice.intersects(list), "\(size)")
            XCTAssertGreaterThan(list.height, layout.trackRow * 2, "\(size): rows to choose from")
            XCTAssertFalse(notice.intersects(card), "\(size)")
            XCTAssertGreaterThan(notice.width, 280, "\(size): room for its words")
            XCTAssertGreaterThan(notice.minY, layout.pillTop(safe: safe) + 44, "\(size): under Close")
            XCTAssertEqual(layout.notice(card: card, list: nil).maxX, card.maxX, "\(size): the card's right end without one")
        }
    }

    /// The parts the two players share are the iPad's sizes unless the iPhone's player asks for its own.
    func testTheIPadsPartsKeepTheirSizes() {
        let pad = PlayerControlLook.pad
        XCTAssertEqual([pad.buttonCell, pad.buttonCircle, pad.buttonLabel, pad.buttonLabelGap], [80, 52, 12, 6])
        XCTAssertEqual([pad.skipCircle, pad.pauseCircle, pad.skipOffset], [60, 80, 120])
        XCTAssertEqual([pad.pillHeight, pad.pillText, pad.barPillHeight, pad.barPillText], [44, 15, 36, PigType.secondary])
        XCTAssertEqual([pad.circleType, pad.circleTypeLong], [PigType.cardTitle, PigType.secondary])
        XCTAssertFalse(pad.plain, "glass, with its symbols")
        XCTAssertTrue(PlayerControlLook.phone().plain)
    }

    @MainActor
    func testAudioAndSubtitlesListsOnlyWhatThereIsToChoose() {
        func track(_ id: String) -> PlaybackModel.MediaTrack { .init(id: id, name: id, selected: false) }
        XCTAssertEqual(PlayerPhoneTracks.sections(audio: [track("a")], subtitles: [track("off"), track("en")]).map(\.title), ["Subtitles"],
                       "one sound track is not a choice")
        XCTAssertEqual(PlayerPhoneTracks.sections(audio: [track("a"), track("b")], subtitles: []).map(\.title), ["Audio"])
    }
}

/// The real players in a sideways iPhone's window, on the offline fixtures.
@MainActor
final class PlayerPhoneTests: XCTestCase {
    private static let size = CGSize(width: 844, height: 390)
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private struct Live: View {
        let app: AppModel
        let playback: PlaybackModel
        let browse: BrowseModel
        @State var state = PadPlayerChromeState()
        var body: some View {
            PadLivePlayerChrome(playback: playback, app: app, browse: browse, pip: nil, slim: true, state: $state, close: {}, touch: {})
        }
    }

    private struct Recorded: View {
        let model: RecordingPlayerModel
        @StateObject var pip = PiPHandle()
        @State var state = PadPlayerChromeState()
        var body: some View {
            PadRecordingChrome(model: model, pip: pip, slim: true, state: $state, close: {}, touch: {})
        }
    }

    private func live(sport: Bool, oneFeed: Bool = false) throws -> (HostedScreen, AppModel) {
        let app = AppModel()
        app.injectPlayerFixture(media: nil, sportFront: sport)
        if oneFeed { app.zapList = [try XCTUnwrap(app.playback).channel] }
        if sport { app.injectPlayerGamesFixture(PlayerGamesFixture.front(), playing: PlayerGamesFixture.playing) }
        let shown = try HostedScreen(Live(app: app, playback: try XCTUnwrap(app.playback), browse: try XCTUnwrap(app.browse)),
                                     size: Self.size, keepsSize: true)
        screen = shown
        return (shown, app)
    }

    private func recorded(live: Bool) throws -> HostedScreen {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":7,"title":"Evening film","channel_name":"Seven","status":"\#(live ? "recording" : "completed")","started_at":1766300000000}"#.utf8))
        let client = APIClient(address: try ServerAddress(AppModel.unreachableFixtureServer), token: "fixture")
        let model = RecordingPlayerModel(recording: recording, client: client)
        model.playReviewMedia(URL(fileURLWithPath: "/dev/null"), live: live)
        let shown = try HostedScreen(Recorded(model: model), size: Self.size, keepsSize: true)
        screen = shown
        return shown
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    /// 1.35.0 on the MacBook: a player closed by an earlier test was still turning the phone upright, this window turned
    /// with it, and the card was drawn for an upright phone, 159 high in two tiers.
    func testTheScreenKeepsItsSizeWhileThePhoneTurnsBack() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func sideways() -> Bool { scene.effectiveGeometry.interfaceOrientation.isLandscape }
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        let player = try HostedScreen(Color.black.forcesLandscapeOnPhone())
        if phone { try await player.until("the phone sideways") { sideways() } }
        player.close()
        let (shown, _) = try live(sport: true)
        if phone { try await shown.until("the phone upright again") { !sideways() } }
        try await Task.sleep(for: .milliseconds(200))
        let card = try await shown.find("player.pad.card").frame
        XCTAssertEqual(card.height, PlayerPhoneLayout.cardHeight(cardWidth: PlayerPhoneLayout.oneTierWidth), accuracy: 1)
    }

    func testAGameHasItsScoreAndButtonsOnOneCard() async throws {
        let (screen, _) = try live(sport: true)
        let score = try await screen.find("player.card.score")
        XCTAssertEqual(score.label, "21 – 17")
        XCTAssertTrue(screen.exists("player.card.clock"))
        XCTAssertFalse(screen.exists("player.card.grey"), "no league or channel line")
        XCTAssertFalse(screen.exists("player.pad.favourite"), "the favourite is a channel's")
        // The iPad's order, which is the TV's (Mark, 23 Dec 2026), Live games last.
        let names = ["player.pad.record", "player.pad.quality", "player.pad.lastChannel", "player.pad.liveGames"]
        let card = try await screen.find("player.pad.card").frame
        var last = score.frame.maxX
        for name in names {
            let button = try await screen.find(name)
            XCTAssertGreaterThan(button.frame.minX, last, "\(name): left to right after the score")
            XCTAssertTrue(card.insetBy(dx: -1, dy: -1).contains(button.frame), "\(name) \(button.frame) in \(card)")
            XCTAssertGreaterThanOrEqual(min(button.frame.width, button.frame.height), 44, name)
            last = button.frame.minX
        }
        XCTAssertLessThan(card.height, Self.size.height / 3, "under a third of the picture")
    }

    func testQualityIsPressedOnlyWhenThereIsAChoice() async throws {
        for oneFeed in [false, true] {
            let (screen, app) = try live(sport: true, oneFeed: oneFeed)
            XCTAssertEqual(app.gameChannels(of: try XCTUnwrap(app.playback)).count > 1, !oneFeed)
            let quality = try await screen.find("player.pad.quality")
            XCTAssertEqual(quality.isEnabled, !oneFeed)
            screen.close()
        }
    }

    /// PigTV #687: the player is on screen while it closes, and its controls stay the game's: the same buttons, and an open
    /// Quality list keeps its feeds. Before, they became the ordinary channel's as soon as it began to close.
    func testAClosingPlayersControlsStayTheGames() async throws {
        let (screen, app) = try live(sport: true)
        try await press(screen, "player.pad.quality")
        let rows = "player.pad.feed."
        try await screen.until("the feeds") { screen.identifiers(startingWith: rows).count > 1 }
        // The buttons exactly; of the list only that it still has its feeds (it makes its rows as they come into view).
        func buttons() -> [String] { screen.identifiers(startingWith: "player.pad.").filter { !$0.hasPrefix(rows) } }
        let before = buttons()
        XCTAssertTrue(before.contains("player.pad.liveGames"), "control: the game's buttons")
        XCTAssertTrue(app.playerPresented, "control: open")
        app.playerPresented = false
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(app.sportPlay, "control: the app itself has forgotten the game (#613)")
        XCTAssertEqual(buttons(), before)
        XCTAssertGreaterThan(screen.identifiers(startingWith: rows).count, 1, "the feeds")
    }

    /// The panel round the list a row is in: the scroll view as it is on the screen, and the panel's padding. (The panel's own
    /// name is its scroll view's, which a test inside the app may not see.)
    private func panel(_ screen: HostedScreen, _ prefix: String) async throws -> CGRect {
        try await screen.until("the list") { !screen.identifiers(startingWith: prefix).isEmpty }
        let rows = screen.elements.filter { $0.identifier.hasPrefix(prefix) }.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        var found: [CGRect] = [], views: [UIView] = [screen.window]
        while let view = views.popLast() {
            let frame = view.convert(view.bounds, to: screen.window)
            if view is UIScrollView, rows.contains(where: frame.contains) { found.append(frame) }
            views += view.subviews
        }
        let list = try XCTUnwrap(found.min { $0.width * $0.height < $1.width * $1.height }, "no list round \(prefix)")
        return list.insetBy(dx: -PlayerPhoneLayout.listPadding, dy: -PlayerPhoneLayout.listPadding)
    }

    func testLiveGamesOpensAboveTheCardWithoutTheGamePlaying() async throws {
        let (screen, _) = try live(sport: true)
        try await screen.find("player.playPause")
        try await press(screen, "player.pad.liveGames")
        let list = try await panel(screen, "player.pad.game.")
        let card = try await screen.find("player.pad.card").frame
        XCTAssertEqual(list.width, 330, accuracy: 1)
        XCTAssertLessThan(list.maxY, card.minY, "all of it clears the card")
        // By its first row: this window is as wide as a sideways phone on an upright one, and UIKit draws a scroll view up under
        // that one's status bar.
        let first = try XCTUnwrap(screen.elements.filter { $0.identifier.hasPrefix("player.pad.game.") }.map(\.frame.minY).min())
        XCTAssertGreaterThanOrEqual(first - PlayerPhoneLayout.listPadding, 0, "on the screen: \(list)")
        try await screen.until("the transport makes room") { !screen.exists("player.playPause") }
        XCTAssertTrue(screen.exists("player.pad.game.fixture:f1-mex"), "a race too")
        XCTAssertTrue(screen.exists("player.pad.game.fixture:nba-lal-bos"))
        XCTAssertFalse(screen.exists("player.pad.game.\(PlayerGamesFixture.playing)"), "the game playing is not listed")
        let row = try await screen.find("player.pad.game.fixture:nfl-kc-buf")
        XCTAssertTrue(row.label.contains("Chiefs") && row.label.contains("Bills"), row.label)
        XCTAssertFalse(row.label.contains("14"), "a game being recorded gives no score away: \(row.label)")
        try await press(screen, "player.pad.liveGames")
        try await screen.until("the button closes it") { screen.identifiers(startingWith: "player.pad.game.").isEmpty }
        try await screen.find("player.playPause", "the transport is back")
    }

    func testLiveTVHasTheProgrammeFavouriteAndChannels() async throws {
        let (screen, app) = try live(sport: false)
        let title = try await screen.find("player.card.title")
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(title.label, playback.programme(at: Date())?.title)
        XCTAssertTrue(screen.exists("player.card.time"))
        XCTAssertTrue(screen.exists("player.pad.favourite"))
        XCTAssertFalse(screen.exists("player.pad.liveGames"))
        XCTAssertTrue(screen.exists("player.live"))
        for gone in ["player.startOver", "player.otherChannels"] { XCTAssertFalse(screen.exists(gone), gone) }
        XCTAssertFalse(screen.says("Go to number"))
        try await press(screen, "player.channels")
        let list = try await panel(screen, "player.pad.channel.")
        let card = try await screen.find("player.pad.card").frame
        XCTAssertLessThan(list.maxY, card.minY)
    }

    func testARecordingHasAutoSkipAndItsTitle() async throws {
        let screen = try recorded(live: false)
        let title = try await screen.find("player.card.title")
        XCTAssertEqual(title.label, "Evening film")
        XCTAssertTrue(screen.exists("player.card.time"))
        for name in ["recording.close", "recording.playPause", "recording.autoSkip"] { XCTAssertTrue(screen.exists(name), name) }
        XCTAssertFalse(screen.exists("player.pad.record"))
        XCTAssertFalse(screen.exists("recording.goLive"), "it is finished")
        XCTAssertTrue(screen.elements.contains { $0.label == "Back 10 seconds" }, "10 seconds, as on the iPad")
    }
}
#endif
