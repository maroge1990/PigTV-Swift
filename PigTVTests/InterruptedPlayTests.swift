#if os(iOS)
import XCTest
import AVFoundation
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import RecordingsCore

/// PigTV #627 with real plays: the notifications are posted as iOS posts them (a simulator has no phone calls).
@MainActor
final class InterruptedPlayTests: XCTestCase {
    private var server: FakePigTVServer!

    override func setUp() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        server = try FakePigTVServer()
    }

    override func tearDown() async throws { server?.http.stop() }

    private func waitFor(_ what: String, timeout: TimeInterval = 15, _ condition: () -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out after \(timeout) s waiting for \(what)", file: file, line: line)
        throw XCTSkip("timed out")
    }

    /// The call begins: iOS stops the player and says why, then tells the session.
    private func interrupt(_ player: AVPlayer, wasPlaying: Bool) async throws {
        if wasPlaying {
            player.pause()
            try await Task.sleep(for: .milliseconds(500)) // its own report, which names this test's pause, goes first
            NotificationCenter.default.post(name: AVPlayer.rateDidChangeNotification, object: player, userInfo: [
                AVPlayer.rateDidChangeReasonKey: AVPlayer.RateDidChangeReason.audioSessionInterrupted.rawValue,
            ])
        }
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
    }

    private func endInterruption() {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
        ])
    }

    private func check(_ player: AVPlayer, _ what: String) async throws {
        try await interrupt(player, wasPlaying: true)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(player.rate, 0, "\(what): control: stopped by the call")
        endInterruption()
        try await waitFor("\(what) playing on after the call") { player.rate != 0 }

        player.pause() // the viewer
        try await Task.sleep(for: .milliseconds(500))
        try await interrupt(player, wasPlaying: false)
        endInterruption()
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(player.rate, 0, "\(what): one paused before stays paused")
    }

    func testLiveTVCarriesOnAfterACall() async throws {
        let channel = Channel(rawID: "harness-call", sourceId: 1, name: "Harness", logo: nil, category: nil, now: nil, next: nil)
        let playback = PlaybackModel(channel: channel, client: try server.client())
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        try await check(playback.player, "live TV")
        playback.player.play()
        try await waitFor("playing on") { playback.player.rate != 0 }
        try await interrupt(playback.player, wasPlaying: true)
        _ = await playback.stop()
        endInterruption()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(playback.player.rate, 0, "a closed play never starts again")
    }

    func testARecordingCarriesOnAfterACall() async throws {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":4242,"title":"Harness","status":"completed","duration_sec":3600}"#.utf8))
        let playback = RecordingPlayerModel(recording: recording, client: try server.client(), fromBeginning: true)
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        try await check(playback.player, "a recording")
        await playback.stop()
    }
}
#endif
