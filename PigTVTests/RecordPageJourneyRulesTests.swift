import SwiftUI
import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import SportCore

#if os(tvOS)
/// The Record pop-up's content and presses on the real card in a window, on the offline fixtures RecordPageUITests uses.
/// Each test names the UI test whose checks it repeats. Focus, Menu and stepping with left and right stay in PigTVUITests.
@MainActor
final class RecordPageJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        unsetenv("PIGTV_UI_TEST_RECORD_LONG_PILLS")
        screen?.close()
        screen = nil
    }

    private enum Kind { case programme, game, scheduled }

    private func open(_ kind: Kind) async throws -> (HostedScreen, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: true)
        let browse = try XCTUnwrap(app.browse)
        GuideFixtures.addSchedules(to: browse)
        let request: RecordRequest
        switch kind {
        case .programme:
            let channel = browse.guide[2]
            let live = try XCTUnwrap(channel.programmes.first { $0.isLive(at: Date()) } ?? channel.programmes.first)
            request = browse.recordRequest(channel: channel, programme: live)
        case .scheduled:
            let later = GuideFixtures.scheduledProgramme(in: browse.guide)
            request = browse.recordRequest(channel: later.channel, programme: later.programme)
        case .game:
            let event = try XCTUnwrap(browse.sport.soon.first { $0.channels.count > 2 })
            var game = try XCTUnwrap(browse.recordRequest(event: event))
            game.gameId = "fixture:\(event.id)"
            request = game
        }
        let screen = try HostedScreen(Color.clear
            .buttonStyle(PigSecondaryButtonStyle())
            .appPresentations(app.presenter, app: app, browse: browse)
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) })
        self.screen = screen
        app.presenter.present(.record(request))
        // Something already set to record has no main button until something changes.
        try await screen.find(kind == .scheduled ? "record.cancelRecording" : "record.schedule", "no record page")
        return (screen, browse)
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func label(_ screen: HostedScreen, _ identifier: String) -> String { screen.element(identifier)?.label ?? "" }

    private let pills = ["record.what.this", "record.what.newEpisodes", "record.what.episodes"]

    /// `frames` make one row of one size.
    private func assertOneRow(_ frames: [CGRect], file: StaticString = #filePath, line: UInt = #line) {
        for (what, of) in [("row", \CGRect.midY), ("width", \CGRect.size.width), ("height", \CGRect.size.height)] {
            let values = frames.map { $0[keyPath: of] }
            XCTAssertLessThanOrEqual((values.max() ?? 0) - (values.min() ?? 0), 2, "one \(what): \(frames)", file: file, line: line)
        }
    }

    /// testAProgrammeOffersWhatAndTwoRows.
    func testAProgrammeOffersWhatAndTwoRows() async throws {
        let (screen, _) = try await open(.programme)
        for pill in pills { try await screen.find(pill) }
        assertOneRow(pills.compactMap { screen.element($0)?.frame })
        XCTAssertTrue(screen.exists("record.when"), "the date and time, in the header")
        XCTAssertFalse(screen.exists("record.stop"), "no When it stops")
        XCTAssertTrue(label(screen, "record.row.quality").hasPrefix("Quality, "), label(screen, "record.row.quality"))
        XCTAssertEqual(screen.element("record.row.quality")?.isButton, false, "one feed: the row opens nothing")
        XCTAssertTrue(label(screen, "record.row.extra").hasSuffix("Usual"), label(screen, "record.row.extra"))
        XCTAssertEqual(label(screen, "record.schedule"), "Record programme")
    }

    /// testAShowsLongPillWordsAreNeverCut.
    func testAShowsLongPillWordsAreNeverCut() async throws {
        setenv("PIGTV_UI_TEST_RECORD_LONG_PILLS", "1", 1)
        let (screen, _) = try await open(.programme)
        for (pill, title) in zip(pills, ["This programme", "Every new episode", "Every episode"]) {
            let pillShown = try await screen.find(pill)
            XCTAssertEqual(pillShown.label, title + " of this series", "the pill's label is its whole title")
        }
        let frames = pills.compactMap { screen.element($0)?.frame }
        assertOneRow(frames)
        for frame in frames { XCTAssertTrue(screen.window.bounds.contains(frame), "a pill runs off the screen: \(frame)") }
    }

    /// testAGameOpensItsQualityAndExtraTimePages, without the focus and the stepping.
    func testAGameOpensItsQualityListAndTheChoiceShowsOnItsRow() async throws {
        let (screen, _) = try await open(.game)
        XCTAssertEqual(screen.element("record.row.quality")?.isButton, true, "three feeds: Quality opens its list")
        XCTAssertFalse(screen.exists("record.row.channel"), "S17: Quality, not Channel")
        for plan in ["this", "team", "league"] { XCTAssertFalse(screen.exists("record.what.\(plan)"), "a game has no plan pills") }
        XCTAssertEqual(label(screen, "record.schedule"), "Record game")
        XCTAssertTrue(label(screen, "record.row.extra").hasSuffix("Usual"))
        let before = label(screen, "record.row.quality")

        try await press(screen, "record.row.quality")
        let best = try await screen.find("record.feed.0", "the Quality list")
        XCTAssertTrue(screen.exists("record.feed.2"), "three feeds")
        XCTAssertFalse(best.label.contains("best"), "no BEST word: \(best.label)")
        XCTAssertFalse(screen.exists("record.schedule"), "the list replaces the main page")
        try await press(screen, "record.feed.1")
        try await screen.find("record.schedule", "choosing returns to the main page")
        XCTAssertNotEqual(label(screen, "record.row.quality"), before, "the row shows the feed chosen")
        XCTAssertTrue(label(screen, "record.row.quality").hasPrefix("Quality, "), label(screen, "record.row.quality"))
    }

    /// testAGameOpensItsQualityAndExtraTimePages: the Extra time page.
    func testAGamesExtraTimeStartsAtItsUsual() async throws {
        let (screen, _) = try await open(.game)
        try await press(screen, "record.row.extra")
        try await screen.find("record.before", "the Extra time page")
        let finish = try await screen.find("record.after")
        XCTAssertTrue(finish.label.hasSuffix("0 min"), "Finish late's usual for a game ESPN follows: \(finish.label)")
        XCTAssertFalse(screen.exists("record.schedule"), "the page replaces the main one")
    }

    /// testSetToRecordHasDoneAndCancelsWithUndo. Mark, 23 Dec: nothing changed, so there is nothing to save and no Done.
    func testSetToRecordCancelsWithUndo() async throws {
        let (screen, _) = try await open(.scheduled)
        try await screen.find("record.cancelRecording", "no record page")
        XCTAssertFalse(screen.exists("record.schedule"), "nothing changed: no button repeats Back")
        XCTAssertTrue(label(screen, "record.state").contains("Set to record"), label(screen, "record.state"))
        XCTAssertFalse(screen.exists("record.what.this"), "one schedule: no What")
        XCTAssertNotEqual(screen.element("record.row.quality")?.isButton, true, "it records where it was set")
        XCTAssertTrue(label(screen, "record.row.extra").hasSuffix("2 min early, 15 min late"), label(screen, "record.row.extra"))
        try await press(screen, "record.cancelRecording")
        try await screen.until("the page did not close") { !screen.exists("record.cancelRecording") }
        try await screen.find("undo.toast", "no Undo")
    }

    /// testExtraTimeFollowsItsScheduleWhenItStartsRecording.
    func testExtraTimeLocksStartEarlyOnceItRecords() async throws {
        let (screen, browse) = try await open(.scheduled)
        try await press(screen, "record.row.extra")
        let beforeShown = try await screen.find("record.before")
        XCTAssertEqual(beforeShown.isButton, true, "Start early can change before it records")
        let index = try XCTUnwrap(browse.schedules.firstIndex { $0.id == 90 })
        browse.schedules[index] = try JSONDecoder().decode(ScheduledRecording.self, from: JSONEncoder()
            .encode(GuideFixtures.ScheduleRow(browse.schedules[index], status: "recording")))
        try await screen.until("Start early did not lock once it recorded") {
            screen.element("record.before").map { !$0.isButton && $0.label.hasSuffix("Started") } == true
        }
        XCTAssertEqual(screen.element("record.after")?.isButton, true, "Finish late can still change")
    }

    /// The main page of the same test: Cancel becomes Stop recording.
    func testARecordingUnderWayOffersStopRecording() async throws {
        let (screen, browse) = try await open(.scheduled)
        let index = try XCTUnwrap(browse.schedules.firstIndex { $0.id == 90 })
        browse.schedules[index] = try JSONDecoder().decode(ScheduledRecording.self, from: JSONEncoder()
            .encode(GuideFixtures.ScheduleRow(browse.schedules[index], status: "recording")))
        try await screen.until("Cancel did not become Stop recording") { label(screen, "record.cancelRecording").hasPrefix("Stop recording") }
        XCTAssertTrue(label(screen, "record.state").contains("Recording now"), label(screen, "record.state"))
    }

    /// testSetToRecordSaysSoWhenItsScheduleIsGone.
    func testSetToRecordSaysSoWhenItsScheduleIsGone() async throws {
        let (screen, browse) = try await open(.scheduled)
        let cancelRecordingShown = try await screen.find("record.cancelRecording")
        XCTAssertEqual(cancelRecordingShown.isEnabled, true)
        browse.schedules.removeAll { $0.id == 90 }
        try await screen.until("Cancel recording stayed on for a schedule that is gone") {
            screen.element("record.cancelRecording")?.isEnabled == false
        }
        XCTAssertNotEqual(screen.element("record.row.extra")?.isButton, true, "no change to a schedule that is gone")
        XCTAssertEqual(label(screen, "record.schedule"), "Done", "somewhere for the remote to stand")
        XCTAssertTrue(screen.says("This recording has finished or no longer exists, so it cannot be changed."))
        XCTAssertTrue(label(screen, "record.state").contains("Ended"), label(screen, "record.state"))
    }
}
#endif
