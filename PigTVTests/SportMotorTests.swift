import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

// D-43 (Apple 99, part B, mock-ups V2-Motor-1 and V2-Motor-4): the Motorsport page's content. Formula 1 from the
// server's own answer (`f1-page-0346.json`): the five sessions as tiles, then the last race (or the grid) and both
// standings, ten each, the followed driver marked; spoiler-free hides all three. NASCAR (C-V `race`): the entry list in
// name order, the last winner (hidden when spoiler-free) and the next race. Before Apple 99 none of this existed: the
// Motorsport page embedded the old F1 page, and IndyCar and NASCAR showed C-R cards only.
final class SportMotorTests: XCTestCase {
    private func page() throws -> F1Page { try JSONDecoder().decode(F1Page.self, from: F1PageTextTests.fixture()) }

    func testNASCARShowsTheEntryListLastWinnerAndNextRace() throws {
        let page = try SportPagesFixture.events("NASCAR")
        let event = SportEventsText.focus(page.events)
        let race = SportEventsText.race(page, event: event, spoilerFree: false)
        XCTAssertEqual(race.entries, race.entries.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        XCTAssertEqual(race.entries.count, 18)
        XCTAssertEqual(race.lastWinner, "Kyle Larson")
        XCTAssertEqual(race.lastRace, "NASCAR Cup Series at Talladega")
        XCTAssertEqual(race.next?.name, "NASCAR Cup Series at Martinsville")
        XCTAssertNil(SportEventsText.race(page, event: event, spoilerFree: true).lastWinner, "spoiler-free: no winner")
    }

}
