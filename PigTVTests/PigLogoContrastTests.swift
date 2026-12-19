import XCTest
import CoreGraphics
@testable import PigTV

/// #425 (1.19.0, pack §8): a team badge below 3:1 against its card gets a subtle neutral backing, that badge only. Fails
/// before 1.19.0: there was no logo contrast check (`PigContrast` handled only Increase Contrast), so Swansea's black
/// crest sat bare on a near-black card.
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
        let blackBadge = Self.sample(red: 0, green: 0, blue: 0)
        let whiteBadge = Self.sample(red: 255, green: 255, blue: 255)
        let blackColour = try XCTUnwrap(PigLogoContrast.averageOpaque(rgba: blackBadge))
        let whiteColour = try XCTUnwrap(PigLogoContrast.averageOpaque(rgba: whiteBadge))
        XCTAssertEqual(blackColour, black, "the clear pixels are left out of the average")
        XCTAssertEqual(whiteColour, white)
        XCTAssertLessThan(PigLogoContrast.ratio(blackColour, darkCard), 3)
        XCTAssertEqual(PigLogoContrast.backing(badge: blackColour, card: darkCard), .light)
        XCTAssertNil(PigLogoContrast.backing(badge: whiteColour, card: darkCard), "never a disc on a badge that reads")
        XCTAssertEqual(PigLogoContrast.backing(badge: whiteColour, card: lightCard), .dark)
        XCTAssertNil(PigLogoContrast.backing(badge: blackColour, card: lightCard))
        XCTAssertNil(PigLogoContrast.backing(badge: nil, card: darkCard), "no opaque pixel: nothing to judge")
        XCTAssertNil(PigLogoContrast.averageOpaque(rgba: [0, 0, 0, 0, 255, 255, 255, 10]))
    }

    /// The decoded image path: a white square drawn small and un-premultiplied averages to white (no backing).
    func testADecodedImageAveragesItsOpaquePixels() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = try XCTUnwrap(context.makeImage())
        let colour = try XCTUnwrap(PigLogoContrast.averageOpaque(image))
        XCTAssertEqual(colour.red, 1, accuracy: 0.01)
        XCTAssertNil(PigLogoContrast.backing(badge: colour, card: darkCard))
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
}
