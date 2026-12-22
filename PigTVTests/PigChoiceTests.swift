import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// #405 (finding item 23, Mark's design 19 Dec 2026): the two-way choice (`PigTwoWayChoice`), first on Upcoming's
/// Following / All events. Fails before 1.19.0: there was no `PigChoiceMetrics`/`PigChoiceLook`/`PigFocusLift.choice`,
/// and Upcoming drew its own faint capsule (`pigRaised` track, the chosen half in `pigFillSecondary`).
final class PigChoiceTests: XCTestCase {
    /// #451 (1.20.1, Board G3): iPad 40 high, 17 pt words, 16 pt sides; Apple TV 24 pt, 23 pt sides, a 56 pt half (the
    /// focus minimum, Brand §15) in a 64 pt track. Fails before 1.20.1: iPad 19 pt words with 10 pt above and below.
    @MainActor
    func testTheChoiceIsSizedPerPlatform() {
        #if os(tvOS)
        XCTAssertEqual(PigChoiceMetrics.text, 24)
        XCTAssertEqual(PigChoiceMetrics.height, 64)
        XCTAssertEqual(PigChoiceMetrics.halfHorizontal, 23)
        XCTAssertEqual(PigChoiceMetrics.halfHeight, PigFocus.minTarget, "a half keeps the television's 56 pt focus minimum")
        #else
        XCTAssertEqual(PigChoiceMetrics.text, 17)
        XCTAssertEqual(PigChoiceMetrics.height, 40)
        XCTAssertEqual(PigChoiceMetrics.halfHorizontal, 16)
        #endif
        XCTAssertEqual(PigChoiceMetrics.halfHeight, PigChoiceMetrics.height - 8, "the chosen half is 8 less high than the track")
        XCTAssertEqual(PigChoiceMetrics.trackInset, 4, "4 pt between the track's edge and the halves")
        XCTAssertEqual(PigChoiceMetrics.gap, 6, "6 pt between the halves")
        XCTAssertEqual(PigChoiceMetrics.edgeWidth, 1)
        XCTAssertEqual(PigChoiceLook.opacity(enabled: false), 0.38)
        XCTAssertEqual(PigChoiceLook.opacity(enabled: true), 1)
    }

    /// #451 (1.20.1, Board G3): Coming up's Following / All events and its All sports / leagues / teams pills are one
    /// height, one type size and one side padding, and 8 pt (iPad) / 14 pt (TV) apart. Measured as laid out (a hosting
    /// controller). Fails before 1.20.1: the choice was about 51 pt high on the iPad beside 32 pt pills (19 pt vs 14 pt).
    @MainActor
    func testTheChoiceAndTheFilterPillsShareOneHeightAndTypeSize() throws {
        XCTAssertEqual(SportUpcomingMetrics.pillHeight, PigChoiceMetrics.height)
        XCTAssertEqual(SportUpcomingMetrics.pill, PigChoiceMetrics.text)
        XCTAssertEqual(SportUpcomingMetrics.pillInset, PigChoiceMetrics.halfHorizontal)
        #if os(tvOS)
        XCTAssertEqual(SportUpcomingMetrics.controlGap, 14)
        #else
        XCTAssertEqual(SportUpcomingMetrics.controlGap, 8)
        #endif
        func height(_ view: some View) -> CGFloat {
            UIHostingController(rootView: AnyView(view.fixedSize())).sizeThatFits(in: CGSize(width: 2_000, height: 1_000)).height
        }
        let choice = PigTwoWayChoice(options: SportScheduleRules.Scope.allCases.map {
            PigChoiceOption(value: $0, title: $0.title, identifier: "scope.\($0.rawValue)")
        }, selection: .constant(SportScheduleRules.Scope.following))
        XCTAssertEqual(height(choice), PigChoiceMetrics.height, accuracy: 0.5, "the track's outer edge")
        // On both platforms since the TV pill has its own style (#451 S5, `SportListFilterPillStyle`).
        let pill = SportListFilterPill(kind: .sport, choices: ["Football"], value: nil, identifier: "pill") { _ in }
        XCTAssertEqual(height(pill), PigChoiceMetrics.height, accuracy: 0.5, "a pill is the choice's height")
        let pills = PigSwitchTests.code(try SourceFiles.text("SportListFilter.swift"))
        XCTAssertTrue(pills.contains(".frame(height: SportUpcomingMetrics.pillHeight)"), "the pill's height, not a minimum")
        let source = PigSwitchTests.code(try SourceFiles.text("PigChoice.swift"))
        XCTAssertEqual(source.components(separatedBy: ".frame(height: PigChoiceMetrics.halfHeight)").count - 1, 2,
                       "both platforms' halves take the half height")
    }

    /// #451 (1.20.1): on the iPad G3 draws the halves 32 pt and the pills 40 pt, under the 44 pt touch minimum; each answers
    /// a touch over at least 44 pt, grown above and below only (nothing drawn, the layout unchanged: the height test above
    /// still measures 40). Fails before this: no `PigVerticalHitArea`, the halves' hit shape was their 32 pt capsule.
    func testTheIPadHalvesAndPillsAreAtLeastFortyFourToTouch() throws {
        for drawn in [PigChoiceMetrics.halfHeight, SportUpcomingMetrics.pillHeight] {
            let hit = PigVerticalHitArea(minHeight: PigTouch.minTarget).path(in: CGRect(x: 0, y: 0, width: 120, height: drawn))
                .boundingRect
            XCTAssertGreaterThanOrEqual(hit.height, 44, "drawn \(drawn)")
            XCTAssertEqual(hit.width, 120, "never wider: the halves are 6 pt apart")
            XCTAssertEqual(hit.midY, drawn / 2, accuracy: 0.01, "grown evenly above and below")
        }
        let tall = PigVerticalHitArea(minHeight: 44).path(in: CGRect(x: 0, y: 0, width: 80, height: 56)).boundingRect
        XCTAssertEqual(tall.height, 56, "a control already 44 or more keeps its own shape")
        #if !os(tvOS)
        XCTAssertEqual(PigChoiceMetrics.halfHeight, 32, "drawn as G3")
        XCTAssertEqual(SportUpcomingMetrics.pillHeight, 40, "drawn as G3")
        #endif
        // tf/757 (Xcode Cloud run 431): a `try SourceFiles.text` inside an assertion turned the cloud's XCTSkip (no source
        // tree on its test machine) into a failure. The scan comes last and reads the sources only where they are.
        let hitShape = ".contentShape(PigVerticalHitArea(minHeight: PigTouch.minTarget))"
        if let choice = SourceFiles.textIfAvailable("PigChoice.swift") {
            XCTAssertTrue(PigSwitchTests.code(choice).contains(hitShape), "the iPad halves")
        }
        if let filter = SourceFiles.textIfAvailable("SportListFilter.swift") {
            XCTAssertTrue(PigSwitchTests.code(filter).contains(hitShape), "the iPad pills")
        }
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
