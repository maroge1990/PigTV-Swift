import XCTest
@testable import PigBase
@testable import PigKit
@testable import PlayerUI
@testable import RecordingsCore
@testable import SportUI

/// #405 (finding item 23, Mark's design 19 Dec 2026): one app-drawn switch across the app (`PigSwitch`). Fails before
/// 1.19.0: there was no `PigSwitchMetrics`/`PigSwitch` (the TV drew `SettingsSwitchGlyph`, grey with no edge when off and a
/// 30 pt knob, and the iPad used the system Toggle), and the off colour roles were not in the catalogue.
final class PigSwitchTests: XCTestCase {
    // MARK: Sizes

    func testTheSwitchIsSizedPerPlatform() {
        XCTAssertEqual(PigSwitchMetrics.tv, .init(trackWidth: 64, trackHeight: 36, knob: 28, inset: 4))
        XCTAssertEqual(PigSwitchMetrics.pad, .init(trackWidth: 52, trackHeight: 30, knob: 24, inset: 3))
        #if os(tvOS)
        XCTAssertEqual(PigSwitchMetrics.current, PigSwitchMetrics.tv, "the Apple TV draws the 64 x 36 switch")
        #else
        XCTAssertEqual(PigSwitchMetrics.current, PigSwitchMetrics.pad, "touch draws the 52 x 30 switch")
        #endif
        for size in [PigSwitchMetrics.tv, PigSwitchMetrics.pad] {
            XCTAssertEqual(size.knob + 2 * size.inset, size.trackHeight, "the knob sits its inset from the top and bottom")
        }
    }

    func testTheKnobIsLeftWhenOffAndRightWhenOn() {
        XCTAssertEqual(PigSwitchMetrics.knobX(on: false, size: PigSwitchMetrics.tv), 4)
        XCTAssertEqual(PigSwitchMetrics.knobX(on: true, size: PigSwitchMetrics.tv), 32, "64 - 4 - 28")
        XCTAssertEqual(PigSwitchMetrics.knobX(on: false, size: PigSwitchMetrics.pad), 3)
        XCTAssertEqual(PigSwitchMetrics.knobX(on: true, size: PigSwitchMetrics.pad), 25, "52 - 3 - 24")
    }

    // MARK: Colours and states

    func testColoursPerState() {
        XCTAssertEqual(PigSwitchMetrics.trackRole(on: true), .accent, "on: the rose track")
        XCTAssertEqual(PigSwitchMetrics.trackRole(on: false), .offFill, "off: the off fill")
        XCTAssertNil(PigSwitchMetrics.edgeRole(on: true), "on: no edge")
        XCTAssertEqual(PigSwitchMetrics.edgeRole(on: false), .offEdge, "off: the off edge")
        XCTAssertEqual(PigSwitchMetrics.edgeWidth(on: false), 2)
        XCTAssertEqual(PigSwitchMetrics.edgeWidth(on: true), 0)
        XCTAssertEqual(PigSwitchMetrics.Role.accent.rawValue, "pigAccent")
        XCTAssertEqual(PigSwitchMetrics.Role.offFill.rawValue, "pigSwitchOffFill")
        XCTAssertEqual(PigSwitchMetrics.Role.offEdge.rawValue, "pigSwitchOffEdge")
        XCTAssertEqual(PigSwitchMetrics.Role.knob.rawValue, "pigOnStatus", "the knob is white in both states")
    }

    func testADisabledSwitchIsDrawnAtThirtyEightPercent() {
        XCTAssertEqual(PigSwitchMetrics.opacity(enabled: true), 1)
        XCTAssertEqual(PigSwitchMetrics.opacity(enabled: false), 0.38)
        // The knob keeps its side: its place depends on the state only.
        XCTAssertEqual(PigSwitchMetrics.knobX(on: true), PigSwitchMetrics.current.trackWidth - PigSwitchMetrics.current.inset
                       - PigSwitchMetrics.current.knob)
    }

    func testTheKnobsShadow() {
        XCTAssertEqual(PigSwitchMetrics.knobShadowX, 0)
        XCTAssertEqual(PigSwitchMetrics.knobShadowY, 1)
        XCTAssertEqual(PigSwitchMetrics.knobShadowRadius, 3)
        XCTAssertEqual(PigSwitchMetrics.knobShadowOpacity, 0.35)
    }

    func testTheSwitchReadsOnOrOff() {
        XCTAssertEqual(PigSwitchMetrics.value(on: true), "On")
        XCTAssertEqual(PigSwitchMetrics.value(on: false), "Off")
    }

    /// The off roles are catalogue colours (#3D3546 fill, #958C9E edge on dark), and the on track is the rose (#EF7AAE).
    func testTheOffRolesAreInTheCatalogue() throws {
        try assertDark("PigSwitchOffFill", hex: 0x3D3546)
        try assertDark("PigSwitchOffEdge", hex: 0x958C9E)
        try assertDark("AccentColor", hex: 0xEF7AAE)
        let fill = try colorset("PigSwitchOffFill"), edge = try colorset("PigSwitchOffEdge")
        XCTAssertNotNil(fill["light"], "a light appearance too")
        XCTAssertNotNil(edge["light"], "a light appearance too")
    }

    /// The view draws the roles above: the off fill with its edge inside, the rose, the white knob, the cross-fade and the
    /// slide (`pigAnimation`, none under Reduce Motion), the disabled dimming from the environment, and no focus of its own.
    func testTheSwitchDrawsItsRoles() throws {
        let source = Self.code(try SourceFiles.text("PigSwitch.swift"))
        let view = try XCTUnwrap(source.range(of: "struct PigSwitch: View {")).upperBound
        let body = String(source[view...].prefix(1800))
        for part in ["Color.pigSwitchOffFill", "strokeBorder(Color.pigSwitchOffEdge, lineWidth: PigSwitchMetrics.offEdgeWidth)",
                     "Capsule().fill(Color.pigAccent)", "Circle().fill(Color.pigOnStatus)", ".offset(x: PigSwitchMetrics.knobX(on: on",
                     ".pigAnimation(value: on, moves: true)", "@Environment(\\.isEnabled)",
                     ".opacity(PigSwitchMetrics.opacity(enabled: enabled))", ".accessibilityHidden(true)"] {
            XCTAssertTrue(body.contains(part), "PigSwitch: \(part)")
        }
        XCTAssertFalse(body.contains("isFocused"), "the switch never changes on focus")
        XCTAssertFalse(body.contains("focusable"), "the switch is never a focus stop")
    }

    // MARK: The screens (source rule)

    /// The screens #405 lists draw `PigSwitch` and keep no system Toggle and no older glyph. Each entry is a file and the
    /// part of it that is the screen (nil: the whole file).
    static let screens: [(file: String, start: String?, end: String?)] = [
        // Settings › Sport (TV, iPad): Hide scores, the team pop-up, Choose competitions, the tiles, Add favourite.
        ("SettingsSportHomeView.swift", nil, nil),
        // Settings › TV Guide › Categories on the TV.
        ("GuideCategories.swift", "struct GuideCategoriesSettingsPage", nil),
        // Settings › TV Guide › Categories on the iPad.
        ("GuidePadViews.swift", "struct GuideCategoriesTouchPage", nil),
        // Settings › Labs.
        ("SettingsView.swift", "private struct LabsToggleRow", nil),
        // Recordings › Recording rules.
        ("ScheduledPage.swift", "struct ScheduledRulesList", nil),
    ]

    /// Labs shows the switch, not "On"/"Off" words; the recording rules' switch is the rule's row (name and switch one
    /// control, Remove beside it), read as a switch with its value.
    func testLabsAndRecordingRulesShowTheSwitch() throws {
        let labs = try Self.part("SettingsView.swift", from: "private struct LabsToggleRow", to: nil)
        XCTAssertFalse(labs.contains("Text(isOn ? \"On\" : \"Off\")"), "Labs: no On/Off words")
        XCTAssertTrue(labs.contains("PigSwitch(on: isOn)"), "Labs on the TV")
        XCTAssertTrue(labs.contains("PigTouchSwitchRow(on: isOn"), "Labs on touch")
        XCTAssertEqual(labs.components(separatedBy: ".pigSwitchAccessibility(").count - 1, 2, "read as a switch on both")
        let rules = try Self.part("ScheduledPage.swift", from: "struct ScheduledRulesList", to: nil)
        XCTAssertTrue(rules.contains("PigSwitch(on: rule.isOn)"), "rules on the TV")
        XCTAssertTrue(rules.contains("PigTouchSwitchRow(on: rule.isOn"), "rules on touch")
        XCTAssertFalse(rules.contains(".labelsHidden()"), "no hidden system Toggle")
        XCTAssertTrue(rules.contains(".accessibilityIdentifier(\"rules.toggle.\\(rule.id)\")"), "the identifier stays")
        let pad = try Self.part("GuidePadViews.swift", from: "struct GuideCategoriesTouchPage", to: nil)
        XCTAssertTrue(pad.contains("PigTouchSwitchRow(on: !category.hidden"), "the iPad's categories")
        XCTAssertTrue(pad.contains(".accessibilityIdentifier(\"settings.categories.row.\\(category.id)\")"), "the identifier stays")
    }

    func testTheListedScreensUseTheAppSwitchAndNoSystemToggle() throws {
        for screen in Self.screens {
            let part = try Self.part(screen.file, from: screen.start, to: screen.end)
            XCTAssertTrue(part.contains("PigSwitch(on:") || part.contains("PigTouchSwitchRow(") || part.contains("SettingsSwitchRow("),
                          "\(screen.file): the app's switch")
            XCTAssertNil(part.range(of: #"\bToggle\s*\("#, options: .regularExpression), "\(screen.file): a system Toggle")
            XCTAssertFalse(part.contains(".toggleStyle("), "\(screen.file): a system toggle style")
        }
        for name in try SourceFiles.swiftFiles() {
            XCTAssertFalse(Self.code(try SourceFiles.text(name)).contains("SettingsSwitchGlyph"), "\(name): the old TV-only glyph")
        }
    }

    /// Settings › Sport's iPad rows are the app's switch row (the whole row tapped), read as a switch with its value.
    func testSettingsSportsSwitchRowsAreTheAppSwitchOnEveryPlatform() throws {
        let source = Self.code(try SourceFiles.text("SettingsSportHomeView.swift"))
        let start = try XCTUnwrap(source.range(of: "struct SettingsSwitchRow: View {")).upperBound
        let end = try XCTUnwrap(source.range(of: "\n}\n", range: start..<source.endIndex)).lowerBound
        let row = String(source[start..<end])
        XCTAssertTrue(row.contains("PigSwitch(on: on)"), "the TV's row")
        XCTAssertTrue(row.contains("PigTouchSwitchRow(on: on, action: action)"), "the iPad's row")
        XCTAssertEqual(row.components(separatedBy: ".pigSwitchAccessibility(title, on: on, hint: hint)").count - 1, 2,
                       "both read as a switch with On/Off")
        XCTAssertTrue(row.contains("enabled ? Color.pigText : Color.pigSecondary"), "a disabled row's title is grey")
        XCTAssertFalse(source.contains("tileSwitchScale"), "the iPad tile's switch is the iPad's size, not the TV's scaled")
    }

    /// Add favourite's results: the switch says on or off; the row has no tint for it (it had `pigSelection`).
    func testAddFavouriteResultsShowTheSwitchAndNoRowTint() throws {
        let source = Self.code(try SourceFiles.text("SettingsSportHomeView.swift"))
        let start = try XCTUnwrap(source.range(of: "private func row(_ result: SportNameSearch.Result)")).upperBound
        let end = try XCTUnwrap(source.range(of: "private func toggle(", range: start..<source.endIndex)).lowerBound
        let row = String(source[start..<end])
        XCTAssertTrue(row.contains("PigSwitch(on: on)"), "the TV's result row")
        XCTAssertTrue(row.contains("PigTouchSwitchRow(on: on"), "the iPad's result row")
        XCTAssertFalse(row.contains("pigSelection"), "no row tint as the on signal")
    }

    // MARK: Helpers

    /// The file's code without `//` comments.
    static func code(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
        }.joined(separator: "\n")
    }

    static func part(_ file: String, from start: String?, to end: String?) throws -> String {
        let text = try SourceFiles.text(file).components(separatedBy: "\n").map { line in
            line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
        }.joined(separator: "\n")
        var lower = text.startIndex
        if let start { lower = try XCTUnwrap(text.range(of: start), "\(file): \(start)").lowerBound }
        var upper = text.endIndex
        if let end { upper = try XCTUnwrap(text.range(of: end, range: lower..<text.endIndex), "\(file): \(end)").lowerBound }
        else if start != nil, let next = text.range(of: "\n}\n", range: lower..<text.endIndex) { upper = next.upperBound }
        return String(text[lower..<upper])
    }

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

    private func assertDark(_ name: String, hex: Int, alpha: Double = 1, file: StaticString = #filePath, line: UInt = #line) throws {
        // tf/706: the read stays out of the assertion, so its Xcode Cloud skip is a skip, not an XCTUnwrap failure.
        let set = try colorset(name)
        let dark = try XCTUnwrap(set["dark"], "\(name) has no dark appearance", file: file, line: line)
        let want = [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha]
        for (got, expected) in zip(dark, want) {
            XCTAssertEqual(got, expected, accuracy: 0.0005, "\(name) (dark)", file: file, line: line)
        }
    }
}
