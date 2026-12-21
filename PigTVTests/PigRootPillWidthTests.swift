import XCTest

/// 1.12.0 (fix 2): the Recordings All / Sport / Shows pills (and every other `PigRootPillStyle` row) keep one width.
/// The style is bold when chosen and medium at rest, so the chosen label was wider and pushed its neighbours sideways.
/// SwiftUI widths cannot be measured off the Mac, so this reads the style: the label is drawn once in bold and hidden
/// (it reserves the bold width), and the visible one keeps the real weight on top.
final class PigRootPillWidthTests: XCTestCase {
    func testThePillReservesTheBoldWidth() throws {
        let text = try SourceFiles.text("PigRootHeader.swift")
        let start = try XCTUnwrap(text.range(of: "struct PigRootPillStyle"))
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex))
        let style = String(text[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(style.contains("ZStack"), "the pill must stack a hidden bold label under the real one")
        XCTAssertTrue(style.contains("weight: .bold") && style.contains(".opacity(0)"),
                      "a hidden (opacity 0) bold copy of the label reserves the bold width")
        XCTAssertTrue(style.contains("weight: selected ? .bold : .medium"), "the visible label keeps the real weight")
        XCTAssertTrue(style.contains(".accessibilityHidden(true)"), "the reserving copy is not read twice by VoiceOver")
    }
}
