import XCTest
@testable import PigState

/// PigTV #616: closing one player never takes the sound from the next.
final class PlayerAudioSessionTests: XCTestCase {
    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [String] = []
        func add(_ call: String) { lock.withLock { made.append(call) } }
        var all: [String] { lock.withLock { made } }
    }

    func testAPlayerClosedLateLeavesTheSoundToTheNext() async throws {
        let calls = Calls()
        let session = PlayerAudioSession(activate: { calls.add("on") }, deactivate: { calls.add("off") })
        let recording = UUID(), live = UUID()
        try await session.use(by: recording)
        try await session.use(by: live) // started while the recording's place is still being saved
        await session.letGo(by: recording)
        XCTAssertEqual(calls.all, ["on", "on"], "the live play keeps its sound")
        await session.letGo(by: live)
        XCTAssertEqual(calls.all, ["on", "on", "off"], "given back once nothing plays")
    }

    func testEachPlayerCountsOnce() async throws {
        let calls = Calls()
        let session = PlayerAudioSession(activate: { calls.add("on") }, deactivate: { calls.add("off") })
        let player = UUID()
        await session.letGo(by: player)
        XCTAssertEqual(calls.all, [], "one that never played has nothing to give back")
        try await session.use(by: player)
        try await session.use(by: player) // Try again, or after a call
        await session.letGo(by: player)
        await session.letGo(by: player)
        XCTAssertEqual(calls.all, ["on", "on", "off"])
    }

    /// Refused (a call is on): the play fails, and its close still gives the session back.
    func testARefusedSessionIsStillGivenBack() async {
        struct Refused: Error {}
        let calls = Calls()
        let session = PlayerAudioSession(activate: { throw Refused() }, deactivate: { calls.add("off") })
        let player = UUID()
        do { try await session.use(by: player); XCTFail("refused") } catch {}
        await session.letGo(by: player)
        XCTAssertEqual(calls.all, ["off"])
    }
}
