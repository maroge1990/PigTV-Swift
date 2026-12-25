import SwiftUI
import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

#if os(tvOS)
/// The Recordings tab's content and presses on the real page in a window, on the offline fixture RecordingsUITests uses.
/// Each test names the UI test whose checks it repeats. What the remote itself does (the walk between cards, a hold,
/// Menu, where focus lands) stays in PigTVUITests.
@MainActor
final class RecordingsJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private struct Fixture {
        var section = RecordedRules.Section.recorded
        /// The server's `GET /api/recordings` rows added to the fixture's.
        var rows: [[String: Any]] = []
        var state: String?
        /// Bookings added to the fixture's.
        var bookings: (BrowseModel) -> Void = { _ in }
        /// The app's own pop-ups and pages (the record page) drawn over the tab, as the app's root draws them.
        var hostsPages = false
    }

    private func open(_ fixture: Fixture = Fixture()) async throws -> (HostedScreen, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        browse.recordings += try JSONDecoder().decode([Recording].self, from: JSONSerialization.data(withJSONObject: fixture.rows))
        GuideFixtures.addSchedules(to: browse)
        fixture.bookings(browse)
        if let state = fixture.state { browse.setRecordingsFixtureState(state) }
        browse.recordingsNavigation.section = fixture.section
        let tab = RecordingsView(model: browse, presenter: app.presenter)
            .buttonStyle(PigSecondaryButtonStyle())
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) }
        let screen = try fixture.hostsPages
            ? HostedScreen(AnyView(tab.appPresentations(app.presenter, app: app, browse: browse)))
            : HostedScreen(AnyView(tab))
        self.screen = screen
        try await screen.until("\(fixture.section.rawValue) did not open") { shows(fixture.section, on: screen) }
        return (screen, browse)
    }

    /// The section is up. A full Scheduled or Recurring is a system scroll view, whose own name (`scheduled.section`) UI
    /// automation reads but a test inside the app does not always get, so its first heading counts too.
    private func shows(_ section: RecordedRules.Section, on screen: HostedScreen) -> Bool {
        switch section {
        case .recorded: screen.exists("recorded")
        case .scheduled: screen.exists("scheduled.section") || !screen.identifiers(startingWith: "scheduled.day.").isEmpty
        case .recurring: screen.exists("recurring.section") || !screen.identifiers(startingWith: "recurring.group.").isEmpty
        }
    }

    /// Presses the control on screen with `identifier`.
    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func gone(_ screen: HostedScreen, _ identifier: String, _ what: String, file: StaticString = #filePath,
                      line: UInt = #line) async throws {
        try await screen.until(what, file: file, line: line) { !screen.exists(identifier) }
    }

    /// The number on a section pill ("Scheduled 2").
    private func count(_ screen: HostedScreen, _ section: RecordedRules.Section) -> Int? {
        screen.element("recordings.section.\(section.rawValue)")?.label.split(separator: " ").last.flatMap { Int($0) }
    }

    private func label(_ screen: HostedScreen, _ identifier: String) -> String { screen.element(identifier)?.label ?? "" }

    // MARK: Recorded

    /// testRecordedPageHeaderContinueLibraryAndScheduledPill.
    func testRecordedHasItsHeaderContinueWatchingAndLibraryAndThePillShowsScheduled() async throws {
        let (screen, _) = try await open()
        XCTAssertFalse(screen.exists("recordings.featured"), "no banner")
        try await screen.find("recordings.section.recorded")
        XCTAssertTrue(label(screen, "recordings.section.scheduled").hasPrefix("Scheduled"))
        XCTAssertTrue(label(screen, "recordings.section.recurring").hasPrefix("Recurring"))
        XCTAssertEqual(label(screen, "recorded.filter"), "All · Filter")
        let continuing = try await screen.find("recorded.continue").frame
        let library = try await screen.find("recorded.library").frame
        XCTAssertLessThan(continuing.minY, library.minY, "Continue watching above the library")
        XCTAssertEqual(screen.identifiers(startingWith: "recorded.card.c:"), ["recorded.card.c:r:30", "recorded.card.c:r:29"],
                       "partly watched, newest first, and nothing not started")
        XCTAssertTrue(screen.exists("recorded.card.l:r:30"), "a Continue watching recording is in the library too")
        XCTAssertFalse(screen.exists("recorded.card.l:r:25"), "a failed recording is not on the tab")
        let counts = label(screen, "recorded.counts")
        XCTAssertTrue(counts.hasPrefix("Newest first · ") && counts.contains("titles") && counts.contains("recordings"), counts)

        try await press(screen, "recordings.section.scheduled")
        try await screen.until("the Scheduled pill did not show Scheduled") { shows(.scheduled, on: screen) }
        try await screen.find("scheduled.row.90", "the series booking")
        XCTAssertFalse(screen.exists("recorded.filter"), "the filter is Recorded's alone")
    }

    /// testNothingRecordedShowsTheEmptyPageUnderTheHeader.
    func testNothingRecordedShowsTheEmptyPageUnderTheHeader() async throws {
        let (screen, _) = try await open(Fixture(state: "no-recordings"))
        let empty = try await screen.find("recordings.empty").frame
        let pill = try await screen.find("recordings.section.scheduled", "the section pills stay").frame
        XCTAssertGreaterThan(empty.minY, pill.maxY, "under the header")
        for absent in ["recorded.filter", "recorded.library", "recordings.comingUp"] { XCTAssertFalse(screen.exists(absent), absent) }
        XCTAssertFalse(screen.says("Record a programme from the TV Guide"), "no hint line on the TV")
    }

    /// testACardOpensViewRecordingAndMenuGoesBack, the press.
    func testACardWithNothingToPlayOpensViewRecording() async throws {
        let (screen, _) = try await open()
        try await press(screen, "recorded.card.l:r:31")
        try await screen.find("recording.facts", "View recording did not open")
    }

    /// testPressingAPartlyWatchedCardAsksWithResumeFocused, the press and the choice.
    func testAPartlyWatchedCardAsksResumeOrStartAgain() async throws {
        let (screen, _) = try await open()
        try await press(screen, "recorded.card.c:r:30")
        let resume = try await screen.find("recorded.choice.resume")
        XCTAssertTrue(resume.label.hasPrefix("Resume from "), resume.label)
        let again = try await screen.find("recorded.choice.startAgain")
        XCTAssertLessThan(resume.frame.minY, again.frame.minY, "Resume first")
        XCTAssertFalse(screen.exists("recorded.choice.watchFromLive"), "no live row on a finished recording")
    }

    /// testPressingARecordingBeingMadeOffersWatchFromStartOrLive, the press and the choice.
    func testARecordingBeingMadeAsksStartOrLive() async throws {
        let now = Date().timeIntervalSince1970 * 1000
        let (screen, _) = try await open(Fixture(rows: [[
            "id": 950, "title": "Evening News Live", "channel_name": "ABC TV", "status": "recording",
            "started_at": now - 0.3 * 3_600_000, "duration_sec": 1080, "watch_live": true]]))
        try await press(screen, "recorded.card.l:r:950")
        let start = try await screen.find("recorded.choice.watchFromStart")
        let live = try await screen.find("recorded.choice.watchFromLive")
        XCTAssertLessThan(start.frame.minY, live.frame.minY, "Watch from start first")
        XCTAssertFalse(screen.exists("recorded.choice.resume"), "no Resume while it records")
    }

    /// testAGroupCardOpensItsPanelWithItsParts.
    func testTwoPartsOfOneGameAreOneCardWhosePanelListsThem() async throws {
        let now = Date().timeIntervalSince1970 * 1000, hour = 3_600_000.0, key = "uitest:f1:1"
        let (screen, _) = try await open(Fixture(rows: [
            ["id": 960, "title": "F1: Test Grand Prix · Qualifying", "channel_name": "Sky Sports F1", "status": "completed",
             "started_at": now - 3 * hour, "duration_sec": 5400, "gameId": key],
            ["id": 961, "title": "F1: Test Grand Prix · Race", "channel_name": "Sky Sports F1", "status": "completed",
             "started_at": now - 1 * hour, "duration_sec": 7200, "gameId": key]]))
        let group = try await screen.find("recorded.card.l:e:g:\(key)", "the two parts are not one card")
        XCTAssertTrue(group.label.contains("2 parts"), group.label)
        XCTAssertFalse(screen.exists("recorded.card.l:r:960") || screen.exists("recorded.card.l:r:961"), "a part has a card of its own")
        XCTAssertTrue(group.press())
        let panel = try await screen.find("recorded.panel")
        XCTAssertGreaterThan(panel.frame.midX, screen.window.frame.midX, "the panel is at the right")
        XCTAssertTrue(label(screen, "recorded.panel.part.0").hasPrefix("Qualifying"), label(screen, "recorded.panel.part.0"))
        XCTAssertTrue(label(screen, "recorded.panel.part.1").hasPrefix("Race"), label(screen, "recorded.panel.part.1"))
        XCTAssertFalse(screen.exists("recorded.panel.part.2"), "two parts only")
    }

    /// testTheFilterAppliesLiveAndResetFiltersClearsIt.
    func testTheFilterAppliesLiveAndResetClearsIt() async throws {
        let (screen, browse) = try await open()
        try await press(screen, "recorded.filter")
        try await screen.find("recorded.filter.panel")
        XCTAssertTrue(label(screen, "recorded.filter.matches").hasPrefix("Library · "), label(screen, "recorded.filter.matches"))
        for row in ["content", "watch", "sort"] { XCTAssertTrue(screen.exists("recorded.filter.row.\(row)"), "the \(row) row") }
        XCTAssertEqual(screen.element("recorded.filter.reset")?.isEnabled, false, "nothing to reset yet")
        try await press(screen, "recorded.filter.row.watch")
        try await press(screen, "recorded.filter.option.Unwatched")
        try await screen.find("recorded.filter.row.watch", "back to the rows")
        XCTAssertTrue(label(screen, "recorded.filter.row.watch").hasSuffix("Unwatched"), label(screen, "recorded.filter.row.watch"))
        XCTAssertTrue(browse.recordingsNavigation.recordedFilter.isActive)
        try await gone(screen, "recorded.card.l:r:30", "a partly watched card stays while filtered")
        XCTAssertFalse(screen.exists("recorded.card.l:r:28"), "a watched card stays")
        XCTAssertFalse(screen.identifiers(startingWith: "recorded.card.l:").contains { $0.hasPrefix("recorded.card.l:a:") }, "a failed one stays")
        XCTAssertTrue(screen.exists("recorded.card.l:r:24"), "an unwatched card goes")
        XCTAssertFalse(screen.exists("recorded.continue"), "Continue watching while filtered")
        XCTAssertEqual(label(screen, "recorded.filter"), "Unwatched · Filter")
        XCTAssertTrue(label(screen, "recorded.counts").contains("match"), label(screen, "recorded.counts"))

        try await press(screen, "recorded.filter.reset")
        try await screen.find("recorded.card.l:r:30", "the partly watched card is back")
        XCTAssertEqual(label(screen, "recorded.filter"), "All · Filter")
        XCTAssertTrue(label(screen, "recorded.counts").contains("titles"), label(screen, "recorded.counts"))
    }

    // MARK: Scheduled and Recurring

    /// testScheduledListsBookingsUnderDayHeadingsWithWhoScheduledThem.
    func testScheduledListsBookingsUnderDaysWithWhoScheduledThem() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: GuideFixtures.addTeamBooking))
        let series = try await screen.find("scheduled.row.90"), team = try await screen.find("scheduled.row.94")
        XCTAssertTrue(series.label.contains("Series · New episodes"), series.label)
        XCTAssertTrue(team.label.contains("Team · Collingwood"), team.label)
        XCTAssertLessThan(series.frame.minY, team.frame.minY, "in start order")
        XCTAssertFalse(screen.identifiers(startingWith: "scheduled.day.").isEmpty, "day headings")
        XCTAssertTrue(screen.words.contains("Tomorrow"), "tomorrow's heading")
        XCTAssertFalse(screen.words.contains { $0.hasPrefix("Manage") }, "no Manage buttons")
        XCTAssertFalse(screen.exists("scheduled.row.91"), "a failed booking is not scheduled")
        XCTAssertEqual(count(screen, .scheduled), 2)
    }

    /// testSkippingATeamBookingActsAtOnceAndUndoBringsItBack.
    func testSkippingATeamBookingActsAtOnceAndUndoBringsItBack() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: GuideFixtures.addTeamBooking))
        try await press(screen, "scheduled.row.94")
        let skip = try await screen.find("scheduled.option.skip")
        XCTAssertEqual(skip.label, "Skip this game")
        XCTAssertEqual(screen.identifiers(startingWith: "scheduled.option."), ["scheduled.option.skip"], "one action")
        XCTAssertTrue(skip.press())
        try await screen.find("undo.toast.undo")
        XCTAssertTrue(screen.says("Collingwood v Carlton skipped"), "the toast's words")
        try await gone(screen, "scheduled.row.94", "the booking did not go at once")
        XCTAssertEqual(count(screen, .scheduled), 1, "the count drops")
        try await press(screen, "undo.toast.undo")
        try await screen.find("scheduled.row.94", "Undo did not bring the booking back")
        XCTAssertEqual(count(screen, .scheduled), 2)
        try await gone(screen, "undo.toast.undo", "the toast stays after Undo")
    }

    /// testCancellingAOneOffMovesFocusToTheNextRow, without where focus lands.
    func testAOneOffOffersCancelRecording() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: { model in
            GuideFixtures.addClash(to: model, at: Date().addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        }))
        try await press(screen, "scheduled.row.92")
        let cancel = try await screen.find("scheduled.option.cancel")
        XCTAssertEqual(cancel.label, "Cancel recording")
        XCTAssertTrue(cancel.press())
        try await gone(screen, "scheduled.row.92", "the booking did not go")
    }

    /// maroge1990/PigTV#681: Change recording in the pop-up closes it and opens the booking's record page.
    func testChangeRecordingOpensTheRecordPage() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: { model in
            let from = Date().timeIntervalSince1970 * 1000 + 3_600_000
            let row: [String: Any] = ["id": 96, "title": "Identified Show", "channel_name": "ABC TV", "program_start": from,
                                      "program_end": from + 3_600_000, "status": "scheduled", "source_id": 1,
                                      "channel_item_id": "77"]
            model.schedules += (try? JSONDecoder().decode([ScheduledRecording].self,
                                                          from: JSONSerialization.data(withJSONObject: [row]))) ?? []
        }, hostsPages: true))
        try await press(screen, "scheduled.row.96")
        try await press(screen, "scheduled.option.change")
        try await screen.find("record.cancelRecording", "no record page")
    }

    /// testStoppingARecordingInProgressAsksFirst.
    func testStoppingARecordingInProgressAsksFirstThenSendsOneCancel() async throws {
        let (screen, browse) = try await open(Fixture(section: .scheduled, bookings: GuideFixtures.addRecordingNow))
        try await press(screen, "scheduled.row.95")
        let stopShown = try await screen.find("scheduled.option.stop")
        XCTAssertEqual(stopShown.label, "Stop recording")
        try await press(screen, "scheduled.option.stop")
        let question = try await screen.find("scheduled.stop.question", "it asks first")
        XCTAssertTrue(question.label.contains("Stop recording Evening News?"), question.label)
        XCTAssertFalse(screen.exists("undo.toast"), "nothing done yet")
        try await press(screen, "scheduled.stop.keep")
        try await gone(screen, "scheduled.options", "Keep recording closes it")
        XCTAssertTrue(screen.exists("scheduled.row.95"))
        XCTAssertEqual(browse.recordingStore.fixtureCancels, [], "asking and Keep recording sent nothing")

        try await press(screen, "scheduled.row.95")
        try await press(screen, "scheduled.option.stop")
        try await press(screen, "scheduled.stop.confirm")
        try await gone(screen, "scheduled.row.95", "stopped, it goes")
        XCTAssertEqual(browse.recordingStore.fixtureCancels, [95], "exactly one cancel, of this booking")
        XCTAssertFalse(screen.exists("undo.toast"), "stopped at once, no Undo")
    }

    /// testALosingBookingStillOffersRecordThisOneInstead.
    func testABookingThatLosesItsClashSaysSoAndOffersToRecordInstead() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: { model in
            GuideFixtures.addClash(to: model, at: Date().addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        }))
        let loser = try await screen.find("scheduled.row.93")
        XCTAssertTrue(loser.label.contains("Clashes with \u{201C}Evening Match\u{201D}, which was scheduled first."), loser.label)
        XCTAssertTrue(label(screen, "scheduled.row.92").contains("this one records; Late Movie waits"), label(screen, "scheduled.row.92"))
        XCTAssertTrue(loser.press())
        try await screen.find("scheduled.option.cancel", "the pop-up's own action")
        try await screen.until("what the choice can cost is said beside it") {
            screen.says("If you record this one instead, you may lose Evening Match (Fox Footy 504).")
        }
        try await press(screen, "scheduled.option.chooseInstead")
        try await screen.until("the choice is confirmed first") { screen.says("Record Late Movie instead?") }
        XCTAssertNotNil(screen.button("Record this one"))
    }

    /// testRecurringGroupsTheRulesWithCoverageAndNextRecording.
    func testRecurringGroupsTheRulesWithCoverageAndNextRecording() async throws {
        let (screen, _) = try await open(Fixture(section: .recurring, bookings: GuideFixtures.addTeamBooking))
        let team = try await screen.find("recurring.row.8"), series = try await screen.find("recurring.row.7")
        XCTAssertFalse(screen.exists("recurring.row.9"), "a rule that is off is not recurring")
        let teams = try await screen.find("recurring.group.teams").frame, shows = try await screen.find("recurring.group.series").frame
        XCTAssertLessThan(teams.minY, shows.minY, "Sports teams first")
        XCTAssertTrue(team.label.contains("Your Australian Football competitions"), team.label)
        XCTAssertFalse(team.label.contains("All competitions"), team.label)
        XCTAssertTrue(team.label.contains("Tomorrow"), "the next recording: \(team.label)")
        XCTAssertTrue(series.label.contains("New episodes"), series.label)
        XCTAssertEqual(count(screen, .recurring), 2)
        XCTAssertFalse(screen.words.contains { $0.hasPrefix("Manage") }, "no Manage buttons")
    }

    /// testStoppingARuleActsAtOnceAndUndoBringsItBack, without where focus lands.
    func testStoppingARuleTakesItsBookingsAndUndoBringsBothBack() async throws {
        let (screen, _) = try await open(Fixture(section: .recurring, bookings: GuideFixtures.addTeamBooking))
        try await press(screen, "recurring.row.8")
        let stop = try await screen.find("recurring.option.stop")
        XCTAssertEqual(stop.label, "Stop recording Collingwood games")
        XCTAssertNil(screen.button("Keep"), "no Keep button")
        XCTAssertTrue(stop.press())
        try await screen.find("undo.toast.undo")
        XCTAssertTrue(screen.says("Stopped recording Collingwood games"), "the toast's words")
        try await gone(screen, "recurring.row.8", "the rule did not go at once")
        XCTAssertEqual(count(screen, .recurring), 1)
        XCTAssertEqual(count(screen, .scheduled), 1, "its booking (94) goes with it")
        try await press(screen, "undo.toast.undo")
        try await screen.find("recurring.row.8", "Undo did not bring the rule back")
        XCTAssertEqual(count(screen, .recurring), 2)
        XCTAssertEqual(count(screen, .scheduled), 2)
    }

    /// testEmptySectionsAreWordsOnly.
    func testEmptySectionsAreWordsOnly() async throws {
        let (screen, _) = try await open(Fixture(section: .scheduled, bookings: { model in
            model.schedules = []
            model.recordingStore.rules = []
        }))
        let emptyShown = try await screen.find("scheduled.empty")
        XCTAssertEqual(emptyShown.label, "Nothing scheduled")
        XCTAssertEqual(count(screen, .scheduled), 0)
        XCTAssertNil(screen.button("Open the TV Guide"), "no button")
        try await press(screen, "recordings.section.recurring")
        let recurringShown = try await screen.find("recurring.empty")
        XCTAssertEqual(recurringShown.label, "No recurring recordings")
    }
}
#endif
