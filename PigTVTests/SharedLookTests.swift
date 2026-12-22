import XCTest
@testable import PigBase

/// The look review's shared fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Shared pieces"): light-mode colours that
/// read, buttons in words alone, one name for playing from the beginning, an error page of one line.
final class SharedLookTests: XCTestCase {
    private typealias RGB = PigLogoContrast.RGB

    /// A colour set's sRGB value, light or dark.
    private func colour(_ name: String, dark: Bool = false) throws -> RGB {
        let data = try Data(contentsOf: try SourceFiles.url("Assets.xcassets/\(name).colorset/Contents.json"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(json["colors"] as? [[String: Any]])
        let entry = try XCTUnwrap(entries.first { entry in
            let values = (entry["appearances"] as? [[String: String]] ?? []).compactMap { $0["value"] }
            return values == (dark ? ["dark"] : [])
        })
        let parts = try XCTUnwrap((entry["color"] as? [String: Any])?["components"] as? [String: String])
        func part(_ key: String) throws -> Double { try XCTUnwrap(parts[key].flatMap(Double.init)) }
        return RGB(red: try part("red"), green: try part("green"), blue: try part("blue"))
    }

    /// 4.5:1 in light mode on every surface small words sit on: the page, a card, a card under the focus fill. Before,
    /// amber measured 2.4 to 4.2, green 2.5 to 4.4 and rose 3.7 to 4.4.
    func testStatusAndRoseWordsReadInLightMode() throws {
        let raised = try colour("PigRaised"), accent = try colour("AccentColor")
        let focused = PigLogoContrast.blend(accent, over: raised, amount: PigFocus.fillOpacity)
        let surfaces = [("page", try colour("PigCanvas")), ("card", raised), ("focused card", focused)]
        for name in ["PigWarningText", "PigSuccessText", "PigAccentText"] {
            let words = try colour(name)
            for (surface, fill) in surfaces {
                XCTAssertGreaterThanOrEqual(PigLogoContrast.ratio(words, fill), 4.5, "\(name) on the \(surface)")
            }
        }
        // A clash row's own amber tint.
        let clash = PigLogoContrast.blend(try colour("PigWarning"), over: raised, amount: PigStateMetrics.noticeTint)
        XCTAssertGreaterThanOrEqual(PigLogoContrast.ratio(try colour("PigWarningText"), clash), 4.5, "a clash row")
        for name in ["Warning", "Success"] {
            XCTAssertEqual(try colour("Pig\(name)Text", dark: true).red, try colour("Pig\(name)", dark: true).red, accuracy: 0.005,
                           "\(name): dark mode is unchanged")
        }
    }

    /// The sport drawings were the same near-white in both appearances, so they vanished on a light card.
    func testTheSportDrawingsAreDarkInLightMode() throws {
        let card = try colour("PigRaised")
        XCTAssertGreaterThan(PigLogoContrast.ratio(try colour("SportLineArtStroke"), card), 10)
        XCTAssertGreaterThan(PigLogoContrast.ratio(try colour("SportLineArtStroke", dark: true), try colour("PigRaised", dark: true)), 10)
    }

    /// Mark, 13 Dec: buttons carry no icons. The shared pages and the setup pages draw words alone.
    func testSharedButtonsAreWordsAlone() throws {
        for file in ["PageStateViews.swift", "SportHomePage.swift", "SportGameCard.swift", "SportHoldMenu.swift", "ProgrammeMenu.swift",
                     "OnNowList.swift", "RecordingView.swift", "SearchTab.swift"] {
            let text = try SourceFiles.text(file)
            for button in ["Button(", "Label("] {
                let found = text.components(separatedBy: "\n").filter { $0.contains(button) && $0.contains("systemImage:") }
                XCTAssertEqual(found, [], "\(file): a button with an icon")
            }
        }
        for (file, words) in [("SignInView.swift", ["\"Continue\"", "\"Cancel pairing\"", "PageWords.tryAgain"]),
                              ("ContentView.swift", ["PageWords.tryAgain", "\"Use a different server\"", "\"Watch downloads\""])] {
            let text = try SourceFiles.text(file)
            for word in words { XCTAssertFalse(text.contains("Button(\(word), systemImage:"), "\(file): \(word) has an icon") }
        }
    }

    /// "Start again" is the one name for playing from the beginning.
    func testPlayingFromTheBeginningHasOneName() throws {
        XCTAssertEqual(RecordingActions.startAgain, "Start again")
        for file in try SourceFiles.swiftFiles() {
            let text = try SourceFiles.text(file)
            for old in ["\"Start over\"", "\"From start\""] { XCTAssertFalse(text.contains(old), "\(file) says \(old)") }
        }
    }

    /// N11: a title, one line, one button; the ring alone shows the wait.
    func testAnErrorPageHasOneLine() throws {
        for failure in [PageWords.sportFailed, PageWords.guideFailed, PageWords.recordingsFailed, PageWords.leagueFailed("NFL")] {
            XCTAssertEqual(failure.message.components(separatedBy: ". ").count, 1, failure.message)
        }
        let view = try SourceFiles.text("PageStateViews.swift")
        XCTAssertFalse(view.contains(").countdown\")"), "no countdown in words")
        XCTAssertFalse(view.contains("failure.message) \\("), "the message is the one line")
        // The ring is hidden from VoiceOver: both Try again buttons say when a try is under way.
        XCTAssertEqual(view.components(separatedBy: "trying ? PageWords.tryingAgain : PageWords.tryAgain").count - 1, 2)
    }
}
