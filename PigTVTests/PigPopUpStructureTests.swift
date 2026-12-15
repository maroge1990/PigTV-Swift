import Foundation
import XCTest

/// 1.11.1 (items 13-14): on the iPad every centred pop-up is hosted in the one root overlay (`PigPopUpHost`, through
/// `pigPopUp`), never a sheet, a detent sheet or a cover of its own, and none sets its own `presentationBackground`: the
/// host's S16 backdrop is the only one. Read from the sources (as BrandRulesTests), in the code compiled for iOS
/// (`BrandRulesTests.touchCode`: the Apple TV's branches keep their covers and backdrop). What may still present is listed
/// below, each with its reason: full-screen pages and players (not pop-ups), the iPhone's own sheets ("iPhone later"),
/// and the host's cover fallback where there is no host. On 1.11.0 PadCard, the recording cards, the Guide's Category
/// list, the sport cards, the full games list and the list cards each presented a cover with a backdrop of their own,
/// and Record was a form sheet, so the counts below failed.
final class PigPopUpStructureTests: XCTestCase {
    enum Kind: String, CaseIterable {
        case background = "presentationBackground"
        case detents = "presentationDetents"
        case sheet = "sheet"
        case cover = "fullScreenCover"

        var pattern: String {
            switch self {
            case .background: #"\.presentationBackground\b"#
            case .detents: #"\.presentationDetents\b"#
            case .sheet: #"(?<![A-Za-z0-9_])sheet\((item|isPresented):"#
            case .cover: #"(?<![A-Za-z0-9_])fullScreenCover\("#
            }
        }
    }

    /// Every presentation the iOS code may still make, by file: how many, and why it is not an iPad pop-up.
    static let allowed: [String: [Kind: (count: Int, reason: String)]] = [
        "PigPopUp.swift": [.background: (1, "the Apple TV's and the iPhone's pop-up cover backdrop (PigPopUpBackground: none when hosted)")],
        "PigPopUpHost.swift": [.cover: (2, "pigPopUp's cover where there is no host: the iPhone (iPhone later) and the Apple TV")],
        "RecordPage.swift": [.background: (1, "the iPhone's Record sheet (SheetSize: none when hosted on the iPad)"),
                             .detents: (1, "the iPhone's half-height Record sheet")],
        "DetailComponents.swift": [.background: (1, "DetailPage: a full page in a sheet (none when hosted: the sport event card)"),
                                   .sheet: (3, "detailCover: the iPhone's pages, and pages on the iPad (Settings), not pop-ups")],
        "AppSearchHost.swift": [.background: (1, "the iPhone's Search page, full screen (the iPad has the Search tab)")],
        "AppPresenter.swift": [.cover: (1, "the recording players, and the iPhone's Search page")],
        "ContentView.swift": [.cover: (2, "the offline downloads page and the player")],
        "PigTVApp.swift": [.cover: (2, "the player, over the UI tests' fixture screens")],
        "RecordingDownloadsView.swift": [.cover: (1, "the recording player")],
        "RecordingsView.swift": [.cover: (1, "the recording player (recordingPlayerCover)")],
    ]

    /// The sites of the iPad's pop-ups: each presents through the host.
    static let hostedSites = ["PigPopUp.swift", "AppPresenter.swift", "RecordingsView.swift", "GuideView.swift",
                              "SportPages.swift", "SportPadPageLayout.swift", "SportFrontPadPage.swift"]

    /// The iOS code of `text`, without `//` comments.
    static func code(_ text: String) -> [String] {
        BrandRulesTests.touchCode(text).components(separatedBy: "\n").map { raw in
            raw.range(of: "//").map { String(raw[..<$0.lowerBound]) } ?? raw
        }
    }

    /// How many times each kind appears in `lines`.
    static func counts(_ lines: [String]) -> [Kind: Int] {
        var found: [Kind: Int] = [:]
        for kind in Kind.allCases {
            let regex = try! NSRegularExpression(pattern: kind.pattern)
            let total = lines.reduce(0) { sum, line in
                sum + regex.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
            }
            if total > 0 { found[kind] = total }
        }
        return found
    }

    func testNoIPadPopUpIsASheetOrSetsItsOwnBackground() throws {
        let names = try SourceFiles.swiftFiles()
        XCTAssertGreaterThan(names.count, 50, "the PigTV sources were not found")
        var problems: [String] = []
        for name in names {
            let found = Self.counts(Self.code(try SourceFiles.text(name)))
            let allowed = Self.allowed[name] ?? [:]
            for kind in Kind.allCases {
                let count = found[kind] ?? 0
                let expected = allowed[kind]?.count ?? 0
                if count != expected {
                    problems.append("\(name): \(count) × \(kind.rawValue), \(expected) allowed"
                                    + (allowed[kind].map { " (\($0.reason))" } ?? " (an iPad pop-up presents with pigPopUp)"))
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, "presentations outside the pop-up host:\n" + problems.joined(separator: "\n"))
        for name in Self.allowed.keys {
            XCTAssertTrue(names.contains(name), "\(name) is listed but gone")
        }
    }

    func testEveryPopUpSitePresentsThroughTheHostAndTheRootInstallsIt() throws {
        for name in Self.hostedSites {
            let code = Self.code(try SourceFiles.text(name)).joined(separator: "\n")
            XCTAssertTrue(code.contains(".pigPopUp("), "\(name) presents its pop-up outside the host")
        }
        let root = Self.code(try SourceFiles.text("LibraryView.swift")).joined(separator: "\n")
        XCTAssertTrue(root.contains(".pigPopUpHost("), "the tabs install the host")
        let card = Self.code(try SourceFiles.text("PadCard.swift")).joined(separator: "\n")
        XCTAssertTrue(card.contains(".pigPopUpCard(width: width)"), "the card grows by its width")
    }

    func testTheScanSeesEachKindAndSkipsTheTelevisionsBranches() {
        let sample = """
        .sheet(item: $x) { Text("") }
        sheet(isPresented: $y, content: page)
        .fullScreenCover(isPresented: $z) { Text("") }
        .presentationBackground(.clear) // .presentationDetents in a comment
        #if os(tvOS)
        .presentationDetents([.medium])
        .fullScreenCover(item: $w) { Text("") }
        #endif
        .detailCover(item: $v) { Text("") }
        """
        XCTAssertEqual(Self.counts(Self.code(sample)), [.sheet: 2, .cover: 1, .background: 1])
    }
}
