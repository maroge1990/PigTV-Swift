import XCTest
@testable import PigBase

/// 1.12.0 (item 12, S17 and Q6 A): the Record pop-up's Quality row and its ✓ list read quality first ("4K · 50 fps",
/// "HD 1080", "HD 720", "SD", "Quality unknown") with the channel's name under it, no channel numbers. Before 1.12.0 the
/// row was "Channel" (the channel's name with a badge) and its page one row per channel name, BEST on the first.
final class FeedQualityLabelTests: XCTestCase {
    private let start = 1_800_000_000_000.0

    private func feed(_ name: String, _ label: MeasuredQuality.Label? = nil, fps: Int? = nil, server: SportQuality? = nil,
                      later: Double = 0) -> FeedQualityLabel.Feed {
        FeedQualityLabel.Feed(measured: label.map { MeasuredQuality(label: $0, fps: fps) }, server: server, channelName: name,
                              start: start + later)
    }

    func testTheRowReadsQualityWithTheChannelUnderIt() {
        let uhd = FeedQualityLabel.lines(measured: MeasuredQuality(label: .uhd, fps: 50), channelName: "Fox Sports 4K")
        XCTAssertEqual(uhd.title, "4K · 50 fps")
        XCTAssertEqual(uhd.detail, "Fox Sports 4K")
        XCTAssertEqual(FeedQualityLabel.lines(measured: MeasuredQuality(label: .fhd), channelName: "beIN Sports 1").title, "HD 1080")
        XCTAssertEqual(FeedQualityLabel.lines(measured: MeasuredQuality(label: .hd), channelName: "Kayo Main Event").title, "HD 720")
        XCTAssertEqual(FeedQualityLabel.lines(measured: MeasuredQuality(label: .sd), channelName: "Fox League").title, "SD")
        XCTAssertEqual(FeedQualityLabel.lines(measured: nil, channelName: "Fox League").title, "Quality unknown")
        XCTAssertEqual(FeedQualityLabel.lines(measured: MeasuredQuality(label: nil), channelName: "Fox League").title,
                       "Quality unknown", "an unreadable measure is no quality")
        XCTAssertEqual(FeedQualityLabel.lines(measured: nil, server: .fhd, channelName: "Fox League").title, "HD 1080",
                       "the server's label before the name's")
        XCTAssertEqual(FeedQualityLabel.lines(measured: nil, channelName: "Kayo UHD").title, "4K", "else what the name says")
        XCTAssertEqual(FeedQualityLabel.lines(measured: MeasuredQuality(label: .hd), server: .uhd, channelName: "Kayo UHD").title,
                       "HD 720", "the measure beats the label and the name")
    }

    func testTheListIsBestFirstTickedOnTheBestWithTimesOnlyWhenTheyDiffer() {
        let feeds = [feed("Fox Sports 4K", .uhd, fps: 50), feed("beIN Sports 1", .fhd), feed("Kayo Main Event", .hd, later: 300_000),
                     feed("Fox League")]
        let rows = FeedQualityLabel.rows(feeds)
        XCTAssertEqual(rows.map(\.title), ["4K · 50 fps", "HD 1080", "HD 720", "Quality unknown"], "best first")
        XCTAssertEqual(rows.map(\.channel), ["Fox Sports 4K", "beIN Sports 1", "Kayo Main Event", "Fox League"])
        XCTAssertEqual(rows.map(\.startsDifferently), [false, false, true, false], "a time only where it differs")
        XCTAssertEqual(FeedQualityLabel.tickedRow(rows, chosen: 0), 0, "✓ on the best to start with")
        XCTAssertEqual(FeedQualityLabel.tickedRow(rows, chosen: 2), 2)
        XCTAssertTrue(FeedQualityLabel.isChoice(rows))
        XCTAssertEqual(FeedQualityLabel.startsText("7:55 am"), "Starts 7:55 am")
        XCTAssertFalse(rows.contains { $0.title.contains("BEST") || $0.channel.contains("503") }, "no BEST, no numbers")
    }

    func testASingleFeedIsNoChoiceAndTwinsFoldIntoOneRow() {
        let one = FeedQualityLabel.rows([feed("Fox Sports 4K", .uhd)])
        XCTAssertEqual(one.count, 1)
        XCTAssertFalse(FeedQualityLabel.isChoice(one), "a single feed shows its quality and takes no focus")
        let twins = FeedQualityLabel.rows([feed("Fox League", .fhd), feed("Fox League", .fhd)])
        XCTAssertEqual(twins.count, 1, "two copies that read the same and start together are one row")
        XCTAssertEqual(twins[0].indices, [0, 1])
        XCTAssertEqual(FeedQualityLabel.tickedRow(twins, chosen: 1), 0)
        XCTAssertFalse(FeedQualityLabel.isChoice(twins))
        let days = FeedQualityLabel.rows([feed("Fox Cricket", .fhd), feed("Fox Cricket", .fhd, later: 86_400_000)])
        XCTAssertEqual(days.count, 2, "another day of a Test is its own row")
        XCTAssertEqual(days.map(\.startsDifferently), [false, true])
        XCTAssertTrue(FeedQualityLabel.rows([]).isEmpty)
    }
}
