import XCTest
import UIKit
@testable import PigBase
@testable import SportCore
@testable import SportUI

/// #421 (1.19.0, Mark 19 Dec 2026): the Sport home game cards' team-colour tint. The colour rule (`SportCardTint`) against
/// the mock generator's samples and each of its steps, the competitors' colours as C-O sends them, and what a card draws
/// (two sides: two tints and no rose; no colours: the league gradient; a single event: unchanged). Every test here fails
/// before 1.19.0: there was no `SportCardTint`, no `Competitor.color`/`alternateColor`, and every home card drew the
/// league gradient with the rose tint over a followed game.
@MainActor
final class SportCardTintTests: XCTestCase {
    typealias Tint = SportCardTint
    typealias Side = SportCardTint.Side

    private func rgb(_ hex: String, file: StaticString = #filePath, line: UInt = #line) -> Tint.RGB {
        guard let value = Tint.RGB(hex: hex) else {
            XCTFail("not hex: \(hex)", file: file, line: line)
            return Tint.plum
        }
        return value
    }

    private func sides(_ first: String, _ second: String) -> Tint.Fill { .sides(rgb(first), rgb(second)) }

    // MARK: The samples

    /// The mock generator's tints (Fable's T2 rule), exact: muted into plum, reds at 28 %, Gold darkened under the ceiling,
    /// Collingwood's black as charcoal.
    func testTheMockSamplesTintAsTheGeneratorDid() {
        let samples = [("Arsenal", "EF0107", "611929"), ("Man United", "DA291C", "5B242F"), ("Tottenham", "132257", "222242"),
                       ("England", "1D3C84", "252B52"), ("Eagles", "004C54", "1B3141"), ("Cardinals", "97233F", "492239"),
                       ("Collingwood", "000000", "3A3840"), ("St Kilda", "ED1B2F", "612034"), ("Gold", "FFCD00", "473923")]
        for (name, colour, want) in samples {
            let tint = Tint.tint(rgb(colour))
            XCTAssertEqual(tint.hex, want, name)
            if !Tint.isGrey(rgb(colour)) {
                XCTAssertLessThanOrEqual(Tint.luminance(tint), Tint.luminanceCeiling, "\(name): under the ceiling")
                XCTAssertGreaterThanOrEqual(Tint.luminance(tint), Tint.luminanceFloor, "\(name): over the floor")
            }
        }
    }

    /// Step 3's weights: a red (hue 340-20) is muted to 28 %, anything else to 36 %; Gold needs the ceiling (its plain mix
    /// is too bright), Arsenal does not.
    func testRedsAreMutedMoreAndABrightColourIsDarkenedUnderTheCeiling() {
        XCTAssertTrue(Tint.isRed(rgb("EF0107")), "hue 358")
        XCTAssertTrue(Tint.isRed(rgb("FF0044")), "hue 344")
        XCTAssertTrue(Tint.isRed(rgb("FF4000")), "hue 15")
        XCTAssertFalse(Tint.isRed(rgb("FF8000")), "hue 30: orange")
        XCTAssertFalse(Tint.isRed(rgb("8000FF")), "hue 270: purple")
        XCTAssertFalse(Tint.isRed(rgb("000000")), "a grey has no hue")
        let gold = rgb("FFCD00")
        XCTAssertGreaterThan(Tint.luminance(Tint.mix([255, 205, 0], Tint.plum, weight: Tint.muteWeight)), Tint.luminanceCeiling)
        XCTAssertEqual(Tint.tint(gold).hex, "473923")
        XCTAssertEqual(Tint.mix([239, 1, 7], Tint.plum, weight: Tint.redMuteWeight).hex, "611929", "Arsenal: the mix alone")
    }

    // MARK: Steps 1, 2 and 5

    /// Step 1: a black, white or grey primary gives way to an alternate with colour; otherwise the primary stays.
    func testAGreyPrimaryGivesWayToAnAlternateWithColour() {
        XCTAssertEqual(Tint.sideColour(primary: "000000", alternate: "ffb612"), rgb("FFB612"), "Steelers: the gold")
        XCTAssertEqual(Tint.sideColour(primary: "000000", alternate: "ffffff"), rgb("000000"), "both grey: the primary")
        XCTAssertEqual(Tint.sideColour(primary: "000000", alternate: nil), rgb("000000"))
        XCTAssertEqual(Tint.sideColour(primary: "ef0107", alternate: "023474"), rgb("EF0107"), "a colour keeps its primary")
        XCTAssertEqual(Tint.sideColour(primary: "1A1A2E", alternate: "ff0000"), rgb("FF0000"),
                       "channels 20 apart count as grey: the red alternate")
        XCTAssertNil(Tint.sideColour(primary: nil, alternate: "ffb612"), "no primary: no side colour")
        XCTAssertNil(Tint.sideColour(primary: "red", alternate: nil))
        XCTAssertTrue(Tint.isGrey(rgb("1A1A2E")), "channels 20 apart: a grey")
        XCTAssertFalse(Tint.isGrey(rgb("1A1A3A")), "32 apart: a colour")
    }

    /// Step 2: a colour still grey is not mixed: charcoal under 50 % lightness, grey from it; never black or white.
    func testAGreyIsCharcoalOrGreyNeverBlackOrWhite() {
        XCTAssertEqual(Tint.tint(rgb("000000")), Tint.charcoal)
        XCTAssertEqual(Tint.tint(rgb("7F7F7F")), Tint.charcoal, "lightness 49.8 %")
        XCTAssertEqual(Tint.tint(rgb("808080")), Tint.grey, "lightness 50.2 %")
        XCTAssertEqual(Tint.tint(rgb("FFFFFF")), Tint.grey)
        XCTAssertEqual(Tint.charcoal.hex, "3A3840")
        XCTAssertEqual(Tint.grey.hex, "47444E")
    }

    /// Step 5: a tint darker than 0.016 has white mixed in, 3 % at a time, until it is not.
    func testATooDarkTintIsLiftedOverTheFloor() {
        let navy = rgb("000033")
        let plain = Tint.mix([0, 0, 51], Tint.plum, weight: Tint.muteWeight)
        XCTAssertLessThan(Tint.luminance(plain), Tint.luminanceFloor, "the plain mix is under the floor")
        let tint = Tint.tint(navy)
        XCTAssertEqual(tint.hex, "292441")
        XCTAssertGreaterThanOrEqual(Tint.luminance(tint), Tint.luminanceFloor)
    }

    // MARK: Step 6: clashes

    /// Two reds clash (hues under 30 degrees apart): the side not followed (the second when neither is) moves to its
    /// alternate when that does not clash.
    func testAClashMovesTheUnfollowedSideToItsAlternate() {
        let arsenal = Side(color: "ef0107", alternateColor: "023474")
        let united = Side(color: "da291c", alternateColor: "fbe122")
        XCTAssertTrue(Tint.clashes(rgb("EF0107"), rgb("DA291C")))
        XCTAssertEqual(Tint.fill(sides: [arsenal, united], league: "EPL"), sides("611929", "433928"),
                       "neither followed: the second moves to its gold")
        var followedUnited = united
        followedUnited.followed = true
        XCTAssertEqual(Tint.fill(sides: [arsenal, followedUnited], league: "EPL"), sides("1C284C", "5B242F"),
                       "United followed: Arsenal moves to its navy")
        var followedArsenal = arsenal
        followedArsenal.followed = true
        XCTAssertEqual(Tint.fill(sides: [followedArsenal, followedUnited], league: "EPL"), sides("611929", "433928"),
                       "both followed: the second moves")
        XCTAssertEqual(Tint.fill(sides: [followedArsenal, united], league: "EPL"), sides("611929", "433928"))
    }

    /// An alternate that clashes too (or none) is charcoal; grey when the other side is charcoal already.
    func testAClashWithNoUsableAlternateIsCharcoalOrGrey() {
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107"), Side(color: "da291c", alternateColor: "c8102e")],
                                 league: "EPL"), sides("611929", "3A3840"), "the alternate is red too")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107"), Side(color: "da291c")], league: "EPL"),
                       sides("611929", "3A3840"), "no alternate")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "000000", alternateColor: "ffffff"), Side(color: "000000")],
                                 league: "AFL"), sides("3A3840", "47444E"), "two blacks: charcoal and grey")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ffffff"), Side(color: "f0f0f0")], league: "AFL"),
                       sides("47444E", "3A3840"), "two whites: grey and charcoal")
    }

    /// No clash: black against white, a colour against a grey, hues 30 degrees or more apart.
    func testSidesThatDoNotClashKeepTheirOwnTints() {
        XCTAssertFalse(Tint.clashes(rgb("000000"), rgb("FFFFFF")))
        XCTAssertFalse(Tint.clashes(rgb("000000"), rgb("EF0107")))
        XCTAssertFalse(Tint.clashes(rgb("FF0000"), rgb("FF8000")), "0 and 30 degrees")
        XCTAssertTrue(Tint.clashes(rgb("FF0044"), rgb("FF2000")), "344 and 8 degrees: across 0")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "000000"), Side(color: "ffffff")], league: "AFL"),
                       sides("3A3840", "47444E"))
        XCTAssertEqual(Tint.fill(sides: [Side(color: "000000", alternateColor: "ffb612"), Side(color: "132257")],
                                 league: "NFL"), sides("4B3826", "222242"), "Steelers in gold against Tottenham's navy")
    }

    // MARK: Step 7: fallbacks

    /// A side with no colour takes its league's colour, muted the same way (plum with no league); neither side with one,
    /// a single event or a card without two sides: the league gradient as before.
    func testAMissingColourFallsBackToTheLeagueThenPlum() {
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107"), Side(alternateColor: "ffffff")], league: "AFL"),
                       sides("611929", "1F2C57"), "AFL's blue 0B3D91, muted")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "zz0107"), Side(color: "ef0107")], league: "AFL"),
                       sides("1F2C57", "611929"), "not hex: missing")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107"), Side()], league: nil), sides("611929", "2A2236"),
                       "no league: plum")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107"), Side()], league: "Darts"), sides("611929", "3A3840"),
                       "an unknown league: LeagueOther's grey, as the catalogue gives it")
        XCTAssertEqual(Tint.fill(sides: [Side(), Side(alternateColor: "ffffff")], league: "AFL"), .league,
                       "neither: the league gradient")
        XCTAssertEqual(Tint.fill(sides: [Side(color: "ef0107")], league: "F1"), .league, "a single event")
        XCTAssertEqual(Tint.fill(sides: [], league: "F1"), .league)
    }

    /// `leagueHex` is the asset catalogue's league colours (both appearances), so a fallback side matches today's card.
    func testTheLeagueHexIsTheCatalogues() throws {
        for league in ["NFL", "F1", "NBA", "AFL", "AFLW", "Cricket", "EPL", "MLB", "NRL", "Darts"] {
            let name = SportFrontText.leagueColorName(league)
            let colour = try XCTUnwrap(UIColor(named: name, in: Bundle.main, compatibleWith: nil), name)
            for style in [UIUserInterfaceStyle.light, .dark] {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                colour.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
                let hex = Tint.RGB(Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())).hex
                XCTAssertEqual(Tint.leagueHex(league), hex, "\(league) (\(name))")
            }
        }
    }

    // MARK: The diagonal

    /// The gradient line runs as CSS's 107.6 degree line does: through the centre, its ends' perpendiculars touching the
    /// top-left and bottom-right corners (in points, whatever the card's shape).
    func testTheDiagonalIsCSSsGradientLine() {
        let flat = Tint.diagonal(width: 100, height: 100, degrees: 90)
        // (cos 90 degrees is not exactly 0 in floating point: compared to within 1e-9)
        for (got, want) in [(flat.startX, 0.0), (flat.startY, 0.5), (flat.endX, 1.0), (flat.endY, 0.5)] {
            XCTAssertEqual(got, want, accuracy: 1e-9)
        }
        let down = Tint.diagonal(width: 100, height: 100, degrees: 180)
        XCTAssertEqual(down.startX, 0.5, accuracy: 1e-9)
        XCTAssertEqual(down.startY, 0, accuracy: 1e-9)
        XCTAssertEqual(down.endY, 1, accuracy: 1e-9)
        for (w, h) in [(400.0, 200.0), (432, 185), (300, 300), (200, 400)] {
            let line = Tint.diagonal(width: w, height: h)
            let radians = Tint.angle * .pi / 180
            let dx = sin(radians), dy = -cos(radians)
            XCTAssertEqual((line.startX + line.endX) / 2, 0.5, accuracy: 1e-9)
            XCTAssertEqual((line.startY + line.endY) / 2, 0.5, accuracy: 1e-9)
            // The start's perpendicular passes through (0, 0); the end's through (w, h).
            XCTAssertEqual((0 - line.startX * w) * dx + (0 - line.startY * h) * dy, 0, accuracy: 1e-6, "\(w)x\(h)")
            XCTAssertEqual((w - line.endX * w) * dx + (h - line.endY * h) * dy, 0, accuracy: 1e-6, "\(w)x\(h)")
            XCTAssertLessThan(line.startX, line.endX, "first side on the left")
            XCTAssertLessThan(line.startY, line.endY, "running slightly down")
        }
        XCTAssertEqual(Tint.firstSolid, 0.4)
        XCTAssertEqual(Tint.secondSolid, 0.6)
        XCTAssertEqual(Tint.shade.hex, "211B2B")
        XCTAssertEqual(Tint.shadeOpacity, 0.38)
    }

    // MARK: The competitors' colours (C-O)

    /// `color` and `alternateColor` decode leniently: six hex digits (lower-cased, "#" dropped); anything else is left
    /// out, never the competitor.
    func testACompetitorsColoursDecodeLeniently() throws {
        func decode(_ json: String) throws -> SportsGame.Competitor {
            try JSONDecoder().decode(SportsGame.Competitor.self, from: Data(json.utf8))
        }
        let cards = try decode(##"{"id":"22","name":"Cardinals","logo":null,"color":"97233f","alternateColor":"#FFB612"}"##)
        XCTAssertEqual(cards.color, "97233f")
        XCTAssertEqual(cards.alternateColor, "ffb612")
        let old = try decode(#"{"id":"22","name":"Cardinals","logo":null}"#)
        XCTAssertNil(old.color, "an older server")
        XCTAssertNil(old.alternateColor)
        for bad in [#""red""#, #""""#, "12", #""97233""#, #""97233fa""#, #""zz233f""#, "null", "[]"] {
            let side = try decode(#"{"id":"22","name":"Cardinals","logo":null,"color":\#(bad),"alternateColor":\#(bad)}"#)
            XCTAssertNil(side.color, bad)
            XCTAssertNil(side.alternateColor, bad)
            XCTAssertEqual(side.name, "Cardinals", "\(bad): the competitor stays")
        }
    }

    // MARK: What a card draws

    private func front(colours: [String: [[String: Any]]] = [:]) throws -> SportFront {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: SportFrontTests.fixture()) as? [String: Any])
        var games = json["games"] as? [[String: Any]] ?? []
        for index in games.indices {
            guard let id = games[index]["id"] as? String, let sides = colours[id],
                  var competitors = games[index]["competitors"] as? [[String: Any]] else { continue }
            for side in competitors.indices where sides.indices.contains(side) {
                competitors[side].merge(sides[side]) { $1 }
            }
            games[index]["competitors"] = competitors
        }
        json["games"] = games
        return try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func look(_ id: String, in front: SportFront) throws -> Tint.Look {
        let game = try XCTUnwrap(front.game(id), id)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        return Tint.look(game, followedSides: stars)
    }

    /// Two sides with colours: two tints and no rose (the star marks the followed Packers); two sides with none: the
    /// league gradient, still no rose; the followed F1 race (no sides): unchanged, the gradient and the rose.
    func testATwoSidedCardDrawsItsTeamsAndNoRoseAndASingleEventIsUnchanged() throws {
        let packers = SportHomeRulesTests.packersLive, nba = SportHomeRulesTests.nba
        let coloured = try front(colours: [packers: [["color": "204e32", "alternateColor": "ffb612"],
                                                     ["color": "0b1c3a", "alternateColor": "c83803"]],
                                           nba: [["color": "552583"], ["color": "007a33"]]])
        let tinted = try look(packers, in: coloured)
        XCTAssertEqual(tinted.fill, .sides(Tint.tint(rgb("204E32")), Tint.tint(rgb("0B1C3A"))))
        XCTAssertFalse(tinted.rose, "followed, but the star alone marks it")
        XCTAssertEqual(try look(nba, in: coloured), Tint.Look(fill: .sides(Tint.tint(rgb("552583")), Tint.tint(rgb("007A33"))),
                                                                rose: false))
        let plain = try front()
        XCTAssertEqual(try look(packers, in: plain), Tint.Look(fill: .league, rose: false),
                       "no colours (an older server): the league gradient, no rose on a two-sided card")
        XCTAssertEqual(try look(SportHomeRulesTests.f1, in: coloured), Tint.Look(fill: .league, rose: true),
                       "the followed F1 race: today's gradient and rose")
        XCTAssertEqual(try look(SportHomeRulesTests.chiefs, in: coloured), Tint.Look(fill: .league, rose: false))
    }

    /// The followed side as the star shows it decides which side moves in a clash.
    func testTheStarredSideKeepsItsColourInAClash() throws {
        let packers = SportHomeRulesTests.packersLive
        let clash = try front(colours: [packers: [["color": "204e32", "alternateColor": "ffb612"],
                                                  ["color": "1f5a30", "alternateColor": "c83803"]]])
        XCTAssertEqual(try look(packers, in: clash).fill, .sides(Tint.tint(rgb("204E32")), Tint.tint(rgb("C83803"))),
                       "the Packers (followed, starred) keep green; the Bears move to orange")
        let game = try XCTUnwrap(clash.game(packers))
        XCTAssertEqual(Tint.look(game, followedSides: [1]).fill, .sides(Tint.tint(rgb("FFB612")), Tint.tint(rgb("1F5A30"))),
                       "the second side starred: the first moves to its gold")
    }
}
