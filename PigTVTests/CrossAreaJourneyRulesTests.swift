import SwiftUI
import XCTest
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

#if os(tvOS)
/// What a change on one area's page does to another area's page, on one signed-in fixture: the real pages in a window,
/// one after the other, as the tabs show them.
@MainActor
final class CrossAreaJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private func show(_ page: some View, _ app: AppModel) throws -> HostedScreen {
        screen?.close()
        let shown = try HostedScreen(page
            .buttonStyle(PigSecondaryButtonStyle())
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) })
        screen = shown
        return shown
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    /// Settings into Scheduled: Record all games off takes the team's booking off Scheduled at once, and leaves the
    /// others; Undo, pressed on Recordings, brings it back there and in Settings.
    func testRecordAllGamesOffInSettingsTakesItsBookingOffScheduledAndUndoBringsItBack() async throws {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: true)
        let browse = try XCTUnwrap(app.browse)
        SportFollowFixtures.apply(to: browse.sportFollows) // Arsenal's rule 7 has booked game 41
        GuideFixtures.addTeamBooking(to: browse) // another rule's booking, 94
        browse.recordingsNavigation.section = .scheduled

        var screen = try show(RecordingsView(model: browse, presenter: app.presenter), app)
        let booking = try await screen.find("scheduled.row.41", "Arsenal's booking")
        XCTAssertTrue(booking.label.contains("Team · Arsenal"), booking.label)

        app.requestedSettingsPage = .sport
        screen = try show(LibrarySettings(model: app, isTab: true), app)
        try await press(screen, "settings.sport.favourite.Football.Arsenal")
        try await press(screen, "settings.team.record")
        try await screen.find("undo.toast.undo", "Settings did not offer Undo")

        screen = try show(RecordingsView(model: browse, presenter: app.presenter), app)
        try await screen.find("scheduled.row.94", "the other rule's booking stays")
        XCTAssertFalse(screen.exists("scheduled.row.41"), "Arsenal's booking is still on Scheduled")
        try await press(screen, "undo.toast.undo")
        try await screen.find("scheduled.row.41", "Undo did not bring the booking back")

        app.requestedSettingsPage = .sport
        screen = try show(LibrarySettings(model: app, isTab: true), app)
        try await screen.find("settings.sport.favourite.Football.Arsenal")
        XCTAssertEqual(screen.element("settings.sport.favourite.Football.Arsenal")?.value, "Records every game", "the rule is back")
    }
}
#endif
