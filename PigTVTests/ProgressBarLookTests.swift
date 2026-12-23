import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI

/// The look review's shared progress bar fix (22 Dec 2026, app-review/FIXES-BY-SCREEN.md).
final class ProgressBarLookTests: XCTestCase {
    /// Nothing watched yet drew a rose dot at the bar's start.
    @MainActor
    func testAnUnwatchedBarDrawsNoFill() throws {
        func rose(_ fraction: Double) throws -> Bool {
            let renderer = ImageRenderer(content: PigProgressBar(fraction: fraction, height: 8).frame(width: 200, height: 8)
                .environment(\.colorScheme, .dark))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -4, y: -4, width: image.width, height: image.height))
            let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return Int(pixel[0]) - Int(pixel[1]) > 60
        }
        XCTAssertFalse(try rose(0))
        XCTAssertTrue(try rose(0.1))
    }
}
