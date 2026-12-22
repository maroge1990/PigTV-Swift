#if os(tvOS)
import XCTest
extension SportJourneysUITests {
    @MainActor
    func testProbeAPressAfterAHold() throws {
        var said: [String] = []
        continueAfterFailure = true
        defer { XCTFail(said.joined(separator: " | ")) }
        for held in [true, false] {
            let app = try launchSportHome { games, now in Self.chiefsToCome(&games, now) }
            openUpcoming(app)
            let chiefs = element(app, "sport.upcoming.row.\(JourneyGame.chiefs)"), record = element(app, "record.page")
            walk(app, to: chiefs, onPage: { $0.hasPrefix("sport.upcoming.") })
            if held {
                XCUIRemote.shared.press(.select, forDuration: 1.5)
                Thread.sleep(forTimeInterval: 1)
            }
            press(.select)
            said.append("PROBE held=\(held) first opened=\(record.waitForExistence(timeout: 5))")
            Thread.sleep(forTimeInterval: 0.5)
            press(.menu)
            said.append("PROBE held=\(held) closed=\(record.waitForNonExistence(timeout: 5)) back=\(waitUntil(5) { chiefs.hasFocus })")
            for n in 1...3 {
                Thread.sleep(forTimeInterval: 2)
                press(.select)
                let opened = record.waitForExistence(timeout: 4)
                said.append("PROBE held=\(held) later press \(n) opened=\(opened) focus=\(focusedID(app))")
                if opened { break }
            }
            app.terminate()
        }
    }
}
#endif
