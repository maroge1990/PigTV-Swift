import SwiftUI
import XCTest
@testable import PigBase

/// The iPhone's pop-ups come up from the bottom edge (iPhone design spec, section 6): the sheet's sizes, what a pull on it
/// means and its motion, pure; then a real one in the host. Before, an iPhone pop-up was a full-screen cover with a card
/// in its middle, so none of this existed.
final class PigPopUpSheetTests: XCTestCase {
    func testOnlyTheIPhoneDrawsASheet() {
        XCTAssertEqual(PigPopUpShape.of(isPad: false, tv: false), .sheet)
        XCTAssertEqual(PigPopUpShape.of(isPad: true, tv: false), .card, "the iPad keeps its centred card")
        XCTAssertEqual(PigPopUpShape.of(isPad: false, tv: true), .card, "the Apple TV too")
    }

    func testTheTallestSheetLeavesThePageHeader() {
        let phone = CGSize(width: 390, height: 844)
        // 752 of 844 is the sheet from its top to the screen's edge: the content, less what the home indicator keeps.
        let content = PigSheetMetrics.tallest(screen: phone, foot: 34)
        XCTAssertEqual(content + 34 - PigSheetMetrics.footOverlap(34), 752, accuracy: 0.01)
        XCTAssertEqual(PigSheetMetrics.tallest(screen: phone, foot: 336), 844 - 92 - 336, accuracy: 0.01,
                       "above the keyboard, never under it")
        XCTAssertEqual(PigSheetMetrics.tallest(screen: CGSize(width: 844, height: 390), foot: 21), 390 - 24 - 21 + 20,
                       accuracy: 0.01, "held sideways it keeps less of the page")
        XCTAssertEqual(PigSheetMetrics.tallest(screen: .zero, foot: 34), 0, "never negative")
    }

    func testAPullClosesItOnlyFarOrFastEnough() {
        XCTAssertFalse(PigSheetMetrics.closes(dragged: 60, predicted: 80, height: 700), "a small pull springs back")
        XCTAssertTrue(PigSheetMetrics.closes(dragged: 120, predicted: 120, height: 700))
        XCTAssertTrue(PigSheetMetrics.closes(dragged: 40, predicted: 400, height: 700), "a flick")
        XCTAssertTrue(PigSheetMetrics.closes(dragged: 60, predicted: 60, height: 240), "a quarter of a short sheet")
        XCTAssertFalse(PigSheetMetrics.closes(dragged: -50, predicted: 500, height: 700), "never upwards")
    }

    func testItSlidesUpAndUnderReduceMotionOnlyFades() {
        XCTAssertEqual(PigPopUpMotion.sheetShown(.before, reduceMotion: false), 0)
        XCTAssertEqual(PigPopUpMotion.sheetShown(.open, reduceMotion: false), 1)
        XCTAssertEqual(PigPopUpMotion.sheetShown(.after, reduceMotion: false), 0)
        for ms in stride(from: 0.0, through: 600, by: 20) {
            let shown = PigPopUpMotion.sheetShown(.held(milliseconds: ms), reduceMotion: false)
            XCTAssertTrue((0...1).contains(shown), "it never lifts off the screen's edge (\(ms) ms: \(shown))")
        }
        XCTAssertEqual(PigPopUpMotion.sheetCurve(into: .open, reduceMotion: false), .settle(response: 0.30, damping: 1))
        XCTAssertEqual(PigPopUpMotion.sheetCurve(into: .after, reduceMotion: false), .decelerate(seconds: 0.18))
        XCTAssertEqual(PigPopUpMotion.opacity(.before, shape: .sheet, reduceMotion: false), 1, "it slides, it doesn't fade")

        for stage in [PigPopUpMotion.Stage.before, .open, .after] {
            XCTAssertEqual(PigPopUpMotion.sheetShown(stage, reduceMotion: true), 1, "Reduce Motion: in place throughout")
            XCTAssertEqual(PigPopUpMotion.opacity(stage, shape: .sheet, reduceMotion: true),
                           PigPopUpMotion.cardOpacity(stage, reduceMotion: true), "Reduce Motion: a fade")
        }
    }

    func testTheCardsFadeIsUnchanged() {
        for stage in [PigPopUpMotion.Stage.before, .open, .after, .held(milliseconds: 60)] {
            for reduceMotion in [false, true] {
                XCTAssertEqual(PigPopUpMotion.opacity(stage, shape: .card, reduceMotion: reduceMotion),
                               PigPopUpMotion.cardOpacity(stage, reduceMotion: reduceMotion))
            }
        }
    }
}

#if os(iOS)
/// The sheet itself, in the host over a page.
@MainActor
final class PigPopUpSheetHostedTests: XCTestCase {
    private var wasPad = false
    private var screen: HostedScreen?
    private let phone = CGSize(width: 390, height: 844)

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
    }

    @Observable final class Site {
        var shown = false
        var dismissed = 0
        var ran = 0
    }

    private struct Page: View {
        @Bindable var site: Site
        let host: PigPopUpHost
        let rows: Int

        var body: some View {
            Color.black
                .pigPopUp(isPresented: $site.shown, onDismiss: { site.dismissed += 1 }) {
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { row in
                            Text("Row \(row)").frame(maxWidth: .infinity).frame(height: 50).accessibilityIdentifier("row.\(row)")
                        }
                    }
                    .pigPopUpWidth(500)
                    .pigPopUpSurface()
                    .pigPopUpPresentation(width: .narrow)
                }
                .pigPopUpHost(host)
        }
    }

    private func open(rows: Int) async throws -> (HostedScreen, Site, PigPopUpHost) {
        let site = Site(), host = PigPopUpHost()
        let shown = try HostedScreen(Page(site: site, host: host, rows: rows), size: phone)
        screen = shown
        site.shown = true
        try await wait { host.stage == .open && shown.element("row.0") != nil }
        // Its slide has settled: on the screen, and in the same place three times running (read on its way, it is cut short).
        var last = CGRect.null, still = 0
        try await wait {
            let now = shown.element("pop.sheet")?.frame ?? .null
            still = now == last && now.minY < self.phone.height - 100 ? still + 1 : 0
            last = now
            return still >= 2
        }
        return (shown, site, host)
    }

    private func wait(_ met: () -> Bool) async throws {
        for _ in 0..<100 {
            if met() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(met(), "waited 5 s")
    }

    func testAShortPopUpSitsAtTheBottomTheFullWidthAsTallAsItsContent() async throws {
        let (shown, _, _) = try await open(rows: 3)
        let sheet = try XCTUnwrap(shown.element("pop.sheet"))
        XCTAssertEqual(sheet.frame.width, phone.width, accuracy: 1, "a card's own width (500) gives way to the screen's")
        // Its three rows, and what the home indicator keeps under them: the whole 34 pt when the window fills the screen
        // (iPhone 17e), less when it is shorter than the screen (iPhone 17).
        let foot = shown.window.safeAreaInsets.bottom
        XCTAssertEqual(sheet.frame.height, 150 + foot - PigSheetMetrics.footOverlap(foot), accuracy: 1, "home indicator \(foot)")
        XCTAssertGreaterThan(sheet.frame.minY, phone.height / 2)
    }

    func testALongPopUpStopsBelowThePageHeader() async throws {
        let (shown, _, _) = try await open(rows: 40)
        let sheet = try XCTUnwrap(shown.element("pop.sheet"))
        XCTAssertGreaterThanOrEqual(sheet.frame.minY, PigSheetMetrics.clearance - 1)
        XCTAssertLessThan(sheet.frame.height, 753)
    }

    func testClosingItTellsTheSiteOnce() async throws {
        let (_, site, host) = try await open(rows: 3)
        host.requestClose()
        try await wait { site.dismissed == 1 }
        XCTAssertFalse(site.shown)
        XCTAssertNil(host.entry)
    }

    func testItStaysWhileItSaves() async throws {
        let (_, site, host) = try await open(rows: 3)
        host.dismissDisabled = true
        host.requestClose()
        XCTAssertEqual(host.stage, .open)
        XCTAssertTrue(site.shown)
    }

    /// A view of UIKit's inside the sheet, whose place can be read on every frame.
    private struct Marker: UIViewRepresentable {
        let view: UIView
        func makeUIView(context: Context) -> UIView { view }
        func updateUIView(_ view: UIView, context: Context) {}
    }

    /// Where a view is drawn on each of the screen's frames.
    private final class Frames: NSObject {
        let view: UIView
        private(set) var tops: [CGFloat] = []
        private var link: CADisplayLink?

        init(_ view: UIView) {
            self.view = view
            super.init()
            link = CADisplayLink(target: self, selector: #selector(frame))
            link?.add(to: .main, forMode: .common)
        }

        func stop() { link?.invalidate() }

        /// In the same place on the last five frames, and higher up than `line`.
        func atRest(above line: CGFloat) -> Bool {
            guard tops.count >= 5, let last = tops.last, last < line else { return false }
            return tops.suffix(5).allSatisfy { abs($0 - last) < 0.5 }
        }

        @objc private func frame() {
            guard let window = view.window, view.bounds.height > 0 else { return }
            let drawn = view.layer.presentation() ?? view.layer
            tops.append(drawn.convert(drawn.bounds, to: window.layer.presentation() ?? window.layer).minY)
        }
    }

    private struct Sliding: View {
        @Bindable var site: Site
        let host: PigPopUpHost
        let marker: UIView

        var body: some View {
            Color.black
                .pigPopUp(isPresented: $site.shown) {
                    Marker(view: marker).frame(height: 200).pigPopUpPresentation(width: .narrow)
                }
                .pigPopUpHost(host)
        }
    }

    /// #674 (Mark, 25 Dec 2026): a pop-up was there at once: its offset was set, never animated. The close too.
    func testItIsDrawnBelowTheScreenFirstThenSlidesUp() async throws {
        XCTAssertFalse(UIAccessibility.isReduceMotionEnabled, "turn Reduce Motion off on this simulator: with it on, the sheet only fades")
        // A slow Mac can miss the frames on the way: three goes. Set at once, it is never seen on its way in any of them.
        var seen: [String] = []
        for _ in 1...3 {
            let site = Site(), host = PigPopUpHost(), marker = UIView()
            let shown = try HostedScreen(Sliding(site: site, host: host, marker: marker), size: phone)
            screen = shown
            let up = Frames(marker)
            site.shown = true
            try await wait { host.stage == .open }
            // Up to 5 s for it to come to rest; a go the Mac stalled in counts as one where it was not seen.
            for _ in 0..<100 where !up.atRest(above: phone.height - 150) { try await Task.sleep(for: .milliseconds(50)) }
            up.stop()
            let rested = up.atRest(above: phone.height - 150)
            let place = up.tops.last ?? 0
            let down = Frames(marker)
            host.requestClose()
            try await wait { host.entry == nil }
            down.stop()
            shown.close()
            screen = nil
            func onItsWay(_ tops: [CGFloat]) -> Bool { tops.contains { $0 > place + 5 && $0 < phone.height - 5 } }
            if rested, onItsWay(up.tops), onItsWay(down.tops) { return }
            seen.append("up \(up.tops.prefix(30)), down \(down.tops)")
        }
        XCTFail("it was never seen on its way: \(seen)")
    }

    private struct Menu: View {
        @Bindable var site: Site
        let host: PigPopUpHost

        var body: some View {
            Color.black
                .pigPopUp(isPresented: $site.shown, onDismiss: { site.dismissed += 1 }) {
                    PigHoldItems { PigHoldButton("Record") { site.ran += 1 }.accessibilityIdentifier("menu.record") }
                        .pigPopUpPresentation(width: .narrow)
                }
                .pigPopUpHost(host)
        }
    }

    /// Codex on the iPhone's screens (medium): the menu still took a second tap while it slid down, so Record ran twice.
    /// And pressed as VoiceOver presses it, an action ran without the sheet closing.
    func testAHoldMenuRunsOneActionThoughItIsTappedTwice() async throws {
        let site = Site(), host = PigPopUpHost()
        let shown = try HostedScreen(Menu(site: site, host: host), size: phone)
        screen = shown
        site.shown = true
        try await wait { host.stage == .open && shown.element("menu.record") != nil }
        let row = try XCTUnwrap(shown.element("menu.record"))
        row.press()
        row.press()
        try await wait { site.dismissed == 1 }
        XCTAssertEqual(site.ran, 1)
    }
}
#endif
