import SwiftUI
import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore

/// D-85 rollout batch D (APP-STANDARDS-ROLLOUT.md §2, §3, §5, §7, §9): Recordings, Scheduled, the Record page, Settings,
/// the stale notices and sign-in. Before build 465 a recording being made was a red "REC · NOW", clashes and notices were
/// outlined, the Ready to watch rail cut its last card at full strength, Appearance tinted the chosen row and the TV drew
/// Cancel and Back buttons.
@MainActor
final class RecordingsStandardsTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        try SourceFiles.text(name)
    }

    func testARecordingBeingMadeIsTheRoseMarkAndSentenceCase() throws {
        XCTAssertEqual(RecordingsHome.recordingWord, "Recording")
        let text = try source("RecordingsView.swift")
        XCTAssertFalse(text.contains("REC · NOW"))
        XCTAssertFalse(text.contains("COMING UP"), "N2: sentence case")
        XCTAssertTrue(text.contains("PigRecordingMark(state: .recording)"))
    }

    // Codex review of 465 (finding 9): the clash tint is above the opaque surface (the nearer background).
    func testTheClashTintIsAboveTheSurface() throws {
        let text = try source("ScheduledSection.swift")
        // A background listed after another is drawn behind it: a tint after the surface is hidden.
        let under = #"\.background\(Color\.pigSurface[^\n]*\n(\s*//[^\n]*\n)*\s*\.background\((clash|warning) \?"#
        XCTAssertNil(text.range(of: under, options: .regularExpression), "a clash tint drawn under the surface")
        XCTAssertNotNil(text.range(of: "clash ? Color.pigWarning.opacity(RecordingsMetrics.clashTint)"))
    }

    func testClashesAndNoticesAreATintNotAnOutline() throws {
        XCTAssertEqual(PigStateMetrics.noticeTint, 0.14)
        for name in ["RecordingsView.swift", "ScheduledSection.swift", "PageStateViews.swift", "SignInView.swift", "SettingsView.swift"] {
            // 504: read outside the assertion, so a skip (no sources on Xcode Cloud) skips instead of failing inside it.
            let text = try source(name)
            XCTAssertFalse(text.contains("strokeBorder(Color.pigWarning"), "\(name): S7, no warning outline")
            XCTAssertFalse(text.contains("strokeBorder(Color.pigDanger"), "\(name): S7, no danger outline")
        }
    }

    func testAppearanceMarksTheChoiceWithATickNotATint() throws {
        let text = try source("SettingsView.swift")
        XCTAssertFalse(text.contains("appearance == value ? Color.pigSelection"), "Q3 A: no tinted row")
        XCTAssertTrue(text.contains("Image(systemName: \"checkmark\")"))
    }

    func testTheTelevisionDrawsNoCancelOrBackButton() throws {
        // N5: the Record page's Cancel and sign-in's Back are touch-only (Menu goes back on the TV).
        let record = try source("RecordPage.swift"), signIn = try source("SignInView.swift")
        XCTAssertTrue(record.contains("// N5 (D-85): no Cancel button on the television"))
        XCTAssertTrue(signIn.contains("// N5 (D-85): no Back button on the television"))
    }
}
