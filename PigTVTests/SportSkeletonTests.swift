import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// The Sport home's names, order and live words on the server's own answers (rounds 48 to 53).
final class SportSkeletonTests: XCTestCase {
    /// Mark (round 50): a sport whose catalogue has one league is titled by that league's pill name; others keep their name.
    func testAOneLeagueSportIsTitledByItsLeague() throws {
        let front = try SportFrontLayoutTests.front()
        XCTAssertEqual(SportFrontLayout.sportTitle("American football", in: front), "NFL")
        XCTAssertEqual(SportFrontLayout.sportTitle("Combat"), "UFC")
        XCTAssertEqual(SportFrontLayout.sportTitle("Motorsport", in: front), "Motorsport", "F1 alone followed, five in the catalogue")
        XCTAssertEqual(SportFrontLayout.sportTitle("Golf"), "Golf", "several tours")
        XCTAssertEqual(SportFrontLayout.sportTitle("Football", in: front), "Football")
        XCTAssertEqual(SportFrontLayout.sportTitle("Netball", labels: ["Super Netball": "Suncorp"]), "Suncorp")
        XCTAssertEqual(SportFrontBannerRules.chips(front, labels: ["F1": "Formula 1"]).first { $0.sport == "Motorsport" }?.title,
                       "Motorsport")
    }

    /// TestFlight 504 (Mark): Australian football (AFL and AFLW in the catalogue) reads "AFL" on its chip and heading.
    func testAustralianFootballIsTitledAFL() throws {
        let front = try SportFrontLayoutTests.front()
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football"), "AFL")
        XCTAssertEqual(SportFrontLayout.sportTitle("Australian football", in: front, labels: ["AFL": "Australian Football League"]), "AFL")
        XCTAssertEqual(SportFrontBannerRules.chip("Australian football", in: front).title, "AFL")
    }

    /// Rule 48 (C-AA): the server's four sections and "More sports" (live first, with counts); the TV chips in the same
    /// order (sections, then more); the client's own order when the fields are absent.
    func testTheFrontFollowsTheServersSectionsAndMore() throws {
        var front = try SportPagesFixture.front()
        XCTAssertEqual(SportFrontBannerRules.chips(front).map(\.sport),
                       ["Football", "Cricket", "Australian football", "Tennis", "Combat", "Golf", "Motorsport"])
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(parts.map(\.sport), ["Football", "Cricket", "Australian football", "Tennis"], "four, in priority order")
        let tiles = SportFrontBannerRules.moreTiles(front, sections: parts)
        XCTAssertEqual(tiles.map(\.sport), ["Combat", "Golf", "Motorsport"])
        XCTAssertEqual(tiles.map(\.live), [1, 1, 0], "rule 40: live counts on every sport button")
        XCTAssertEqual(SportFrontBannerRules.chips(front).first { $0.sport == "Combat" }?.title, "UFC")
        front.sections = nil
        front.more = nil
        XCTAssertEqual(SportFrontBannerRules.chips(front).map(\.sport), SportFrontLayout.sports(front), "fallback: C-R's order")
    }

    /// D1 (build 2, server 1017): a present `sections`, even empty, is the server's answer: no sections (never the
    /// client's own), More sports straight from `more` in its order, and the game row in the server's priority order.
    func testAnEmptySectionsListIsTheServersAnswer() throws {
        var front = try SportPagesFixture.front()
        XCTAssertFalse(SportFrontBannerRules.liveRow(front).isEmpty, "control: the fixture has games live")
        let more = front.more ?? []
        front.sections = []
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(parts, [], "nothing qualifies: no sections, not the client's own")
        XCTAssertEqual(SportFrontBannerRules.moreSports(front, sections: parts), more.map(\.sport), "More sports is the server's")
        XCTAssertEqual(SportFrontBannerRules.moreTiles(front, sections: parts).map(\.sport), more.map(\.sport))
        XCTAssertEqual(SportFrontBannerRules.priorityOrder(front), more.map(\.sport), "the order is still the server's")
        // The row keeps the server's order (the sports with most live first only for an older server).
        let rank = Dictionary(uniqueKeysWithValues: more.map(\.sport).enumerated().map { ($1, $0) })
        let live = SportFrontBannerRules.liveRow(front).filter(\.live).map(\.sport).filter { rank[$0] != nil }
        XCTAssertEqual(live, live.sorted { rank[$0, default: 0] < rank[$1, default: 0] })
    }

    /// D1 (build 2): `more[].next` decodes (optional), and a More sports tile with nothing live shows its next date.
    func testAMoreSportsTileShowsItsNextDate() throws {
        let decode = { (json: String) in try JSONDecoder().decode(SportFront.Priority.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"sport":"Golf","live":0,"next":1765500000000}"#).next, 1_765_500_000_000)
        XCTAssertNil(try decode(#"{"sport":"Golf","live":0,"next":null}"#).next)
        XCTAssertNil(try decode(#"{"sport":"Golf"}"#).next, "an older server")
        XCTAssertNil(try decode(#"{"sport":"Golf","next":"soon"}"#).next, "tolerant of a wrong type")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9)))
        let ms = { (hours: Double) in (now.timeIntervalSince1970 + hours * 3_600) * 1000 }
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(10.25), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.compactWhen(now.addingTimeInterval(10.25 * 3_600), now: now, calendar: calendar))
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(48), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.compactWhen(now.addingTimeInterval(48 * 3_600), now: now, calendar: calendar))
        XCTAssertEqual(SportFrontBannerRules.nextWords(ms(24 * 9), now: now, calendar: calendar),
                       "Next " + SportFrontBannerRules.dayDate(now.addingTimeInterval(24 * 9 * 3_600), calendar: calendar))
        XCTAssertNil(SportFrontBannerRules.nextWords(ms(-1), now: now, calendar: calendar), "a past date says nothing")
        XCTAssertNil(SportFrontBannerRules.nextWords(nil, now: now, calendar: calendar))

        var front = try SportPagesFixture.front()
        front.more = (front.more ?? []).map { entry in
            var entry = entry
            entry.next = ms(30)
            return entry
        }
        let tiles = SportFrontBannerRules.moreTiles(front, sections: SportFrontBannerRules.sections(front))
        let quiet = try XCTUnwrap(tiles.first { $0.live == 0 }, "the fixture's Motorsport has nothing live")
        XCTAssertEqual(quiet.next, ms(30))
        XCTAssertEqual(SportFrontBannerRules.chipLine(quiet, now: now, calendar: calendar), SportFrontBannerRules.nextWords(ms(30), now: now, calendar: calendar))
        let busy = try XCTUnwrap(tiles.first { $0.live > 0 })
        XCTAssertEqual(SportFrontBannerRules.chipLine(busy, now: now, calendar: calendar), "\(busy.live) live", "live: the count, not the date")
    }

    /// N8 (Mark, 10 Dec): a heading never opens the same page as a chip or tile; then it is a plain label.
    func testAHeadingNeverOpensWhatAChipOpens() throws {
        let front = try SportPagesFixture.front()
        let parts = SportFrontBannerRules.sections(front)
        let tiles = SportFrontBannerRules.moreTiles(front, sections: parts)
        for part in parts { XCTAssertTrue(SportFrontBannerRules.headingOpens(part.sport, besides: tiles), part.sport) }
        let chips = SportFrontBannerRules.chips(front)
        for part in parts { XCTAssertFalse(SportFrontBannerRules.headingOpens(part.sport, besides: chips), "TV: the chip opens \(part.sport)") }
    }

    /// Rule 17 / N2: a live card with no clock says "Live", not "Live".
    func testALiveCardWithNoClockSaysLive() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.progress.period == nil
            && $0.family != .cricket && $0.freshness == "fresh" })
        XCTAssertEqual(SportFrontText.cardClock(game, in: front, hidden: false), "Live")
    }

    /// Rule 17 / N2, S1: live words are "Live" (no capitals) wherever a row or chip falls back to them.
    func testLiveWordsHaveNoCapitals() throws {
        let front = try SportPagesFixture.front()
        let game = try XCTUnwrap(front.games.first { $0.status == "live" && $0.progress.clock == nil && $0.family != .cricket })
        XCTAssertEqual(game.statusLabel, "Live")
        XCTAssertEqual(SportFrontBannerRules.chipTone("Live"), .live)
        XCTAssertEqual(SportLabels.yours(sport: "Football"), "Your team")
    }

    /// M11: the TV's game row follows the server's section order within live (Football's one live game before
    /// Cricket's two); an older answer keeps most live first.
    func testTheGameRowFollowsTheServersOrder() throws {
        var front = try SportPagesFixture.front()
        let live = SportFrontBannerRules.liveRow(front).filter(\.live).map(\.sport)
        XCTAssertEqual(Array(live.prefix(4)), ["Football", "Cricket", "Australian football", "Tennis"])
        front.sections = nil
        front.more = nil
        let legacy = SportFrontBannerRules.liveRow(front).filter(\.live)
        XCTAssertEqual(legacy.first?.games.count, legacy.map(\.games.count).max(), "most live first without sections")
    }
}
