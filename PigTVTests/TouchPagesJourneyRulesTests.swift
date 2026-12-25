import SwiftUI
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import SportCore

#if os(iOS)
/// The rest of the iPad's and iPhone's pages in the hosted tabs: the Guide's and Recordings' cards, Settings, the Record
/// pop-up and the sport pages. Each test names the UI test whose checks it repeats and skips on the other device. A tap
/// outside, drags, typing and turning the device stay in PigTVUITests.
@MainActor
final class TouchPagesJourneyRulesTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        HostedScreen.way = nil
    }

    /// Runs `body` upright and sideways, on a new screen each time.
    private func bothWays(_ body: (String) async throws -> Void) async throws {
        for way in HostedScreen.Way.allCases {
            HostedScreen.way = way
            try await body(way.rawValue)
            screen?.close()
            screen = nil
        }
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func only(_ idiom: UIUserInterfaceIdiom) throws {
        guard UIDevice.current.userInterfaceIdiom == idiom else { throw XCTSkip("\(idiom == .pad ? "iPad" : "iPhone") only") }
    }

    /// The app's tabs, open on `tab`, on the Home fixture.
    private func open(_ tab: String, sportFollows: Bool = false) async throws -> (HostedScreen, AppModel, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture(sportFollows: sportFollows)
        let browse = try XCTUnwrap(app.browse)
        if sportFollows { SportFollowFixtures.apply(to: browse.sportFollows) }
        GuideFixtures.addSchedules(to: browse)
        browse.sportFront.setFixture(try JSONDecoder().decode(SportFront.self, from: Fixture.data("sport-front-0381.json")))
        let screen = try HostedScreen(LibraryView(model: app, initialTab: tab)
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) })
        self.screen = screen
        return (screen, app, browse)
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func label(_ screen: HostedScreen, _ identifier: String) -> String { screen.element(identifier)?.label ?? "" }

    /// Waits until the element reads `text` somewhere in its label.
    private func reads(_ screen: HostedScreen, _ identifier: String, _ text: String, file: StaticString = #filePath,
                       line: UInt = #line) async throws {
        try await screen.until("\(identifier) reads \(text), not \(label(screen, identifier))", file: file, line: line) {
            label(screen, identifier).contains(text)
        }
    }

    // MARK: Guide

    /// IPadGuideUITests.testTheCategoryList, without the tap outside.
    func testTheIPadsCategoryListOpensUnderItsButton() async throws {
        try only(.pad)
        try await bothWays { way in
            let (screen, _, _) = try await open("guide")
            let button = try await screen.find("guide.category").frame // hidden from VoiceOver while the list is up
            try await press(screen, "guide.category")
            try await screen.find("guide.categories", "the list card")
            try await screen.until("\(way): the card grows to its button's left edge") { // it grows from 94 %
                abs((screen.element("guide.categories")?.frame.minX ?? .infinity) - button.minX) <= 1
            }
            let list = try await screen.find("guide.categories").frame
            XCTAssertGreaterThanOrEqual(list.minY, button.maxY, "\(way): under its button")
            XCTAssertTrue(screen.exists("guide.filter.all") && screen.exists("guide.filter.favourites"), "All and Favourites")
        }
    }

    /// IPadGuideUITests.testTheProgrammeAndChannelCards, without the hold and the tap outside.
    func testTheIPadsProgrammeCardSwapsForTheChannelCard() async throws {
        try only(.pad)
        try await bothWays { way in
            let (screen, app, browse) = try await open("guide")
            try await screen.find("guide.pad")
            let channel = browse.guide[2]
            let live = try XCTUnwrap(channel.programmes.first { $0.isLive(at: Date()) })
            app.presenter.present(.programmeCard(channel, live, origin: "test"))
            try await screen.find("card.programme.status", "the programme card")
            try await screen.until("the programme card is 520 wide") { abs((screen.element("pad.card")?.frame.width ?? 0) - 520) < 1 }
            XCTAssertEqual(try XCTUnwrap(screen.element("pad.card")).frame.midX, screen.window.bounds.midX, accuracy: 1, "centred")
            try await press(screen, "card.channel")
            try await screen.find("card.channel.row", "the channel card")
            try await screen.until("cards never stack") { !screen.exists("card.programme.status") }
            try await screen.until("the channel card is 560 wide") { abs((screen.element("pad.card")?.frame.width ?? 0) - 560) < 1 }
            XCTAssertEqual(try XCTUnwrap(screen.element("pad.card")).frame.height, (screen.window.bounds.height * 0.7).rounded(),
                           accuracy: 2, "\(way): about 70 % high")
        }
    }

    /// TouchLayoutUITests.testPhoneGuideSearchIsIconOnly.
    func testTheIPhonesGuideSearchIsAnIcon() async throws {
        try only(.phone)
        let (screen, _, _) = try await open("guide")
        try await screen.until("the Guide's Search button") { screen.button("Search") != nil }
        let frame = try XCTUnwrap(screen.button("Search")).frame
        XCTAssertLessThan(frame.width, frame.height * 1.6, "Search is \(frame.width) x \(frame.height): it still carries its text")
    }

    // MARK: Recordings

    /// IPadRecordingsUITests.testACardWithNothingToPlayOpensTheRecordingCard, without the tap outside.
    func testARecordingBeingMadeOpensItsCardWithDeleteAndNoWatch() async throws {
        try only(.pad)
        try await bothWays { way in
            let (screen, _, _) = try await open("recordings")
            try await press(screen, "recorded.card.l:r:31")
            try await screen.find("recording.card", "the recording card")
            let delete = try await screen.find("recording.card.delete")
            XCTAssertFalse(screen.exists("recording.card.watch"), "\(way): nothing to watch yet")
            XCTAssertLessThanOrEqual(delete.frame.maxX, screen.window.bounds.maxX, "on screen")
        }
    }

    // MARK: Settings

    private func openSettings() async throws -> HostedScreen {
        let (screen, app, _) = try await open("settings", sportFollows: true)
        app.requestedSettingsPage = .sport
        try await screen.find("settings.sport.delay.value", "Score delay is on the Sport page itself")
        try await screen.find("settings.sport.favourite.Football.Arsenal", "the fixture's follows")
        return screen
    }

    /// IPadSettingsUITests.testTheSportPageIsEditedInPlace.
    func testTheIPadsSportSettingsAreEditedInPlace() async throws {
        try only(.pad)
        let screen = try await openSettings()
        try await reads(screen, "settings.sport.delay.value", "30 seconds")
        for (id, line) in [("sport", "2 sports"), ("tvGuide", "categories shown"), ("appearance", ""), ("labs", ""), ("about", "App ")] {
            let row = label(screen, "settings.menu.\(id)")
            XCTAssertTrue(row.contains(", ") && (line.isEmpty || row.contains(line)), "\(id): its value line under the name: \(row)")
        }
        XCTAssertFalse(screen.exists("settings.menu.diagnostics"), "Diagnostics is on the Apple TV only")
        let sports = try await screen.find("settings.sport.heading.competitions").frame
        let favourites = try await screen.find("settings.sport.heading.favourites").frame
        let scores = try await screen.find("settings.sport.heading.scores").frame
        XCTAssertLessThan(sports.maxY, favourites.minY, "My sports first, then My favourites")
        XCTAssertLessThan(favourites.maxY, scores.minY, "Scores at the bottom")
        try await press(screen, "settings.sport.delay.more")
        try await reads(screen, "settings.sport.delay.value", "40 seconds")
        XCTAssertFalse(screen.exists("settings.back"), "no other page opened")
    }

    /// IPadSettingsUITests.testTheSportPageFillsTheLandscapeWidth and TouchColumnsUITests.testIPadSettingsColumnsShareATopLine,
    /// both ways round.
    func testTheIPadsSportSettingsTilesAreFourAcrossFromTheMenusLine() async throws {
        try only(.pad)
        try await bothWays { way in
            let screen = try await openSettings()
            let football = try await screen.find("settings.sport.tile.Football").frame
            let tennis = try await screen.find("settings.sport.tile.Tennis").frame
            XCTAssertEqual(tennis.minY, football.minY, accuracy: 2, "\(way): the tiles stay four to a row")
            XCTAssertLessThanOrEqual(tennis.maxX, screen.window.bounds.maxX, "inside the window")
            let arsenal = try await screen.find("settings.sport.favourite.Football.Arsenal").frame
            let add = try await screen.find("settings.sport.favourite.add").frame
            let large = min(screen.window.bounds.width, screen.window.bounds.height) >= 1000
            if large, way == "landscape" {
                XCTAssertEqual(add.minY, arsenal.minY, accuracy: 2, "the 13-inch sideways: My favourites is four across")
                XCTAssertGreaterThan(tennis.maxX - football.minX, 900, "the tiles fill the landscape column")
            } else if !large, way == "portrait" {
                XCTAssertGreaterThan(add.minY, arsenal.maxY, "upright on the 11-inch: three across")
            }
            let menu = try await screen.find("settings.menu.sport").frame
            let heading = try await screen.find("settings.sport.heading.competitions").frame
            XCTAssertEqual(heading.midY, menu.midY, accuracy: 14, "the menu and the page start on one line: \(menu) \(heading)")
        }
    }

    // MARK: Record

    private enum Kind { case programme, scheduled, game }

    private func openRecord(_ kind: Kind) async throws -> HostedScreen {
        let (screen, app, browse) = try await open("guide", sportFollows: true)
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
        app.presenter.present(.record(request))
        let phoneScheduled = !isPad && kind == .scheduled // no Done on the iPhone: Cancel recording alone
        try await screen.find(phoneScheduled ? "record.cancelRecording" : "record.schedule", "no record page")
        try await Task.sleep(for: .milliseconds(500)) // the pop-up's or the sheet's opening
        return screen
    }

    /// The iPhone's Record: a sheet from the bottom edge, its rows then its one action the full width of it, no Cancel or
    /// Done (iPhone design spec, section 6; `7-popups/B1`).
    func testTheIPhonesRecordIsASheetWithItsActionAtTheFoot() async throws {
        try only(.phone)
        for (kind, action, title, extraWords) in [(Kind.programme, "record.schedule", "Record programme", "Usual"),
                                                  (.game, "record.schedule", "Record game", "Usual"),
                                                  (.scheduled, "record.cancelRecording", "Cancel recording", "2 min early, 15 min late")] {
            let screen = try await openRecord(kind)
            let width = screen.window.bounds.width
            let sheet = try await screen.find("record.page").frame, button = try await screen.find(action)
            let quality = try await screen.find("record.row.quality").frame, extra = try await screen.find("record.row.extra")
            XCTAssertEqual(sheet.width, width, accuracy: 1, "\(kind): the full width")
            XCTAssertLessThanOrEqual(sheet.height, screen.window.bounds.height * 0.62, "\(kind): as tall as what it holds")
            XCTAssertEqual(button.label, title)
            XCTAssertEqual(button.frame.width, width - 32, accuracy: 1, "\(kind)")
            XCTAssertEqual(button.frame.height, 50, accuracy: 1, "\(kind)")
            for row in [quality, extra.frame] {
                XCTAssertEqual(row.width, width - 32, accuracy: 1, "\(kind)")
                XCTAssertEqual(row.height, 52, accuracy: 1, "\(kind)")
                XCTAssertLessThan(row.maxY, button.frame.minY, "\(kind): the action is the last thing")
            }
            XCTAssertGreaterThan(extra.frame.minY, quality.maxY, "\(kind): a row each")
            XCTAssertTrue(extra.label.hasSuffix(extraWords), extra.label)
            XCTAssertFalse(screen.exists("record.close"), "\(kind): no Cancel")
            screen.close()
        }
    }

    /// A show's three choices each have a row of the sheet on the iPhone. Three across broke "programme" over two lines.
    func testTheIPhonesShowChoicesAreARowEach() async throws {
        try only(.phone)
        let screen = try await openRecord(.programme)
        var last = CGRect.zero
        for choice in ["record.what.this", "record.what.newEpisodes", "record.what.episodes"] {
            let row = try await screen.find(choice)
            XCTAssertEqual(row.frame.width, screen.window.bounds.width - 32, accuracy: 1, choice)
            XCTAssertEqual(row.frame.height, 44, accuracy: 1, "\(choice): its words on one line")
            XCTAssertGreaterThan(row.frame.minY, last.maxY, "\(choice): under the one before")
            last = row.frame
        }
        let quality = try await screen.find("record.row.quality").frame
        XCTAssertGreaterThan(quality.minY, last.maxY)
    }

    /// Set to record has no Done: Save comes under Cancel recording once something has changed.
    func testTheIPhoneOffersSaveOnlyOnceSomethingHasChanged() async throws {
        try only(.phone)
        let screen = try await openRecord(.scheduled)
        XCTAssertFalse(screen.exists("record.schedule"), "nothing to save yet")
        try await press(screen, "record.row.extra")
        try await press(screen, "record.after.more")
        try await press(screen, "record.back")
        let save = try await screen.find("record.schedule")
        XCTAssertEqual(save.label, "Save changes")
        let cancel = try await screen.find("record.cancelRecording")
        XCTAssertGreaterThan(save.frame.minY, cancel.frame.maxY)
    }

    /// Resume or Start again (Sport's Catch up) comes up from the bottom too.
    func testTheIPhonesWatchCardIsASheetOfRows() async throws {
        try only(.phone)
        let (screen, app, browse) = try await open("guide", sportFollows: true)
        let recording = try XCTUnwrap(browse.recordings.first { $0.status == "completed" })
        app.presenter.present(.watchAsk(recording, position: 90))
        let resume = try await screen.find("watch.ask.resume"), again = try await screen.find("watch.ask.startAgain")
        XCTAssertTrue(screen.exists("pop.sheet"))
        for row in [resume.frame, again.frame] {
            XCTAssertEqual(row.width, screen.window.bounds.width - 32, accuracy: 1)
            XCTAssertEqual(row.height, 52, accuracy: 1)
        }
    }

    /// TouchLayoutUITests.testTouchRecordSheetPages: a game's card, its feeds and its extra time.
    func testAGamesRecordPagesOnTouch() async throws {
        let screen = try await openRecord(.game)
        XCTAssertTrue(screen.exists("record.row.quality"), "Quality, not Channel")
        XCTAssertFalse(screen.exists("record.what.this"), "a game has no plan pills")
        XCTAssertFalse(screen.exists("record.close"), "no Cancel: a tap outside closes it")
        XCTAssertEqual(label(screen, "record.schedule"), "Record game")
        try await press(screen, "record.row.extra")
        try await screen.find("record.after.value")
        XCTAssertEqual(label(screen, "record.after.value"), "0 min", "a game ESPN follows: Finish late 0")
        XCTAssertEqual(screen.element("record.after.less")?.isEnabled, false, "no − under 0")
        try await press(screen, "record.after.more")
        try await reads(screen, "record.after.value", "1 min")
        try await press(screen, "record.after.more")
        try await reads(screen, "record.after.value", "2 min")
        try await press(screen, "record.back")
        try await reads(screen, "record.row.extra", "1 min early, 2 min late")
    }

    // MARK: Sport pages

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

    private static func json(_ name: String) throws -> [String: Any] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data(name)) as? [String: Any], name)
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        return try XCTUnwrap(shifted(json, by: delta) as? [String: Any], name)
    }

    private static func decode<T: Decodable>(_ value: Any?) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: XCTUnwrap(value)))
    }

    /// The Sport tab on sport-pages-d43.json.
    private func openSport(spoilerFree: Bool) async throws -> HostedScreen {
        let pages = try Self.json("sport-pages-d43.json")
        var sent = try XCTUnwrap(pages["front"] as? [String: Any])
        if spoilerFree { sent["spoilerFree"] = true }
        let leagues = pages["leagues"] as? [String: Any] ?? [:], events = pages["events"] as? [String: Any] ?? [:]
        let app = AppModel()
        app.injectHomeFixture(sportFront: true, cricket: true, pageLeagues: leagues.keys.sorted(), events: true)
        let browse = try XCTUnwrap(app.browse)
        browse.sportFront.setFixture(try Self.decode(sent))
        for (name, value) in leagues { browse.leaguePages.setFixture(try Self.decode(value), league: name) }
        for (name, value) in events { browse.eventPages.setFixture(try Self.decode(value), league: name) }
        browse.cricketPage.setFixture(try Self.decode(pages["cricket"]))
        browse.f1Page.setFixture(F1PageFixtures.page(live: false, guide: browse.guide))
        browse.nflPage.setFixture(try Self.decode(Self.json("nfl-page-0379.json")))
        let screen = try HostedScreen(LibraryView(model: app))
        self.screen = screen
        try await screen.find(PadIdiom.isPad ? "sport.front" : "sport.home.liveNow", "the page")
        return screen
    }

    /// SportPhoneFrontUITests.testSpoilerFreeSaysSoAndDrawsNoScore.
    func testASpoilerFreeSportHomeDrawsNoScore() async throws {
        let screen = try await openSport(spoilerFree: true)
        try await screen.find("sport.home.liveNow")
        XCTAssertFalse(screen.exists("sport.front.scores"), "D7: no Scores chip")
        let scored = screen.words.filter { $0.range(of: "[0-9]+–[0-9]+", options: .regularExpression) != nil }
        XCTAssertEqual(scored, [], "no score anywhere")
    }
}
#endif
