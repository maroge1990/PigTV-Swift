import XCTest
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore

/// 1.13.0 (Codex R1): Settings › Recording reads the rules even when Settings' menu row overtook the page's own read of
/// the follows (on a cold session the menu's `loadFollowsIfNeeded` can start while the page's `load` waits; the page's
/// read is then superseded and `load` returns before the rules, leaving the rows without marks and every switch inert).
@MainActor
final class SettingsRecordingLoadTests: XCTestCase {
    /// Counts the rules' reads; a read answers at once.
    private final class Owner: RecordingRuleOwner {
        let recordingStore = RecordingsStore()
        var reloads = 0
        func reloadRules() async {
            reloads += 1
            recordingStore.rulesLoaded = true
            recordingStore.rulesError = nil
        }
        func changeRule(_ choose: () -> RuleChange?) async throws -> Bool { false }
        func settlePendingRemoval(_ key: String) {}
    }

    private nonisolated static let follows = #"{"spoilerFree":false,"sports":[{"sport":"Football","leagues":["Premier League"],"teams":["Arsenal"]}]}"#

    /// The follows: the first answer waits while `hold` is true (nil: at once), the rest answer at once.
    private func server(hold: Locked<Bool>?, reads: Locked<Int>) throws -> LocalHTTPServer {
        let follows = Self.follows
        return try LocalHTTPServer { request in
            switch (request.method, request.path) {
            case ("GET", "/api/sports/follows"):
                reads.value += 1
                var answer = LocalHTTPServer.Response.json(follows)
                if reads.value == 1 { answer.held = hold }
                return answer
            default:
                return .notFound
            }
        }
    }

    private lazy var defaults = UserDefaults(suiteName: "pigtv.settingsRecordingLoad.\(UUID().uuidString)")!

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func testTheRulesAreReadWhenTheMenusReadOvertookThePages() async throws {
        let reads = Locked(0)
        let hold = Locked(true)
        let http = try server(hold: hold, reads: reads)
        defer { hold.value = false; http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let owner = Owner()
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = owner

        continueAfterFailure = false
        let done = Locked(false)
        let page = Task { await model.loadRecording(); done.value = true }
        await waitUntil { reads.value >= 1 }
        XCTAssertEqual(reads.value, 1, "the page read the follows")
        // The menu row's read starts while the page's waits, and answers first.
        await model.loadFollowsIfNeeded()
        // Codex fix check: the menu read went out while the page read was held, so the page read was superseded.
        XCTAssertEqual(reads.value, 2, "the menu did not read the follows while the page waited")
        // Codex fix check: the page read is still waiting (not timed out) and the menu read is what was applied.
        XCTAssertFalse(done.value, "the page finished before the menu overtook it")
        XCTAssertNotNil(model.follows, "the menu read was applied")
        hold.value = false
        await page.value

        XCTAssertEqual(model.follows?.sports.first?.teams, ["Arsenal"])
        XCTAssertEqual(owner.reloads, 1, "the page read the rules itself")
        XCTAssertTrue(model.rulesKnown, "the rows carry their marks and the switches work")
    }

    func testAnUnhinderedLoadReadsTheRulesOnce() async throws {
        let reads = Locked(0)
        let http = try server(hold: nil, reads: reads)
        defer { http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let owner = Owner()
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = owner

        await model.loadRecording()

        XCTAssertEqual(owner.reloads, 1, "load read them; the page does not read them again")
    }

    /// Codex R1 sign-off: an earlier failure (Scheduled's read, before Settings had any follows) does not stop the page's
    /// own read when the menu overtook its follows: a read that answers clears it and the switches work.
    func testAnEarlierRulesFailureIsReadAgainWhenTheMenuOvertookThePage() async throws {
        let reads = Locked(0)
        let hold = Locked(true)
        let http = try server(hold: hold, reads: reads)
        defer { hold.value = false; http.stop() }
        let client = APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)
        let owner = Owner()
        owner.recordingStore.rulesError = PageWords.rulesFailed
        let model = SportFollowSettingsModel(client: client, defaults: defaults)
        model.ruleOwner = owner

        continueAfterFailure = false
        let done = Locked(false)
        let page = Task { await model.loadRecording(); done.value = true }
        await waitUntil { reads.value >= 1 }
        XCTAssertEqual(reads.value, 1, "the page read the follows")
        await model.loadFollowsIfNeeded()
        // Codex fix check: the menu read went out while the page read was held, so the page read was superseded.
        XCTAssertEqual(reads.value, 2, "the menu did not read the follows while the page waited")
        // Codex fix check: the page read is still waiting (not timed out) and the menu read is what was applied.
        XCTAssertFalse(done.value, "the page finished before the menu overtook it")
        XCTAssertNotNil(model.follows, "the menu read was applied")
        hold.value = false
        await page.value

        XCTAssertEqual(owner.reloads, 1, "the page read the rules itself")
        XCTAssertNil(owner.recordingStore.rulesError, "the answer cleared the earlier failure")
        XCTAssertTrue(model.rulesKnown, "the rows carry their marks and the switches work")
    }
}
