import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerCore
@testable import PlayerUI

/// The look review's player fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Player").
final class PlayerLookTests: XCTestCase {
    private typealias RGB = PigLogoContrast.RGB
    private let white = RGB(red: 1, green: 1, blue: 1), black = RGB(red: 0, green: 0, blue: 0)

    /// White words read over the brightest picture there is, on every plate. Before, the plate had no dark of its own
    /// (white titles measured 3.48:1 over a bright test picture) and a pill had 20 % to 35 %.
    func testWhiteWordsReadOnEveryPlateOverAWhitePicture() {
        for (name, dark) in [("panel", PlayerPlate.panel), ("pill", PlayerPlate.pill), ("a peek", PlayerPlate.panel(dimming: 0))] {
            let plate = PigLogoContrast.blend(black, over: white, amount: dark)
            XCTAssertGreaterThanOrEqual(PigLogoContrast.ratio(white, plate), 4.5, name)
        }
    }

    func testAPeekIsDarkerThanTheOpenRowAndNeverPastBlack() {
        XCTAssertEqual(PlayerPlate.panel(dimming: 0), PlayerPlate.panel, accuracy: 1e-9)
        XCTAssertGreaterThan(PlayerPlate.panel(dimming: 0.35), PlayerPlate.panel)
        XCTAssertEqual(PlayerPlate.panel(dimming: 2), 1, accuracy: 1e-9)
    }

    /// GB on the tuning screen and in the player for the same game (before: "GP" from the name's initials while tuning).
    func testTheTuningBadgeUsesTheTeamsCode() {
        XCTAssertEqual(TuningSport.Side(name: "Green Bay Packers", logo: nil, code: "GB").code, "GB")
        XCTAssertEqual(TuningSport.Side(name: "Chelsea", logo: nil).code, "CHE", "no abbreviation: the name's first letters")
        XCTAssertEqual(TuningSport.Side(name: "", logo: nil).code, "?")
    }

    /// S9: a favourite is a star everywhere, the players included.
    func testNoPlayerDrawsAHeart() throws {
        for file in ["CustomPlayer.swift", "PlayerButtons.swift", "PlayerExtras.swift", "PadPlayerModel.swift", "PadPlayerChrome.swift"] {
            let text = try SourceFiles.text(file)
            XCTAssertFalse(text.contains("\"heart"), file)
        }
    }

    #if os(tvOS)
    /// A wait with nothing to press takes the focus itself, so Menu reaches the player (the loading page lost its button).
    @MainActor
    func testAWaitWithNoButtonHoldsTheFocus() async throws {
        let screen = try HostedScreen(ProgressView("Loading").modifier(HoldsFocus()))
        defer { screen.close() }
        for _ in 0..<60 where UIFocusSystem.focusSystem(for: screen.window)?.focusedItem == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNotNil(UIFocusSystem.focusSystem(for: screen.window)?.focusedItem)
        let recording = try SourceFiles.text("RecordingPlayback.swift")
        XCTAssertTrue(recording.contains(".modifier(HoldsFocus())"))
    }
    #endif

    /// No picture: every one of these screens is the one card, and a failed poll puts nothing over the picture.
    func testTheScreensWithoutAPictureUseTheCard() throws {
        let live = try SourceFiles.text("ContentView.swift"), recording = try SourceFiles.text("RecordingPlayback.swift")
        let playback = try SourceFiles.text("PlaybackModel.swift")
        XCTAssertEqual(live.components(separatedBy: "PlayerStateCard(").count - 1, 3, "error, another device, a recording")
        XCTAssertEqual(recording.components(separatedBy: "PlayerStateCard(").count - 1, 2, "error, resume")
        XCTAssertFalse(playback.contains("notifications are temporarily unavailable"))
    }
}
