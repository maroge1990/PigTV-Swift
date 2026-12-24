import XCTest

/// 1.12.0 Codex R1 #1: a cherry-pick left a statement from `side(_:link:)` above `import SwiftUI` in
/// SportFixtureSkeleton.swift, which stopped both builds. Every app source opens with its imports (after comments), so a
/// stray line pasted at the top of a file fails here, on any machine, before it reaches the Mac.
final class SourceShapeTests: XCTestCase {
    /// The first line that is neither blank nor a comment.
    nonisolated static func firstCodeLine(_ text: String) -> String? {
        var inBlock = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if inBlock { if line.contains("*/") { inBlock = false }; continue }
            if line.isEmpty || line.hasPrefix("//") { continue }
            if line.hasPrefix("/*") { inBlock = !line.contains("*/"); continue }
            return line
        }
        return nil
    }

    nonisolated static func opensWithImports(_ text: String) -> Bool {
        guard let first = firstCodeLine(text) else { return true }
        return first.hasPrefix("import ") || first.hasPrefix("@testable import ") || first.hasPrefix("@preconcurrency import ")
            || first.hasPrefix("#if ")
    }

    func testTheRuleOnMadeUpFiles() {
        XCTAssertTrue(Self.opensWithImports("// note\n\nimport SwiftUI\n"))
        XCTAssertTrue(Self.opensWithImports("/* a\n b */\n#if os(tvOS)\nimport UIKit\n#endif\n"))
        XCTAssertFalse(Self.opensWithImports("            let heading = shape.showsTableHeading()\nimport SwiftUI\n"))
    }

    func testEveryAppSourceOpensWithItsImports() throws {
        for file in try SourceFiles.swiftFiles() {
            let text = try SourceFiles.text(file)
            XCTAssertTrue(Self.opensWithImports(text), "\(file) has a stray line above its imports: \(Self.firstCodeLine(text) ?? "")")
        }
    }

    /// maroge1990/PigTV#469: the models still on `ObservableObject`. They move to `@Observable` an area at a time, and each
    /// move takes its name out. A new model is `@Observable`: never add a name here.
    nonisolated static let stillObservableObjects: Set<String> = [
        "BrowseModel",
        "CricketPageModel",
        "F1PageModel",
        "GuideCategoriesModel",
        "GuideClock",
        "GuideMoment",
        "LeaguePageModel",
        "LibrarySearchRunner",
        "NFLPageModel",
        "PiPHandle",
        "PlaybackModel",
        "PlayerThumbnailStore",
        "ProviderReminderModel",
        "RecordingPlayerModel",
        "RecordingsNavigation",
        "ScoreDelaySetting",
        "SportEventsPageModel",
        "SportFollowSettingsModel",
        "SportFrontModel",
        "SportModel",
        "SportNameSearchModel",
        "SportNavigation",
        "SportPresenter",
        "SportQuestionPresenter",
        "SportRecordFlow",
        "SportUpcomingLoader",
        "TabSwitchProbe",
    ]

    /// The classes a source makes an `ObservableObject`, in the class or an extension; `//` comments do not count.
    nonisolated static func observableObjects(in text: String) -> [String] {
        let code = text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        return code.matches(of: #/\b(?:class|extension)\s+(\w+)[^{]*:[^{]*\bObservableObject\b[^{]*\{/#).map { String($0.1) }
    }

    func testObservableObjectsAreFoundOnMadeUpFiles() {
        XCTAssertEqual(Self.observableObjects(in: "final package class A: ObservableObject {\n}\n@MainActor private final class B: NSObject,\n    ObservableObject {"), ["A", "B"])
        XCTAssertEqual(Self.observableObjects(in: "// class C: ObservableObject {\n@Observable final class D: NSObject {\n}\nstruct E {}"), [])
        XCTAssertEqual(Self.observableObjects(in: "final class F {}\nextension F: ObservableObject {}"), ["F"])
    }

    func testNoNewModelIsAnObservableObject() throws {
        let found = try Set(SourceFiles.swiftFiles().flatMap { try Self.observableObjects(in: SourceFiles.text($0)) })
        XCTAssertEqual(found.subtracting(Self.stillObservableObjects).sorted(), [], "make it @Observable")
        XCTAssertEqual(Self.stillObservableObjects.subtracting(found).sorted(), [], "moved: take the name out of the list")
    }
}
