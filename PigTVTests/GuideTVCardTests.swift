import XCTest
@testable import GuideCore
@testable import PigBase
@testable import RecordingsCore
@testable import SportUI

/// 1.12.0 (item 8, T2 = Q1 B; Fable review 1): the Apple TV's programme card, a pop-up in the 1120 Record family. Before
/// 1.12.0 the TV pushed a full programme page (hero, Watch live · Record, "Later on <channel>"); none of these rules or
/// sizes existed (the types did not), so every test here fails on the old code.
final class GuideTVCardTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()

    /// Tuesday 15 December 2026, Sydney time.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func programme(_ title: String, _ start: Date, _ end: Date, subtitle: String? = nil,
                           description: String? = nil) -> GuideProgramme {
        GuideProgramme(title: title, description: description, startTime: start.timeIntervalSince1970 * 1000,
                       endTime: end.timeIntervalSince1970 * 1000, subtitle: subtitle)
    }

    // MARK: The card's shape

    func testTheProgrammeCardIsTheRecordPopUpsWidthWithTheArtLeft() {
        XCTAssertEqual(GuideTVCardMetrics.width, 1120, "the Record pop-up family's width")
        XCTAssertEqual(GuideTVCardMetrics.art.width, 384)
        XCTAssertEqual(GuideTVCardMetrics.art.height, 216)
    }

    func testTheStoryStopsAtThreeLinesAbout960Wide() {
        XCTAssertEqual(GuideTVCardMetrics.storyLines, 3)
        XCTAssertEqual(GuideTVCardMetrics.storyWidth, 960)
        XCTAssertLessThan(GuideTVCardMetrics.storyWidth, GuideTVCardMetrics.width)
        let story = programme("Hard Quiz", date(15, 19, 30), date(15, 20),
                              description: "  Tom Gleeson grills contestants on their chosen expert subject.\n")
        XCTAssertEqual(GuideTVProgrammeCardText.story(story), "Tom Gleeson grills contestants on their chosen expert subject.")
        XCTAssertNil(GuideTVProgrammeCardText.story(programme("Gruen", date(15, 20), date(15, 21), description: "  ")))
    }

    // MARK: The buttons

    func testTheButtonsAreWatchLiveRecordChannel() {
        let titles = { (live: Bool, record: ProgrammeActions.Record) in
            GuideTVProgrammeCardText.actions(live: live, record: record).map(\.title)
        }
        XCTAssertEqual(titles(true, .record), ["Watch live", "Record", "Channel"])
        XCTAssertEqual(titles(false, .record), ["Record", "Channel"], "a programme to come: no Watch")
        XCTAssertEqual(titles(true, .options), ["Watch live", "Record options", "Channel"], "set to record")
        XCTAssertEqual(titles(false, .cancelling), ["Cancelling…", "Channel"])
        XCTAssertEqual(titles(false, .nothing), ["Channel"], "ended, never recorded")
        XCTAssertEqual(GuideTVProgrammeCardText.actions(live: true, record: .record).map(\.identifier),
                       ["card.watch", "card.record", "card.channel"])
    }

    /// Channel swaps the card for the channel's; Record replaces it with the Record pop-up; Watch closes it and plays.
    /// Nothing opens over the card.
    func testEveryChoiceReplacesTheCardAndNothingStacks() {
        XCTAssertEqual(GuideTVProgrammeCardText.next(after: .channel), .channelCard)
        XCTAssertEqual(GuideTVProgrammeCardText.next(after: .record), .recordPopUp)
        XCTAssertEqual(GuideTVProgrammeCardText.next(after: .recordOptions), .recordPopUp)
        XCTAssertEqual(GuideTVProgrammeCardText.next(after: .watchLive), .closeThenPlay)
        XCTAssertEqual(GuideTVProgrammeCardText.next(after: .cancelling), .nothing)
    }

    /// The one pop-up slot: a second card closes the first, then opens; the two are never up together.
    func testTheChannelCardWaitsForTheProgrammeCardToClose() {
        var flow = PigPopUpFlow()
        let programmeCard = PigPopUpFlow.Token(id: UUID(), owner: UUID())
        let channelCard = PigPopUpFlow.Token(id: UUID(), owner: programmeCard.owner)
        XCTAssertEqual(flow.present(programmeCard), [.open(programmeCard)])
        flow.opened(programmeCard)
        XCTAssertEqual(flow.present(channelCard), [.close(programmeCard, askOwner: false)])
        XCTAssertEqual(flow.shown, programmeCard, "still closing: the channel card waits")
        XCTAssertEqual(flow.closed(programmeCard), [.dismissed(programmeCard), .open(channelCard)])
        XCTAssertEqual(flow.shown, channelCard)
    }

    /// One width, words only: the row is `PigOneWidthRow` of `PigOneWidthLabel`s, with no icon.
    func testTheButtonsAreOneWidthAndWordsOnly() throws {
        let code = try SourceFiles.text("GuideTVCards.swift")
        XCTAssertTrue(code.contains("PigOneWidthRow(spacing:"), "the buttons are one row of one width")
        XCTAssertTrue(code.contains("PigOneWidthLabel(action.title)"), "each button is its words")
        XCTAssertFalse(code.contains("Image(systemName"), "no icons on the cards")
        XCTAssertNil(code.range(of: #"(?<![A-Za-z])Label\("#, options: .regularExpression), "no icon labels on the cards")
        XCTAssertTrue(code.contains(".lineLimit(GuideTVCardMetrics.storyLines)"), "the story is cut at three lines")
    }

    // MARK: The words

    func testTheLineIsTheChannelThenTheSeriesAndTheTitleTheEpisodes() {
        let episode = programme("Hard Quiz", date(15, 19, 30), date(15, 20), subtitle: "Series 10, Episode 4")
        XCTAssertEqual(GuideTVProgrammeCardText.line(channel: "ABC TV", programme: episode), "ABC TV · Hard Quiz")
        XCTAssertEqual(GuideTVProgrammeCardText.title(episode), "Series 10, Episode 4")
        let film = programme("Utopia", date(15, 21), date(15, 21, 30), subtitle: "Utopia")
        XCTAssertEqual(GuideTVProgrammeCardText.line(channel: "ABC TV", programme: film), "ABC TV", "no series line")
        XCTAssertEqual(GuideTVProgrammeCardText.title(film), "Utopia")
    }

    func testNextOnNamesTheChannelTheTitleAndTheTime() {
        let next = programme("Gruen", date(15, 20), date(15, 20, 30))
        XCTAssertEqual(GuideTVProgrammeCardText.next(channel: "ABC TV", programme: next, calendar: calendar),
                       "Next on ABC TV: Gruen at 8:00 pm")
        XCTAssertGreaterThanOrEqual(GuideTVCardMetrics.nextSize, 23, "Fable: 23 pt grey, no smaller")
    }
}
