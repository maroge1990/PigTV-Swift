import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// The iPhone's Settings (iPhone design spec, section 8; `iphone-design/9-settings`): a menu, then a page; Settings ›
/// Sport two across, Scores first; the Guide's categories in one list.
final class SettingsPhoneRulesTests: XCTestCase {
    func testScoresComeFirstOnTheIPhoneAndLastElsewhere() {
        XCTAssertEqual(SettingsSportHome.phoneSections, [.scores, .mySports, .myFavourites])
        XCTAssertEqual(SettingsSportHome.sections, [.mySports, .myFavourites, .scores], "the iPad's and the Apple TV's stay")
        XCTAssertEqual(Set(SettingsSportHome.phoneSections), Set(SettingsSportHome.PageSection.allCases), "none left out")
    }

    /// The iPad's and the Apple TV's page is laid out from the same sizes as before the iPhone had one.
    @MainActor
    func testTheWideLookIsTheIPadsAndTheTelevisions() {
        let wide = SettingsSportLook.wide
        XCTAssertEqual(wide.tileColumns, 4)
        XCTAssertEqual(wide.tileHeight, SettingsSportHomeMetrics.tileHeight)
        XCTAssertEqual(wide.cardHeight, SettingsSportHomeMetrics.cardHeight)
        XCTAssertEqual(wide.gridGap, SettingsSportHomeMetrics.gridGap)
        XCTAssertTrue(wide.tileChevron)
        XCTAssertFalse(wide.phone)
    }

    /// Two across, a tile dragged down one row passes two places.
    func testAMoveOnTheIPhoneGoesByRowsOfTwo() {
        var reorder = SportTileReorder(order: ["A", "B", "C", "D"], columns: SettingsSportHome.phoneTileColumns)
        XCTAssertTrue(reorder.begin("A"))
        reorder.move(.down)
        XCTAssertEqual(reorder.order, ["B", "C", "A", "D"])
    }
}

#if os(iOS)
/// Fails before the review's fix: a save that ended after its step was left closed the same step opened again.
final class SettingsPhoneRouteTests: XCTestCase {
    func testEachOpeningOfAStepIsItsOwn() {
        XCTAssertNotEqual(SettingsPhoneRoute.step(.follow("Football")), .step(.follow("Football")))
        XCTAssertEqual(SettingsPhoneRoute.page(.sport), .page(.sport))
    }

    /// #678: only a sideways move is the menu's own; up and down scrolls it.
    func testTheMenuTakesOnlyASidewaysSwipe() {
        XCTAssertTrue(SettingsSidewaysSwipe.takes(CGPoint(x: 12, y: 3)))
        XCTAssertTrue(SettingsSidewaysSwipe.takes(CGPoint(x: -12, y: 3)))
        XCTAssertFalse(SettingsSidewaysSwipe.takes(CGPoint(x: 3, y: 12)))
        XCTAssertFalse(SettingsSidewaysSwipe.takes(CGPoint(x: 5, y: 5)))
    }

    /// Fails before the review's fix: the iPhone's Settings hid a category that its Guide went on listing.
    @MainActor
    func testACategoryHiddenInSettingsLeavesTheIPhonesGuide() {
        let wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
        defer { PadIdiom.isPad = wasPad }
        let app = AppModel()
        app.setCategories([PigBase.Category(rawID: "news", sourceId: 1, name: "News", channelCount: 3),
                           PigBase.Category(rawID: "kids", sourceId: 1, name: "Kids", channelCount: 2, hidden: true)])
        XCTAssertEqual(app.categories.map(\.name), ["News"])
        XCTAssertEqual(app.hiddenCategories.map(\.name), ["Kids"])
    }
}

/// The real page in an iPhone's window, on the offline fixture (Football and Cricket followed; Arsenal, Liverpool,
/// Australia).
@MainActor
final class SettingsPhoneTests: XCTestCase {
    private var screen: HostedScreen?
    private var wasPad = false

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
    }

    private func open(_ page: SettingsPage? = nil) async throws -> (HostedScreen, AppModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: true)
        SportFollowFixtures.apply(to: try XCTUnwrap(app.browse).sportFollows)
        app.requestedSettingsPage = page
        let shown = try HostedScreen(LibrarySettings(model: app, isTab: true)
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) }
            .pigPopUpHost(PigPopUpHost()), size: CGSize(width: 390, height: 844))
        screen = shown
        return (shown, app)
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    func testTheMenuSaysWhatEachPageIsSetTo() async throws {
        let (screen, _) = try await open()
        try await screen.until("the follows are read") {
            screen.element("settings.menu.sport")?.label == "Sport, 2 sports · 3 follows"
        }
        XCTAssertEqual(screen.identifiers(startingWith: "settings.menu."),
                       ["sport", "tvGuide", "account", "appearance", "labs", "about"].map { "settings.menu.\($0)" })
        let about = try await screen.find("settings.menu.about"), guide = try await screen.find("settings.menu.tvGuide")
        XCTAssertTrue(about.label.contains("App ") && about.label.contains("Server 0503"), about.label)
        XCTAssertTrue(guide.label.contains("shown"), guide.label)
        XCTAssertEqual(about.frame.width, 390 - 32, accuracy: 1, "full width")
        XCTAssertGreaterThanOrEqual(about.frame.height, 44)
        XCTAssertFalse(screen.exists("settings.back"), "no page is open")
    }

    func testATapMovesToThePageAndBackReturns() async throws {
        let (screen, _) = try await open()
        try await press(screen, "settings.menu.appearance")
        try await screen.find("appearance.dark", "the page")
        let title = try await screen.find("settings.page.title")
        XCTAssertEqual(title.label, "Appearance")
        XCTAssertEqual(title.frame.midX, 195, accuracy: 2, "in the middle")
        try await press(screen, "settings.back")
        try await screen.until("back on the menu") { !screen.exists("appearance.dark") && screen.exists("settings.menu.sport") }
    }

    func testSportHasItsScoresFirstThenTilesAndFavouritesTwoAcross() async throws {
        let (screen, _) = try await open(.sport)
        let football = try await screen.find("settings.sport.tile.Football").frame
        let cricket = try await screen.find("settings.sport.tile.Cricket").frame
        let rugby = try await screen.find("settings.sport.tile.Rugby league").frame
        let hide = try await screen.find("settings.sport.spoilerFree").frame
        let more = try await screen.find("settings.sport.delay.more").frame
        XCTAssertLessThan(hide.maxY, football.minY, "Scores first")
        XCTAssertLessThan(more.maxY, football.minY)
        XCTAssertGreaterThanOrEqual(more.height, 44, "−10 and +10 are big enough to touch")
        XCTAssertGreaterThanOrEqual(more.width, 44)
        XCTAssertEqual(football.minY, cricket.minY, accuracy: 1, "side by side")
        XCTAssertGreaterThan(rugby.minY, football.maxY, "two to a row")
        XCTAssertEqual(football.height, 72, accuracy: 1)
        XCTAssertEqual(football.width, cricket.width, accuracy: 1)
        XCTAssertGreaterThan(football.width, 160)
        XCTAssertLessThanOrEqual(cricket.maxX, 390)
        XCTAssertFalse(screen.exists("settings.sport.add"), "no Add sport: every sport is a tile")
    }

    func testAFadedSportIsFollowedWithUndoAndNoPopUp() async throws {
        let (screen, app) = try await open(.sport)
        let rugby = "settings.sport.tile.Rugby league"
        try await screen.until("not followed") { screen.element(rugby)?.value == "Off" }
        try await press(screen, rugby)
        try await screen.until("followed") { screen.element(rugby)?.value.hasPrefix("On") == true }
        try await screen.find("undo.toast.undo", "Undo is offered")
        XCTAssertFalse(screen.exists("settings.competitions"), "its competitions wait for the next tap")
        try await press(screen, "undo.toast.undo")
        try await screen.until("Undo stops it again") { screen.element(rugby)?.value == "Off" }
        XCTAssertNil(app.browse?.sportFollows.stoppedSports["Rugby league"], "and leaves no stop to bring back")
    }

    func testAFollowedSportOpensItsPopUpFromTheBottom() async throws {
        let (screen, _) = try await open(.sport)
        try await press(screen, "settings.sport.tile.Football")
        try await screen.find("settings.competitions.following")
        let sheet = try await screen.find("pop.sheet").frame
        XCTAssertEqual(sheet.width, 390, accuracy: 1)
    }

    func testTheCategoriesAreOneListWithTheirSwitches() async throws {
        let (screen, _) = try await open(.tvGuide)
        try await screen.until("the categories") { !screen.identifiers(startingWith: "settings.categories.row.").isEmpty }
        let rows = screen.elements.filter { $0.identifier.hasPrefix("settings.categories.row.") }
        XCTAssertGreaterThan(rows.count, 1)
        XCTAssertEqual(Set(rows.map { $0.frame.minX.rounded() }).count, 1, "one column")
        XCTAssertGreaterThan(rows[0].frame.width, 250, "the page's width")
    }

    /// Sign out is in the text colour, and asks in its row with both answers side by side.
    func testSignOutAsksInItsRow() async throws {
        let (screen, _) = try await open(.account)
        try await press(screen, "settings.account.signOut")
        let stay = try await screen.find("settings.account.stay").frame
        let leave = try await screen.find("settings.account.confirmSignOut").frame
        XCTAssertEqual(stay.midY, leave.midY, accuracy: 1)
        XCTAssertEqual(stay.width, leave.width, accuracy: 1, "one size")
        XCTAssertLessThanOrEqual(leave.maxX, 390 - 16)
        try await press(screen, "settings.account.stay")
        try await screen.until("the row is back") { screen.exists("settings.account.signOut") }
        XCTAssertFalse(screen.exists("settings.account.unseenDownloads"), "nothing hidden on this device")
    }

    /// Another account's downloads: how many and how large, never a title, and Delete asks in the row.
    func testDownloadsThisAccountCannotSeeAreDeletedOnlyAfterAsking() async throws {
        XCTAssertEqual(UnseenDownloadsText.title(.others(count: 6, bytes: 12_000_000_000)), "Downloads from another account or server")
        XCTAssertTrue(UnseenDownloadsText.detail(.others(count: 6, bytes: 12_000_000_000)).hasPrefix("6 · 12"))
        XCTAssertEqual(UnseenDownloadsText.question(.others(count: 6, bytes: 1)), "Delete 6 downloads?")
        XCTAssertEqual(UnseenDownloadsText.question(.others(count: 1, bytes: 1)), "Delete 1 download?")
        XCTAssertTrue(UnseenDownloadsText.consequence(.unreadable).hasPrefix("Yours too"))

        let there = RecordingDownloads.Unseen.others(count: 6, bytes: 12_000_000_000)
        var deleted: [RecordingDownloads.Unseen] = []
        let shown = try HostedScreen(Form { UnseenDownloadsRow(unseen: there) { deleted.append($0) } }, size: CGSize(width: 390, height: 844))
        screen = shown
        let row = try await shown.find("settings.account.unseenDownloads")
        XCTAssertTrue(row.label.contains("another account or server") && row.label.contains("6 · 12"), row.label)
        try await press(shown, "settings.account.deleteDownloads")
        try await press(shown, "settings.account.keepDownloads")
        try await shown.until("the row is back") { shown.exists("settings.account.unseenDownloads") }
        XCTAssertTrue(deleted.isEmpty)
        try await press(shown, "settings.account.deleteDownloads")
        try await press(shown, "settings.account.confirmDeleteDownloads")
        XCTAssertEqual(deleted, [there])
    }
}
#endif
