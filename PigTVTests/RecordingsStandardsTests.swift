import SwiftUI
import XCTest
@testable import PigTV

/// D-85 rollout batch D (APP-STANDARDS-ROLLOUT.md §2, §3, §5, §7, §9): Recordings, Scheduled, the Record page, Settings,
/// the stale notices and sign-in. Before build 465 a recording being made was a red "REC · NOW", clashes and notices were
/// outlined, the Ready to watch rail cut its last card at full strength, Appearance tinted the chosen row and the TV drew
/// Cancel and Back buttons.
@MainActor
final class RecordingsStandardsTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("PigTV")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.sources.appendingPathComponent(name), encoding: .utf8)
    }

    func testARecordingBeingMadeIsTheRoseMarkAndSentenceCase() throws {
        XCTAssertEqual(RecordingsHome.recordingWord, "Recording")
        let text = try source("RecordingsView.swift")
        XCTAssertFalse(text.contains("REC · NOW"))
        XCTAssertFalse(text.contains("COMING UP"), "N2: sentence case")
        XCTAssertTrue(text.contains("PigRecordingMark(state: .recording)"))
    }

    func testTheRailHintIsNarrowAndDimmed() {
        XCTAssertEqual(RecordingsMetrics.hintOpacity, 0.45)
        // Codex review of 465 (finding 8): only the card the rail end cuts; whole on screen, or focused, it is full.
        XCTAssertEqual(RecordingsHome.hintOpacity(minX: 900, maxX: 1300, railWidth: 1000, focused: false), 0.45)
        XCTAssertEqual(RecordingsHome.hintOpacity(minX: 500, maxX: 900, railWidth: 1000, focused: false), 1)
        XCTAssertEqual(RecordingsHome.hintOpacity(minX: 900, maxX: 1300, railWidth: 1000, focused: true), 1)
        XCTAssertEqual(RecordingsHome.hintOpacity(minX: 1100, maxX: 1500, railWidth: 1000, focused: false), 1, "off screen")
    }

    // Codex review of 465 (finding 9): the clash tint is above the opaque surface (the nearer background).
    func testTheClashTintIsAboveTheSurface() throws {
        let text = try source("ScheduledPage.swift")
        // A background listed after another is drawn behind it: a tint after the surface is hidden.
        let under = #"\.background\(Color\.pigSurface[^\n]*\n(\s*//[^\n]*\n)*\s*\.background\((clash|warning) \?"#
        XCTAssertNil(text.range(of: under, options: .regularExpression), "a clash tint drawn under the surface")
        XCTAssertNotNil(text.range(of: "clash ? Color.pigWarning.opacity(ScheduledMetrics.clashTint)"))
    }

    func testClashesAndNoticesAreATintNotAnOutline() throws {
        XCTAssertEqual(PigStateMetrics.noticeTint, 0.14)
        for name in ["RecordingsView.swift", "ScheduledPage.swift", "PageStateViews.swift", "SignInView.swift", "SettingsView.swift"] {
            XCTAssertFalse(try source(name).contains("strokeBorder(Color.pigWarning"), "\(name): S7, no warning outline")
            XCTAssertFalse(try source(name).contains("strokeBorder(Color.pigDanger"), "\(name): S7, no danger outline")
        }
    }

    func testAppearanceMarksTheChoiceWithATickNotATint() throws {
        let text = try source("SettingsView.swift")
        XCTAssertFalse(text.contains("appearance == value ? Color.pigSelection"), "Q3 A: no tinted row")
        XCTAssertTrue(text.contains("Image(systemName: \"checkmark\")"))
    }

    func testTheTelevisionDrawsNoCancelOrBackButton() throws {
        // N5: the Record page's Cancel and sign-in's Back are touch-only (Menu goes back on the TV).
        XCTAssertTrue(try source("RecordPage.swift").contains("// N5 (D-85): no Cancel button on the television"))
        XCTAssertTrue(try source("SignInView.swift").contains("// N5 (D-85): no Back button on the television"))
    }
}
