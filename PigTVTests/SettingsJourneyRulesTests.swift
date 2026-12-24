import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

#if os(tvOS)
/// Settings' content and presses on the real page in a window, on the offline fixture SettingsUITests, SportSettingsUITests
/// and SettingsSportPopUpsUITests use. Each test names the UI test whose checks it repeats. What the remote itself does
/// (where focus lands, Menu, a hold, moving a lifted tile) stays in PigTVUITests.
@MainActor
final class SettingsJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        GuidePerfProbe.setEnabled(false) // kept in the app's settings, so a test that stops half-way would leave it on for the next run
    }

    private func open(_ page: SettingsPage, olderServer: Bool = false) async throws -> HostedScreen {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: true)
        let follows = try XCTUnwrap(app.browse?.sportFollows)
        if olderServer { // no team ids: no names search
            follows.setFixture(SportFollowFixtures.follows, catalog: SportFollowFixtures.catalog,
                               names: ["Premier League": .init(kind: "team", names: ["Arsenal", "Chelsea"])], teamIds: false)
        } else {
            SportFollowFixtures.apply(to: follows)
        }
        app.requestedSettingsPage = page // as "Choose your sport" opens it
        let screen = try HostedScreen(LibrarySettings(model: app, isTab: true)
            .buttonStyle(PigSecondaryButtonStyle())
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) })
        self.screen = screen
        try await screen.find("settings.menu.\(page.rawValue)")
        return screen
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func gone(_ screen: HostedScreen, _ identifier: String, _ what: String, file: StaticString = #filePath,
                      line: UInt = #line) async throws {
        try await screen.until(what, file: file, line: line) { !screen.exists(identifier) }
    }

    /// Waits until the control reads `value`.
    private func reads(_ screen: HostedScreen, _ identifier: String, _ value: String, _ what: String = "",
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        try await screen.until("\(identifier) reads \(value). \(what)", file: file, line: line) {
            screen.element(identifier)?.value == value
        }
    }

    private func frame(_ screen: HostedScreen, _ identifier: String) async throws -> CGRect {
        try await screen.find(identifier).frame
    }

    private let football = "settings.sport.tile.Football", cricket = "settings.sport.tile.Cricket"
    private let rugby = "settings.sport.tile.Rugby league", tennis = "settings.sport.tile.Tennis"
    private let arsenal = "settings.sport.favourite.Football.Arsenal", liverpool = "settings.sport.favourite.Football.Liverpool"
    private let following = "settings.competitions.following", undo = "undo.toast.undo"

    // MARK: The menu and its pages

    /// testTheSummaryFollowsTheFocusAndAPressOpensThePage: the menu's rows and order, the page beside it.
    func testTheMenuListsItsPagesInOrderBesideTheOpenOne() async throws {
        let screen = try await open(.sport)
        XCTAssertEqual(screen.identifiers(startingWith: "settings.menu."),
                       ["sport", "tvGuide", "account", "appearance", "labs", "diagnostics", "about"].map { "settings.menu.\($0)" })
        let tops = screen.elements.filter { $0.identifier.hasPrefix("settings.menu.") }.map(\.frame.minY)
        XCTAssertEqual(tops, tops.sorted(), "top to bottom")
        let menu = try await frame(screen, "settings.menu.sport"), tile = try await frame(screen, football)
        XCTAssertGreaterThan(tile.minX, menu.maxX, "the page is beside the menu, not below it")
        print("EDGE unit menu=\(menu) tile=\(tile) safe=\(screen.window.safeAreaInsets) window=\(screen.window.frame) focus=\(String(describing: UIFocusSystem.focusSystem(for: screen.window)?.focusedItem))")
        try await reads(screen, "settings.menu.sport", "Selected")
        XCTAssertEqual(screen.element("settings.menu.appearance")?.value, "")
    }

    /// testAFixtureCanOpenAPage, and the press on Appearance in testTheSummaryFollowsTheFocusAndAPressOpensThePage.
    func testAppearanceOpensWithItsChoices() async throws {
        let screen = try await open(.appearance)
        try await screen.find("appearance.dark")
        try await reads(screen, "settings.menu.appearance", "Selected")
        XCTAssertFalse(screen.exists(football), "one page at a time")
    }

    /// testSignOutConfirmsInsideItsRow, without the focus and without signing out.
    func testSignOutConfirmsInsideItsRowAndStayPutsItBack() async throws {
        let screen = try await open(.account)
        try await press(screen, "settings.account.signOut")
        try await screen.find("settings.account.confirm", "the question is in the row")
        XCTAssertTrue(screen.exists("settings.account.confirmSignOut"))
        XCTAssertNil(screen.window.rootViewController?.presentedViewController, "a dialog asked instead")
        try await press(screen, "settings.account.stay")
        try await gone(screen, "settings.account.confirm", "Stay signed in left the confirmation open")
        try await screen.find("settings.account.signOut", "the row is back")
    }

    /// testTheGuideSpeedReadoutShowsItsLineWhileOn.
    func testTheGuideSpeedReadoutShowsItsLineWhileOn() async throws {
        let screen = try await open(.about)
        let toggle = "settings.guideReadout", summary = "settings.guideReadout.summary"
        if try await screen.find(toggle).value == "On" { // left on by an earlier run
            try await press(screen, toggle)
            try await gone(screen, summary, "off hides it")
        }
        XCTAssertFalse(screen.exists(summary), "no readout while the switch is off")
        try await press(screen, toggle)
        let line = try await screen.find(summary, "switching on showed no readout")
        XCTAssertTrue(line.label.contains("Apple "), line.label)
        XCTAssertTrue(screen.exists("settings.guideReadout.reset"))
        try await reads(screen, toggle, "On")
        try await press(screen, toggle)
        try await gone(screen, summary, "switching off left the readout")
    }

    // MARK: Sport: the page

    /// testTheSectionShowsTheFollowsAndOpensASport (SportSettingsUITests).
    func testTheSportPageShowsTheFollowsAndNothingRetired() async throws {
        let screen = try await open(.sport)
        try await reads(screen, football, "On, Premier League, Champions League", "followed, with its competitions")
        XCTAssertEqual(screen.element(football)?.label, "Football")
        XCTAssertEqual(screen.element(cricket)?.value, "On, International (men)")
        XCTAssertEqual(screen.element(rugby)?.value, "Off", "every catalogue sport is a tile")
        XCTAssertEqual(screen.element(tennis)?.value, "Off")
        for retired in ["settings.sport.add", "settings.sport.row.Football", "settings.sport.suggestion.add.League Cup",
                        "settings.menu.recording"] {
            XCTAssertFalse(screen.exists(retired), retired)
        }
        XCTAssertEqual(screen.element("settings.sport.spoilerFree")?.value, "On")
        XCTAssertTrue(screen.exists(arsenal) && screen.exists(liverpool), "the favourites")
        XCTAssertTrue(screen.exists("settings.sport.favourite.add"), "+ Add favourite")
    }

    /// testTheSportPageHasMySportsFirstAndTheScoresLast: the order down the page.
    func testMySportsComesFirstThenFavouritesThenScores() async throws {
        let screen = try await open(.sport)
        let mine = try await screen.find("settings.sport.heading.competitions")
        XCTAssertEqual(mine.label, "My sports", "#435")
        let favourites = try await frame(screen, "settings.sport.heading.favourites")
        let scores = try await frame(screen, "settings.sport.heading.scores")
        let tile = try await frame(screen, football)
        let hide = try await frame(screen, "settings.sport.spoilerFree"), delay = try await frame(screen, "settings.sport.delay")
        XCTAssertGreaterThan(tile.minY, mine.frame.maxY, "its tiles under it")
        XCTAssertGreaterThan(favourites.minY, tile.maxY, "then My favourites")
        XCTAssertGreaterThan(scores.minY, favourites.maxY, "Scores last")
        XCTAssertLessThan(scores.maxY, hide.minY, "Hide scores under Scores")
        XCTAssertGreaterThan(delay.minY, hide.maxY, "then Score delay")
        XCTAssertFalse(screen.exists("settings.sport.delay.value"), "its stepper is one level down")
        let titles = screen.elements.filter { $0.label == "Sport" && $0.frame.minX >= hide.minX - 1 }
        XCTAssertTrue(titles.isEmpty, "a page title: \(titles)")
    }

    /// testTheSportPageHasMySportsFirstAndTheScoresLast: the delay's own page.
    func testScoreDelayOpensItsStepperAndPlusTenAddsTen() async throws {
        let screen = try await open(.sport)
        try await press(screen, "settings.sport.delay")
        let valueShown = try await screen.find("settings.sport.delay.value")
        XCTAssertEqual(valueShown.label, "Score delay 30 seconds")
        try await press(screen, "settings.sport.delay.more")
        try await screen.until("+10 did not add ten") {
            screen.element("settings.sport.delay.value")?.label == "Score delay 40 seconds"
        }
    }

    /// testTheTilesAreFourToARowInTheCataloguesOrder.
    func testTheTilesAreFourToARowInOrder() async throws {
        let screen = try await open(.sport)
        try await screen.find(football)
        let tiles = screen.elements.filter { $0.identifier.hasPrefix("settings.sport.tile.") }.prefix(4)
        XCTAssertEqual(tiles.count, 4)
        XCTAssertEqual(Set(tiles.map { $0.frame.minY.rounded() }).count, 1, "one row of four: \(tiles)")
        XCTAssertEqual(tiles.map(\.frame.minX), tiles.map(\.frame.minX).sorted())
    }

    // MARK: Sport: a sport's pop-up

    /// testTheSectionShowsTheFollowsAndOpensASport, testATapOpensAFollowedSportsPopUp…
    func testAFollowedTileOpensItsCompetitionsWithNoSearch() async throws {
        let screen = try await open(.sport)
        try await press(screen, football)
        try await reads(screen, following, "On")
        XCTAssertEqual(screen.element("settings.competitions.Premier League")?.value, "On")
        XCTAssertEqual(screen.element("settings.competitions.A-League")?.value, "Off")
        XCTAssertFalse(screen.exists("settings.competitions.search"), "#438 (D1): no search")
    }

    /// testATilesPressFollowsThenOpensItsPopUpWhoseFollowingOffOffersUndo, without the hold and the focus.
    func testASportWithOneCompetitionIsFollowedInPlaceAndFollowingOffOffersUndo() async throws {
        let screen = try await open(.sport)
        try await press(screen, rugby)
        try await reads(screen, rugby, "On, NRL", "a press follows")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertFalse(screen.exists(following), "one competition: no pop-up")
        try await press(screen, rugby)
        try await press(screen, following)
        try await screen.find(undo)
        XCTAssertTrue(screen.says("Stopped following Rugby league"), "the toast's words")
        try await reads(screen, rugby, "Off", "Following off stops it")
        try await press(screen, undo)
        try await reads(screen, rugby, "On, NRL", "Undo brings it back")
    }

    /// testAPressOnASportWithSeveralCompetitionsFollowsItAndOpensThem.
    func testASportWithSeveralCompetitionsIsFollowedAndOpened() async throws {
        let screen = try await open(.sport)
        try await press(screen, tennis)
        try await screen.find(following, "the pop-up did not open after the follow")
        try await reads(screen, "settings.competitions.Grand Slams", "On", "its first competition on")
        XCTAssertEqual(screen.element("settings.competitions.ATP Tour")?.value, "Off")
        try await reads(screen, tennis, "On, Grand Slams")
        let joined = try await frame(screen, tennis), next = try await frame(screen, rugby)
        XCTAssertLessThan(joined.minX, next.minX, "the new follow joins the end of the followed tiles")
    }

    /// testTheLastCompetitionStaysOnAndFollowingOffStopsTheSport, without the focus.
    func testTheLastCompetitionStaysOnUntilAnotherIs() async throws {
        let screen = try await open(.sport)
        let only = "settings.competitions.Cricket", bbl = "settings.competitions.BBL"
        try await press(screen, cricket)
        try await reads(screen, only, "On")
        XCTAssertEqual(screen.element(only)?.isEnabled, false, "the sport's last competition can't be switched off here")
        XCTAssertEqual(screen.element(bbl)?.value, "Off")
        try await press(screen, bbl)
        try await reads(screen, bbl, "On", "BBL was not added")
        try await screen.until("with two on, either can go") { screen.element(only)?.isEnabled == true }
        try await press(screen, bbl)
        try await reads(screen, bbl, "Off", "BBL was not removed")
        try await press(screen, following)
        try await reads(screen, cricket, "Off", "Following off did not stop Cricket")
        try await gone(screen, following, "the pop-up closes first")
        try await screen.until("the toast's words") { screen.says("Stopped following Cricket") }
        try await press(screen, undo)
        try await reads(screen, cricket, "On, International (men)", "Undo did not bring Cricket back")
    }

    // MARK: Sport: a favourite's pop-up

    /// testATeamOpensWithFocusOnFavouriteAndMenuReturnsToItsCard, without the focus.
    func testATeamRecordedEveryGameSaysSoAndShowsItsNextRecording() async throws {
        let screen = try await open(.sport)
        try await reads(screen, arsenal, "Records every game", "Q1: the ring")
        XCTAssertEqual(screen.element(liverpool)?.value, "")
        try await press(screen, arsenal)
        try await reads(screen, "settings.team.favourite", "On")
        XCTAssertEqual(screen.element("settings.team.record")?.value, "On", "Record all games")
        XCTAssertTrue(screen.exists("settings.team.next"), "the rule's booked game")
        XCTAssertNil(screen.button("Done"), "no Done")
    }

    /// testFavouriteOffUnfollowsAtOnceWithUndo, testATeamPopUpClosesOnATapOutsideAndFavouriteOffOffersUndo.
    func testFavouriteOffUnfollowsAtOnceAndUndoBringsItBack() async throws {
        let screen = try await open(.sport)
        try await press(screen, liverpool)
        try await press(screen, "settings.team.favourite")
        try await screen.find(undo)
        XCTAssertTrue(screen.says("Unfollowed Liverpool"), "the toast's words")
        try await gone(screen, liverpool, "Liverpool is still a favourite")
        try await press(screen, undo)
        try await screen.find(liverpool, "Undo did not bring Liverpool back")
    }

    /// testRecordAllGamesFlipsAndOffOffersUndo, without the focus.
    func testRecordAllGamesFlipsAndOffOffersUndo() async throws {
        let screen = try await open(.sport)
        try await press(screen, liverpool)
        try await reads(screen, "settings.team.record", "Off")
        XCTAssertFalse(screen.exists("settings.team.next"), "nothing booked")
        try await press(screen, "settings.team.record")
        try await reads(screen, "settings.team.record", "On")
        try await reads(screen, liverpool, "Records every game", "the ring")
    }

    func testRecordAllGamesOffTakesTheRingAndUndoBringsItBack() async throws {
        let screen = try await open(.sport)
        try await press(screen, arsenal)
        try await press(screen, "settings.team.record")
        try await screen.find(undo)
        XCTAssertTrue(screen.says("Stopped recording Arsenal games"), "the toast's words")
        try await reads(screen, arsenal, "", "the ring stays after the rule went")
        try await press(screen, undo)
        try await reads(screen, arsenal, "Records every game", "Undo did not bring the rule back")
    }

    /// testAddFavouriteOpensOnItsSearchAndMenuReturns, without the focus.
    func testAddFavouriteOpensItsSearch() async throws {
        let screen = try await open(.sport)
        try await press(screen, "settings.sport.favourite.add")
        try await screen.find(field: "settings.addFavourite.search", "Search")
        XCTAssertEqual(screen.element("settings.addFavourite.title")?.label, "Add favourite")
    }

    /// testAnOlderServersAddFavouriteChoosesASportThenItsNames, without the focus.
    func testWithoutTeamIdsAddFavouriteAsksForTheSportThenItsNames() async throws {
        let screen = try await open(.sport, olderServer: true)
        try await press(screen, "settings.sport.favourite.add")
        try await screen.find("settings.chooseSport.Football", "the sport choice did not open")
        XCTAssertTrue(screen.exists("settings.chooseSport.Cricket"))
        try await press(screen, "settings.chooseSport.Football")
        try await screen.find(field: "settings.sport.search.field", "Search teams", "Football's name picker did not open")
    }
}
#endif
