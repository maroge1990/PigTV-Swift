import XCTest
@testable import PigTV

/// #405 (finding item 23, Mark's design 19 Dec 2026): the two-way choice (`PigTwoWayChoice`), first on Upcoming's
/// Following / All events. Fails before 1.19.0: there was no `PigChoiceMetrics`/`PigChoiceLook`/`PigFocusLift.choice`,
/// and Upcoming drew its own faint capsule (`pigRaised` track, the chosen half in `pigFillSecondary`).
final class PigChoiceTests: XCTestCase {
    func testTheChoiceIsSizedPerPlatform() {
        #if os(tvOS)
        XCTAssertEqual(PigChoiceMetrics.text, 24)
        XCTAssertEqual(PigChoiceMetrics.halfVertical, 12)
        XCTAssertEqual(PigChoiceMetrics.halfHorizontal, 24)
        #else
        XCTAssertEqual(PigChoiceMetrics.text, 19)
        XCTAssertEqual(PigChoiceMetrics.halfVertical, 10)
        XCTAssertEqual(PigChoiceMetrics.halfHorizontal, 19)
        #endif
        XCTAssertEqual(PigChoiceMetrics.trackInset, 4, "4 pt between the track's edge and the halves")
        XCTAssertEqual(PigChoiceMetrics.gap, 6, "6 pt between the halves")
        XCTAssertEqual(PigChoiceMetrics.edgeWidth, 1)
        XCTAssertEqual(PigChoiceLook.opacity(enabled: false), 0.38)
        XCTAssertEqual(PigChoiceLook.opacity(enabled: true), 1)
    }

    func testEachHalfsLookByState() {
        // Chosen: solid, dark semibold words, focused or not (it stays white while focus is on the other half).
        for focused in [false, true] {
            XCTAssertEqual(PigChoiceLook.fill(chosen: true, focused: focused), .chosen)
            XCTAssertEqual(PigChoiceLook.ink(chosen: true, focused: focused), .chosen)
        }
        // Not chosen: no fill and light words; focused (TV), white 16 % and white words.
        XCTAssertEqual(PigChoiceLook.fill(chosen: false, focused: false), .none)
        XCTAssertEqual(PigChoiceLook.ink(chosen: false, focused: false), .rest)
        XCTAssertEqual(PigChoiceLook.fill(chosen: false, focused: true), .focus)
        XCTAssertEqual(PigChoiceLook.ink(chosen: false, focused: true), .focus)
        XCTAssertTrue(PigChoiceLook.semibold(chosen: true))
        XCTAssertFalse(PigChoiceLook.semibold(chosen: false))
        XCTAssertEqual(PigChoiceLook.Fill.chosen.rawValue, "pigChoiceChosen")
        XCTAssertEqual(PigChoiceLook.Fill.focus.rawValue, "pigChoiceLine", "the focused half's fill is the edge's white 16 %")
        XCTAssertEqual(PigChoiceLook.Ink.chosen.rawValue, "pigChoiceChosenText")
        XCTAssertEqual(PigChoiceLook.Ink.rest.rawValue, "pigChoiceText")
        XCTAssertEqual(PigChoiceLook.Ink.focus.rawValue, "pigChoiceFocusText")
    }

    func testAFocusedHalfLiftsByThreePercent() {
        XCTAssertEqual(PigFocusLift.choice.scale, 1.03)
        XCTAssertEqual(PigFocusLift.choice.scale(forWidth: 200), 1.03, accuracy: 0.0001)
    }

    /// The roles are catalogue colours with the design's dark values, and a light appearance.
    func testTheRolesAreInTheCatalogue() throws {
        try assertDark("PigChoiceTrack", [1, 1, 1, 0.08])
        try assertDark("PigChoiceLine", [1, 1, 1, 0.16])
        try assertDark("PigChoiceChosen", hex: 0xF5F1F4)
        try assertDark("PigChoiceChosenText", hex: 0x1B1320)
        try assertDark("PigChoiceText", hex: 0xD7CFDC)
        try assertDark("PigChoiceFocusText", [1, 1, 1, 1])
        for name in ["PigChoiceTrack", "PigChoiceLine", "PigChoiceChosen", "PigChoiceChosenText", "PigChoiceText", "PigChoiceFocusText"] {
            let set = try colorset(name)
            XCTAssertNotNil(set["light"], "\(name): a light appearance too")
        }
    }

    /// The view: the track with its edge, the halves' style through the shared focus treatment, never rose.
    func testTheChoiceIsDrawnFromItsRoles() throws {
        let source = PigSwitchTests.code(try SourceFiles.text("PigChoice.swift"))
        for part in ["Capsule().fill(Color.pigChoiceTrack)",
                     "strokeBorder(Color.pigChoiceLine, lineWidth: PigChoiceMetrics.edgeWidth)",
                     "HStack(spacing: PigChoiceMetrics.gap)", ".padding(PigChoiceMetrics.trackInset)",
                     ".pigFocus(focused, in: Capsule(), lift: .choice)", ".pigTarget()",
                     ".accessibilityAddTraits(chosen ? .isSelected : [])"] {
            XCTAssertTrue(source.contains(part), "PigChoice: \(part)")
        }
        XCTAssertFalse(source.contains("pigAccent"), "the choice is never rose")
    }

    /// Upcoming's Following / All events is the two-way choice, with its identifiers; no capsule of its own.
    func testUpcomingUsesTheTwoWayChoice() throws {
        let source = PigSwitchTests.code(try SourceFiles.text("SportScheduleViews.swift"))
        let start = try XCTUnwrap(source.range(of: "private var scopeCapsule: some View {")).upperBound
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start..<source.endIndex)).lowerBound
        let capsule = String(source[start..<end])
        XCTAssertTrue(capsule.contains("PigTwoWayChoice("), "the shared two-way choice")
        XCTAssertTrue(capsule.contains("identifier: \"sport.upcoming.scope.\\($0.rawValue)\""), "the identifiers stay")
        XCTAssertTrue(capsule.contains("selection: $scope"))
        for old in ["pigFillSecondary", "pigRaised", "SportHomeHeadingStyle"] {
            XCTAssertFalse(capsule.contains(old), "the old capsule's \(old)")
        }
    }

    // MARK: Helpers

    private func colorset(_ name: String) throws -> [String: [Double]] {
        let url = try SourceFiles.url("Assets.xcassets/\(name).colorset/Contents.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], name)
        var out: [String: [Double]] = [:]
        for entry in try XCTUnwrap(json["colors"] as? [[String: Any]]) {
            let parts = try XCTUnwrap((entry["color"] as? [String: Any])?["components"] as? [String: String])
            let dark = (entry["appearances"] as? [[String: String]])?.contains { $0["value"] == "dark" } ?? false
            out[dark ? "dark" : "light"] = try ["red", "green", "blue", "alpha"].map { try XCTUnwrap(Double(parts[$0] ?? "")) }
        }
        return out
    }

    private func assertDark(_ name: String, hex: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        try assertDark(name, [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, 1],
                       file: file, line: line)
    }

    private func assertDark(_ name: String, _ want: [Double], file: StaticString = #filePath, line: UInt = #line) throws {
        // tf/706: the read stays out of the assertion, so its Xcode Cloud skip is a skip, not an XCTUnwrap failure.
        let set = try colorset(name)
        let dark = try XCTUnwrap(set["dark"], "\(name) has no dark appearance", file: file, line: line)
        for (got, expected) in zip(dark, want) {
            XCTAssertEqual(got, expected, accuracy: 0.0005, "\(name) (dark)", file: file, line: line)
        }
    }
}
