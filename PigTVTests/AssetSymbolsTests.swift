import XCTest

/// Restructure (phase 2): Xcode generates the catalog's colour symbols only in the app's module, so PigKit declares them
/// itself (AssetSymbols.swift). A colour set with no lines there, or lines left for one that is gone, fails here instead of
/// drawing nothing.
final class AssetSymbolsTests: XCTestCase {
    func testEveryColourSetHasItsSymbolsInPigKit() throws {
        let catalog = try SourceFiles.url("Assets.xcassets")
        let source = try SourceFiles.text("AssetSymbols.swift")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: catalog, includingPropertiesForKeys: nil))
        let sets = Set(files.compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".colorset") }
            .map { String($0.dropLast(".colorset".count)) }).subtracting(["AccentColor"]) // read by name
        XCTAssertGreaterThan(sets.count, 30, "the catalog was not found")
        let declared = Set(source.components(separatedBy: "ColorResource(name: \"").dropFirst()
            .compactMap { $0.components(separatedBy: "\"").first })
        XCTAssertEqual(declared, sets, "AssetSymbols.swift and the catalog name different colours")
        for name in sets {
            let symbol = name.prefix(1).lowercased() + name.dropFirst()
            XCTAssertEqual(source.components(separatedBy: "static var \(symbol): Color {").count - 1, 2, "\(name): Color and ShapeStyle")
            XCTAssertEqual(source.components(separatedBy: "static var \(symbol): UIColor {").count - 1, 1, "\(name): UIColor")
        }
    }
}
