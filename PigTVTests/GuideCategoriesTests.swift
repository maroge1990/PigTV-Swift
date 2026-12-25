import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState

// TV Guide categories (C-AB `guideCategories`, spec of 12 Dec 2026): the account's order and hidden set, the Guide's All
// without the hidden ones, and the details panel's words (C10).
final class GuideCategoriesTests: XCTestCase {
    private let news = PigBase.Category(rawID: "news", sourceId: 1, name: "News", channelCount: 3)
    private let kids = PigBase.Category(rawID: "kids", sourceId: 1, name: "Kids", channelCount: 2)
    private let films = PigBase.Category(rawID: "films", sourceId: 2, name: "Films", channelCount: 4)
    private let sport = PigBase.Category(rawID: "sport", sourceId: 1, name: "Sport", channelCount: 5, sport: true)
    private func hidden(_ category: PigBase.Category) -> PigBase.Category {
        PigBase.Category(rawID: category.rawID, sourceId: category.sourceId, name: category.name,
                 channelCount: category.channelCount, sport: category.sport, hidden: true)
    }

    func testTheListReadsHiddenAndKeepsShownOnesFirst() throws {
        let json = #"[{"id":"news","sourceId":1,"name":"News","channelCount":3,"hidden":true},"#
            + #"{"id":"kids","sourceId":1,"name":"Kids","channelCount":2}]"#
        let all = try JSONDecoder().decode([PigBase.Category].self, from: Data(json.utf8))
        XCTAssertEqual(all.map(\.hidden), [true, false], "hidden is read, false when absent")
        XCTAssertEqual(GuideCategoryList.arranged(all).map(\.rawID), ["kids", "news"])
    }

    func testSelectHidesToTheTopOfTheHiddenOnesAndShowsToTheEndOfTheShownOnes() {
        let all = [news, kids, films, hidden(sport)]
        let afterHide = GuideCategoryList.toggled(all, id: kids.id)
        XCTAssertEqual(afterHide.map(\.rawID), ["news", "films", "kids", "sport"])
        XCTAssertEqual(afterHide.map(\.hidden), [false, false, true, true])
        let afterShow = GuideCategoryList.toggled(afterHide, id: sport.id)
        XCTAssertEqual(afterShow.map(\.rawID), ["news", "films", "sport", "kids"])
        XCTAssertEqual(afterShow.map(\.hidden), [false, false, false, true])
        XCTAssertEqual(GuideCategoryList.toggled(all, id: "9:none").map(\.rawID), ["news", "kids", "films", "sport"],
                       "an unknown id changes nothing")
    }

    func testAMoveOrdersTheShownOnesAndLeavesTheHiddenOnesAfter() {
        let all = [news, kids, films, hidden(sport)]
        XCTAssertEqual(GuideCategoryList.reordered(all, shownOrder: [films.id, news.id]).map(\.rawID),
                       ["films", "news", "kids", "sport"], "ids the move does not name keep their place after it")
        XCTAssertEqual(GuideCategoryList.reordered(all, shownOrder: [sport.id, films.id, news.id, kids.id]).map(\.rawID),
                       ["films", "news", "kids", "sport"], "a hidden one cannot be moved among the shown ones")
    }

    func testTheSaveSendsEveryCategoryInOrderAndTheHiddenOnes() throws {
        let body = GuideCategoryList.body([hidden(sport), films, news])
        XCTAssertEqual(body.order.map(\.id), ["films", "news", "sport"])
        XCTAssertEqual(body.order.map(\.sourceId), [2, 1, 1], "the raw id and its source, as the server keys them")
        XCTAssertEqual(body.hidden.map(\.id), ["sport"])
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(GuideCategoriesBody(order: [.init(news)], hidden: [])),
                                        encoding: .utf8))
        XCTAssertTrue(json.contains(#""order":[{"#) && json.contains(#""hidden":[]"#), json)
        XCTAssertTrue(json.contains(#""id":"news""#) && json.contains(#""sourceId":1"#), json)
    }

    func testTheStoredFilterFallsBackToAllWhenItsCategoryIsHidden() {
        let shown = [news, films]
        XCTAssertEqual(GuideCategoryList.filter(kids.id, shown: shown, loaded: true), "all", "hidden or gone: All")
        XCTAssertEqual(GuideCategoryList.filter(news.id, shown: shown, loaded: true), news.id)
        XCTAssertEqual(GuideCategoryList.filter(GuideChips.sport, shown: shown, loaded: true), "all", "no sport shown")
        XCTAssertEqual(GuideCategoryList.filter(GuideChips.sport, shown: shown + [sport], loaded: true), GuideChips.sport)
        XCTAssertEqual(GuideCategoryList.filter("favourites", shown: shown, loaded: true), "favourites")
        XCTAssertEqual(GuideCategoryList.filter(kids.id, shown: [], loaded: false), kids.id, "unchanged before the load")
    }

    func testAllLeavesOutTheHiddenCategoriesButFavouritesAndAChosenCategoryDoNot() {
        let guide = [GuideChannel(rawID: "a", sourceId: 1, name: "ABC News", logo: nil, category: "news", programmes: []),
                     GuideChannel(rawID: "b", sourceId: 1, name: "ABC Kids", logo: nil, category: "kids", programmes: []),
                     GuideChannel(rawID: "b", sourceId: 1, name: "ABC Kids", logo: nil, category: "Films", programmes: []),
                     GuideChannel(rawID: "c", sourceId: 2, name: "Cinema", logo: nil, category: "films", programmes: [])]
        let all = GuideRowFilter.rows(from: guide, categories: nil, search: "", onlyFavourites: false, favourites: ChannelSet(),
                                      hidden: [kids])
        XCTAssertEqual(all.map(\.category), ["news", "Films", "films"],
                       "the kids listing leaves All; the same channel's other listing stays")
        let favourites = GuideRowFilter.rows(from: guide, categories: nil, search: "", onlyFavourites: true,
                                             favourites: ChannelSet(guide), hidden: [kids])
        XCTAssertTrue(favourites.contains { $0.rawID == "b" }, "Favourites keep a channel in a hidden category")
        XCTAssertEqual(GuideRowFilter.rows(from: guide, categories: nil, search: "", onlyFavourites: false,
                                           favourites: ChannelSet()).count, 4, "nothing hidden: everything")
    }

    func testThePanelSaysTheEpisodeTitleUnderTheProgrammeAndChannel() {
        let episode = GuideProgramme(title: "Doctor Who", description: "  The TARDIS lands.  ", startTime: 0, endTime: 1,
                                     subtitle: "The Star Beast")
        let text = GuidePanelContent.make(channel: "ABC TV", number: 2, programme: episode, mark: .recording)
        XCTAssertEqual(text.line, "Doctor Who \u{00B7} ABC TV 2")
        XCTAssertEqual(text.title, "The Star Beast")
        XCTAssertEqual(text.description, "The TARDIS lands.")
        XCTAssertEqual(text.mark, .recording)
        XCTAssertEqual(text.channel, "ABC TV 2")
        let film = GuideProgramme(title: "Up", description: " ", startTime: 0, endTime: 1, subtitle: "Up")
        let plain = GuidePanelContent.make(channel: "Cinema", number: nil, programme: film)
        XCTAssertEqual(plain.line, "Cinema", "no episode title: the title is not said twice")
        XCTAssertEqual(plain.title, "Up")
        XCTAssertNil(plain.description)
        let empty = GuidePanelContent.make(channel: "Cinema", number: 4, programme: nil, mark: .recording)
        XCTAssertEqual(empty.title, "Cinema")
        XCTAssertEqual(empty.line, "Cinema 4")
        XCTAssertNil(empty.mark, "no programme: no mark")
    }

    /// The panel is hidden while its title is empty (nothing focused): a programme sent without one still shows it.
    func testAProgrammeWithoutATitleIsUnderItsChannelsName() {
        let blank = GuideProgramme(title: " ", description: "Late news.", startTime: 0, endTime: 1)
        let text = GuidePanelContent.make(channel: "ABC TV", number: 2, programme: blank)
        XCTAssertEqual(text.title, "ABC TV")
        XCTAssertEqual(text.line, "ABC TV 2")
        XCTAssertEqual(text.description, "Late news.")
        let empty = GuideProgramme(title: "", description: nil, startTime: 0, endTime: 1)
        XCTAssertEqual(GuidePanelContent.make(channel: "ABC TV", number: 2, programme: empty).title, "ABC TV", "hidden before")
        XCTAssertEqual(GuidePanelContent.make(channel: "", number: 2, programme: empty).title.trimmingCharacters(in: .whitespaces),
                       "2", "a channel with no name either")
        let episode = GuideProgramme(title: "", description: nil, startTime: 0, endTime: 1, subtitle: "The Star Beast")
        let named = GuidePanelContent.make(channel: "ABC TV", number: 2, programme: episode)
        XCTAssertEqual(named.title, "The Star Beast")
        XCTAssertEqual(named.line, "ABC TV 2", "no stray dot before the channel")
        XCTAssertEqual(GuidePanelContent.make(channel: nil, number: nil, programme: nil).title, "", "nothing focused: hidden")
    }

    #if os(tvOS)
    func testTheBandAndCardKeepTheAgreedSizes() {
        XCTAssertEqual(GuideCategoryMetrics.halfWidth, 872)
        XCTAssertEqual(GuideCategoryMetrics.bandHeight, 140)
        XCTAssertEqual(GuideCategoryMetrics.chipWidth, GuideDayStripMetrics.chipWidth, "the button lines up with the days")
        XCTAssertEqual(GuideDayStripMetrics.stripWidth, 4 * 206 + 3 * 16, "four day chips wide")
        XCTAssertLessThanOrEqual(GuideDayStripMetrics.stripWidth, GuideCategoryMetrics.halfWidth)
    }

    /// 1.4.1 (item 2): the strip kept 6 pt round its chips and cut the focus ring of Now and the Jump to button.
    func testTheStripHoldsAFocusedChipsLiftAndRing() {
        let reach = PigFocusLift.control.maxGrowth + PigFocus.ringOutset
        XCTAssertGreaterThanOrEqual(GuideDayStripMetrics.endRoom, reach)
        XCTAssertGreaterThanOrEqual(GuideDayStripMetrics.verticalRoom, reach + PigFocusLift.control.shadowRadius)
        XCTAssertLessThanOrEqual(GuideDayStripMetrics.endRoom, GuideDayStripMetrics.chipSpacing, "the next chip never shows in it")
        XCTAssertLessThanOrEqual(GuideDayStripMetrics.endRoom, GuideCategoryMetrics.gap, "nor does it reach under the panel")
    }

    /// 1.4.1 (item 3): artwork that could not be loaded left an empty box; the logo tile takes its place.
    func testArtworkThatFailsGivesWayToTheLogoTile() {
        typealias F = GuidePanelArtwork.Failure
        XCTAssertEqual(GuidePanelArtwork.artwork("/api/logo/a", airing: "7|1", failed: nil), "/api/logo/a")
        XCTAssertNil(GuidePanelArtwork.artwork("/api/logo/a", airing: "7|1", failed: F(image: "/api/logo/a", airing: "7|1")))
        XCTAssertEqual(GuidePanelArtwork.artwork("/api/logo/b", airing: "7|1", failed: F(image: "/api/logo/a", airing: "7|1")),
                       "/api/logo/b", "another programme's is tried")
        XCTAssertNil(GuidePanelArtwork.artwork(nil, failed: nil))
        XCTAssertNil(GuidePanelArtwork.artwork("", failed: nil))
    }

    /// 1.4.2 (1.4.1's Codex low): two programmes share one picture; focus moves from the first to the second while the
    /// first's request is loading, and that request then fails. The second still gets its own try (its own load, `id`
    /// by airing); the first's failure is the first's. Before, the failure was kept by the picture's address alone, so
    /// the second showed the channel logo without a try of its own.
    func testASharedPicturesFailureIsTheFailedProgrammesOnly() throws {
        let shared = "/api/logo/shared"
        let firstFailed = GuidePanelArtwork.Failure(image: shared, airing: "7|1000")
        XCTAssertEqual(GuidePanelArtwork.artwork(shared, airing: "7|2000", failed: firstFailed), shared, "the second tries")
        XCTAssertNil(GuidePanelArtwork.artwork(shared, airing: "7|1000", failed: firstFailed), "the first shows the logo")
        let source = try SourceFiles.text("GuideDayStrip.swift")
        XCTAssertTrue(source.contains(".id(airing)"), "a load of its own per programme")
        XCTAssertTrue(source.contains("failed = Failure(image: $0, airing: airing)"), "a failure names its programme")
    }
    #endif
}
