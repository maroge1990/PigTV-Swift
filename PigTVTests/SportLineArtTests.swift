import XCTest
@testable import PigBase
@testable import SportCore

/// #424 (1.19.0): the sport line art. Fails before 1.19.0: there was no line art (SportLineArtData did not exist).
final class SportLineArtTests: XCTestCase {
    private let catalogueSports = ["Australian football", "Football", "Cricket", "Rugby league", "Rugby union", "Basketball",
                                   "American football", "Ice hockey", "Baseball", "Motorsport", "Tennis", "Golf", "Combat",
                                   "Netball"]

    func testEveryCatalogueSportHasADrawingInsideTheCanvas() {
        XCTAssertEqual(Set(SportLineArtData.strokes.keys), Set(catalogueSports))
        for sport in catalogueSports {
            let strokes = SportLineArtRules.strokes(sport)
            XCTAssertFalse(strokes.isEmpty, sport)
            // round caps may reach a few points past the edge; the card's shape clips them
            for point in strokes.joined() {
                XCTAssertTrue((-8...576).contains(point.x) && (-8...308).contains(point.y), "\(sport) \(point)")
            }
            // the drawing lives in the canvas's right half, away from the text (field lines may run left and fade)
            let xs = strokes.joined().map(\.x).sorted()
            XCTAssertGreaterThan(xs[xs.count / 2], 284, sport)
        }
    }

    func testLeaguesFindTheirSport() {
        XCTAssertEqual(SportLineArtRules.sport(league: "EPL"), "Football")
        XCTAssertEqual(SportLineArtRules.sport(league: "afl"), "Australian football")
        XCTAssertEqual(SportLineArtRules.sport(league: "BBL"), "Cricket")
        XCTAssertEqual(SportLineArtRules.sport(league: "F1"), "Motorsport")
        XCTAssertEqual(SportLineArtRules.sport(league: "UFC"), "Combat")
        XCTAssertEqual(SportLineArtRules.sport(sport: "Tennis", league: nil), "Tennis")
        XCTAssertNil(SportLineArtRules.sport(league: "Darts"))
        XCTAssertNil(SportLineArtRules.sport(league: nil))
        let catalog = SportCatalog(sports: [.init(sport: "Netball", leagues: [.init(league: "ANZ Premiership")])])
        XCTAssertEqual(SportLineArtRules.sport(league: "ANZ Premiership", catalog: catalog), "Netball")
    }

    func testDrawingIsAnchoredBottomRightAtTheBoxHeight() {
        let size = CGSize(width: 600, height: 236)
        let t = SportLineArtRules.transform(for: size)
        let corner = CGPoint(x: 568, y: 300).applying(t)
        XCTAssertEqual(corner.x, 600, accuracy: 0.001)
        XCTAssertEqual(corner.y, 236, accuracy: 0.001)
        XCTAssertEqual(CGPoint(x: 0, y: 0).applying(t).y, 0, accuracy: 0.001)
    }
}
