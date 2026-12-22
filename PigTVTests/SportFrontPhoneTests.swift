import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

// sport-followed-redesign (8 Dec 2026, agreed boards "AgreedPhone" and "AgreedIPadP"): the iPhone's Sport front page
// (and an iPad's in portrait). Its follow cards say how far into a partly watched recording this login is, show the
// latest five games as boxes around today, and keep what the Apple TV panel shows for a chosen event or session
// (`SportFrontBannerRules.shown`, shared); under them, one part per sport with a game live or soon (live first, at most
// three games), then "More sports". On `sport-front-banners.json` (C-Z) and `sport-front-0381.json` (C-R). Before this
// the iPhone drew the D-44 page (a carousel of the follows' next games and fixture rows per sport): none of these rules
// existed.
@MainActor
final class SportFrontPhoneTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_793_410_062.253)

    private func banners() throws -> SportBanners {
        try JSONDecoder().decode(SportBanners.self, from: Fixture.data("sport-front-banners.json"))
    }

    private func front() throws -> SportFront {
        try JSONDecoder().decode(SportFront.self, from: Fixture.data("sport-front-0381.json"))
    }

    // MARK: Which page

    func testAnIPadInPortraitDrawsTheIPhonePageWidened() {
        XCTAssertEqual(SportFrontBannerRules.layout(regular: false, width: 393, height: 852), .phone)
        XCTAssertEqual(SportFrontBannerRules.layout(regular: false, width: 852, height: 393), .phone, "an iPhone on its side")
        XCTAssertEqual(SportFrontBannerRules.layout(regular: true, width: 834, height: 1194), .padPortrait)
        XCTAssertEqual(SportFrontBannerRules.layout(regular: true, width: 1194, height: 834), .tv, "landscape: the Apple TV page")
        XCTAssertEqual(SportFrontBannerRules.layout(regular: true, width: 1000, height: 1000), .tv)
    }

    // MARK: The follow card

    func testAPartlyWatchedRecordingSaysHowFarIn() {
        let partial = SportBanners.Watch(state: .partial, recordingId: 31, positionSec: 2040, durationSec: 6720)
        XCTAssertEqual(SportFrontBannerRules.progressWords(partial), "34 of 112 min")
        XCTAssertNil(SportFrontBannerRules.progressWords(SportBanners.Watch(state: .partial, recordingId: 31)), "no position")
        XCTAssertNil(SportFrontBannerRules.progressWords(SportBanners.Watch(state: .partial, positionSec: 0, durationSec: 600)))
        XCTAssertNil(SportFrontBannerRules.progressWords(SportBanners.Watch(state: .unwatched, positionSec: 60, durationSec: 600)))
        XCTAssertEqual(SportFrontBannerRules.progressWords(SportBanners.Watch(state: .partial, positionSec: 9000, durationSec: 600)),
                       "10 of 10 min", "never past the end")
    }

    func testTheCardShowsTheChosenGameWithItsProgressAndTheTelevisionDoesNot() throws {
        let answer = try banners()
        let arsenal = answer.banners[1]
        let front = try front()
        let byDefault = SportFrontBannerRules.shown(arsenal, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false,
                                                    now: Self.now, progress: true)
        XCTAssertEqual(byDefault.eventIndex, 2, "the live game when the featured index points at nothing")

        let chosen = SportFrontBannerRules.shown(arsenal, chosenEvent: 1, chosenSessions: [:], front: front, hidden: false,
                                                 now: Self.now, progress: true, actions: false)
        XCTAssertEqual(chosen.eventIndex, 1)
        XCTAssertEqual(chosen.top?.kicker, "Premier League · 34 of 112 min")
        XCTAssertEqual(chosen.top?.title, "Arsenal v Brentford")
        XCTAssertEqual(chosen.buttons.map(\.label), ["Resume", "Start again"], "a recording plays without C-R's card")
        XCTAssertEqual(chosen.actsOn, "espn:soccer/eng.1:11")
        XCTAssertEqual(chosen.recordingId, 31)

        let television = SportFrontBannerRules.shown(arsenal, chosenEvent: 1, chosenSessions: [:], front: front, hidden: false,
                                                     now: Self.now)
        XCTAssertEqual(television.top?.kicker, "Premier League · partly watched")

        let outOfRange = SportFrontBannerRules.shown(arsenal, chosenEvent: 9, chosenSessions: [:], front: front, hidden: false,
                                                     now: Self.now)
        XCTAssertEqual(outOfRange.eventIndex, 2, "a choice that no longer points at a game: the default")
    }

    func testAChosenSessionTakesTheTopAndItsButtons() throws {
        let piastri = try banners().banners[0]
        let front = try front()
        let race = piastri.events[1]
        let plain = SportFrontBannerRules.shown(piastri, chosenEvent: nil, chosenSessions: [:], front: front, hidden: false,
                                                now: Self.now, progress: true)
        XCTAssertEqual(plain.eventIndex, 1, "the server's featured race")
        XCTAssertNil(plain.session)
        XCTAssertEqual(plain.markedSession, 1, "the race, the last session played")
        XCTAssertEqual(plain.top?.kicker, "Last race · recorded, not watched")

        let key = SportFrontBannerRules.sessionKey(piastri, race)
        let fp3 = SportFrontBannerRules.shown(piastri, chosenEvent: nil, chosenSessions: [key: 0], front: front, hidden: false,
                                              now: Self.now, progress: true, actions: false)
        XCTAssertEqual(fp3.session?.name, "FP3")
        XCTAssertEqual(fp3.markedSession, 0)
        XCTAssertEqual(fp3.top?.kicker, "FP3 · 10 of 60 min")
        XCTAssertEqual(fp3.buttons.map(\.label), ["Resume FP3", "Start again"])
        XCTAssertEqual(fp3.actsOn, "espn:racing/f1:1:fp3")
        XCTAssertEqual(fp3.recordingId, 40)

        let gone = SportFrontBannerRules.shown(piastri, chosenEvent: nil, chosenSessions: [key: 5], front: front, hidden: false,
                                               now: Self.now)
        XCTAssertNil(gone.session, "a session index out of range is no choice")
    }

    func testNothingToShowIsNothing() throws {
        let empty = SportBanners.Banner(follow: SportBanners.Follow(name: "Lakers", league: "NBA"))
        let shown = SportFrontBannerRules.shown(empty, chosenEvent: 0, chosenSessions: [:], front: try front(), hidden: false,
                                                now: Self.now)
        XCTAssertEqual(shown, .nothing)
    }

    // MARK: The boxes

    private func events(_ statuses: [SportBanners.Status]) -> [SportBanners.Event] {
        statuses.enumerated().map {
            SportBanners.Event(id: "e\($0.offset)", name: "Game \($0.offset)", start: Double($0.offset), status: $0.element)
        }
    }

    func testTheBoxesAreTheLatestFiveEndingWithTheNextGame() {
        // AgreedPhone: four played, the next game to come.
        let board = events([.finished, .finished, .finished, .finished, .scheduled, .scheduled])
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(board, chosen: nil), [0, 1, 2, 3, 4])
        // Five played, one live, two to come: three played, the live one, the next.
        let full = events([.finished, .finished, .finished, .finished, .finished, .live, .scheduled, .scheduled])
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(full, chosen: nil), [2, 3, 4, 5, 6])
        // Nothing to come: the last five played.
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(events(Array(repeating: .finished, count: 7)), chosen: nil), [2, 3, 4, 5, 6])
        // Nothing played yet: the first five to come.
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(events(Array(repeating: .scheduled, count: 7)), chosen: nil), [0, 1, 2, 3, 4])
        // Fewer than five: all of them.
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(events([.finished, .scheduled]), chosen: nil), [0, 1])
        XCTAssertEqual(SportFrontBannerRules.phoneWindow([], chosen: nil), [])
    }

    func testTheBoxesMoveToHoldTheChosenGame() {
        let full = events([.finished, .finished, .finished, .finished, .finished, .live, .scheduled, .scheduled])
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(full, chosen: 0), [0, 1, 2, 3, 4], "an older game chosen")
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(full, chosen: 7), [3, 4, 5, 6, 7], "the game after next")
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(full, chosen: 4), [2, 3, 4, 5, 6], "already shown: no move")
        XCTAssertEqual(SportFrontBannerRules.phoneWindow(full, chosen: 42), [2, 3, 4, 5, 6], "out of range: no move")
    }

    // MARK: The sports under the cards

    func testOnePartPerSportLiveFirstAtMostThreeGames() throws {
        let front = try front()
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(parts.map(\.sport), ["NFL", "NBA", "Cricket", "F1"])
        XCTAssertEqual(parts.map(\.live), [1, 1, 0, 0])
        XCTAssertEqual(parts[0].games.map(\.id), ["espn:football/nfl:401", "espn:football/nfl:406"], "live, then to come")
        XCTAssertFalse(parts.flatMap(\.games).contains { $0.id == "espn:football/nfl:405" }, "a result is not listed")
        let one = SportFrontBannerRules.sections(front, rows: 1)
        XCTAssertEqual(one[0].games.map(\.id), ["espn:football/nfl:401"])
        XCTAssertEqual(one[0].live, 1, "the live count is the sport's, not the rows'")
    }

    func testMoreSportsAreTheFollowedSportsWithNothingOn() throws {
        let front = try front()
        let parts = SportFrontBannerRules.sections(front)
        XCTAssertEqual(SportFrontBannerRules.moreSports(front, sections: parts), [], "every sport has a game")
        XCTAssertEqual(SportFrontBannerRules.moreSports(front, sections: Array(parts.prefix(2))), ["F1", "Cricket"],
                       "in C-R's order")
    }

    func testARowsStatusAndCode() throws {
        let front = try front()
        let f1 = try XCTUnwrap(front.game("espn:racing/f1:1"))
        let words = SportFrontBannerRules.rowStatus(f1, in: front, hidden: false, now: Self.now)
        XCTAssertEqual(words.code, "F1")
        XCTAssertEqual(words.status, SportFrontBannerRules.compactStart(f1, now: Self.now))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixture.data("sport-front-0381.json")) as? [String: Any])
        json["scores"] = "unavailable"
        let off = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
        let nba = try XCTUnwrap(off.game("espn:basketball/nba:1"))
        XCTAssertEqual(SportFrontBannerRules.rowStatus(nba, in: off, hidden: false, now: Self.now).status, "Live",
                       "without the scores feed a live game says LIVE")
    }

    /// TestFlight 504: a live row's status is drawn live (S1: the red dot and red words); a game to come's time is not.
    func testALiveRowsStatusIsDrawnLive() throws {
        let front = try front()
        let live = try XCTUnwrap(front.game("espn:football/nfl:401"))
        let later = try XCTUnwrap(front.game("espn:racing/f1:1"))
        XCTAssertTrue(SportFrontText.showsLive(live), "the fixture's live game")
        let liveWords = SportFrontBannerRules.rowStatus(live, in: front, hidden: false, now: Self.now)
        XCTAssertTrue(SportFrontText.rowStatusIsLive(live, status: liveWords.status))
        let laterWords = SportFrontBannerRules.rowStatus(later, in: front, hidden: false, now: Self.now)
        XCTAssertFalse(SportFrontText.rowStatusIsLive(later, status: laterWords.status))
        XCTAssertFalse(SportFrontText.rowStatusIsLive(live, status: ""), "no words, nothing to mark")
    }

    /// Mark (8 Dec, AgreedTV): the row's short times drop ":00" and say the weekday only when it is not today.
    func testCompactTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15, minute: 40))!
        let tonight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 19, minute: 15))!
        let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 7))!
        let today = SportFrontBannerRules.compactWhen(tonight, now: now, calendar: calendar)
        let later = SportFrontBannerRules.compactWhen(thursday, now: now, calendar: calendar)
        XCTAssertTrue(today.hasPrefix("7:15"), today)
        XCTAssertFalse(later.contains(":00"), later)
        XCTAssertTrue(later.hasPrefix("Thu 7"), later)
    }
}
