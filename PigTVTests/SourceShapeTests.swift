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
}
