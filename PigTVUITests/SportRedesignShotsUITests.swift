import XCTest

// sport-followed-redesign (8 Dec 2026): T3 screenshots of the new Sport section against the agreed designs, on the server's
// own answers (sport-front-0427.json, sport-front-banners.json; times moved to the clock). Visual tier only: it asserts
// little and saves each screen to the attachments and, with TEST_RUNNER_PIGTV_SCREENSHOT_DIR, to that folder.
final class SportRedesignShotsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private static func moved(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if ["now", "start", "end", "observedAt"].contains(key), let number = inner as? Double {
                    dict[key] = number + delta
                } else {
                    dict[key] = moved(inner, by: delta)
                }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { moved($0, by: delta) } }
        return value
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func launch(banners: Bool = true) throws -> XCUIApplication {
        let read = { (name: String) throws -> [String: Any] in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: UIFixture.url(name))) as? [String: Any])
        }
        let clock = UIFixture.now.timeIntervalSince1970 * 1000
        let front = try read("sport-front-0427.json")
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(
            withJSONObject: Self.moved(front, by: clock - (front["now"] as? Double ?? 0))).base64EncodedString()
        if banners {
            let answer = try read("sport-front-banners.json")
            app.launchEnvironment["PIGTV_UI_TEST_BANNERS_JSON"] = try JSONSerialization.data(
                withJSONObject: Self.moved(answer, by: clock - (answer["now"] as? Double ?? 0))).base64EncodedString()
        }
        app.launch()
        return app
    }

    #if os(tvOS)
    @MainActor
    func testTheTelevisionSportSection() throws {
        // 1.14.0 (SPEC-sport-home.md): the three-column home, no banners or chips: a shot as it opens (focus on the
        // first live game), then one with focus moved through each column.
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.home.liveNow"].waitForExistence(timeout: 15), "Live now")
        sleep(2)
        shot(app, "tv-front")
        let remote = XCUIRemote.shared
        remote.press(.down); sleep(1)
        shot(app, "tv-front-live-down1")
        remote.press(.left); sleep(1)
        shot(app, "tv-front-catch-up")
        remote.press(.right); sleep(1)
        remote.press(.right); sleep(1)
        shot(app, "tv-front-coming-up")
        remote.press(.up); remote.press(.up); remote.press(.up); sleep(1)
        shot(app, "tv-front-heading")
    }

    @MainActor
    func testTheTelevisionFrontWithoutBanners() throws {
        let app = try launch(banners: false)
        XCTAssertTrue(app.descendants(matching: .any)["sport.front"].waitForExistence(timeout: 15))
        sleep(2)
        shot(app, "tv-front-fallback")
    }
    #else
    @MainActor
    func testTheTouchSportSection() throws {
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "phone"
        for orientation in (idiom == "ipad" ? [UIDeviceOrientation.landscapeLeft, .portrait] : [.portrait]) {
            XCUIDevice.shared.orientation = orientation
            let app = try launch()
            let name = "\(idiom)-\(orientation == .portrait ? "portrait" : "landscape")"
            // 1.14.0: the iPad home is the three sections (no banner); the iPhone keeps its follow cards.
            if idiom == "ipad" {
                XCTAssertTrue(app.descendants(matching: .any)["sport.home.liveNow"].waitForExistence(timeout: 15), "Live now")
            } else {
                XCTAssertTrue(app.descendants(matching: .any).bannerTitle.waitForExistence(timeout: 15))
            }
            sleep(2)
            shot(app, "\(name)-front")
            if idiom == "ipad" { app.terminate(); continue }
            app.swipeUp(); sleep(1)
            shot(app, "\(name)-front-scrolled")
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.'")).matching(
                NSPredicate(format: "label CONTAINS 'Football' OR label CONTAINS 'Basketball'")).firstMatch
            if chip.exists { chip.tap(); sleep(3); shot(app, "\(name)-sport-page") }
            app.terminate()
        }
    }
    #endif
}
