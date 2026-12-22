import XCTest

/// N2: the small label above a title keeps its words' own case and spacing (it was drawn in capitals, spaced out).
final class EyebrowLookTests: XCTestCase {
    func testTheLabelIsNotInCapitals() throws {
        let text = try SourceFiles.text("DetailComponents.swift")
        let label = try XCTUnwrap(text.components(separatedBy: "struct Eyebrow: View {").dropFirst().first?
            .components(separatedBy: "\n}").first)
        XCTAssertFalse(label.contains("uppercased"))
        XCTAssertFalse(label.contains("tracking"))
    }
}
