import SwiftUI
import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import SportCore
@testable import SportUI

/// The iPhone's Sport home: the iPad's in one column (iPhone design spec, section 1).
final class SportHomePhoneTests: XCTestCase {
    func testTheSectionsGoLiveNowComingUpCatchUp() {
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 9, live: 5, comingUp: 4).map(\.column), [.liveNow, .comingUp, .catchUp])
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 9, live: 5, comingUp: 4).map(\.limit), [3, 3, 3], "three cards each")
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 1, live: 0, comingUp: 0).map(\.column), [.catchUp], "an empty section goes")
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 0, live: 1, comingUp: 0, unknown: true).map(\.column), [.liveNow, .comingUp],
                       "#437: the way into Coming up stays when its later games could not be read")
        XCTAssertTrue(SportHomeRules.phoneLanes(catchUp: 0, live: 0, comingUp: 0).isEmpty)
    }

    /// PigTV#677 (Mark, 25 Dec 2026). Fails before: always three.
    func testComingUpAloneShowsUpToFive() {
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 0, live: 0, comingUp: 12), [.init(column: .comingUp, span: 1, limit: 5)])
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 0, live: 1, comingUp: 12).map(\.limit), [3, 3], "a live game")
        XCTAssertEqual(SportHomeRules.phoneLanes(catchUp: 1, live: 0, comingUp: 12).map(\.limit), [3, 3], "a recording to catch up on")
        XCTAssertEqual(SportHomeTopUp.count(near: 1, total: 4, limit: 5), 4, "fewer than five: what there is")
        XCTAssertLessThanOrEqual(SportHomeRules.phoneAlone, SportHomeTopUp.slots, "the later games asked for can fill it")
    }

    func testOnlyAFollowedGamesRowHasTheRose() {
        XCTAssertEqual(SportPhoneRowLook.of(followed: true, last: false), .followed)
        XCTAssertEqual(SportPhoneRowLook.of(followed: true, last: true), .followed)
        XCTAssertEqual(SportPhoneRowLook.of(followed: false, last: false), .plain(line: true))
        XCTAssertEqual(SportPhoneRowLook.of(followed: false, last: true), .plain(line: false), "no line under the last row")
    }

    func testOneCardAcrossTheScreenBetweenItsMargins() {
        let layout = SportHomeLayout.phone(width: 390 - 2 * SportPhoneHomeMetrics.margin)
        XCTAssertEqual(layout.cardWidth, 358)
        XCTAssertEqual(layout.cardHeight, 124)
        XCTAssertEqual(layout.across(span: 1), 1)
        XCTAssertTrue(layout.scrolls)
        XCTAssertEqual(layout.rowGap, 8)
        XCTAssertGreaterThanOrEqual(layout.cardHeight, SportHomeLayout.minimumCardHeight(SportLiveGridRules.phone))
    }

    func testTheIPadsAndAppleTVsLayoutsAreNotThePhones() {
        for layout in [SportHomeLayout.make(width: 1700, height: 900, portrait: false, device: .tv),
                       SportHomeLayout.make(width: 780, height: 1100, portrait: true, device: .pad11)] {
            XCTAssertFalse(layout.phone)
            XCTAssertEqual(layout.rowGap, SportHomeLayout.cardGap)
            XCTAssertEqual(layout.sectionGap, SportHomeLayout.cardGap)
        }
    }
}

#if os(iOS)
final class SportNarrowWindowTests: XCTestCase {
    /// Mark, 23 Dec 2026: an iPad window too narrow for the columns shows the iPhone's page.
    func testANarrowIPadWindowHasTheIPhonesSportHome() {
        XCTAssertTrue(SportFrontView.phone(isPad: true, width: .compact))
        XCTAssertFalse(SportFrontView.phone(isPad: true, width: .regular))
        XCTAssertTrue(SportFrontView.phone(isPad: false, width: .regular), "a large iPhone on its side")
    }
}

/// The page and its two lists as an iPhone draws them. Holds and pulls stay in PigTVUITests.
@MainActor
final class SportHomePhoneHostedTests: XCTestCase {
    private var wasPad = false
    private var screen: HostedScreen?
    private let phone = CGSize(width: 390, height: 844)
    private static let hour = 3_600_000.0
    private static let packers = "espn:football/nfl:401", chiefs = "espn:football/nfl:406"

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
    }

    private func open(onlyToCome: Bool = false) async throws -> HostedScreen {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        let now = Date().timeIntervalSince1970 * 1000
        let recordings: [[String: Any]] = [
            ["id": 901, "title": "Packers v Bears", "status": "completed", "started_at": now - 3 * Self.hour, "duration_sec": 10_800,
             "watched": false, "gameId": "espn:football/nfl:405", "teams": [["name": "Packers"], ["name": "Bears"]]],
        ]
        var front = try Fixture.data("sport-front-0381.json")
        if onlyToCome {
            browse.recordings = []
            front = try Self.onlyToCome(front)
        } else {
            browse.recordings += try JSONDecoder().decode([Recording].self, from: JSONSerialization.data(withJSONObject: recordings))
        }
        browse.sportFront.setFixture(try JSONDecoder().decode(SportFront.self, from: front))
        browse.f1Page.setFixture(F1Page(available: false))
        let shown = try HostedScreen(SportFrontView(app: app, browse: browse)
            .appPresentations(app.presenter, app: app, browse: browse)
            .pigPopUpHost(PigPopUpHost()), size: phone)
        screen = shown
        try await shown.find(onlyToCome ? "sport.home.comingUp" : "sport.home.liveNow", "the Sport home")
        return shown
    }

    /// The fixture with nothing on and seven of the Chiefs' games to come.
    private static func onlyToCome(_ data: Data) throws -> Data {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let game = try XCTUnwrap((json["games"] as? [[String: Any]])?.first { $0["id"] as? String == chiefs })
        let start = try XCTUnwrap(game["start"] as? Double)
        json["games"] = (0..<7).map { index in
            var one = game
            one["id"] = "\(chiefs)\(index)"
            one["start"] = start + Double(index) * hour
            one["followed"] = true
            return one
        }
        return try JSONSerialization.data(withJSONObject: json)
    }

    /// PigTV#677: with nothing on and nothing to catch up on, five games to come, then the button.
    func testComingUpAloneFillsTheScreen() async throws {
        let screen = try await open(onlyToCome: true)
        XCTAssertFalse(screen.exists("sport.home.liveNow"))
        XCTAssertFalse(screen.exists("sport.home.catchUp"))
        XCTAssertEqual(Set(screen.elements.map(\.identifier).filter { $0.hasPrefix("sport.front.game.") }).count, 5)
        XCTAssertTrue(screen.exists("sport.home.button.comingUp"))
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    func testOneColumnOfFullWidthCardsInTheAgreedOrder() async throws {
        let screen = try await open()
        let live = try await screen.find("sport.home.liveNow").frame, coming = try await screen.find("sport.home.comingUp").frame
        let catchUp = try await screen.find("sport.home.catchUp").frame
        XCTAssertLessThan(live.maxY, coming.minY)
        XCTAssertLessThan(coming.maxY, catchUp.minY)
        let cards = screen.elements.filter { $0.identifier.hasPrefix("sport.front.game.") && $0.isButton }
        XCTAssertGreaterThan(cards.count, 2)
        for card in cards {
            XCTAssertEqual(card.frame.minX, 16, accuracy: 1, card.identifier)
            XCTAssertEqual(card.frame.width, 358, accuracy: 1, card.identifier)
        }
        for button in ["liveNow", "comingUp", "catchUp"] {
            let height = try await screen.find("sport.home.button.\(button)").frame.height
            XCTAssertGreaterThanOrEqual(height, 44, button)
        }
        XCTAssertTrue(screen.identifiers(startingWith: "sport.chip.").isEmpty, "no sport chips")
        XCTAssertFalse(screen.exists("sport.front.banners"))
    }

    func testAllLiveGamesComesUpFromTheBottomAsRows() async throws {
        let screen = try await open()
        try await press(screen, "sport.home.button.liveNow")
        let sheet = try await screen.find("pop.sheet")
        XCTAssertEqual(sheet.frame.width, 390, accuracy: 1)
        let row = try await screen.find("sport.home.list.game.\(Self.packers)", "the list's rows")
        XCTAssertEqual(row.frame.width, 358, accuracy: 1)
        XCTAssertLessThan(row.frame.height, 80, "a row, not a card")
        try await press(screen, "sport.home.list.sport")
        try await screen.until("the sports, over the list") { !screen.identifiers(startingWith: "sport.filter.option").isEmpty }
    }

    /// PigTV#675: in both lists a followed team's game is drawn on the rose and any other on the sheet itself. Fails before:
    /// every row had the same mauve backing and none the rose.
    func testAFollowedGamesRowIsDrawnOnTheRose() async throws {
        let front = try JSONDecoder().decode(SportFront.self, from: Fixture.data("sport-front-0381.json"))
        let now = Date(timeIntervalSince1970: front.now / 1000)
        let context = SportScheduleRules.Context(timeZone: .gmt, now: now)
        func corner(_ view: some View, _ scheme: ColorScheme) throws -> [CGFloat] {
            let renderer = ImageRenderer(content: view.frame(width: 358).environment(\.colorScheme, scheme))
            let image = try XCTUnwrap(renderer.cgImage)
            let drawing = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // The middle of the row's left edge, clear of its words and its line.
            drawing.draw(image, in: CGRect(x: -4, y: -image.height / 2, width: image.width, height: image.height))
            let pixel = try XCTUnwrap(drawing.data).assumingMemoryBound(to: UInt8.self)
            return (0..<4).map { CGFloat(pixel[$0]) }
        }
        for scheme in [ColorScheme.light, .dark] {
            for followed in [true, false] {
                let live = try XCTUnwrap(front.games.first { ($0.followed == true) == followed && $0.id != Self.chiefs })
                let coming = try XCTUnwrap(SportScheduleRules.row([live], context: context, mark: { _ in nil }))
                let rows = [SportPhoneListRow(live: live, front: front, hidden: true, now: now, mark: nil, last: false, client: nil),
                            SportPhoneListRow(upcoming: coming, front: front, last: false, client: nil)]
                for row in rows {
                    let seen = try corner(row, scheme)
                    if followed {
                        XCTAssertEqual(seen[3], 0.14 * 255, accuracy: 4, "\(scheme): the follow tint")
                        XCTAssertGreaterThan(seen[0], seen[1], "\(scheme): rose")
                    } else {
                        XCTAssertEqual(seen[3], 0, "\(scheme): no backing")
                    }
                }
            }
        }
    }

    func testComingUpComesUpFromTheBottom() async throws {
        let screen = try await open()
        try await press(screen, "sport.home.button.comingUp")
        try await screen.find("sport.upcoming.range", "Coming up")
        XCTAssertTrue(screen.exists("pop.sheet"))
        let row = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("sport.upcoming.row.") && $0.isButton }, screen.summary)
        XCTAssertLessThanOrEqual(row.frame.maxX, 390 - 15, "nothing runs off the side")
        XCTAssertGreaterThanOrEqual(row.frame.minX, 15)
    }
}
#endif
