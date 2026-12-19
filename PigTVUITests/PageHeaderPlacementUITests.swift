import XCTest

// 18 Oct (app test team): the pig and the page title still sat at slightly different positions and sizes on every
// tab. Build 42 gave every tab the same PigPageHeader, but each page placed it with its own padding (0, 20, 24, 40,
// 48 pt) and its own top inset, and the Guide's taller trailing buttons re-centred the row. Cycling through the tabs,
// the title (and the pig beside it in the same row) must not move or change size. Runs on tvOS, iPad and iPhone
// (portrait), on the offline library fixture.
final class PageHeaderPlacementUITests: XCTestCase {
    @MainActor
    func testThePigAndTitleStayPutAcrossTabs() throws {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "home"
        app.launch()
        // #216 (D-44): Sport · TV Guide · Recordings · Settings; the fixture opens on Sport, as the app does.
        let tabs = ["Sport", "TV Guide", "Recordings", "Settings"]
        #if os(tvOS)
        // Build 2 (D5): the Apple TV has Search between Recordings and Settings.
        assertTheCornerPigAndContentTop(app, tabs: ["Sport", "TV Guide", "Recordings", "Search", "Settings"])
        #else
        var frames: [(String, CGRect)] = []

        func title(_ name: String) -> XCUIElement {
            app.staticTexts.matching(identifier: "page.header.title")
                .matching(NSPredicate(format: "label == %@", name)).firstMatch
        }
        func headerFrame(_ name: String) -> CGRect? {
            let element = title(name)
            guard element.waitForExistence(timeout: 15) else { return nil }
            // Let the tab's cross-fade and any first layout settle: two equal reads in a row.
            var last = element.frame
            _ = waitUntil(5) {
                Thread.sleep(forTimeInterval: 0.3)
                let now = element.frame
                defer { last = now }
                return now == last
            }
            return last
        }

        // 1.8.0 (A3): the iPad Sport home has no header row (its pig sits on the tab line); the other tabs keep theirs.
        let padSport = UIDevice.current.userInterfaceIdiom == .pad
        if padSport {
            XCTAssertTrue(app.descendants(matching: .any)["sport.pad.pig"].waitForExistence(timeout: 15), "the fixture did not open on Sport")
            XCTAssertFalse(title("Sport").exists, "A3: no header row on the iPad Sport home")
        } else {
            XCTAssertTrue(title("Sport").waitForExistence(timeout: 15), "the fixture did not open on Sport")
        }
        for (index, name) in tabs.enumerated() {
            if index == 0 && padSport { continue }
            if index > 0 {
                #if os(tvOS)
                XCUIRemote.shared.press(.right)
                #else
                // iPad draws its tabs at the top, not as a tab bar
                let tab = app.tabBars.buttons[name].firstMatch
                (tab.exists ? tab : app.buttons[name].firstMatch).tap()
                #endif
            }
            // 1.9.0 (SPEC-1.9.0, A3): the iPad Guide has no header row either; its pig is on the tab line.
            if padSport && name == "TV Guide" {
                XCTAssertTrue(app.descendants(matching: .any)["guide.category"].waitForExistence(timeout: 15), "the iPad Guide's band")
                XCTAssertTrue(app.descendants(matching: .any)["sport.pad.pig"].exists, "A3: the pig on the tab line")
                XCTAssertFalse(title(name).exists, "A3: no header row on the iPad Guide")
                continue
            }
            // 1.14.0 (found running this test on an iPad, which no Mac tier did): the iPad Recordings and Settings tabs
            // also draw the pig on the tab line (RecordingsView, SettingsView: SportPadPig) and no header row.
            if padSport {
                XCTAssertTrue(app.descendants(matching: .any)["sport.pad.pig"].waitForExistence(timeout: 15), "\(name): the pig on the tab line")
                XCTAssertFalse(title(name).exists, "\(name): no header row on the iPad")
                continue
            }
            let frame = try XCTUnwrap(headerFrame(name), "\(name): no page header title")
            frames.append((name, frame))
            print(String(format: "HEADER %@ x %.1f y %.1f h %.1f", name, frame.minX, frame.minY, frame.height))
        }
        guard let reference = frames.first?.1 else { return }
        for (name, frame) in frames.dropFirst() {
            XCTAssertEqual(frame.minX, reference.minX, accuracy: 0.5, "\(name): title x \(frame.minX), Sport \(reference.minX)")
            XCTAssertEqual(frame.minY, reference.minY, accuracy: 0.5, "\(name): title y \(frame.minY), Sport \(reference.minY)")
            XCTAssertEqual(frame.height, reference.height, accuracy: 0.5, "\(name): title height \(frame.height), Sport \(reference.height)")
        }
        #endif
    }

    #if os(tvOS)
    /// Build 2 (D2, D3): no header row on the Apple TV. Across the tabs the one corner pig stays at x 80, 66 high, centred
    /// on the tab bar, shown with the bar and naming the shown tab; the TV Guide's, Recordings' and Settings' content
    /// starts at y 140 (the Sport home's is its own suite's).
    private func assertTheCornerPigAndContentTop(_ app: XCUIApplication, tabs: [String]) {
        let corner = app.descendants(matching: .any)["page.cornerMark"]
        XCTAssertTrue(corner.waitForExistence(timeout: 15), "no corner pig")
        let bar = app.tabBars.firstMatch
        let keys = ["TV Guide": "guide", "Recordings": "recordings", "Settings": "settings"]
        var reference: CGRect?
        for (index, name) in tabs.enumerated() {
            if index > 0 { XCUIRemote.shared.press(.right) }
            XCTAssertTrue(waitUntil(10) { corner.label == name }, "the shown tab is not \(name): \(corner.label)")
            Thread.sleep(forTimeInterval: 1) // the push (0.5 s) has ended
            let frame = corner.frame
            print(String(format: "CORNER %@ x %.1f y %.1f h %.1f bar midY %.1f", name, frame.minX, frame.minY, frame.height,
                         bar.frame.midY))
            XCTAssertEqual(frame.minX, 80, accuracy: 0.5, "\(name): the pig's x")
            XCTAssertEqual(frame.height, 66, accuracy: 0.5, "\(name): the pig's height")
            XCTAssertEqual(frame.midY, bar.frame.midY, accuracy: 1, "\(name): the pig is not centred on the tab bar \(bar.frame)")
            XCTAssertEqual(corner.value as? String, "shown", "\(name): the pig is not shown with the bar")
            if let reference { XCTAssertEqual(frame, reference, "\(name): the pig moved") } else { reference = frame }
            // 1.17.0 (Mock 12): Recordings' own header is its title and the section strip, in the page's first row.
            if name != "Recordings" {
                XCTAssertFalse(app.staticTexts.matching(identifier: "page.header.title").firstMatch.exists, "\(name): a header row")
            }
            if let key = keys[name] {
                let top = app.descendants(matching: .any)["page.top.\(key)"]
                XCTAssertTrue(top.waitForExistence(timeout: 10), "\(name): no content top")
                XCTAssertEqual(top.frame.minY, 140, accuracy: 1, "\(name): the content starts at \(top.frame.minY)")
            }
        }
    }
    #endif

    /// #243 (6 Nov audit): the Sport front page (C-R, the server's `sportFront`) had no pig-and-title header on tvOS and
    /// iPad, and its date read "Friday 6 November" where the guide's reads "Fri, 6 Nov". Its header sits where the TV
    /// Guide's does, with the same date.
    @MainActor
    func testTheSportFrontPageHeaderSitsWhereTheGuidesDoes() throws {
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let fixture = try UIFixture.url("sport-front-0427.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = "front"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_F1"] = "1"
        app.launchEnvironment["PIGTV_UI_TEST_FRONT_JSON"] = try JSONSerialization.data(withJSONObject: Self.shifted(json, by: delta))
            .base64EncodedString()
        app.launch()
        #if os(tvOS)
        // Build 2 (D2): the Apple TV Sport home has no header row (no title, no date); the corner pig stands for it.
        XCTAssertTrue(app.descendants(matching: .any)["page.cornerMark"].waitForExistence(timeout: 15), "no corner pig")
        XCTAssertTrue(app.descendants(matching: .any)["sport.front"].waitForExistence(timeout: 15), "the Sport home")
        XCTAssertFalse(app.staticTexts.matching(identifier: "page.header.title").firstMatch.exists, "a page title")
        let today = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        // A Coming up card may read today's day ("Fri 18 Dec"): only a date in the header band fails.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label == %@", today)).allElementsBoundByIndex
                        .contains { $0.frame.minY < 140 - 1 }, "the header's date")
        // 1.14.0 (SPEC-sport-home.md): the home is its three columns from under the tab bar; the time is the tab bar's
        // clock (top right, every tab), never a header.
        // 1.19.0 (#426): nothing to catch up on in this fixture, so no Catch up lane; the lanes shown start there.
        XCTAssertFalse(app.descendants(matching: .any)["sport.home.catchUp"].exists, "#426: no Catch up lane")
        for column in ["liveNow", "comingUp"] {
            let section = app.descendants(matching: .any)["sport.home.\(column)"]
            XCTAssertTrue(section.waitForExistence(timeout: 10), "the \(column) column")
            XCTAssertGreaterThanOrEqual(section.frame.minY, 140 - 1, "\(column) starts under the tab bar: \(section.frame)")
        }
        let clock = app.descendants(matching: .any)["page.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the tab bar's clock")
        #else
        func title(_ name: String) -> XCUIElement {
            app.staticTexts.matching(identifier: "page.header.title").matching(NSPredicate(format: "label == %@", name)).firstMatch
        }
        let sport = title("Sport")
        if UIDevice.current.userInterfaceIdiom == .pad {
            // 1.8.0 (A3): no header row (no title, no date) on the iPad Sport home; the pig on the tab line stands for it.
            XCTAssertTrue(app.descendants(matching: .any)["sport.pad.pig"].waitForExistence(timeout: 15), "the pig on the tab line")
            XCTAssertFalse(sport.exists, "A3: no page title")
            // 1.14.0: the three-section home under it.
            XCTAssertTrue(app.descendants(matching: .any)["sport.home.liveNow"].waitForExistence(timeout: 10), "Live now")
            return
        }
        XCTAssertTrue(sport.waitForExistence(timeout: 15), "the Sport front page has the shared page header")
        let date = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        XCTAssertTrue(app.staticTexts[date].exists, "the header's date reads like the guide's: \(date)")
        let sportFrame = sport.frame
        #if os(tvOS)
        // up to the tab bar, then right to the TV Guide
        for _ in 0..<6 { XCUIRemote.shared.press(.up) }
        XCUIRemote.shared.press(.right)
        #else
        let tab = app.tabBars.buttons["TV Guide"].firstMatch
        (tab.exists ? tab : app.buttons["TV Guide"].firstMatch).tap()
        #endif
        let guide = title("TV Guide")
        XCTAssertTrue(guide.waitForExistence(timeout: 15), "the TV Guide")
        _ = waitUntil(5) { Thread.sleep(forTimeInterval: 0.3); return guide.frame.minY > 0 }
        XCTAssertEqual(guide.frame.minX, sportFrame.minX, accuracy: 0.5, "title x: Guide \(guide.frame.minX), Sport \(sportFrame.minX)")
        XCTAssertEqual(guide.frame.minY, sportFrame.minY, accuracy: 0.5, "title y: Guide \(guide.frame.minY), Sport \(sportFrame.minY)")
        XCTAssertEqual(guide.frame.height, sportFrame.height, accuracy: 0.5, "title height")
        #endif
    }

    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if ["now", "start", "end", "observedAt"].contains(key), let number = inner as? Double {
                    dict[key] = number + delta
                } else {
                    dict[key] = shifted(inner, by: delta)
                }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }
}
