import Foundation
import XCTest

/// The source scans' one way to the checkout (maroge1990/PigTV#377). Xcode Cloud builds on one machine and runs the tests
/// on another that has only the build products, no source tree (#351), so a test that reads `PigTV/` there skips. Where the
/// `PigTV/` folder is (the Mac, GitHub CI) every file named must be there: a renamed or deleted file is a failure, never a
/// skip, so a scan cannot pass having read nothing. tf/502's Test - iOS failed 26 scans that read `#filePath` directly.
enum SourceFiles {
    /// The repository root: this file is `PigTVTests/Support/SourceFiles.swift`.
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    /// The app's sources, `PigTV/`.
    static let folder = repository.appendingPathComponent("PigTV")

    static let skipReason = "sources not available where these tests run (Xcode Cloud)"

    struct Missing: Error, CustomStringConvertible {
        let path: String
        var description: String { "\(path) is missing from the checkout (renamed or deleted?): the scan that reads it cannot run" }
    }

    /// The decision, apart from the real checkout so it can be tested: no `sources` folder skips; a missing file fails.
    static func resolve(_ path: String, from base: URL, sources: URL, fileManager: FileManager = .default) throws -> URL {
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: sources.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw XCTSkip(skipReason)
        }
        let url = base.appendingPathComponent(path)
        guard fileManager.fileExists(atPath: url.path) else { throw Missing(path: url.path) }
        return url
    }

    /// A file or folder under `PigTV/`, e.g. "GuideView.swift" or "Assets.xcassets/LaunchBrand.imageset".
    static func url(_ path: String) throws -> URL { try resolve(path, from: folder, sources: folder) }

    /// A file at the repository root, e.g. "XcodeCloud.xctestplan" (skips with the sources: it is the same checkout).
    static func repositoryURL(_ path: String) throws -> URL { try resolve(path, from: repository, sources: folder) }

    /// The text of a file under `PigTV/`.
    static func text(_ path: String) throws -> String { try String(contentsOf: url(path), encoding: .utf8) }

    /// For a scan at the end of a test that also checks behaviour: the text, or nil where the sources are not there
    /// (Xcode Cloud), so the behaviour checks still run there. A missing file still fails. Never `try? text(...)`: that
    /// turns the Cloud skip into an empty text, and tf/648 and tf/651 failed on a scan that read "" (1.16.0).
    static func textIfAvailable(_ path: String, file: StaticString = #filePath, line: UInt = #line) -> String? {
        do { return try text(path) } catch is XCTSkip { return nil } catch {
            XCTFail("\(error)", file: file, line: line)
            return nil
        }
    }

    /// The names of the `.swift` files in `PigTV/`, sorted.
    static func swiftFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url("").path).filter { $0.hasSuffix(".swift") }.sorted()
    }
}

/// The helper's decision on a made-up checkout: no sources folder skips; a sources folder without the file fails.
final class SourceFilesTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SourceFilesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func testNoSourcesFolderSkips() {
        let sources = root.appendingPathComponent("PigTV")
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources)) { error in
            XCTAssertTrue(error is XCTSkip, "\(error)")
        }
    }

    func testAFileWhereTheSourcesFolderShouldBeStillSkips() throws {
        let sources = root.appendingPathComponent("PigTV")
        try Data().write(to: sources)
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources)) { error in
            XCTAssertTrue(error is XCTSkip, "\(error)")
        }
    }

    /// 1.16.0: tf/648 and tf/651 (Xcode Cloud) failed on a read that turned the skip into "" with try?, which read the skip as
    /// an empty file. No test swallows a read with `try?`: a scan beside behaviour checks uses `textIfAvailable`.
    func testNoTestSwallowsASourceReadWithTry() throws {
        var found: [String] = []
        for folder in ["PigTVTests", "PigTVUITests"] {
            let base = try SourceFiles.repositoryURL(folder)
            let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            for url in files where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                for (n, line) in text.components(separatedBy: "\n").enumerated() where line.contains("try? SourceFiles" + ".") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    found.append("\(folder)/\(url.lastPathComponent):\(n + 1)")
                }
            }
        }
        XCTAssertEqual(found, [], "a swallowed source read passes on the Mac and fails on Xcode Cloud")
    }

    func testAMissingFileInThePresentFolderFailsNotSkips() throws {
        let sources = root.appendingPathComponent("PigTV")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        XCTAssertThrowsError(try SourceFiles.resolve("Renamed.swift", from: sources, sources: sources)) { error in
            XCTAssertFalse(error is XCTSkip, "a missing file is a failure")
            XCTAssertTrue(error is SourceFiles.Missing, "\(error)")
        }
        // The same for a repository-root file when the sources are there.
        XCTAssertThrowsError(try SourceFiles.resolve("Gone.xctestplan", from: root, sources: sources)) { error in
            XCTAssertTrue(error is SourceFiles.Missing, "\(error)")
        }
    }

    func testAPresentFileResolves() throws {
        let sources = root.appendingPathComponent("PigTV")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: sources.appendingPathComponent("GuideView.swift"))
        XCTAssertEqual(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources).lastPathComponent, "GuideView.swift")
    }

    /// tf/532: a source read inside an assertion (`XCTAssertFalse(try SourceFiles.text(...))`) turns the skip it throws
    /// on Xcode Cloud into a failure: the assertion catches the error. Each read goes in a `let` (or `_ =`) first.
    func testNoAssertionWrapsASourceRead() throws {
        let tests = try SourceFiles.repositoryURL("PigTVTests")
        let wrapped = try NSRegularExpression(pattern: #"XCT[A-Za-z]+\(\s*try[?!]?\s+SourceFiles\."#)
        var found: [String] = []
        let files = FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for file in files where file.pathExtension == "swift" && file.lastPathComponent != "SourceFiles.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated()
            where wrapped.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                found.append("\(file.lastPathComponent):\(index + 1)")
            }
        }
        XCTAssertEqual(found, [], "source reads inside an assertion fail on Xcode Cloud instead of skipping")
    }

    /// Here (the Mac, GitHub CI) the real checkout is found, so no scan skips for want of it.
    func testTheRealCheckoutIsFoundWhereItExists() throws {
        _ = try SourceFiles.url("GuideView.swift")
        XCTAssertGreaterThan(try SourceFiles.swiftFiles().count, 50)
    }
}
