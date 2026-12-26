import XCTest

// Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): the snapshot baseline. Every offline fixture
// screen (PIGTV_UI_TEST_SCREEN), in light and dark, launched alone and shot once it stops changing. Run on pinned 1.21.0
// it is the baseline the move and each rebuilt area must match (Tools/snapshots.sh capture/compare); the comparison is
// Tools/snapshot-diff.swift. A screenshot suite (Tools/test.sh VISUAL): it asserts only that each screen launched.
// Attachments are named <device>-<screen>-[landscape-]<appearance>[-unsettled]; with PIGTV_SCREENSHOT_DIR also saved as PNGs there.
// One that never settled (a spinner) also has <name without -unsettled>-moving-<n>: where it moves, for the comparison to leave out.
final class SnapshotBaselineUITests: XCTestCase {
    /// Every fixture screen PigTVApp.root opens (keep in step with it and DesignTestScreen.screens).
    static let screens = [
        "home", "guide", "settings", "settings-sport", "tab-guide", "tab-recordings", "tab-search", "tab-settings",
        "front", "player", "player-starting", "player-tuning", "player-games", "topshelf-cards",
        "programme", "programme-later", "record", "record-change", "record-sport", "schedule", "channel", "recording",
        "search", "unreachable", "onboarding", "sport-channels", "recording-player", "recording-player-golive",
        "recordings", "recording-game", "pairing", "recording-loading", "recording-preparing", "recording-error",
        "recording-resume", "signin-server", "sport-picker-qualities", "sport-picker-qualities-later", "record-qualities",
    ]

    /// Tools/snapshots.sh check: only the screens a change can reach (PIGTV_SNAPSHOT_SCREENS, comma separated), only these
    /// appearances (PIGTV_SNAPSHOT_APPEARANCES). Unset or empty: all. A name that is not one fails, never a quiet nothing.
    private func chosen(_ variable: String, of all: [String]) -> [String] {
        let names = (ProcessInfo.processInfo.environment[variable] ?? "").split(separator: ",").map(String.init)
        XCTAssertTrue(Set(names).isSubset(of: all), "\(variable) names something unknown: \(names)")
        return names.isEmpty ? all : all.filter(names.contains)
    }
    private var chosenScreens: [String] { chosen("PIGTV_SNAPSHOT_SCREENS", of: Self.screens) }

    override func setUp() { continueAfterFailure = true }

    private var device: String {
        #if os(tvOS)
        "tv"
        #else
        UIDevice.current.userInterfaceIdiom == .pad
            ? (max(XCUIScreen.main.screenshot().image.size.width, XCUIScreen.main.screenshot().image.size.height) > 1300 ? "ipad13" : "ipad11")
            : "iphone"
        #endif
    }

    /// A shot once two in a row are the same (up to `timeout`); `moving` holds the last few before it when the screen
    /// kept changing: one other picture can show a spinner at the same moment of its turn, and so not that it turns.
    /// `caret`: a text cursor may be blinking, and two shots can catch it in the same state: seven in a row then, at uneven steps.
    private func settledShot(timeout: TimeInterval = 12, caret: Bool = false) -> (XCUIScreenshot, moving: [XCUIScreenshot]) {
        var last = XCUIScreen.main.screenshot(), earlier: [XCUIScreenshot] = [], same = 0, step = 0
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: caret ? [0.1, 0.1, 0.5][step % 3] : 0.8)
            step += 1
            let next = XCUIScreen.main.screenshot()
            if next.pngRepresentation == last.pngRepresentation {
                same += 1
                if same >= (caret ? 6 : 1) { return (next, []) }
            } else {
                same = 0
            }
            earlier = (earlier + [last]).suffix(6)
            last = next
        }
        return (last, earlier)
    }

    /// `landscape` (iPad): the screen's picture lies on its side but is whole; `app.screenshot()` cuts off a fifth of it there.
    private func shoot(_ screen: String, appearance: String, device: String, landscape: Bool = false) {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = appearance
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "\(screen) did not launch")
        Thread.sleep(forTimeInterval: 1.5)
        if landscape { XCTAssertGreaterThan(app.frame.width, app.frame.height, "\(screen) is not in landscape") }
        let (shot, moving) = settledShot(caret: screen.contains("search"))
        let plain = "\(device)-\(screen)-\(landscape ? "landscape-" : "")\(appearance)"
        let name = plain + (moving.isEmpty ? "" : "-unsettled")
        attach(shot, name)
        for (n, picture) in moving.enumerated() { attach(picture, "\(plain)-moving-\(n + 1)") }
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        // Trial only: a GitHub simulator now and then can't end the app at the first go.
        let loose = XCTExpectedFailure.Options()
        loose.isStrict = false
        XCTExpectFailure("a slow simulator", options: loose) { app.terminate() }
        if app.state != .notRunning { Thread.sleep(forTimeInterval: 5); app.terminate() }
    }

    private func attach(_ shot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testEveryFixtureScreenLight() { every("light") }

    @MainActor
    func testEveryFixtureScreenDark() { every("dark") }

    #if os(iOS)
    /// The iPad in landscape, as it is mostly held.
    @MainActor
    func testEveryFixtureScreenInLandscapeOnIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        let device = device
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for appearance in chosen("PIGTV_SNAPSHOT_APPEARANCES", of: ["light", "dark"]) {
            for screen in chosenScreens { shoot(screen, appearance: appearance, device: device, landscape: true) }
        }
    }
    #endif

    private func every(_ appearance: String) {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let device = device
        for screen in chosenScreens { shoot(screen, appearance: appearance, device: device) }
    }
}
