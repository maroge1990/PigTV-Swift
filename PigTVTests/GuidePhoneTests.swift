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
