import SwiftUI
import UIKit
import XCTest
@testable import GuideCore
@testable import PigBase
@testable import SportUI

/// 1.12.1 (FIXES.md item C, Mark 16 Dec): on the iPad the splash's pig flew to the window's very top corner, not onto the
/// corner pig. The corner pig was moved into place with `.offset`, which only moves the drawing: the landing spot
/// (`splashLandingSpot`, `onGeometryChange` in the global space) measured the unmoved frame at (0, 0). It is now placed by
/// layout (padding), so the frame the splash lands on is the pig's own.
@MainActor
final class PadCornerPigLandingTests: XCTestCase {
    /// The cause, shown on a hosted view: a frame measured outside `.offset` stays where layout put it; one placed by
    /// padding is measured where it is drawn.
    func testAnOffsetIsNotWhereTheLandingSpotMeasures() throws {
        final class Box { var frame: CGRect? }
        /// Hosts `build` in a 400 pt window; `build` gets the reporter to put on the measured view.
        func measured<V: View>(_ build: (_ spot: Box) -> V) -> CGRect? {
            let box = Box()
            let host = UIHostingController(rootView: build(box)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea())
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            window.isHidden = true
            return box.frame
        }
        // The old corner pig: the spot measured outside `.offset`.
        let old = try XCTUnwrap(measured { box in
            Color.clear.frame(width: 44, height: 44).offset(x: 20, y: 31)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
        })
        // The new: the spot on the pig, placed by padding.
        let new = try XCTUnwrap(measured { box in
            Color.clear.frame(width: 44, height: 44)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
                .padding(.leading, 20).padding(.top, 31)
        })
        XCTAssertEqual(new.minX, 20, accuracy: 0.5, "the pig is measured where it is drawn")
        XCTAssertEqual(new.minY, 31, accuracy: 0.5)
        XCTAssertNotEqual(old.minX, new.minX, "an offset was measured at its layout place, not where the pig is drawn")
    }

    /// The corner pig reports the frame it is drawn at: measured inside the padding that places it, never across an
    /// offset.
    func testTheCornerPigIsPlacedByLayout() throws {
        let page = try SourceFiles.text("SportFrontPadPage.swift")
        let start = try XCTUnwrap(page.range(of: "struct SportPadPig: View {")).upperBound
        let end = try XCTUnwrap(page.range(of: "private struct PadTabBarProbe")).lowerBound
        let pig = String(page[start..<end])
        XCTAssertFalse(pig.contains(".offset("), "an offset moves only the drawing, not the landing spot")
        let spot = try XCTUnwrap(pig.range(of: ".splashLandingSpot(SplashTimeline.padCornerKey)")).lowerBound
        let padding = try XCTUnwrap(pig.range(of: ".padding(.leading, frame.minX)")).lowerBound
        XCTAssertLessThan(spot, padding, "the spot is the pig's own frame, inside the padding that places it")
    }
}
