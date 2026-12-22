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
    /// The app's sources, `PigTV/`. After the restructure's move (phase 2) this is the thin app (entry point, assets) and the
    /// code lives in the package's source folders; both layouts resolve until phase 6 removes the old one.
    static let folder = repository.appendingPathComponent("PigTV")
    /// The package's source folders (`PigKit/Sources/<target>`), absent in the old layout.
    static let packageSources = repository.appendingPathComponent("PigKit/Sources")

    /// The declared source folders, old layout then new: `PigTV/` and `Shared/` (the app's code before the move), the
    /// package's `PigKit/Sources/PigKit` and `PigKit/Sources/PigShared`. Only these: a stray folder (a scratch copy under
    /// `PigKit/Sources`) is never read (Codex round 1 on the gate inputs, medium). Those that exist, in this order.
    static let declaredRoots = ["PigTV", "Shared"] + (["PigShared"] + areas).map { "PigKit/Sources/" + $0 }

    /// The split by area: the package's area folders, lowest first (each uses only those before it).
    static let areas = ["PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "SearchCore", "PigState", "PlayerUI", "SportUI", "RecordingsUI", "GuideUI", "SearchUI", "SettingsUI", "PigKit"]

    /// Only a root confirmed missing (no such file, at it or a parent) is left out. Anything else that stops reading it, a
    /// folder that cannot be traversed or a file where a folder should be, throws: a scan must never pass having quietly
    /// lost the package's folders (Codex fix check on the gate inputs, high).
    static func roots(in repository: URL, fileManager: FileManager = .default) throws -> [URL] {
        try declaredRoots.map { repository.appendingPathComponent($0) }.filter { url in
            let attributes: [FileAttributeKey: Any]
            do { attributes = try fileManager.attributesOfItem(atPath: url.path) } catch let error as CocoaError
                where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return false
            }
            guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw Unreadable(path: url.path) }
            _ = try fileManager.contentsOfDirectory(atPath: url.path)
            // A folder that lists but cannot be searched (no x bit) would make every named lookup in it read as absent.
            guard fileManager.isExecutableFile(atPath: url.path) else { throw Unreadable(path: url.path) }
            return true
        }
    }

    static func roots() throws -> [URL] { try roots(in: repository) }

    /// A declared source folder that is there but is not a folder.
    struct Unreadable: Error, CustomStringConvertible {
        let path: String
        var description: String { "\(path) is not a readable folder: the scans cannot read the app's sources" }
    }

    static let skipReason = "sources not available where these tests run (Xcode Cloud)"

    /// Codex review of 1.18.1 (medium, #411): only the cloud test plan (`XcodeCloud.xctestplan`, which sets this) may run
    /// without the source tree. Anywhere else (the Mac's and GitHub CI's `-testPlan PigTV`) a checkout that is not where
    /// the bundle was built from is a failure, so a green run never leaves the scans out.
    static let absentKey = "PIGTV_SOURCES_MAY_BE_ABSENT"
    static var mayBeAbsent: Bool { ProcessInfo.processInfo.environment[absentKey] == "1" }

    struct NoCheckout: Error, CustomStringConvertible {
        let path: String
        var description: String {
            "the checkout's \(path) is not there: only the cloud test plan (\(SourceFiles.absentKey)=1) runs without the sources"
        }
    }

    struct Missing: Error, CustomStringConvertible {
        let path: String
        var description: String { "\(path) is missing from the checkout (renamed or deleted?): the scan that reads it cannot run" }
    }

    /// A scan that found no source file at all, where the sources are present: never a pass that read nothing.
    struct Empty: Error, CustomStringConvertible {
        let roots: [String]
        var description: String { "no .swift file in the source folders (\(roots.joined(separator: ", "))): the scans read nothing" }
    }

    /// Restructure (phase 2): a name found in more than one source folder (old and new layout both, or two targets) is a
    /// failure, never a pick: a scan must read exactly the file the app builds.
    struct Ambiguous: Error, CustomStringConvertible {
        let path: String
        let matches: [String]
        var description: String { "\(path) is in more than one source folder (\(matches.joined(separator: ", "))): exactly one may hold it" }
    }

    /// The decision, apart from the real checkout so it can be tested: no `sources` folder skips under the cloud plan
    /// (`mayBeAbsent`) and fails anywhere else; a missing file fails.
    static func resolve(_ path: String, from base: URL, sources: URL, mayBeAbsent: Bool = SourceFiles.mayBeAbsent,
                        fileManager: FileManager = .default) throws -> URL {
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: sources.path, isDirectory: &isFolder), isFolder.boolValue else {
            if mayBeAbsent { throw XCTSkip(skipReason) }
            throw NoCheckout(path: sources.path)
        }
        let url = base.appendingPathComponent(path)
        guard fileManager.fileExists(atPath: url.path) else { throw Missing(path: url.path) }
        return url
    }

    /// The same decision over several source folders (the old and the new layout): exactly one folder must hold `path`.
    static func resolve(_ path: String, in roots: [URL], sources: URL, mayBeAbsent: Bool = SourceFiles.mayBeAbsent,
                        fileManager: FileManager = .default) throws -> URL {
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: sources.path, isDirectory: &isFolder), isFolder.boolValue else {
            if mayBeAbsent { throw XCTSkip(skipReason) }
            throw NoCheckout(path: sources.path)
        }
        let matches = roots.map { $0.appendingPathComponent(path) }.filter { fileManager.fileExists(atPath: $0.path) }
        guard let url = matches.first else { throw Missing(path: path) }
        guard matches.count == 1 else { throw Ambiguous(path: path, matches: matches.map(\.path)) }
        return url
    }

    /// The `.swift` files of every source folder, as paths relative to their folder (a subfolder's file as
    /// "Sub/X.swift", which `url` resolves the same way), merged and sorted. A path in two folders fails (`Ambiguous`),
    /// a folder that cannot be listed fails, and so does finding none (`Empty`) (Codex round 1 on the gate inputs, high).
    static func swiftFiles(in roots: [URL], sources: URL, mayBeAbsent: Bool = SourceFiles.mayBeAbsent,
                           fileManager: FileManager = .default) throws -> [String] {
        _ = try resolve("", from: sources, sources: sources, mayBeAbsent: mayBeAbsent, fileManager: fileManager)
        var seen: [String: String] = [:], wholes: [String: String] = [:]
        for root in roots {
            for path in try fileManager.subpathsOfDirectory(atPath: root.path) where path.hasSuffix(".swift") {
                if let file = whole(path, in: root) { wholes[file] = root.appendingPathComponent(path).path; continue }
                if let other = seen[path] { throw Ambiguous(path: path, matches: [other, root.appendingPathComponent(path).path]) }
                seen[path] = root.appendingPathComponent(path).path
            }
        }
        // A part whose file is gone would be read by no scan.
        if let orphan = wholes.keys.sorted().first(where: { seen[$0] == nil }) { throw Missing(path: "\(orphan) (of \(wholes[orphan]!))") }
        guard !seen.isEmpty else { throw Empty(roots: roots.map(\.path)) }
        return seen.keys.sorted()
    }

    /// A file or folder in the app's sources (either layout), e.g. "GuideView.swift" or "Assets.xcassets/LaunchBrand.imageset".
    static func url(_ path: String) throws -> URL { try resolve(path, in: roots(), sources: folder) }

    /// Whether a source name exists (for allowlists): a skip or a missing checkout still throws; two copies fail.
    static func exists(_ path: String) throws -> Bool {
        do { _ = try url(path); return true } catch is Missing { return false }
    }

    /// A file at the repository root, e.g. "XcodeCloud.xctestplan" (skips with the sources: it is the same checkout).
    static func repositoryURL(_ path: String) throws -> URL { try resolve(path, from: repository, sources: folder) }

    /// The text of a file in the app's sources, with its parts: a file split by area is `X.swift` in one area and
    /// `X+<Area>.swift` in the others, and a scan of "X.swift" reads them all.
    static func text(_ path: String) throws -> String {
        let file = try url(path)
        return try ([file] + parts(of: path, in: roots())).map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    /// `X+<Area>.swift` in `<Area>`'s own folder, for each area that has one, lowest area first.
    static func parts(of path: String, in roots: [URL], fileManager: FileManager = .default) throws -> [URL] {
        guard path.hasSuffix(".swift"), !path.contains("/") else { return [] }
        return roots.filter { areas.contains($0.lastPathComponent) }
            .map { $0.appendingPathComponent("\(path.dropLast(6))+\($0.lastPathComponent).swift") }
            .filter { fileManager.fileExists(atPath: $0.path) }
    }

    /// The file a part belongs to ("X+GuideUI.swift" in GuideUI is "X.swift"), or nil for a file that is not a part.
    static func whole(_ path: String, in root: URL) -> String? {
        let suffix = "+\(root.lastPathComponent).swift"
        guard areas.contains(root.lastPathComponent), path.hasSuffix(suffix) else { return nil }
        return path.dropLast(suffix.count) + ".swift"
    }

    /// For a scan at the end of a test that also checks behaviour: the text, or nil where the sources are not there
    /// (Xcode Cloud), so the behaviour checks still run there. A missing file still fails. Never `try? text(...)`: that
    /// turns the Cloud skip into an empty text, and tf/648 and tf/651 failed on a scan that read "" (1.16.0).
    static func textIfAvailable(_ path: String, file: StaticString = #filePath, line: UInt = #line) -> String? {
        do { return try text(path) } catch is XCTSkip { return nil } catch {
            XCTFail("\(error)", file: file, line: line)
            return nil
        }
    }

    /// The names of the `.swift` files in the app's sources (either layout, merged), sorted.
    static func swiftFiles() throws -> [String] { try swiftFiles(in: roots(), sources: folder) }
}

/// The helper's decision on a made-up checkout: no sources folder skips; a sources folder without the file fails.
final class SourceFilesTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SourceFilesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func testNoSourcesFolderSkipsUnderTheCloudPlan() {
        let sources = root.appendingPathComponent("PigTV")
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources, mayBeAbsent: true)) { error in
            XCTAssertTrue(error is XCTSkip, "\(error)")
        }
    }

    /// Codex review of 1.18.1 (medium, #411): elsewhere a moved or removed checkout fails, never skips. Fails before the
    /// fix, where every plan skipped.
    func testNoSourcesFolderFailsAnywhereElse() {
        let sources = root.appendingPathComponent("PigTV")
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources, mayBeAbsent: false)) { error in
            XCTAssertFalse(error is XCTSkip, "a missing checkout is a failure outside the cloud plan")
            XCTAssertTrue(error is SourceFiles.NoCheckout, "\(error)")
        }
    }

    func testAFileWhereTheSourcesFolderShouldBeStillSkipsUnderTheCloudPlan() throws {
        let sources = root.appendingPathComponent("PigTV")
        try Data().write(to: sources)
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources, mayBeAbsent: true)) { error in
            XCTAssertTrue(error is XCTSkip, "\(error)")
        }
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", from: sources, sources: sources, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.NoCheckout, "\(error)")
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
    /// tf/706: the same through a test's own reader: `colorset(_:)` reads `Assets.xcassets` through `SourceFiles`.
    func testNoAssertionWrapsASourceRead() throws {
        let tests = try SourceFiles.repositoryURL("PigTVTests")
        let wrapped = try NSRegularExpression(pattern: #"XCT[A-Za-z]+\(\s*try[?!]?\s+(SourceFiles\.|colorset\()"#)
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

    /// Restructure (phase 2, OP-2): a name in both the old and the new layout fails, never picks one. Fails before the
    /// dual-layout resolver, which read only `PigTV/`.
    func testANameInBothLayoutsFails() throws {
        let old = root.appendingPathComponent("PigTV")
        let new = root.appendingPathComponent("PigKit/Sources/PigKit")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: old.appendingPathComponent("GuideView.swift"))
        try Data("x".utf8).write(to: new.appendingPathComponent("GuideView.swift"))
        let roots = try SourceFiles.roots(in: root)
        XCTAssertEqual(roots.map(\.lastPathComponent), ["PigTV", "PigKit"])
        // A stray folder under PigKit/Sources is not a source folder.
        try FileManager.default.createDirectory(at: root.appendingPathComponent("PigKit/Sources/Scratch"), withIntermediateDirectories: true)
        XCTAssertEqual(try SourceFiles.roots(in: root).map(\.lastPathComponent), ["PigTV", "PigKit"])
        XCTAssertThrowsError(try SourceFiles.resolve("GuideView.swift", in: roots, sources: old, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Ambiguous, "\(error)")
        }
        XCTAssertThrowsError(try SourceFiles.swiftFiles(in: roots, sources: old, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Ambiguous, "\(error)")
        }
    }

    /// A name in neither layout fails (`Missing`); a name in exactly one resolves there, from either layout, and the file
    /// list merges both.
    func testANameInOneLayoutResolvesAndNeitherFails() throws {
        let old = root.appendingPathComponent("PigTV")
        let kit = root.appendingPathComponent("PigKit/Sources/PigKit")
        let shared = root.appendingPathComponent("PigKit/Sources/PigShared")
        for folder in [old, kit, shared] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("x".utf8).write(to: old.appendingPathComponent("PigTVMain.swift"))
        try Data("x".utf8).write(to: kit.appendingPathComponent("GuideView.swift"))
        try Data("x".utf8).write(to: shared.appendingPathComponent("TopShelfSnapshot.swift"))
        let roots = try SourceFiles.roots(in: root)
        XCTAssertEqual(try SourceFiles.resolve("GuideView.swift", in: roots, sources: old, mayBeAbsent: false), kit.appendingPathComponent("GuideView.swift"))
        XCTAssertEqual(try SourceFiles.resolve("PigTVMain.swift", in: roots, sources: old, mayBeAbsent: false), old.appendingPathComponent("PigTVMain.swift"))
        XCTAssertThrowsError(try SourceFiles.resolve("Gone.swift", in: roots, sources: old, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Missing, "\(error)")
        }
        XCTAssertEqual(try SourceFiles.swiftFiles(in: roots, sources: old, mayBeAbsent: false),
                       ["GuideView.swift", "PigTVMain.swift", "TopShelfSnapshot.swift"])
    }

    /// Codex round 1 on the gate inputs (medium): the shared file resolves from the old `Shared/` or the package's
    /// `PigShared`, exactly one: old only, package only, both (fails) and neither (fails).
    func testTheSharedFileResolvesFromEitherLayoutExactlyOnce() throws {
        let app = root.appendingPathComponent("PigTV")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let old = root.appendingPathComponent("Shared")
        let new = root.appendingPathComponent("PigKit/Sources/PigShared")
        let name = "TopShelfSnapshot.swift"
        XCTAssertThrowsError(try SourceFiles.resolve(name, in: try SourceFiles.roots(in: root), sources: app, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Missing, "\(error)")
        }
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: old.appendingPathComponent(name))
        XCTAssertEqual(try SourceFiles.resolve(name, in: try SourceFiles.roots(in: root), sources: app, mayBeAbsent: false), old.appendingPathComponent(name))
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: new.appendingPathComponent(name))
        XCTAssertThrowsError(try SourceFiles.resolve(name, in: try SourceFiles.roots(in: root), sources: app, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Ambiguous, "\(error)")
        }
        try FileManager.default.removeItem(at: old)
        XCTAssertEqual(try SourceFiles.resolve(name, in: try SourceFiles.roots(in: root), sources: app, mayBeAbsent: false), new.appendingPathComponent(name))
    }

    /// The split by area: a file's parts (`X+<Area>.swift` in `<Area>`) are read with it and listed as it, so a scan of
    /// "X.swift" still sees all of its code. A part in another area's folder is an ordinary file; a part alone fails.
    func testAFilesPartsAreReadAndListedAsTheFile() throws {
        let app = root.appendingPathComponent("PigTV")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        for (area, name) in [("SportUI", "Sport.swift"), ("PigBase", "Sport+PigBase.swift"), ("PigBase", "Guide+GuideUI.swift")] {
            let folder = root.appendingPathComponent("PigKit/Sources/\(area)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(area.utf8).write(to: folder.appendingPathComponent(name))
        }
        let roots = try SourceFiles.roots(in: root)
        XCTAssertEqual(roots.map(\.lastPathComponent), ["PigTV", "PigBase", "SportUI"])
        XCTAssertEqual(try SourceFiles.swiftFiles(in: roots, sources: app, mayBeAbsent: false), ["Guide+GuideUI.swift", "Sport.swift"])
        XCTAssertEqual(try SourceFiles.parts(of: "Sport.swift", in: roots).map(\.lastPathComponent), ["Sport+PigBase.swift"])
        XCTAssertEqual(try SourceFiles.parts(of: "Guide.swift", in: roots), [])
        try FileManager.default.removeItem(at: root.appendingPathComponent("PigKit/Sources/SportUI/Sport.swift"))
        XCTAssertThrowsError(try SourceFiles.swiftFiles(in: roots, sources: app, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Missing, "\(error)")
        }
    }

    /// Codex round 1 on the gate inputs (high): a file in a subfolder of a source folder is scanned, and a scan of
    /// folders holding no source file fails rather than passing on nothing.
    func testTheScanReadsSubfoldersAndNeverPassesEmpty() throws {
        let app = root.appendingPathComponent("PigTV")
        let kit = root.appendingPathComponent("PigKit/Sources/PigKit/Sport")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        XCTAssertThrowsError(try SourceFiles.swiftFiles(in: try SourceFiles.roots(in: root), sources: app, mayBeAbsent: false)) { error in
            XCTAssertTrue(error is SourceFiles.Empty, "\(error)")
        }
        try FileManager.default.createDirectory(at: kit, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: kit.appendingPathComponent("SportPages.swift"))
        let roots = try SourceFiles.roots(in: root)
        XCTAssertEqual(try SourceFiles.swiftFiles(in: roots, sources: app, mayBeAbsent: false), ["Sport/SportPages.swift"])
        XCTAssertEqual(try SourceFiles.resolve("Sport/SportPages.swift", in: roots, sources: app, mayBeAbsent: false),
                       kit.appendingPathComponent("SportPages.swift"))
    }

    /// Codex fix check on the gate inputs (high): a package folder that cannot be read is a failure, never a root quietly
    /// left out while the app's folder still gives the scan files. So is a file where a source folder should be. Only a
    /// root confirmed missing is left out. Fails before: roots(in:) used fileExists, false for both, and the scan passed on
    /// PigTV/ alone.
    func testAnUnreadablePackageFolderFailsBesideAReadableAppFolder() throws {
        let app = root.appendingPathComponent("PigTV")
        let sources = root.appendingPathComponent("PigKit/Sources")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: app.appendingPathComponent("PigTVMain.swift"))
        try FileManager.default.createDirectory(at: sources.appendingPathComponent("PigKit"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: sources.appendingPathComponent("PigKit/Sport.swift"))
        XCTAssertEqual(try SourceFiles.roots(in: root).map(\.lastPathComponent), ["PigTV", "PigKit"])
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: sources.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sources.path) }
        XCTAssertThrowsError(try SourceFiles.roots(in: root), "an untraversable PigKit/Sources must not drop the package's roots")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sources.path)
        // A package folder that can be listed but not searched (0444) holding a duplicate: not a quiet absence either.
        try Data("x".utf8).write(to: sources.appendingPathComponent("PigKit/PigTVMain.swift"))
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: sources.appendingPathComponent("PigKit").path)
        XCTAssertThrowsError(try SourceFiles.roots(in: root), "a listable but unsearchable package folder must fail")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sources.appendingPathComponent("PigKit").path)
        try FileManager.default.removeItem(at: sources.appendingPathComponent("PigKit"))
        try Data("x".utf8).write(to: sources.appendingPathComponent("PigKit"))
        XCTAssertThrowsError(try SourceFiles.roots(in: root)) { error in
            XCTAssertTrue(error is SourceFiles.Unreadable, "\(error)")
        }
        try FileManager.default.removeItem(at: root.appendingPathComponent("PigKit"))
        XCTAssertEqual(try SourceFiles.roots(in: root).map(\.lastPathComponent), ["PigTV"], "a missing package is only absent")
    }

    /// Here (the Mac, GitHub CI) the real checkout is found, so no scan skips for want of it; and nothing but the cloud
    /// plan allows the sources to be absent.
    func testTheRealCheckoutIsFoundWhereItExists() throws {
        XCTAssertFalse(SourceFiles.mayBeAbsent, "the full plan (-testPlan PigTV) never lets the scans skip")
        _ = try SourceFiles.url("GuideView.swift")
        XCTAssertGreaterThan(try SourceFiles.swiftFiles().count, 50)
    }
}
