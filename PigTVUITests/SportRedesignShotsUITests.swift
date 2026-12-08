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
        let clock = Date().timeIntervalSince1970 * 1000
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
        let app = try launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["sport.front.banner.title"].waitForExistence(timeout: 15), "the banner")
        sleep(2)
        shot(app, "tv-front")
        let remote = XCUIRemote.shared
        remote.press(.down); sleep(1)
        shot(app, "tv-front-buttons")
        remote.press(.down); sleep(1)
        shot(app, "tv-front-down1")
        remote.press(.down); sleep(1)
        shot(app, "tv-front-down2")
        remote.press(.left); sleep(1)
        shot(app, "tv-front-down2-left")
        remote.press(.down); sleep(1)
        shot(app, "tv-front-down3")
        remote.press(.down); sleep(1)
        shot(app, "tv-front-down4")
        // Back up to the banner's first button (never past it into the tab bar), then right past its last button or
        // session: the next follow.
        let first = any["sport.front.banner.button.0"]
        for _ in 0..<6 where !first.hasFocus { remote.press(.up); usleep(400_000) }
        XCTAssertTrue(first.hasFocus, "the banner's first button")
        let title = any["sport.front.banner.title"].firstMatch.label
        for _ in 0..<10 where any["sport.front.banner.title"].firstMatch.label == title { remote.press(.right); usleep(500_000) }
        sleep(1)
        XCTAssertNotEqual(any["sport.front.banner.title"].firstMatch.label, title, "the next follow's banner")
        shot(app, "tv-front-next-follow")
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.chip.'")).firstMatch
        if chip.waitForExistence(timeout: 5) {
            for _ in 0..<8 where !chip.hasFocus { remote.press(.down); usleep(400_000) }
            remote.press(.select); sleep(3)
            shot(app, "tv-sport-page")
        }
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
            XCTAssertTrue(app.descendants(matching: .any)["sport.front.banner.title"].waitForExistence(timeout: 15))
            sleep(2)
            shot(app, "\(name)-front")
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
