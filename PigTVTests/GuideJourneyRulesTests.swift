import SwiftUI
import XCTest
@testable import PigKit

#if os(tvOS)
/// The Guide's programme and channel cards on the real pop-ups in a window, as GuidePagesUITests opens them. Each test
/// names the UI test whose checks it repeats. The grid's focus, the long-press menu and Menu stay in PigTVUITests.
@MainActor
final class GuideJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private enum Card { case onNow, later, channel }

    private func open(_ card: Card) async throws -> HostedScreen {
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        GuideFixtures.addSchedules(to: browse)
        let channel = browse.guide[2]
        let screen = try HostedScreen(Color.clear
            .buttonStyle(PigSecondaryButtonStyle())
            .appPresentations(app.presenter, app: app, browse: browse))
        self.screen = screen
        switch card {
        case .onNow:
            let live = try XCTUnwrap(channel.programmes.first { $0.isLive(at: Date()) })
            app.presenter.present(.programmeCard(channel, live, origin: "test"))
        case .later:
            let next = try XCTUnwrap(channel.programmes.filter { !$0.isLive(at: Date()) && $0.startTime > Date().timeIntervalSince1970 * 1000 }.first)
            app.presenter.present(.programmeCard(channel, next, origin: "test"))
        case .channel:
            app.presenter.present(.channelCard(channel, origin: "test"))
        }
        let id = card == .channel ? "guide.card.channel" : "guide.card.programme"
        var last = try await screen.find(id).frame
        for _ in 0..<40 { // the card grows as it opens: read it once it has stopped
            try await Task.sleep(for: .milliseconds(150))
            let now = screen.element(id)?.frame ?? .zero
            if now == last { break }
            last = now
        }
        return screen
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    /// testSelectOnALaterProgrammeOpensItsCardAndMenuReturnsFocus, without the focus.
    func testALaterProgrammesCardHasRecordAndChannelCentredInOneRow() async throws {
        let screen = try await open(.later)
        let card = try await screen.find("guide.card.programme").frame
        let record = try await screen.find("card.record").frame, channel = try await screen.find("card.channel").frame
        XCTAssertFalse(screen.exists("card.watch"), "a programme to come has no Watch")
        XCTAssertFalse(screen.exists("details.record"), "the programme page is gone")
        XCTAssertEqual(card.width, 1120, accuracy: 2, "the Record pop-up family's width")
        XCTAssertEqual(record.midY, channel.midY, accuracy: 1, "one row")
        XCTAssertEqual((record.minX + channel.maxX) / 2, card.midX, accuracy: 4, "centred under the story")
    }

    /// testChannelScheduleOpensTheChannelCard, without the focus.
    func testTheChannelCardHasItsSizeButtonsAndRowsToCome() async throws {
        let screen = try await open(.channel)
        let card = try await screen.find("guide.card.channel").frame
        XCTAssertEqual(card.width, 1120, accuracy: 2, "the Record pop-up family's width")
        XCTAssertEqual(card.height, 900, accuracy: 2, "a fixed height")
        XCTAssertFalse(screen.exists("channel.watch"), "the channel page is gone")
        let watch = try await screen.find("card.watch").frame, favourite = try await screen.find("details.favourite").frame
        XCTAssertEqual(watch.midY, favourite.midY, accuracy: 1, "one row")
        let rowShown = try await screen.find("card.channel.row", "no rows to come")
        XCTAssertEqual(rowShown.frame.height, 64, accuracy: 1, "rows are 64 high")
        XCTAssertTrue(screen.exists("card.channel.day"), "no day heading")
    }

    /// testChannelOnTheProgrammeCardSwapsTheCard.
    func testChannelSwapsTheProgrammeCardForTheChannelsAndARowSwapsItBack() async throws {
        let screen = try await open(.onNow)
        try await press(screen, "card.channel")
        try await screen.find("guide.card.channel", "Channel did not open the channel card")
        try await screen.until("the programme card is still up under it (stacked)") { !screen.exists("guide.card.programme") }
        try await press(screen, "card.channel.row")
        try await screen.find("guide.card.programme", "a row did not open its programme's card")
        try await screen.until("the channel card is still up under it (stacked)") { !screen.exists("guide.card.channel") }
    }
}
#endif
