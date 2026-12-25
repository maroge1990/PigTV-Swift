import XCTest
@testable import PigBase
@testable import SportCore

/// maroge1990/PigTV#652: what a "Remind me" (or "Watch when it starts") finds when it looks its game up again. Before, the
/// game was taken as it was when the reminder was set: a postponed one was still "Starting now on X".
@MainActor
final class SportStartCheckTests: XCTestCase {
    private static let id = "espn:football/nfl:401"
    private static let start: Double = 1_900_000_000_000, hour: Double = 3_600_000
    private let now = Date(timeIntervalSince1970: start / 1000)
    private let one = SportEventChannel(sourceId: 1, rawID: "w1", name: "Watch One")
    private var set: SportEvent { event("old", [one]) }

    private func event(_ id: String, _ channels: [SportEventChannel], moved: Double = 0) -> SportEvent {
        SportEvent(id: id, title: "Packers v Bears", league: "NFL", startTime: Self.start + moved, endTime: Self.start + moved + 3 * Self.hour,
                   channels: channels, serverEventID: id)
    }

    /// The front page with the game: its status, moved by `moved`, on `channels` (id, start and end from `start`, in hours).
    private func front(_ status: String = "scheduled", moved: Double = 0, on channels: [(String, Double, Double)],
                       airing: Bool = false, clock: Double? = nil) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        var game = try XCTUnwrap((json["games"] as? [[String: Any]])?.first { $0["id"] as? String == Self.id })
        game["status"] = status
        game["start"] = Self.start + moved
        game["channels"] = channels.map {
            ["sourceId": 1, "id": $0.0, "name": $0.0, "start": Self.start + $0.1 * Self.hour, "end": Self.start + $0.2 * Self.hour]
        }
        game["events"] = airing ? [["id": "old", "start": Self.start, "end": Self.start + 3 * Self.hour]] : []
        json["games"] = [game]
        json["now"] = clock ?? Self.start
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func check(_ front: SportFront?, events: [SportEvent]? = nil, was: Double? = start) -> (what: String, channel: String?, start: Double?) {
        switch SportStartCheck.check(set, on: one, card: front == nil ? nil : .init(id: Self.id, start: was), front: front, events: events, now: now) {
        case .now(let event, let channel): ("now", channel.rawID, event.airing(on: channel).start)
        case .later(let event, let channel): ("later", channel.rawID, event.airing(on: channel).start)
        case .off: ("off", nil, nil)
        }
    }

    func testOverCancelledOrPostponedIsOff() throws {
        for status in ["postponed", "cancelled", "finished"] {
            XCTAssertEqual(check(try front(status, on: [("w1", 0, 3)])).what, "off", status)
        }
        XCTAssertEqual(check(try front(on: [("w1", -3, 0)])).what, "off", "its broadcast has ended")
        // ESPN read a while ago: the card says only `unknown`, and gives no channel although the guide has it on now.
        XCTAssertEqual(check(try front("unknown", on: [], airing: true)).what, "off", "unknown")
    }

    func testOnTimeIsNowOnItsOwnChannel() throws {
        for status in ["scheduled", "live", "unknown", "suspended"] {
            let found = check(try front(status, on: [("best", -0.5, 3), ("w1", 0, 3)]))
            XCTAssertEqual([found.what, found.channel], ["now", "w1"], status)
        }
        let other = check(try front(on: [("best", -0.5, 3)]))
        XCTAssertEqual([other.what, other.channel], ["now", "best"], "its channel no longer shows it: another does")
        let behind = check(try front(on: [("best", -0.5, 3)], clock: Self.start - 2_000))
        XCTAssertEqual([behind.what, behind.channel], ["now", "w1"], "the server's clock is 2 s behind: not on there yet")
    }

    func testMovedLaterWaitsForTheNewTime() throws {
        let moved = check(try front(moved: 2 * Self.hour, on: [("w1", 2, 5)]))
        XCTAssertEqual([moved.what, moved.channel], ["later", "w1"])
        XCTAssertEqual(moved.start, Self.start + 2 * Self.hour)
        let unlisted = check(try front(moved: 48 * Self.hour, on: []))
        XCTAssertEqual([unlisted.what, unlisted.channel], ["later", "w1"], "not listed again yet")
        XCTAssertEqual(unlisted.start, Self.start + 48 * Self.hour)
        // A rain delay: the guide still has the old time.
        let rain = check(try front(moved: 2 * Self.hour, on: [("w1", 0, 3)]))
        XCTAssertEqual([rain.what, rain.channel], ["later", "w1"])
        XCTAssertEqual(rain.start, Self.start + 2 * Self.hour)
        XCTAssertEqual(check(try front("live", moved: 2 * Self.hour, on: [("w1", 0, 3)])).what, "now", "under way, whatever its start says")
        XCTAssertEqual(check(try front(moved: 2 * Self.hour, on: [("w1", 1, 5)])).start, Self.start + Self.hour, "the new listing's build-up")
        // Coverage that starts an hour before play is not a delay.
        XCTAssertEqual(check(try front(moved: Self.hour, on: [("w1", 0, 3)]), was: Self.start + Self.hour).what, "now")
        XCTAssertEqual(check(try front(moved: Self.hour, on: [("w1", 0, 3)]), was: nil).what, "now", "start not known")
    }

    /// A C-I event's id changes with its start: known by its event alone, a moved game is found by its title.
    func testAGameWithNoCardIsFoundInTheEvents() {
        XCTAssertEqual(check(nil, events: [event("old", [one])]).what, "now")
        let moved = check(nil, events: [event("new", [one], moved: 2 * Self.hour)])
        XCTAssertEqual(moved.what, "later")
        XCTAssertEqual(moved.start, Self.start + 2 * Self.hour)
        XCTAssertEqual(check(nil, events: [event("old", [one]), event("next", [one], moved: -Self.hour)]).start, Self.start, "its own first")
    }

    func testNothingNewerKnownIsAsItWas() throws {
        XCTAssertEqual(check(nil).what, "now", "no answer")
        XCTAssertEqual(check(nil, events: []).what, "now", "not in the answer")
        XCTAssertEqual(check(try front(on: [])).what, "now", "on time, with no channel listed")
    }

    func testWatchingIsAnyChannelAiringItNow() {
        let two = SportEventChannel(sourceId: 1, rawID: "w2", name: "Two")
        let late = SportEventChannel(sourceId: 1, rawID: "w3", name: "Late", startTime: Self.start + Self.hour, endTime: Self.start + 4 * Self.hour)
        let game = event("old", [one, two, late])
        func watching(_ id: String?) -> Bool { SportStartCheck.isWatching(id, event: game, on: one, now: now) }
        XCTAssertTrue(watching("1:w1"))
        XCTAssertTrue(watching("1:w2"), "another of its channels")
        XCTAssertFalse(watching("1:w3"), "one that shows it later")
        XCTAssertFalse(watching("1:x"))
        XCTAssertFalse(watching(nil))
    }
}
