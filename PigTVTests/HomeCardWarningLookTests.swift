import SwiftUI
import XCTest
@testable import SportCore
@testable import SportUI

/// A home card that carries a warning (maroge1990/PigTV#416) has the amber tint.
final class HomeCardWarningLookTests: XCTestCase {
    @MainActor
    func testAWarningTintsTheCard() throws {
        func pixel(warning: Bool) throws -> [Int] {
            let renderer = ImageRenderer(content: SportHomeCardSurface(league: nil, followed: false, art: nil, fill: .league,
                                                                      warning: warning)
                .frame(width: 100, height: 100).environment(\.colorScheme, .dark))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -50, y: -50, width: image.width, height: image.height))
            let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return [Int(data[0]), Int(data[1]), Int(data[2])]
        }
        let plain = try pixel(warning: false), amber = try pixel(warning: true)
        XCTAssertGreaterThan(amber[0] - plain[0], 8, "\(plain) \(amber)")
        XCTAssertGreaterThan(amber[0] - plain[0], amber[2] - plain[2], "amber, not white")
    }
}
