import XCTest

// 1.11.1 (items 13-14, POPUP-MOTION-SPEC option B "Fade and grow", S16): on the iPad every centred pop-up opens in the
// one root overlay over the blurred page (6 pt blur, a 15 % scrim) and fades and grows in from its centre (from 94 %, or
// 97 % for the wide card); none slides up from the bottom. Each test opens and closes one kind of pop-up in both
// orientations, with screenshots open and mid-open (PIGTV_UI_TEST_POPUP_HOLD=100 holds the opening 100 ms in), an
// interrupted close (a tap outside the held opening), Escape and Command-. from a hardware keyboard, and Reduce Motion
// (PIGTV_UI_TEST_REDUCE_MOTION=1: a fade only). The host's state is read from its debug probe ("debug.popUp",
// PIGTV_UI_TEST_POPUP_PROBE=1). Offline fixtures, no provider. Run on the iPad Pro 13-inch (M5) and the iPad Air 11-inch
// (M4). On 1.11.0 each pop-up was its own cover (or Record a form sheet) with no host and no probe, so every test failed
// at its first probe read. Screenshots go to the attachments (and PIGTV_SCREENSHOT_DIR when set).
final class IPadPopUpMotionUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    #if os(iOS)
    private var device: String { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 1300 ? "ipad-13" : "ipad-11" }
    private let orientations: [(UIDeviceOrientation, String)] = [(.landscapeLeft, "landscape"), (.portrait, "portrait")]

    private func launch(_ screen: String, hold: Int? = nil, reduceMotion: Bool = false,
                        extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIGTV_UI_TEST_SCREEN"] = screen
        app.launchEnvironment["PIGTV_UI_TEST_APPEARANCE"] = "dark"
        app.launchEnvironment["PIGTV_UI_TEST_POPUP_PROBE"] = "1"
        if let hold { app.launchEnvironment["PIGTV_UI_TEST_POPUP_HOLD"] = String(hold) }
        if reduceMotion { app.launchEnvironment["PIGTV_UI_TEST_REDUCE_MOTION"] = "1" }
        for (key, value) in extra { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }
    #endif

    private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    #if os(iOS)
    /// #402: the screen's top band (the floating tab bar and the corner pig, y 0-120), upright in either orientation.
    private func attachTopBand(_ app: XCUIApplication, _ name: String) {
        let full = app.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = full.scale
        let size = CGSize(width: full.size.width, height: min(120, full.size.height))
        let band = UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(at: .zero) }
        let shot = XCTAttachment(image: band)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PIGTV_SCREENSHOT_DIR"], !dir.isEmpty, let png = band.pngData() {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
    #endif

    /// The host's probe: "stage=open start=0.940 scale=1.000 opacity=1.000 blur=6.000 dim=0.150 reduceMotion=0 bar=picture".
    private func probe(_ app: XCUIApplication) -> [String: String] {
        // The probe is always in the tree under PIGTV_UI_TEST_POPUP_PROBE=1 ("none" with nothing up: an empty result).
        let element = app.descendants(matching: .any)["debug.popUp"]
        // Codex fix check 4: a missing probe is never "nothing up"; only its literal "none" is.
        guard element.waitForExistence(timeout: 2) else { return ["probe": "missing"] }
        let label = element.label
        if label == "none" { return [:] }
        var values: [String: String] = [:]
        for part in label.split(separator: " ") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { values[String(pair[0])] = String(pair[1]) }
        }
        return values
    }

    private func number(_ app: XCUIApplication, _ key: String) -> Double { Double(probe(app)[key] ?? "") ?? -1 }

    /// The pop-up is up in the host, over the blurred page under a 15 % scrim, fully open.
    private func assertOpen(_ app: XCUIApplication, start: Double, _ label: String) {
        XCTAssertTrue(waitUntil(5) { self.probe(app)["stage"] == "open" },
                      "\(label): open in the pop-up host (\(probe(app)))")
        XCTAssertEqual(number(app, "start"), start, accuracy: 0.001, "\(label): grows from \(start)")
        XCTAssertEqual(number(app, "scale"), 1, accuracy: 0.001, "\(label): full size")
        XCTAssertEqual(number(app, "opacity"), 1, accuracy: 0.001, "\(label): opaque")
        if UIAccessibilityReduceTransparencyProbe.enabled {
            XCTAssertEqual(number(app, "dim"), 0.9, accuracy: 0.001, "\(label): Reduce Transparency, a solid scrim")
            XCTAssertEqual(number(app, "blur"), 0, accuracy: 0.001, "\(label): Reduce Transparency, no blur")
        } else {
            XCTAssertEqual(number(app, "dim"), 0.15, accuracy: 0.001, "\(label): S16, a 15 % scrim")
            XCTAssertEqual(number(app, "blur"), 6, accuracy: 0.001, "\(label): S16, the page blurred 6 pt")
        }
    }

    // MARK: The recording card (PadCard, medium)

    /// Open, both screenshots, closed by a tap outside; the page under it is hidden from VoiceOver meanwhile.
    @MainActor
    func testTheRecordingCardFadesAndGrowsOverTheBlurredPage() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings")
            let any = app.descendants(matching: .any)
            let row = app.buttons["recorded.card.l:r:31"] // 1.17.0: the card of a recording with nothing to play yet
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(name): the card that opens the recording card")
            row.tap()
            XCTAssertTrue(any["recording.card"].waitForExistence(timeout: 5), "\(name): the recording card")
            assertOpen(app, start: 0.94, name)
            XCTAssertEqual(any.matching(identifier: "pad.card").count, 1, "\(name): one card")
            attach(app, "1111-popup-recording-\(device)-\(name)-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recording.card"].waitForNonExistence(timeout: 5), "\(name): a tap outside closes it")
            XCTAssertTrue(any["recorded"].waitForExistence(timeout: 5), "\(name): back on the page")
            XCTAssertTrue(probe(app).isEmpty, "\(name): nothing left in the host")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Mid-open (held 100 ms in): part grown, part opaque, the backdrop part way; a tap outside then closes it from there.
    @MainActor
    func testMidOpenAndAnInterruptedClose() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings", hold: 100)
            let any = app.descendants(matching: .any)
            let row = app.buttons["recorded.card.l:r:31"] // 1.17.0: the card of a recording with nothing to play yet
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(name): the card that opens the recording card")
            row.tap()
            XCTAssertTrue(waitUntil(5) { self.probe(app)["stage"] == "held" }, "\(name): held 100 ms into its open")
            let scale = number(app, "scale"), opacity = number(app, "opacity"), dim = number(app, "dim")
            XCTAssertGreaterThan(scale, 0.94, "\(name): growing (\(scale))")
            XCTAssertLessThan(scale, 1, "\(name): not yet full size (\(scale))")
            XCTAssertGreaterThan(opacity, 0.5, "\(name): mostly opaque by 100 ms (\(opacity))")
            XCTAssertLessThan(opacity, 1, "\(name): not yet opaque (\(opacity))")
            XCTAssertGreaterThan(dim, 0, "\(name): the scrim on its way (\(dim))")
            XCTAssertLessThan(dim, 0.15, "\(name): not yet 15 % (\(dim))")
            Thread.sleep(forTimeInterval: 0.5)
            attach(app, "1111-popup-recording-\(device)-\(name)-mid-open")
            // Interrupted: a tap outside while it opens closes it from where it is.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recording.card"].waitForNonExistence(timeout: 5), "\(name): the interrupted open closes")
            XCTAssertTrue(any["recorded"].waitForExistence(timeout: 5), "\(name): back on the page")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: The booking options (pigPopUpPresentation, narrow; 1.18.0 Mock 21, was 1.17.0's wide Scheduled card)

    @MainActor
    func testTheBookingOptionsPopUpGrowsFrom94Percent() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings")
            let any = app.descendants(matching: .any)
            let link = app.buttons["recordings.section.scheduled"]
            XCTAssertTrue(link.waitForExistence(timeout: 15), "\(name): the Scheduled pill")
            link.tap()
            let row = app.buttons["scheduled.row.90"]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(name): the booking")
            row.tap()
            XCTAssertTrue(any["scheduled.options"].waitForExistence(timeout: 5), "\(name): the booking's pop-up")
            assertOpen(app, start: 0.94, name)
            attach(app, "1180-popup-booking-\(device)-\(name)-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            XCTAssertTrue(any["scheduled.options"].waitForNonExistence(timeout: 5), "\(name): a tap outside closes it")
            XCTAssertTrue(row.exists, "\(name): closing acts on nothing")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: The play choice and the hold menu (pigPopUpPresentation, narrow)

    /// 1.17.0 (Mock 14): a tap on a partly watched card opens the play choice (Resume / Start again) as a narrow pop-up
    /// in the host; Command-. closes it. Before 1.17.0 the card's Watch opened the Watch card, replacing the recording
    /// card; the page now asks straight from the card, so there is no card to replace.
    @MainActor
    func testThePlayChoiceOnAPartWatchedCardIsANarrowPopUp() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings")
            let any = app.descendants(matching: .any)
            let card = app.buttons["recorded.card.c:r:30"]
            XCTAssertTrue(card.waitForExistence(timeout: 15), "\(name): a Continue watching card (part watched)")
            card.tap()
            XCTAssertTrue(any["recorded.choice"].waitForExistence(timeout: 5), "\(name): Resume or Start again")
            assertOpen(app, start: 0.94, name)
            XCTAssertEqual(any.matching(identifier: "recorded.choice").count, 1, "\(name): one pop-up")
            attach(app, "1170-popup-recorded-choice-\(device)-\(name)-open")
            app.typeKey(".", modifierFlags: .command)
            XCTAssertTrue(any["recorded.choice"].waitForNonExistence(timeout: 5), "\(name): Command-. closes it")
            XCTAssertTrue(waitUntil(5) { self.probe(app).isEmpty }, "\(name): nothing left in the host")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// 1.17.0 (Mock 17): a hold on a card opens its menu as a narrow pop-up in the host; a tap outside closes it.
    @MainActor
    func testTheHoldMenuIsANarrowPopUp() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings")
            let any = app.descendants(matching: .any)
            let card = app.buttons["recorded.card.l:r:24"]
            XCTAssertTrue(card.waitForExistence(timeout: 15), "\(name): a library card")
            card.press(forDuration: 1.0)
            XCTAssertTrue(any["recorded.hold"].waitForExistence(timeout: 5), "\(name): the hold menu")
            assertOpen(app, start: 0.94, name)
            attach(app, "1170-popup-recorded-hold-\(device)-\(name)-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recorded.hold"].waitForNonExistence(timeout: 5), "\(name): a tap outside closes it")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: A hardware keyboard

    @MainActor
    func testEscapeAndCommandPeriodCloseIt() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings")
            let any = app.descendants(matching: .any)
            let row = app.buttons["recorded.card.l:r:31"] // 1.17.0: the card of a recording with nothing to play yet
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(name): the card that opens the recording card")
            row.tap()
            XCTAssertTrue(any["recording.card"].waitForExistence(timeout: 5), "\(name): the recording card")
            XCTAssertTrue(waitUntil(5) { self.probe(app)["stage"] == "open" }, "\(name): open")
            app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
            let escape = any["recording.card"].waitForNonExistence(timeout: 5)
            // Each key is judged on its own: if Escape left it up, a tap outside closes it before Command-. is tried.
            if !escape {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
                _ = any["recording.card"].waitForNonExistence(timeout: 5)
            }
            row.tap()
            XCTAssertTrue(any["recording.card"].waitForExistence(timeout: 5), "\(name): open again")
            XCTAssertTrue(waitUntil(5) { self.probe(app)["stage"] == "open" }, "\(name): open again")
            app.typeKey(".", modifierFlags: .command)
            let commandPeriod = any["recording.card"].waitForNonExistence(timeout: 5)
            XCTAssertTrue(commandPeriod, "\(name): Command-. closes it")
            // 1.11.1 gate (Xcode 27.3, iOS 27.0 simulator): typeKey's Escape never reaches the app, while Command-. reaches
            // the same key view (PigPopUpCloseKeys answers both, as a key command and as a raw press). Escape is checked on
            // a device; here it is reported, not gating.
            XCTExpectFailure("the simulator does not deliver typeKey Escape", strict: false) {
                XCTAssertTrue(escape, "\(name): Escape closes it")
            }
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: Reduce Motion

    /// Held 100 ms in under Reduce Motion: no scale at all, part way through its fade, the blur and dim still coming.
    @MainActor
    func testReduceMotionIsAFadeOnly() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-recordings", hold: 100, reduceMotion: true)
            let any = app.descendants(matching: .any)
            let row = app.buttons["recorded.card.l:r:31"] // 1.17.0: the card of a recording with nothing to play yet
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(name): the card that opens the recording card")
            row.tap()
            XCTAssertTrue(waitUntil(5) { self.probe(app)["stage"] == "held" }, "\(name): held")
            XCTAssertEqual(probe(app)["reduceMotion"], "1")
            XCTAssertEqual(number(app, "start"), 1, accuracy: 0.0001, "\(name): no grow")
            XCTAssertEqual(number(app, "scale"), 1, accuracy: 0.0001, "\(name): no scale mid-open")
            XCTAssertGreaterThan(number(app, "opacity"), 0, "\(name): fading in")
            XCTAssertLessThan(number(app, "opacity"), 1, "\(name): a 200 ms fade, part way")
            XCTAssertGreaterThan(number(app, "dim"), 0, "\(name): the dim stays")
            Thread.sleep(forTimeInterval: 0.5)
            attach(app, "1111-popup-recording-\(device)-\(name)-reduce-motion-mid-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(any["recording.card"].waitForNonExistence(timeout: 5), "\(name): closes")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: The Guide: the programme card, Record from it, the Category list

    @MainActor
    func testTheGuidesProgrammeCardRecordAndCategoryList() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-guide")
            let any = app.descendants(matching: .any)
            let grid = app.collectionViews["guide.grid"]
            XCTAssertTrue(grid.waitForExistence(timeout: 15), "\(name): the grid")
            sleep(1)
            let programme = grid.cells.matching(NSPredicate(format: "label CONTAINS ', '")).firstMatch
            XCTAssertTrue(programme.exists, "\(name): a programme cell")
            programme.press(forDuration: 1.2)
            XCTAssertTrue(any["card.programme.status"].waitForExistence(timeout: 5), "\(name): the programme card")
            assertOpen(app, start: 0.94, "\(name) programme card")
            attach(app, "1111-popup-programme-\(device)-\(name)-open")
            // Record from the card: Record replaces it (close, then open; never stacked), as a card, not a form sheet.
            let record = app.buttons["card.record"]
            if record.exists && record.isEnabled {
                record.tap()
                XCTAssertTrue(any["record.page"].waitForExistence(timeout: 5), "\(name): the Record pop-up")
                XCTAssertTrue(waitUntil(5) { !any["card.programme.status"].exists }, "\(name): it replaced the card")
                assertOpen(app, start: 0.94, "\(name) Record")
                // Record is not a PadCard: its identifier lands on its parts, so judge the box around them (its content,
                // inside the card's even padding): centred both ways, never a sheet up from the bottom.
                let parts = any.matching(identifier: "record.page").allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty }
                let box = parts.dropFirst().reduce(parts.first ?? .zero) { $0.union($1) }
                let window = app.windows.firstMatch.frame
                XCTAssertEqual(box.midX, window.midX, accuracy: 24, "\(name): Record is centred (\(box) in \(window))")
                XCTAssertEqual(box.midY, window.midY, accuracy: 24,
                               "\(name): centred top to bottom, not a sheet from the bottom (\(box) in \(window))")
                attach(app, "1111-popup-record-\(device)-\(name)-open")
            }
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil(5) { self.probe(app).isEmpty }, "\(name): a tap outside closes it")
            // G3: the Category list, under its button, over the blurred page.
            any["guide.category"].tap()
            XCTAssertTrue(any["guide.categories"].waitForExistence(timeout: 5), "\(name): the Category list")
            assertOpen(app, start: 0.94, "\(name) Category list")
            attach(app, "1111-popup-categories-\(device)-\(name)-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
            XCTAssertTrue(any["guide.categories"].waitForNonExistence(timeout: 5), "\(name): a tap outside closes it")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: The top bar under a pop-up (#402)

    /// #402 (S16): with the Guide's programme card up, then Record from it, the system's floating tab bar blurs with the
    /// page: its picture stands in for it inside the blurred page (the probe's `bar=picture`), and the bar is back once
    /// the pop-up has gone. Under Reduce Transparency nothing blurs (`bar=system`, the solid dim covers it). The top band
    /// is attached before, open and after for the eye check (T3): the tab bar's words sharp before and after, blurred like
    /// the page while open. Before #402 the probe had no `bar` and the band showed the bar sharp over the blurred page.
    @MainActor
    func testTheTopBarBlursWithThePageUnderAPopUp() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        let expected = UIAccessibilityReduceTransparencyProbe.enabled ? "system" : "picture"
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("tab-guide")
            let any = app.descendants(matching: .any)
            let grid = app.collectionViews["guide.grid"]
            XCTAssertTrue(grid.waitForExistence(timeout: 15), "\(name): the grid")
            sleep(1)
            attachTopBand(app, "402-topbar-\(device)-\(name)-before")
            let programme = grid.cells.matching(NSPredicate(format: "label CONTAINS ', '")).firstMatch
            XCTAssertTrue(programme.exists, "\(name): a programme cell")
            programme.press(forDuration: 1.2)
            XCTAssertTrue(any["card.programme.status"].waitForExistence(timeout: 5), "\(name): the programme card")
            assertOpen(app, start: 0.94, "\(name) programme card")
            XCTAssertEqual(probe(app)["bar"], expected, "\(name): the tab bar under the programme card (\(probe(app)))")
            attachTopBand(app, "402-topbar-\(device)-\(name)-programme-open")
            let record = app.buttons["card.record"]
            if record.exists && record.isEnabled {
                record.tap()
                XCTAssertTrue(any["record.page"].waitForExistence(timeout: 5), "\(name): the Record pop-up")
                assertOpen(app, start: 0.94, "\(name) Record")
                XCTAssertEqual(probe(app)["bar"], expected, "\(name): the tab bar under Record (\(probe(app)))")
                attachTopBand(app, "402-topbar-\(device)-\(name)-record-open")
            }
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil(5) { self.probe(app).isEmpty }, "\(name): a tap outside closes it")
            sleep(1)
            attachTopBand(app, "402-topbar-\(device)-\(name)-after")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    /// Codex review of 1.18.1 (medium, #402): turning the iPad with a pop-up up never leaves the bar's picture at the old
    /// layout's size and place: once the new layout is drawn the picture is where the bar is (the probe's `barFrame`
    /// against the bar's own frame), and after the pop-up has gone the bar is back and answers a tap.
    @MainActor
    func testTurningWithAPopUpUpKeepsTheTopBarPictureWhereTheBarIs() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        guard !UIAccessibilityReduceTransparencyProbe.enabled else { throw XCTSkip("no picture under Reduce Transparency") }
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch("tab-guide")
        let any = app.descendants(matching: .any)
        let grid = app.collectionViews["guide.grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 15))
        sleep(1)
        let programme = grid.cells.matching(NSPredicate(format: "label CONTAINS ', '")).firstMatch
        programme.press(forDuration: 1.2)
        XCTAssertTrue(any["card.programme.status"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(3) { self.probe(app)["bar"] == "picture" }, "\(probe(app))")
        // Codex round 2 (medium): two size changes close together (portrait, then back within the wait), then a third:
        // the picture still comes back once the layout has settled.
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.2)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 0.2)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitUntil(5) { self.probe(app)["bar"] == "picture" }, "pictured again after the turns: \(probe(app))")
        let drawn = (probe(app)["barFrame"] ?? "").split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(drawn.count, 4, "\(probe(app))")
        // Codex check of 662 (medium): while the picture stands in, the live bar is hidden (its tabs are not on screen).
        XCTAssertFalse(app.buttons["TV Guide"].firstMatch.isHittable, "the live bar is hidden under its picture")
        attachTopBand(app, "402-topbar-\(device)-turned-open")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        XCTAssertTrue(waitUntil(5) { self.probe(app).isEmpty }, "a tap outside closes it")
        sleep(1)
        // Mac gate (1.18.1): the bar is measured once it is back (hidden under its picture, it is not in the accessibility
        // tree). On iPadOS 26 and later the bar is the floating bar's strip (not a TabBar element): its tabs are buttons.
        // The picture holds every tab, is the strip's height (not a bigger view's), and is centred on the tabs.
        let tabs = ["Sport", "TV Guide", "Recordings", "Search", "Settings"].map { app.buttons[$0].firstMatch }
        XCTAssertTrue(tabs.allSatisfy { $0.waitForExistence(timeout: 3) && $0.isHittable }, "the bar is back and answers a tap")
        let strip = tabs.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        if drawn.count == 4 {
            let picture = CGRect(x: drawn[0], y: drawn[1], width: drawn[2], height: drawn[3])
            XCTAssertTrue(picture.insetBy(dx: -2, dy: -2).contains(strip), "the tabs \(strip) are inside the picture \(picture)")
            XCTAssertLessThanOrEqual(picture.height, strip.height + 24, "the picture is the strip, not a bigger view (\(picture))")
            // Codex check of 663 (medium): and no wider than the tabs with the capsule's edge (a window-wide parent fails)
            XCTAssertLessThanOrEqual(picture.width, strip.width + 24, "the picture is the capsule, not a wider view (\(picture))")
            XCTAssertEqual(picture.midX, strip.midX, accuracy: 4, "the picture is centred on the tabs")
        }
        tabs[2].tap()
        XCTAssertTrue(app.descendants(matching: .any)["recorded"].waitForExistence(timeout: 10), "Recordings opens from the bar")
        app.terminate()
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }

    // MARK: Sport: Choose a channel

    /// On the busy fixture (`PopUpSportFixture`: the live AFL game on two channels), Choose quality always opens.
    /// 1.14.0: the Sport home's All games link went with the redesign (its Live now list is IPadSportHomeUITests').
    @MainActor
    func testTheSportChannelCardFadesAndGrows() throws {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in orientations {
            XCUIDevice.shared.orientation = orientation
            let app = launch("front", extra: ["PIGTV_UI_TEST_PAGES_JSON": try PopUpSportFixture.pages()])
            let any = app.descendants(matching: .any)
            // The followed AFL game started last of the live follows: the first card in Live now.
            let tile = app.buttons["sport.front.game.\(PopUpSportFixture.twoChannelGame)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 15), "\(name): the live AFL game")
            // 1.12.1 (item E): the AFL game's hold menu, "Choose quality" (it replaced Watch another channel).
            tile.press(forDuration: 1.0)
            let watch = app.buttons["menu.chooseQuality"]
            XCTAssertTrue(watch.waitForExistence(timeout: 3), "\(name): two feeds on air, so Choose quality")
            watch.tap()
            XCTAssertTrue(any["pad.card"].waitForExistence(timeout: 8), "\(name): Choose quality")
            assertOpen(app, start: 0.94, "\(name) Choose quality")
            attach(app, "1111-popup-channels-\(device)-\(name)-open")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
            XCTAssertTrue(waitUntil(5) { !any["pad.card"].exists }, "\(name): a tap outside closes it")
            app.terminate()
        }
        #else
        throw XCTSkip("iPad layout only")
        #endif
    }
}

/// Whether the simulator has Reduce Transparency on (then the host draws no blur: the solid fallback).
private enum UIAccessibilityReduceTransparencyProbe {
    static var enabled: Bool {
        #if os(iOS)
        UIAccessibility.isReduceTransparencyEnabled
        #else
        false
        #endif
    }
}
