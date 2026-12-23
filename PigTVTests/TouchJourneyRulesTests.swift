import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

#if os(iOS)
/// The iPad's and iPhone's pages inside the real tabs in a window, on the offline fixtures the touch UI suites use. Each
/// test names the UI test whose checks it repeats and skips on the other device. Drags, swipes, holds, a tap outside a
/// pop-up and turning the device stay in PigTVUITests.
@MainActor
final class TouchJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        HostedScreen.way = nil
    }

    private func only(_ idiom: UIUserInterfaceIdiom) throws {
        guard UIDevice.current.userInterfaceIdiom == idiom else { throw XCTSkip("\(idiom == .pad ? "iPad" : "iPhone") only") }
    }

    /// The app's tabs, open on `tab`, on the Home fixture.
    private func open(_ tab: String, sportFollows: Bool = false, _ change: (AppModel, BrowseModel) throws -> Void = { _, _ in })
    async throws -> (HostedScreen, AppModel, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: sportFollows)
        let browse = try XCTUnwrap(app.browse)
        if sportFollows { SportFollowFixtures.apply(to: browse.sportFollows) }
        GuideFixtures.addSchedules(to: browse)
        browse.sportFront.setFixture(try JSONDecoder().decode(SportFront.self, from: Fixture.data("sport-front-0381.json")))
        try change(app, browse)
        let screen = try HostedScreen(LibraryView(model: app, initialTab: tab)
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) })
        self.screen = screen
        return (screen, app, browse)
    }

    /// The front page on sport-pages-d43.json, its times moved to the clock.
    private func openSportPages(_ change: (inout [String: Any]) -> Void = { _ in }) async throws -> HostedScreen {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-pages-d43.json")) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let pages = try XCTUnwrap(Self.shifted(json, by: delta) as? [String: Any])
        var front = try XCTUnwrap(pages["front"] as? [String: Any])
        change(&front)
        let leagues = pages["leagues"] as? [String: Any] ?? [:]
        let app = AppModel()
        app.injectHomeFixture(sportFront: true, cricket: true, pageLeagues: leagues.keys.sorted(), events: true)
        let browse = try XCTUnwrap(app.browse)
        browse.sportFront.setFixture(try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: front)))
        for (league, value) in leagues {
            browse.leaguePages.setFixture(try JSONDecoder().decode(LeaguePage.self, from: JSONSerialization.data(withJSONObject: value)),
                                          league: league)
        }
        browse.f1Page.setFixture(F1Page(available: false))
        browse.nflPage.setFixture(NFLPage(available: false))
        let screen = try HostedScreen(LibraryView(model: app))
        self.screen = screen
        try await screen.find(PadIdiom.isPad ? "sport.front" : "sport.home.liveNow", "the Sport home")
        return screen
    }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if let dict = value as? [String: Any] {
            return dict.mapValues { inner -> Any in
                if let number = inner as? Double, number > 1e12 { return number + delta }
                return shifted(inner, by: delta)
            }
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func label(_ screen: HostedScreen, _ identifier: String) -> String { screen.element(identifier)?.label ?? "" }

    private func title(_ screen: HostedScreen, _ name: String) -> CGRect? {
        screen.elements.first { $0.identifier == "page.header.title" && $0.label == name }?.frame
    }

    // MARK: Every tab

    /// PageHeaderPlacementUITests.testThePigAndTitleStayPutAcrossTabs, SportPhoneFrontUITests.testTheSportHeaderIsEveryTabsHeader.
    func testTheHeaderStaysPutAcrossTheIPhonesTabs() async throws {
        try only(.phone)
        let (screen, app, _) = try await open("sport")
        try await screen.until("the Sport header") { title(screen, "Sport") != nil }
        let sport = try XCTUnwrap(title(screen, "Sport"))
        for (tab, name) in [("guide", "TV Guide"), ("recordings", "Recordings"), ("settings", "Settings")] {
            app.requestedTab = tab
            try await screen.until("the \(name) header") { title(screen, name) != nil }
            let frame = try XCTUnwrap(title(screen, name))
            XCTAssertEqual(frame.minX, sport.minX, accuracy: 0.5, "\(name): title x")
            XCTAssertEqual(frame.minY, sport.minY, accuracy: 0.5, "\(name): title y")
            XCTAssertEqual(frame.height, sport.height, accuracy: 0.5, "\(name): title height")
        }
    }

    /// PageHeaderPlacementUITests.testThePigAndTitleStayPutAcrossTabs on the iPad.
    func testTheIPadsTabsHaveThePigOnTheTabLineAndNoHeaderRow() async throws {
        try only(.pad)
        let (screen, app, _) = try await open("sport")
        for (tab, name) in [("sport", "Sport"), ("guide", "TV Guide"), ("recordings", "Recordings"), ("settings", "Settings")] {
            app.requestedTab = tab
            let pig = try await screen.find("sport.pad.pig", "\(name): the pig")
            XCTAssertEqual(pig.frame.midY, 53, accuracy: 2, "\(name): R1, the 44 pt pig centred at y 53")
            XCTAssertNil(title(screen, name), "\(name): A3, no header row")
        }
    }

    // MARK: Recordings

    /// IPadRecordingsUITests.testRecordedPageHasContinueWatchingAboveAThreeColumnLibrary, testTheStripStartsWhereTheOtherTabsStart.
    func testTheIPadsRecordedPageIsThreeColumnsUnderItsStrip() async throws {
        try only(.pad)
        let (screen, _, _) = try await open("recordings")
        let continuing = try await screen.find("recorded.continue").frame, library = try await screen.find("recorded.library").frame
        XCTAssertLessThan(continuing.maxY, library.minY + 1, "Continue above the library")
        for retired in ["recordings.featured", "recordings.pad", "recordings.latest", "recordings.comingUp"] {
            XCTAssertFalse(screen.exists(retired), retired)
        }
        XCTAssertEqual(label(screen, "recorded.filter"), "All · Filter")
        XCTAssertTrue(screen.exists("recorded.card.c:r:30") && screen.exists("recorded.card.c:r:29"), "the partly watched recordings")
        XCTAssertTrue(label(screen, "recorded.counts").hasPrefix("Newest first · "), label(screen, "recorded.counts"))
        let cards = screen.identifiers(startingWith: "recorded.card.l:").compactMap { screen.element($0)?.frame }
        XCTAssertGreaterThan(cards.count, 3)
        for card in cards.prefix(3) {
            XCTAssertEqual(card.minY, cards[0].minY, accuracy: 1, "three on the first row")
            XCTAssertEqual(card.width, cards[0].width, accuracy: 1, "one width")
            XCTAssertLessThanOrEqual(card.maxX, screen.window.bounds.maxX, "on screen")
        }
        if cards.count > 3 { XCTAssertGreaterThan(cards[3].minY, cards[0].maxY, "the fourth starts the next row") }
        for section in ["recorded", "scheduled", "recurring"] {
            let pill = "recordings.section.\(section)"
            try await press(screen, pill)
            let pillShown = try await screen.find(pill)
            XCTAssertEqual(pillShown.frame.minY, 100, accuracy: 1, "\(section): the strip at y 100")
        }
    }

    /// IPadRecordingsUITests.testTappingAPartlyWatchedCardAsksResumeOrStartAgain,
    /// IPadPopUpMotionUITests.testThePlayChoiceOnAPartWatchedCardIsANarrowPopUp (without the motion and the keys).
    func testAPartlyWatchedCardAsksResumeOrStartAgainOnTheIPad() async throws {
        try only(.pad)
        let (screen, _, _) = try await open("recordings")
        try await press(screen, "recorded.card.c:r:30")
        let resume = try await screen.find("recorded.choice.resume")
        XCTAssertTrue(resume.label.hasPrefix("Resume from "), resume.label)
        let again = try await screen.find("recorded.choice.startAgain")
        XCTAssertLessThan(resume.frame.minY, again.frame.minY, "Resume first")
        XCTAssertFalse(screen.exists("recorded.choice.watchFromLive"))
    }

    /// IPadRecordingsUITests.testScheduledAndRecurringActAtOnceWithUndo, IPadPopUpMotionUITests.testTheBookingOptionsPopUpGrowsFrom94Percent
    /// (without the motion).
    func testSkippingABookingOnTheIPadActsAtOnceWithUndo() async throws {
        try only(.pad)
        let (screen, _, _) = try await open("recordings")
        try await press(screen, "recordings.section.scheduled")
        let row = try await screen.find("scheduled.row.90", "the series booking")
        XCTAssertTrue(row.label.contains("Series · New episodes"), row.label)
        XCTAssertTrue(row.press())
        let skipShown = try await screen.find("scheduled.option.skip")
        XCTAssertEqual(skipShown.label, "Skip this episode")
        try await press(screen, "scheduled.option.skip")
        try await screen.find("undo.toast")
        try await screen.until("the booking goes at once") { !screen.exists("scheduled.row.90") }
        try await press(screen, "undo.toast.undo")
        try await screen.find("scheduled.row.90", "Undo brings it back")
    }

    /// TouchColumnsUITests.testTheRecordingCardAndComingUpShareOneWidth, testTheIPhoneRecordingCardOffersDownload.
    func testTheIPhonesRecordingCardAndComingUpShareTheHeadersEdges() async throws {
        try only(.phone)
        let (screen, _, _) = try await open("recordings")
        let card = try await screen.find("recordings.stack.card").frame, coming = try await screen.find("recordings.comingUp.card").frame
        XCTAssertEqual(card.minX, coming.minX, accuracy: 1)
        XCTAssertEqual(card.maxX, coming.maxX, accuracy: 1)
        XCTAssertEqual(card.minX, 16, accuracy: 1, "the header's edge")
        try await screen.find("recording.download", "Download on the card")
    }

    // MARK: Guide

    /// IPadGuideUITests.testTheGuidePage, without tomorrow's chip.
    func testTheIPadsGuideIsOneBandOverTheGrid() async throws {
        try only(.pad)
        let (screen, _, _) = try await open("guide")
        try await screen.find("guide.pad")
        for gone in ["guide.jump", "guide.strip.details"] { XCTAssertFalse(screen.exists(gone), gone) }
        let category = try await screen.find("guide.category").frame
        XCTAssertEqual(category.minY, 100, accuracy: 1, "the band at y 100")
        XCTAssertEqual(category.height, 44, accuracy: 1, "one line, 44 high")
        for chip in screen.elements where chip.identifier.hasPrefix("guide.day.") {
            XCTAssertEqual(chip.frame.minY, category.minY, accuracy: 1, "the chips on the band's line: \(chip)")
        }
        XCTAssertTrue(screen.exists("guide.day.Now"))
    }

    // MARK: Sport

    /// IPadParityUITests.testSportHomeIsOneScreen, IPadSportHomeUITests.testPortraitStacksTheSectionsAndLandscapePutsThemSideBySide
    /// both ways round.
    func testTheIPadsSportHomeIsOneScreen() async throws {
        try only(.pad)
        for way in HostedScreen.Way.allCases {
            HostedScreen.way = way
            let screen = try await openSportPages()
            try await screen.find("sport.home.liveNow")
            try await screen.find("sport.home.comingUp")
            for retired in ["sport.home.catchUp", "sport.front.banners", "sport.front.row", "sport.front.allGames"] {
                XCTAssertFalse(screen.exists(retired), retired)
            }
            XCTAssertTrue(screen.identifiers(startingWith: "sport.chip.").isEmpty, "no sport buttons")
            let cards = screen.elements.filter { $0.identifier.hasPrefix("sport.front.game.") }
            XCTAssertFalse(cards.isEmpty)
            for card in cards {
                XCTAssertLessThanOrEqual(card.frame.maxY, screen.window.bounds.maxY, "on screen: \(card)")
                XCTAssertLessThanOrEqual(card.frame.maxX, screen.window.bounds.maxX, "inside the window: \(card)")
            }
            let live = try await screen.find("sport.home.liveNow").frame, coming = try await screen.find("sport.home.comingUp").frame
            if way == .portrait {
                XCTAssertGreaterThan(coming.minY, live.minY, "upright: Coming up under Live now")
            } else {
                XCTAssertGreaterThan(coming.minX, live.minX, "sideways: Coming up beside Live now")
            }
            screen.close()
        }
    }

    /// SportPhoneFrontUITests.testTheCarouselAndOneCardPerSport.
    func testTheIPhonesSportHomeHasItsFollowsAndACardPerSport() async throws {
        try only(.phone)
        let screen = try await openSportPages()
                XCTAssertTrue(screen.exists("sport.front.follow.0"), "the first follow's card")
        XCTAssertFalse(screen.exists("sport.front.scores"), "D7: no Scores chip")
        XCTAssertFalse(screen.exists("sport.pad.pig") || screen.exists("sport.front.allGames"), "nothing of the iPad's")
        XCTAssertGreaterThanOrEqual(screen.identifiers(startingWith: "sport.front.group.").count, 2, "a card per sport")
        let header = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("sport.rail.header.") && $0.isButton })
        XCTAssertTrue(header.press())
        try await screen.find("sport.page.\(header.identifier.dropFirst("sport.rail.header.".count))", "the header opens its page")
    }

    /// SportPhoneFrontUITests.testASportPageShowsItsLeaguesRoundAndTableInline.
    func testAnIPhoneSportPageHasItsRoundThenItsTable() async throws {
        try only(.phone)
        let screen = try await openSportPages()
        try await press(screen, "sport.rail.header.Australian football")
        try await screen.find("sport.page.Australian football")
        for retired in ["sport.page.phone.carousel", "sport.page.more"] { XCTAssertFalse(screen.exists(retired), retired) }
        try await screen.until("the round and the table inline") {
            !screen.identifiers(startingWith: "sport.fixture.grid.").isEmpty && !screen.identifiers(startingWith: "sport.fixture.table.").isEmpty
        }
        let grid = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("sport.fixture.grid.") })
        let table = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("sport.fixture.table.") })
        XCTAssertGreaterThan(table.frame.minY, grid.frame.maxY - 1, "under the round's games")
        try await press(screen, "sport.page.back")
        try await screen.until("back on the front page") { !screen.exists("sport.page.Australian football") }
    }
}
#endif
