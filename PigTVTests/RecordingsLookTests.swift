import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsUI

/// The look review's Recordings fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Recordings").
final class RecordingsLookTests: XCTestCase {
    #if os(tvOS)
    /// The page is inside the Apple TV's 80 pt safe area already: a margin of its own put its content at 160.
    func testTheTelevisionPageAddsNoMarginToTheSafeArea() {
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).margin, 0)
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).content, 1_760)
    }
    #endif

    /// Nothing watched yet drew a rose dot at the bar's start.
    @MainActor
    func testAnUnwatchedBarDrawsNoFill() throws {
        func rose(_ fraction: Double) throws -> Bool {
            let renderer = ImageRenderer(content: PigProgressBar(fraction: fraction, height: 8).frame(width: 200, height: 8)
                .environment(\.colorScheme, .dark))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -4, y: -4, width: image.width, height: image.height))
            return Int(pixel[0]) - Int(pixel[1]) > 60
        }
        XCTAssertFalse(try rose(0))
        XCTAssertTrue(try rose(0.1))
    }

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        XCTAssertTrue(try SourceFiles.text("ScheduledSection.swift").contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(try SourceFiles.text("RecordPage.swift").contains(#"live?.status == "recording" ? Color.pigDanger : Color.pigText"#))
        XCTAssertFalse(try SourceFiles.text("RecordingDownloadsView.swift").contains("ContentUnavailableView"))
    }
}
