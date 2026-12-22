import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import SportCore

/// maroge1990/PigTV#378 (SPEC §2, Fable review 3): a sport recording's info card on the Apple TV. Before, every recording
/// had the same card (channel, date and title over a black fade), so a game recording never showed its teams, and nothing
/// kept the final score behind the household's spoiler setting on that card.
final class RecordingSportCardTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Sydney")!
        c.locale = Locale(identifier: "en_AU")
        return c
    }()

    private func recording(_ title: String, gameId: String? = "g1") -> Recording {
        let started = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 19, minute: 30))!
        var item = Recording(id: 7, title: title, channel_name: "Fox Footy", started_at: started.timeIntervalSince1970 * 1000,
                             status: "completed", file_size_bytes: nil, duration_sec: 7200, is_partial: nil,
                             ad_detect_status: nil, compress_status: nil, native_status: nil, native_error: nil)
        item.gameId = gameId
        return item
    }

    private func game(status: String, scores: String = #"["88","75"]"#) throws -> SportsGame {
        let json = #"{"id":"g1","league":"AFL","title":"Collingwood v Carlton","start":1,"end":2,"session":"Round 3","circuit":null,"format":null,"competitors":[{"id":"a","name":"Collingwood","logo":"/api/logo/coll"},{"id":"b","name":"Carlton","logo":null}],"status":"\#(status)","freshness":"fresh","progress":{},"scores":\#(scores),"situation":null,"breakLabel":null,"availability":"available","broadcastStatus":"scheduled","channels":[],"events":[],"canWatch":false,"dataSource":null}"#
        return try JSONDecoder().decode(SportsGame.self, from: Data(json.utf8))
    }

    func testAGameShowsItsTeamsAndTheGreyLine() throws {
        let card = try XCTUnwrap(RecordingSportCard.make(recording("AFL: Collingwood v Carlton"),
                                                         context: RecordingSportContext(games: [try game(status: "done")]),
                                                         calendar: calendar))
        XCTAssertEqual(card.home, RecordTeam(name: "Collingwood", logo: "/api/logo/coll"))
        XCTAssertEqual(card.away.name, "Carlton")
        XCTAssertEqual(card.league, "AFL")
        XCTAssertEqual(card.grey, "AFL · Round 3 · Recorded Sun 6 Dec · Fox Footy")
    }

    func testTheScoreOnlyWhenShownAndTheGameIsOver() throws {
        let item = recording("Collingwood v Carlton")
        let hidden = RecordingSportCard.make(item, context: RecordingSportContext(games: [try game(status: "done")]))
        XCTAssertNil(hidden?.score, "scores hidden (or unknown): v")
        XCTAssertNil(hidden?.caption)
        let shown = RecordingSportCard.make(item, context: RecordingSportContext(games: [try game(status: "done")],
                                                                                 hidesScores: false))
        XCTAssertEqual(shown?.score, "88 – 75")
        XCTAssertEqual(shown?.caption, "Full time")
        let underway = RecordingSportCard.make(item, context: RecordingSportContext(games: [try game(status: "live")],
                                                                                    hidesScores: false))
        XCTAssertNil(underway?.score, "never a score or a clock before full time")
        // Codex round 1: a game matched only by the sides' names may be another meeting of the same teams.
        let unlinked = RecordingSportCard.make(recording("Collingwood v Carlton", gameId: nil),
                                               context: RecordingSportContext(games: [try game(status: "done")], hidesScores: false))
        XCTAssertEqual(unlinked?.league, "AFL", "the name match still gives the league and the logos")
        XCTAssertNil(unlinked?.score, "but never another fixture's score")
    }

    func testEachScoreStaysWithItsSideWhenTheTitleIsReversed() throws {
        // Codex round 2: the game lists Collingwood 88, Carlton 75; the airing's title puts Carlton first.
        let card = RecordingSportCard.make(recording("AFL: Carlton v Collingwood"),
                                           context: RecordingSportContext(games: [try game(status: "done")], hidesScores: false))
        XCTAssertEqual(card?.home.name, "Carlton")
        XCTAssertEqual(card?.score, "75 – 88")
        // Codex fix check: a linked game whose sides the title does not name gives its logos, never a score.
        let unpaired = RecordingSportCard.make(recording("AFL: Magpies v Blues"),
                                               context: RecordingSportContext(games: [try game(status: "done")], hidesScores: false))
        XCTAssertNotNil(unpaired)
        XCTAssertNil(unpaired?.score)
        XCTAssertNil(RecordingSportCard.scores(of: try game(status: "done"), title: "Collingwood v Collingwood"), "ambiguous")
    }

    func testAShowIsTheGeneralCard() {
        XCTAssertNil(RecordingSportCard.make(recording("Gardening Australia", gameId: nil), context: RecordingSportContext()))
        // A game whose Sport data has gone still draws its sides (monogram discs), and "v".
        let card = RecordingSportCard.make(recording("Collingwood v Carlton", gameId: nil), context: RecordingSportContext(),
                                           calendar: calendar)
        XCTAssertEqual(card?.home.name, "Collingwood")
        XCTAssertNil(card?.score)
        XCTAssertEqual(card?.grey, "Recorded Sun 6 Dec · Fox Footy")
    }
}
