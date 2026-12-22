import XCTest
@testable import PigBase
@testable import RecordingsCore

/// 1.12.0 (item 8, Q1 B): on the Apple TV a programme opens its card, a pop-up in the presentation layer's pop-up slot
/// (`pigPopUp`), where before it pushed a page on the Guide's (or Search's) stack; and Channel on the card replaces it
/// (the presenter closes it first), never stacked. `programmesOpenCards` did not exist before.
@MainActor
final class GuideTVCardPresentationTests: XCTestCase {
    private let channel = GuideChannel(rawID: "abc", sourceId: 1, name: "ABC TV", logo: nil, category: nil, programmes: [])
    private let programme = GuideProgramme(title: "Hard Quiz", description: nil, startTime: 1_000_000, endTime: 2_800_000)

    func testAProgrammeOpensItsCardOnTheTVAndTheIPad() {
        let card = AppPresentation.programmeCard(channel, programme, origin: "guide")
        #if os(tvOS)
        XCTAssertTrue(AppPresentation.programmesOpenCards, "the TV opens the card, not the page")
        XCTAssertTrue(card.presentsAsPopUp, "in the pop-up slot, not a page cover")
        XCTAssertFalse(card.coversScreen)
        #else
        XCTAssertEqual(AppPresentation.programmesOpenCards, PadIdiom.isPad, "the iPhone keeps the pages")
        XCTAssertEqual(card.presentsAsPopUp, PadIdiom.isPad)
        #endif
    }

    func testChannelOnTheProgrammeCardSwapsTheCardNeverStacks() {
        let presenter = AppPresenter()
        presenter.present(.programmeCard(channel, programme, origin: "guide"))
        XCTAssertEqual(presenter.presented?.id, "programmeCard:\(channel.id)|\(programme.startTime)")
        presenter.present(.channelCard(channel, origin: "guide"))
        XCTAssertNil(presenter.presented, "the programme card closes first")
        XCTAssertEqual(presenter.queued?.id, "channelCard:\(channel.id)")
        presenter.didDismiss()
        XCTAssertEqual(presenter.presented?.id, "channelCard:\(channel.id)", "then the channel card opens in its place")
        XCTAssertNil(presenter.queued)
    }

    func testMenuClosesTheCard() {
        let presenter = AppPresenter()
        presenter.present(.programmeCard(channel, programme, origin: "guide"))
        presenter.hostSet(nil)
        XCTAssertNil(presenter.presented)
        XCTAssertTrue(presenter.closing)
        presenter.didDismiss()
        XCTAssertNil(presenter.presented, "nothing opens after it")
    }
}
