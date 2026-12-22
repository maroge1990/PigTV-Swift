import XCTest

#if os(iOS)
// #298 (batch L, 11 Nov 2026): an iPhone at the largest text size: the Sport header cut "Sport" to "S…". On
// PigTVTests/Fixtures/sport-pages-d43.json (times moved to the clock), no server. Screenshots go to the attachments (T3).
final class SportFitUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }

    private func launch(arguments: [String]) throws -> XCUIApplication {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_PAGES_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launchArguments += arguments
        app.launch()
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// An iPhone at the largest text size: the Sport header's title and date and the sports' titles stay whole and on
    /// screen (before, "S… We… Sc…"). Build 2 (D7): the header has no Scores chip.
    @MainActor
    func testTheIPhoneSportHeaderAtTheLargestTextSize() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone layout only") }
        XCUIDevice.shared.orientation = .portrait
        let app = try launch(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let any = app.descendants(matching: .any)
        let title = app.staticTexts.matching(identifier: "page.header.title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the header")
        XCTAssertTrue(any["sport.front.carousel"].waitForExistence(timeout: 15), "the page")
        Thread.sleep(forTimeInterval: 1)
        attach(app, "298-iphone-ax5-header")
        let window = app.windows.firstMatch.frame
        print("WIDTH298 header title \(title.frame) window \(window)")
        XCTAssertLessThanOrEqual(title.frame.maxX, window.maxX + 0.5, "the title ends on screen")
        XCTAssertFalse(any["sport.front.scores"].exists, "build 2 (D7): no Scores chip")
        // The sports' titles further down.
        let page = app.scrollViews.containing(.any, identifier: "sport.front").firstMatch
        for step in 0..<3 {
            page.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            attach(app, "298-iphone-ax5-sections-\(step)")
        }
        for header in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sport.rail.header.'")).allElementsBoundByIndex
        where header.isHittable {
            print("WIDTH298 section \(header.identifier) \(header.frame)")
            XCTAssertLessThanOrEqual(header.frame.maxX, window.maxX + 0.5, "\(header.identifier) ends on screen")
        }
    }
}
#endif
