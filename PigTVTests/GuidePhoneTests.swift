import SwiftUI
import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigState

/// The iPhone's TV Guide (iPhone design spec, sections 3 and 4): its sizes.
final class GuidePhoneTests: XCTestCase {
    func testTheSidewaysBandAndGridFitBetweenTheSafeEdges() {
        let layout = GuidePhoneLayout.make(width: 844, height: 390, leading: 59, trailing: 59)
        XCTAssertEqual(layout.leading, 59)
        XCTAssertEqual(layout.categoryWidth, 210)
        XCTAssertEqual(layout.categoryWidth + GuidePhoneLayout.bandGap + layout.daysWidth, 726, accuracy: 0.001)
        XCTAssertEqual(layout.gridWidth, 785, "to the screen's edge")
        XCTAssertGreaterThanOrEqual(layout.rowsShown, 5, "and most of a sixth")
    }

    func testTwoHoursShowBeforeTheTrailingEdge() {
        let layout = GuidePhoneLayout.make(width: 844, height: 390, leading: 59, trailing: 59)
        let timeline = layout.gridWidth - GuidePhoneLayout.channelColumn
        XCTAssertEqual(layout.visibleDuration * (timeline - 59) / timeline, 7200, accuracy: 0.01)
    }

    func testAPhoneWithoutSafeEdgesKeepsAMargin() {
        let layout = GuidePhoneLayout.make(width: 667, height: 375, leading: 0, trailing: 0)
        XCTAssertEqual(layout.leading, 16)
        XCTAssertEqual(layout.trailing, 16)
        XCTAssertGreaterThan(layout.daysWidth / 4, 88, "a day's name fits its button")
    }

    /// Fails before the review's fix: the sheet kept the time it opened with, and Record asked for it.
    func testTheSheetFollowsAProgrammesNewTimeButNeverAnotherProgramme() {
        func show(_ title: String, _ from: Double, _ to: Double) -> GuideProgramme {
            GuideProgramme(title: title, description: nil, startTime: from * 60_000, endTime: to * 60_000)
        }
        let opened = show("News", 60, 90)
        XCTAssertEqual(GuideAiring.current(opened, in: [show("Golf", 0, 70), show("News", 70, 100)])?.startTime, 70 * 60_000)
        XCTAssertEqual(GuideAiring.current(opened, in: [show("News", 60, 120)])?.endTime, 120 * 60_000)
        XCTAssertNil(GuideAiring.current(opened, in: [show("Golf", 60, 90), show("News", 90, 120)]), "gone, and a repeat is not it")
        XCTAssertEqual(GuideAiring.current(opened, in: []), opened, "not loaded: nothing says it has gone")
        XCTAssertEqual(GuideAiring.current(opened, in: [show("Golf", 0, 60)]), opened, "loaded only up to it")
        XCTAssertNil(GuideAiring.current(opened, in: [show("Golf", 75, 120)]), "something else is on in its slot")
        var first = opened, second = show("News", 75, 105)
        first.episode = "S2 E5"
        second.episode = "S2 E6"
        XCTAssertNil(GuideAiring.current(first, in: [show("Golf", 0, 75), second]), "another episode is another programme")
        second = first
        first.subtitle = "The Harbor"
        second.subtitle = "The Harbour"
        XCTAssertEqual(GuideAiring.current(first, in: [second]), second, "a spelling put right is the same episode")
    }

    /// Fails before the review's fix: turned upright from tomorrow, tomorrow's programmes were listed as on now.
    func testUprightNeverListsAnotherDayAsOnNow() {
        let now = Date()
        XCTAssertEqual(GuidePhoneList.shows(window: now.addingTimeInterval(-7200), rows: .distantPast, now: now, stale: false), .channels)
        XCTAssertEqual(GuidePhoneList.shows(window: now.addingTimeInterval(-7200), rows: .distantPast, now: now, stale: true), .channels, "with its notice")
        XCTAssertEqual(GuidePhoneList.shows(window: now.addingTimeInterval(86_400), rows: .distantPast, now: now, stale: false), .loading)
        XCTAssertEqual(GuidePhoneList.shows(window: now.addingTimeInterval(86_400), rows: .distantPast, now: now, stale: true), .failed)
        XCTAssertEqual(GuidePhoneList.shows(window: now.addingTimeInterval(-7200), rows: now.addingTimeInterval(86_400), now: now, stale: false),
                       .loading, "today has loaded, but the rows are still tomorrow's")
    }

    func testAllReadsAllChannels() {
        XCTAssertEqual(GuidePhoneWords.category(id: "all", title: "All"), "All channels")
        XCTAssertEqual(GuidePhoneWords.category(id: "news", title: "News"), "News")
    }
}

#if os(iOS)
/// The page as an iPhone draws it, upright and sideways. Holds, drags and turns stay in PigTVUITests.
@MainActor
final class GuidePhoneHostedTests: XCTestCase {
    private var wasPad = false
    private var savedFilter: Any?
    private var screen: HostedScreen?
    private var app: AppModel?

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
        savedFilter = UserDefaults.standard.object(forKey: "pigtv.guide.filter")
        UserDefaults.standard.set("all", forKey: "pigtv.guide.filter")
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        app = nil
        PadIdiom.isPad = wasPad
        UserDefaults.standard.set(savedFilter, forKey: "pigtv.guide.filter")
    }

    private func open(sideways: Bool = false) async throws -> (HostedScreen, BrowseModel) {
        let app = AppModel()
        app.injectGuideFixture()
        self.app = app
        let browse = try XCTUnwrap(app.browse)
        let shown = try HostedScreen(GuideView(app: app, model: browse)
            .appPresentations(app.presenter, app: app, browse: browse)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, sideways ? .compact : .regular)
            .pigPopUpHost(PigPopUpHost()),
                                     size: sideways ? CGSize(width: 844, height: 390) : CGSize(width: 390, height: 844))
        screen = shown
        if sideways {
            try await shown.find("guide.day.Now", "the band")
            try await shown.until("the grid's rows") { !shown.elements.filter { $0.label == browse.guide[0].name }.isEmpty }
        } else {
            try await shown.until("the channels") { !shown.identifiers(startingWith: "guide.onNow.row.").isEmpty }
        }
        return (shown, browse)
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    func testUprightEachChannelIsACardWithNoDayButtons() async throws {
        let (screen, browse) = try await open()
        let logo = try await screen.find("guide.onNow.channel.\(browse.guide[0].id)")
        let row = try await screen.find("guide.onNow.row.\(browse.guide[0].id)")
        XCTAssertEqual(logo.frame.minX, 16, accuracy: 1)
        XCTAssertEqual(row.frame.maxX, 374, accuracy: 1)
        XCTAssertEqual(row.frame.height, 88, accuracy: 1)
        XCTAssertGreaterThanOrEqual(logo.frame.width, 44)
        XCTAssertTrue(row.value.contains("Now: "), row.value)
        XCTAssertTrue(screen.identifiers(startingWith: "guide.day.").isEmpty, "later days are for sideways")
        XCTAssertFalse(screen.exists("guide.grid"))
        let category = try await screen.find("guide.category")
        XCTAssertEqual(category.label, "All channels")
        XCTAssertGreaterThanOrEqual(category.frame.height, 44)
    }

    func testTheCategoriesComeUpFromTheBottomAndChangeTheList() async throws {
        let (screen, _) = try await open()
        try await press(screen, "guide.category")
        try await screen.find("guide.filter.all", "the categories")
        XCTAssertTrue(screen.exists("pop.sheet"))
        try await press(screen, "guide.filter.favourites")
        try await screen.until("the button names the choice") { screen.element("guide.category")?.label == "Favourites" }
    }

    func testTheLogoOpensTheChannelsDay() async throws {
        let (screen, browse) = try await open()
        try await press(screen, "guide.onNow.channel.\(browse.guide[0].id)")
        try await screen.find("card.channel.row", "its programmes")
        XCTAssertTrue(screen.exists("pop.sheet"))
        try await screen.until("its slide has settled") { screen.element("card.watch").map { $0.frame.maxY <= 844 } ?? false }
        let watch = try await screen.find("card.watch")
        XCTAssertEqual(watch.frame.height, 50, accuracy: 1)
        XCTAssertGreaterThan(watch.frame.minY, 700, "at the foot")
        XCTAssertTrue(screen.exists("details.favourite"))
    }

    func testAProgrammesSheetOffersWatchAndRecordOnAirAndRecordAloneLater() async throws {
        let (screen, browse) = try await open()
        let channel = browse.guide[0]
        let live = try XCTUnwrap(channel.programmes.first { $0.isLive(at: Date()) })
        app?.presenter.present(.programmeCard(channel, live, origin: "test"))
        let watch = try await screen.find("card.watch")
        XCTAssertEqual(watch.frame.width, 358, accuracy: 1)
        let record = try await screen.find("card.record")
        XCTAssertGreaterThan(record.frame.minY, watch.frame.minY)
        // Next replaces it with a programme still to come.
        try await press(screen, "card.programme.next")
        try await screen.until("the next programme's sheet") { !screen.exists("card.watch") && screen.exists("card.record") }
    }

    func testSidewaysTheGridFillsTheScreenUnderOneBand() async throws {
        let (screen, browse) = try await open(sideways: true)
        let days = screen.identifiers(startingWith: "guide.day.")
        XCTAssertEqual(days.count, 4, "\(days)")
        XCTAssertFalse(screen.exists("page.header.title"), "no header sideways")
        let now = try await screen.find("guide.day.Now")
        XCTAssertLessThan(now.frame.maxY, 60)
        let tile = try XCTUnwrap(screen.elements.first { $0.label.hasSuffix(browse.guide[0].name) && $0.frame.width < 100 }, screen.summary)
        XCTAssertEqual(tile.frame.width, 84, accuracy: 1)
        XCTAssertEqual(tile.frame.height, 46, accuracy: 1)
    }
}
#endif
