import SwiftUI
import XCTest
@testable import PigTV

/// D-85 S5, rule 33 and N10 (APP-STANDARDS-ROLLOUT.md §5): on the television every button rests on the translucent
/// `pigFillSecondary` and only the focused one is rose; on touch the one primary stays rose at rest and secondaries are a
/// translucent fill with no outline. Before build 461 the tvOS primary rested on 16% `pigText`, the secondary on the opaque
/// `pigRaised`, the sign-in tile was rose at rest and `PigButtonType` did not exist.
@MainActor
final class PigButtonRestTests: XCTestCase {
    func testTVPrimaryIsWhiteAtRestAndRoseFocused() {
        #if os(tvOS)
        XCTAssertEqual(PigPrimaryButtonStyle.fill(focused: false), Color.pigFillSecondary)
        XCTAssertEqual(PigPrimaryButtonStyle.fill(focused: true), Color.pigAccent)
        XCTAssertEqual(PigPrimaryButtonStyle.label(focused: false), Color.pigText)
        XCTAssertEqual(PigPrimaryButtonStyle.label(focused: true), Color.pigOnAccent)
        #else
        XCTAssertEqual(PigPrimaryButtonStyle.fill(focused: false), Color.pigAccent, "touch keeps the rose primary at rest")
        #endif
    }

    func testTVSecondaryRestsOnTranslucentWhite() {
        XCTAssertEqual(PigSecondaryButtonStyle.restFill, Color.pigFillSecondary)
    }

    func testTouchSecondaryHasNoOutline() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("PigTV/TVActionStyle.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "struct PigSecondaryButtonStyle"))
        let end = try XCTUnwrap(text.range(of: "struct PigSurfaceButtonStyle", range: start.upperBound..<text.endIndex))
        let body = String(text[start.upperBound..<end.lowerBound])
        XCTAssertFalse(body.contains("strokeBorder("), "a secondary button is a fill, never outlined (rule 33)")
        XCTAssertFalse(body.contains("pigRaised"), "it rests on pigFillSecondary")
    }

    func testTheRecommendedSignInTileIsRoseOnlyWhenFocusedOnTheTelevision() {
        #if os(tvOS)
        XCTAssertFalse(SignInTileStyle.rose(primary: true, focused: false))
        XCTAssertTrue(SignInTileStyle.rose(primary: true, focused: true))
        XCTAssertFalse(SignInTileStyle.rose(primary: false, focused: true))
        XCTAssertEqual(SignInTileStyle.restFill, Color.pigFillSecondary)
        #else
        XCTAssertTrue(SignInTileStyle.rose(primary: true, focused: false), "touch: the one rose primary at rest")
        #endif
    }

    func testTelevisionButtonWordsAreTwentySixSemibold() {
        #if os(tvOS)
        XCTAssertEqual(PigButtonType.tvSize, 26)
        XCTAssertEqual(PigButtonType.tvWeight, .semibold)
        XCTAssertGreaterThanOrEqual(PigFocus.minTarget, 56)
        #endif
    }
}
