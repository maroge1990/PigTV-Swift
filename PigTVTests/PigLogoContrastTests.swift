import XCTest
import CoreGraphics
@testable import PigBase
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// #425 (1.19.0, pack §8): a team badge that would vanish on its card gets a subtle neutral backing, that badge only.
/// Fails before 1.19.0: there was no logo contrast check (`PigContrast` handled only Increase Contrast), so Swansea's black
/// crest sat bare on a near-black card.
/// #448 item 9 (1.20.1): the crest's best-contrast part is judged (backed only when fewer than 25 % of its opaque pixels
/// reach 2:1 against the card), not its average colour against 3:1.
final class PigLogoContrastTests: XCTestCase {
    /// The Sport home card in dark appearance (PigRaised, #251E2E).
    private let darkCard = PigLogoContrast.RGB(red: 0x25 / 255.0, green: 0x1E / 255.0, blue: 0x2E / 255.0)
    private let lightCard = PigLogoContrast.RGB(red: 0.913, green: 0.871, blue: 0.902)
    private let black = PigLogoContrast.RGB(red: 0, green: 0, blue: 0)
    private let white = PigLogoContrast.RGB(red: 1, green: 1, blue: 1)

    func testWCAGLuminanceAndRatio() {
        XCTAssertEqual(PigLogoContrast.luminance(black), 0, accuracy: 0.0001)
        XCTAssertEqual(PigLogoContrast.luminance(white), 1, accuracy: 0.0001)
        XCTAssertEqual(PigLogoContrast.ratio(black, white), 21, accuracy: 0.001)
        XCTAssertEqual(PigLogoContrast.ratio(white, black), 21, accuracy: 0.001, "either order")
        // #767676 on white is WCAG's well-known 4.54:1.
        let grey = PigLogoContrast.RGB(red: 0x76 / 255.0, green: 0x76 / 255.0, blue: 0x76 / 255.0)
        XCTAssertEqual(PigLogoContrast.ratio(grey, white), 4.54, accuracy: 0.01)
    }

    /// The black sample (a black crest with a clear field round it) on the dark card: backed with the light neutral; the
    /// white sample: no backing. On a light card the other way round.
    func testABlackBadgeIsBackedOnADarkCardAndAWhiteOneIsNot() throws {
        let blackBadge = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.sample(red: 0, green: 0, blue: 0)))
        let whiteBadge = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.sample(red: 255, green: 255, blue: 255)))
        XCTAssertEqual(blackBadge, PigLogoContrast.Sample(luminances: [0, 0, 0, 0]), "the clear pixels are left out")
        XCTAssertEqual(PigLogoContrast.backing(sample: blackBadge, card: darkCard), .light)
        XCTAssertNil(PigLogoContrast.backing(sample: whiteBadge, card: darkCard), "never a disc on a badge that reads")
        XCTAssertEqual(PigLogoContrast.backing(sample: whiteBadge, card: lightCard), .dark)
        XCTAssertNil(PigLogoContrast.backing(sample: blackBadge, card: lightCard))
        XCTAssertNil(PigLogoContrast.backing(sample: nil, card: darkCard), "no opaque pixel: nothing to judge")
        XCTAssertNil(PigLogoContrast.sample(rgba: [0, 0, 0, 0, 255, 255, 255, 10]))
    }

    /// The decoded image path: a white square drawn small and un-premultiplied reads as white (no backing).
    func testADecodedImageSamplesItsOpaquePixels() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = try XCTUnwrap(context.makeImage())
        let sample = try XCTUnwrap(PigLogoContrast.sample(image))
        XCTAssertEqual(sample.luminances.count, 24 * 24)
        XCTAssertEqual(sample.luminances.first ?? 0, 1, accuracy: 0.01)
        XCTAssertNil(PigLogoContrast.backing(sample: sample, card: darkCard))
    }

    /// Fails before 1.20.1 (#448 item 9): a multicolour crest (Arsenal's red, white, gold and navy) on its own team tint
    /// averaged to a mid tone under 3:1, so it got a disc although its red, white and gold parts stand out. Now only a
    /// crest that genuinely vanishes keeps one: a mostly navy crest (Tottenham) on a navy tint, a black one (Swansea) on
    /// near-black.
    func testOnlyACrestThatVanishesIsBackedNotAMulticolourOne() throws {
        func card(_ hex: String) throws -> PigLogoContrast.RGB {
            PigLogoContrast.rgb(SportCardTint.tint(try XCTUnwrap(SportCardTint.RGB(hex: hex))))
        }
        let red: [UInt8] = [0xEF, 0x01, 0x07], whiteBytes: [UInt8] = [255, 255, 255], gold: [UInt8] = [0x9C, 0x82, 0x4A]
        let navy: [UInt8] = [0x13, 0x22, 0x57]
        // 20 opaque pixels: 10 red, 4 white, 2 gold, 4 navy (and clear ones between them).
        let arsenal = Self.pixels([(red, 10), (whiteBytes, 4), (gold, 2), (navy, 4)])
        let arsenalCard = try card("EF0107")
        let arsenalSample = try XCTUnwrap(PigLogoContrast.sample(rgba: arsenal))
        XCTAssertLessThan(PigLogoContrast.ratio(Self.average(arsenal), arsenalCard), 3,
                          "its average is under 3:1 (the old rule backed it)")
        XCTAssertGreaterThanOrEqual(PigLogoContrast.standingOut(arsenalSample, card: arsenalCard), 0.25)
        XCTAssertNil(PigLogoContrast.backing(sample: arsenalSample, card: arsenalCard), "multicolour crest: no disc")

        // Tottenham: navy with a thin white cockerel (10 %) on its navy tint: backed.
        let spurs = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.pixels([(navy, 18), (whiteBytes, 2)])))
        let spursCard = try card("132257")
        XCTAssertLessThan(PigLogoContrast.standingOut(spurs, card: spursCard), 0.25)
        XCTAssertEqual(PigLogoContrast.backing(sample: spurs, card: spursCard), .light)

        // Swansea: black on the near-black card: backed.
        let swansea = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.pixels([([0, 0, 0], 20)])))
        XCTAssertEqual(PigLogoContrast.backing(sample: swansea, card: darkCard), .light)
    }

    /// Fails before the 1.19.0 Codex R1 fix (medium): the backing was decided against the league gradient's estimate
    /// even on a card drawing its sides' team tints, so a badge that reads against the league colour but not against the
    /// tint under it went unbacked. The decision now takes the colour drawn at the badge's place (`SportCardTint.surface`:
    /// the tint there under the shade at that height); the league estimate only when the card is untinted.
    func testABadgeThatFailsOnItsTeamTintGetsTheBackingThoughItPassesOnTheLeagueColour() throws {
        let fill = SportCardTint.fill(sides: [.init(color: "FFCD00"), .init(color: "0B3D91")], league: "EPL")
        guard case .sides(let gold, _) = fill else { return XCTFail("two team colours tint the card") }
        // A badge on the first row, at the card's left (iPad landscape 432 x 185): inside the first side's band.
        let tinted = try XCTUnwrap(SportCardTint.surface(fill, x: 0.1, y: 0.4, width: 432, height: 185))
        let shaded = PigLogoContrast.rgb(tinted)
        XCTAssertLessThan(PigLogoContrast.luminance(shaded), PigLogoContrast.luminance(PigLogoContrast.rgb(gold)),
                          "the shade darkens the tint at that height")
        let league = try XCTUnwrap(SportCardTint.RGB(hex: SportCardTint.leagueHex("EPL")))
        let leagueCard = PigLogoContrast.leagueCard(PigLogoContrast.rgb(league), base: darkCard)
        let badge = PigLogoContrast.RGB(red: 0.36, green: 0.36, blue: 0.36)
        XCTAssertGreaterThanOrEqual(PigLogoContrast.ratio(badge, leagueCard), 2, "it reads against the league colour")
        XCTAssertLessThan(PigLogoContrast.ratio(badge, shaded), 2, "and not against its side's team tint")
        let sample = PigLogoContrast.sample(badge)
        XCTAssertNil(PigLogoContrast.backing(sample: sample, card: leagueCard), "judged on the league colour: unbacked (the bug)")
        XCTAssertEqual(PigLogoContrast.backing(sample: sample, card: shaded), .light, "judged on the drawn tint: backed")
        XCTAssertNil(SportCardTint.surface(.league, x: 0.1, y: 0.4, width: 432, height: 185), "untinted: the league estimate")
        let right = try XCTUnwrap(SportCardTint.surface(fill, x: 0.95, y: 0.1, width: 432, height: 185))
        XCTAssertNotEqual(right, tinted, "the second side's tint at the right")
    }

    /// #459 (1.21.0): every badge is judged against what it sits on in this appearance. The server sends ESPN's
    /// dark-background logo (the Jets' white crest), which vanished on Coming up's white rows in light appearance. Fails
    /// before 1.21.0: only the Sport home cards checked (no `Ground`, no `backing(sample:ground:dark:)`).
    func testWhiteCrestOnALightRowGetsADarkBacking() throws {
        let jets = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.pixels([([255, 255, 255], 18), ([18, 87, 64], 2)])))
        XCTAssertEqual(PigLogoContrast.groundColour(.surface, dark: false), white, "Coming up's rows: PigSurface")
        XCTAssertEqual(PigLogoContrast.backing(sample: jets, ground: .surface, dark: false), .dark)
        XCTAssertEqual(PigLogoContrast.backing(sample: jets, ground: .canvas, dark: false), .dark)
        XCTAssertEqual(PigLogoContrast.backing(sample: jets, ground: .raised, dark: false), .dark)
        let blackCrest = PigLogoContrast.sample(black)
        XCTAssertNil(PigLogoContrast.backing(sample: blackCrest, ground: .surface, dark: false), "a dark crest reads on white")
        XCTAssertNil(PigLogoContrast.backing(sample: jets, ground: .media, dark: false),
                     "the phone banner's panel is dark in either appearance")
        XCTAssertNil(PigLogoContrast.groundColour(.leagueCard, dark: false), "the league card is estimated by the badge")
    }

    /// #459: in dark appearance the answer is today's: a white crest reads bare, a black one gets the light backing.
    func testDarkAppearanceKeepsTodaysAnswer() throws {
        XCTAssertEqual(PigLogoContrast.groundColour(.raised, dark: true), darkCard, "PigRaised, as the cards judged it")
        let jets = try XCTUnwrap(PigLogoContrast.sample(rgba: Self.pixels([([255, 255, 255], 18), ([18, 87, 64], 2)])))
        let swansea = PigLogoContrast.sample(black)
        for ground in [PigLogoContrast.Ground.canvas, .surface, .raised, .media] {
            XCTAssertNil(PigLogoContrast.backing(sample: jets, ground: ground, dark: true), "\(ground): white reads")
            XCTAssertEqual(PigLogoContrast.backing(sample: swansea, ground: ground, dark: true), .light, "\(ground)")
        }
        XCTAssertEqual(PigLogoContrast.backing(sample: swansea, ground: .raised, dark: true),
                       PigLogoContrast.backing(sample: swansea, card: darkCard))
    }

    /// PigTV#673: badges take the light-page logo on light cards only. Fails before it: every badge took the dark-page logo.
    /// The media panel, dark appearance and a card in its teams' colours stay dark in either appearance.
    @MainActor
    func testOnlyALightCardTakesTheLightPageLogo() throws {
        func light(_ ground: PigLogoContrast.Ground, dark: Bool, surface: PigLogoContrast.RGB? = nil) throws -> Bool {
            PigLogoContrast.isLight(try XCTUnwrap(SportBadge.card(surface: surface, ground: ground, league: "NFL", dark: dark)))
        }
        for ground in [PigLogoContrast.Ground.canvas, .surface, .raised, .leagueCard] {
            XCTAssertTrue(try light(ground, dark: false), "\(ground) in light appearance")
            XCTAssertFalse(try light(ground, dark: true), "\(ground) in dark appearance")
        }
        XCTAssertFalse(try light(.media, dark: false))
        let tint = PigLogoContrast.rgb(SportCardTint.tint(try XCTUnwrap(SportCardTint.RGB(hex: "FB4F14")))) // the Broncos' orange
        XCTAssertFalse(try light(.leagueCard, dark: false, surface: tint))
    }

    /// A 4 x 4 badge: the inner 2 x 2 opaque in the colour, the ring round it clear (and coloured, to prove it is left out).
    private static func sample(red: UInt8, green: UInt8, blue: UInt8) -> [UInt8] {
        var bytes: [UInt8] = []
        for y in 0..<4 {
            for x in 0..<4 {
                let inside = (1...2).contains(x) && (1...2).contains(y)
                bytes += inside ? [red, green, blue, 255] : [128, 64, 200, 0]
            }
        }
        return bytes
    }

    /// Opaque pixels of each colour, `count` of them, with a clear pixel after each group.
    private static func pixels(_ groups: [([UInt8], Int)]) -> [UInt8] {
        var bytes: [UInt8] = []
        for (colour, count) in groups {
            for _ in 0..<count { bytes += colour + [255] }
            bytes += [255, 255, 255, 0]
        }
        return bytes
    }

    /// The old rule's input: the average colour of the opaque pixels.
    private static func average(_ bytes: [UInt8]) -> PigLogoContrast.RGB {
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index + 3] >= 128 {
                red += Double(bytes[index]); green += Double(bytes[index + 1]); blue += Double(bytes[index + 2])
                count += 1
            }
            index += 4
        }
        return PigLogoContrast.RGB(red: red / count / 255, green: green / count / 255, blue: blue / count / 255)
    }
}
