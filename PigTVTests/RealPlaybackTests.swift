import XCTest
import AVFoundation
import Combine
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI
@testable import RecordingsCore
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

/// Real playback through the app's own code (build 28). Two crashes reached
/// the TV because no test ever played a stream: the AVKit `externalMetadata`
/// category (builds 21–23) and, before it, the display-criteria wait. Here a
/// real PlaybackModel resolves against FakePigTVServer (a socket on
/// 127.0.0.1) and AVPlayer plays the bundled HLS fixture, so item creation,
/// metadata, display criteria, the KVO status/timeControlStatus observers,
/// the notification observers, client events and release all run for real.
@MainActor
final class RealPlaybackTests: XCTestCase {
    private var channelKeys: [String] = []
    override func tearDown() async throws {
        // Leave no audio-encode memory behind for the harness channels.
        let left = (UserDefaults.standard.stringArray(forKey: AudioEncodeMemory.key) ?? []).filter { !channelKeys.contains($0) }
        UserDefaults.standard.set(left, forKey: AudioEncodeMemory.key)
        channelKeys = []
        try await super.tearDown()
    }

    private func channel() -> Channel {
        let id = "harness-\(UUID().uuidString.prefix(8))"
        let channel = Channel(rawID: id, sourceId: 1, name: "Harness", logo: nil, category: nil, now: nil, next: nil)
        channelKeys.append(channel.identityKey)
        return channel
    }

    private func programmes() -> [GuideProgramme] {
        let now = Date().timeIntervalSince1970 * 1000
        return [GuideProgramme(title: "Test Card", description: "The fixture.", startTime: now - 600_000, endTime: now + 600_000),
                GuideProgramme(title: "Next Up", description: nil, startTime: now + 600_000, endTime: now + 1_800_000)]
    }

    /// A1: this device's saved-position key for a recording on `server` (account 1, as `client()` signs in).
    private static func resumeKey(_ server: FakePigTVServer, _ id: Int) -> String {
        ((try? server.client())?.localResumeKey(id)) ?? "pigtv.resume.unscoped"
    }

    private func requireFixture() throws {
        guard HLSFixture.isComplete else {
            XCTFail("The HLS fixture is missing from the test bundle: \(HLSFixture.files.filter { HLSFixture.contents[$0] == nil })")
            throw XCTSkip("no fixture")
        }
    }

    private func waitFor(_ what: String, timeout: TimeInterval = 10, _ condition: () -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out after \(timeout) s waiting for \(what)", file: file, line: line)
        throw XCTSkip("timed out")
    }

    private func itemPath(_ playback: PlaybackModel) -> String? {
        (playback.player.currentItem?.asset as? AVURLAsset)?.url.path
    }

    private func isPlaying(_ playback: PlaybackModel) -> Bool {
        playback.player.timeControlStatus == .playing && playback.player.currentItem?.status == .readyToPlay
    }

    func testFixtureIsServedOverTheLocalSocket() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let url = URL(string: server.http.baseURL + "/api/transcode/s1/master.m3u8?token=fixture")!
        let (data, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("FRAME-RATE=25.000"))
        XCTAssertTrue(text.contains("VIDEO-RANGE=SDR"))
        var ranged = URLRequest(url: URL(string: server.http.baseURL + "/api/transcode/s1/fixture-seg0.m4s")!)
        ranged.setValue("bytes=0-99", forHTTPHeaderField: "Range")
        let (part, partial) = try await URLSession.shared.data(for: ranged)
        XCTAssertEqual((partial as? HTTPURLResponse)?.statusCode, 206)
        XCTAssertEqual(part.count, 100)
        server.http.stop()
    }

    /// #37 (C-W): a viewer's pause tells the server (it keeps the stream up to 30 minutes), and so does playing again.
    func testAPausedLivePlayTellsTheServerAndSoDoesTheResume() async throws {
        try requireFixture()
        let server = try FakePigTVServer(livePause: .init { _, _ in .json(#"{"pausedUntil":1}"#) })
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.start()
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        playback.player.pause()
        try await waitFor("the pause seen") { playback.isLivePaused }
        playback.player.play()
        try await waitFor("the resume seen") { !playback.isLivePaused && self.isPlaying(playback) }
        try await waitFor("both told to the server") { server.http.requests(path: "/api/playback/s1/pause").count >= 2 }
        let asked = server.http.requests(path: "/api/playback/s1/pause").map { String(decoding: $0.body, as: UTF8.self) }
        // The pause, then the resume, first (CI's slow runner can see the 6 s fixture pause again on its own).
        XCTAssertEqual(Array(asked.prefix(2)), [#"{"paused":true}"#, #"{"paused":false}"#], "pause, then resume")
        _ = await playback.stop()
        server.http.stop()
    }

    /// #36 (Apple 174): the play-start says where its start went: the answer, ready to play, the first picture (and the
    /// display-mode switch on a television when one happens), each in ms since the play began, in order.
    func testThePlayStartCarriesItsPhases() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.start()
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        try await waitFor("the play-start sent") {
            server.http.requests(path: "/api/playback/client-event").contains { String(decoding: $0.body, as: UTF8.self).contains("play-start") }
        }
        let body = try XCTUnwrap(server.http.requests(path: "/api/playback/client-event").map(\.body)
            .first { String(decoding: $0, as: UTF8.self).contains("play-start") })
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let phases = try XCTUnwrap(json["phases"] as? [String: Double], "phases sent")
        let resolve = try XCTUnwrap(phases["resolveMs"]), ready = try XCTUnwrap(phases["readyMs"]), frame = try XCTUnwrap(phases["frameMs"])
        XCTAssertLessThanOrEqual(resolve, ready, "the answer before the item was ready")
        XCTAssertLessThanOrEqual(ready, frame, "ready before the first picture")
        XCTAssertEqual(frame, try XCTUnwrap(json["totalMs"] as? Double), accuracy: 0.001, "the first picture is the total")
        _ = await playback.stop()
        server.http.stop()
    }

    /// Apple 175 (174 Codex round 1): a display-mode switch that ends before this play asked for one (a previous player
    /// handing the display back while the new resolve is pending) is not this play's.
    func testAModeSwitchEndingBeforeThePlayAskedIsNotCounted() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.start()
        // switches ending from the press until the item is installed (the resolve pending): none of them is this play's
        let deadline = Date().addingTimeInterval(10)
        while playback.player.currentItem == nil, Date() < deadline {
            NotificationCenter.default.post(name: Notification.Name("AVDisplayManagerModeSwitchEndNotification"), object: nil)
            try await Task.sleep(for: .milliseconds(10))
        }
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        let phases = playback.startPhases(frameMs: nil)
        XCTAssertNotNil(phases.readyMs)
        XCTAssertNil(phases.modeMs, "the earlier switch is not counted")
        _ = await playback.stop()
        server.http.stop()
    }

    /// #239 (Apple 172): the conflict poll asked the server every 5 s whatever the app was doing; it now rests while the
    /// scene is not active, and asks again once it is.
    func testTheConflictPollRestsWhileTheAppIsNotActive() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.conflictInterval = .milliseconds(100)
        playback.start()
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        try await waitFor("the poll running") { server.http.requests(path: "/api/playback/conflict").count >= 2 }
        playback.sceneActive = false
        try await Task.sleep(for: .milliseconds(250)) // one request may already be on its way
        let resting = server.http.requests(path: "/api/playback/conflict").count
        try await Task.sleep(for: .milliseconds(1_000))
        XCTAssertEqual(server.http.requests(path: "/api/playback/conflict").count, resting, "no request while not active")
        playback.sceneActive = true
        try await waitFor("the poll back") { server.http.requests(path: "/api/playback/conflict").count >= resting + 2 }
        _ = await playback.stop()
        server.http.stop()
    }

    /// Apple 157 (156 Codex round 1, high): pause and resume were sent by separate tasks, so a slow "paused" could reach
    /// the server after the "resumed" that followed it, leaving a playing stream paused there. One sender now: the
    /// resume goes only once the pause has been answered.
    func testAResumeIsSentOnlyAfterTheSlowPauseIsAnswered() async throws {
        try requireFixture()
        let times = Locked<[(String, Date)]>([])
        let server = try FakePigTVServer(livePause: .init { n, body in
            times.value.append((body, Date()))
            var answer = LocalHTTPServer.Response.json(#"{"pausedUntil":1}"#)
            if n == 1 { answer.delay = 1.5 }
            return answer
        })
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.start()
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        playback.player.pause()
        try await waitFor("the pause seen") { playback.isLivePaused }
        playback.player.play()
        try await waitFor("both sent", timeout: 6) { times.value.count == 2 }
        let sent = times.value
        XCTAssertEqual(sent.map(\.0), [#"{"paused":true}"#, #"{"paused":false}"#])
        XCTAssertGreaterThanOrEqual(sent[1].1.timeIntervalSince(sent[0].1), 1.4, "the resume waited for the pause's answer")
        _ = await playback.stop()
        server.http.stop()
    }

    /// Apple 158 (157 Codex round 2, medium): a resume the server did not take (a 500) was counted as sent, leaving a
    /// playing stream paused on the server. It is sent again until the server has it.
    func testAFailedResumeIsSentAgain() async throws {
        try requireFixture()
        let bodies = Locked<[String]>([])
        let server = try FakePigTVServer(livePause: .init { n, body in
            bodies.value.append(body)
            return n == 2 ? .json(#"{"error":"busy"}"#, status: 500) : .json(#"{"pausedUntil":null}"#)
        })
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        playback.start()
        try await waitFor("playing", timeout: 12) { self.isPlaying(playback) && playback.hasPlayed }
        playback.player.pause()
        try await waitFor("the pause seen") { playback.isLivePaused }
        playback.player.play()
        try await waitFor("the resume sent again", timeout: 6) { bodies.value.count >= 3 }
        XCTAssertEqual(Array(bodies.value.prefix(3)), [#"{"paused":true}"#, #"{"paused":false}"#, #"{"paused":false}"#])
        _ = await playback.stop()
        server.http.stop()
    }

    /// The whole live start: resolve → item → ready → AVPlayer actually
    /// playing → play-start event → stop releases the session.
    func testLiveChannelReallyPlays() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client(), programmes: programmes())
        let began = Date()
        playback.start()
        try await waitFor("ready") { playback.ready }
        XCTAssertLessThan(Date().timeIntervalSince(began), 3, "nothing may wait before the item is installed")
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/master.m3u8")
        // #7 (D-36, build 72): no fixed 30 s hold from the start; the play builds it at 0.97x with the pitch kept.
        XCTAssertNotEqual(playback.player.currentItem?.configuredTimeOffsetFromLive.seconds, 30, "no fixed hold")
        XCTAssertEqual(playback.player.currentItem?.audioTimePitchAlgorithm, .timeDomain)
        XCTAssertTrue(playback.catchingUp)
        XCTAssertEqual(playback.player.defaultRate, LiveCatchUp.slowRate)
        #if os(tvOS)
        XCTAssertNotNil(playback.displayCriteria, "criteria come from the resolve decision's fps")
        #endif
        try await waitFor("AVPlayer .playing") { isPlaying(playback) }
        try await waitFor("the picture's clock to move") { playback.player.currentTime().seconds > 0.5 }
        // The fixture is a 6 s playlist that ends: no hold to build, so it goes to 1.0 (its own 2 s timer).
        try await waitFor("a source that ends plays at 1.0") { !playback.catchingUp && playback.player.defaultRate == 1 }
        XCTAssertNil(playback.error)
        // The timeControlStatus KVO observer fired and reported the start.
        try await waitFor("play-start event") { server.clientEvents().contains("play-start") }
        let body = try XCTUnwrap(server.resolveBodies().first)
        XCTAssertEqual(body["force"] as? Bool, false)
        XCTAssertNil(body["audioEncode"])
        let warning = await playback.stop()
        XCTAssertNil(warning)
        XCTAssertNil(playback.player.currentItem)
        XCTAssertEqual(server.http.requests(path: "/api/playback/s1", method: "DELETE").count, 1, "the session is released")
        server.http.stop()
    }

    /// Exiting holds the screen until release completes. Clearing the item must
    /// not make that screen present its initial tuning card again.
    func testStoppingAPlayingStreamNeverReturnsToTuning() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.start()
        try await waitFor("playing before exit") { isPlaying(playback) }
        var returnedToTuning = false
        let observation = playback.$ready.dropFirst().sink { ready in
            if !ready && !playback.stopping { returnedToTuning = true }
        }
        _ = await playback.stop()
        XCTAssertFalse(returnedToTuning, "stop must publish its closing state before clearing ready")
        XCTAssertTrue(playback.stopping)
        XCTAssertFalse(playback.ready)
        XCTAssertNil(playback.player.currentItem)
        XCTAssertEqual(server.http.requests(path: "/api/playback/s1", method: "DELETE").count, 1)
        withExtendedLifetime(observation) {}
        server.http.stop()
    }

    /// Build 57 (Codex review of 56): the 30 s hold applies to live playlists only. On a source that ends
    /// (the fixture is a 6 s VOD), a forward skip near the end goes to the end, never back by the offset.
    func testForwardSkipOnAFiniteSourceNeverMovesBack() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.start()
        try await waitFor("AVPlayer .playing") { isPlaying(playback) }
        try await waitFor("a seekable window") { playback.seekWindow() != nil }
        try await waitFor("past 1 s") { playback.player.currentTime().seconds > 1 }
        XCTAssertEqual(playback.seekWindow()?.live, false, "a VOD playlist is not live")
        let before = playback.player.currentTime().seconds
        playback.skip(15)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertGreaterThanOrEqual(playback.player.currentTime().seconds, before, "not jumped back by the live offset")
        _ = await playback.stop()
        server.http.stop()
    }

    /// A decision without a usable frame rate: the asset's display criteria
    /// load in the background (the build 27 path), and playback never waits.
    func testPlaysWithoutFrameRateInTheDecision() async throws {
        try requireFixture()
        let server = try FakePigTVServer { count, _ in FakePigTVServer.decision(session: "s\(count)", playlist: "stream.m3u8", fps: nil) }
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.start()
        try await waitFor("AVPlayer .playing") { isPlaying(playback) }
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/stream.m3u8")
        XCTAssertNil(playback.error)
        _ = await playback.stop()
        server.http.stop()
    }

    /// -11868 (no compatible alternates): a VIDEO-RANGE=PQ master on a
    /// display that cannot show it. When the simulator refuses the PQ variant,
    /// the model must fall back to the same session's stream.m3u8 and play.
    /// Skipped when this simulator plays the PQ variant anyway.
    func testNoCompatibleAlternatesFallsBackToTheStreamPlaylist() async throws {
        try requireFixture()
        let server = try FakePigTVServer { count, _ in FakePigTVServer.decision(session: "pq\(count)", videoRange: "PQ") }
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.start()
        try await waitFor("ready") { playback.ready }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !isPlaying(playback), playback.error == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        if itemPath(playback) == "/api/transcode/pq1/master.m3u8", isPlaying(playback) {
            _ = await playback.stop()
            server.http.stop()
            throw XCTSkip("This simulator plays the PQ variant, so -11868 cannot be triggered here.")
        }
        XCTAssertNil(playback.error, "the fallback should have recovered: \(playback.error ?? "")")
        XCTAssertEqual(itemPath(playback), "/api/transcode/pq1/stream.m3u8")
        try await waitFor("AVPlayer .playing on stream.m3u8") { isPlaying(playback) }
        XCTAssertEqual(server.resolves.count, 1, "the fallback needs no new resolve")
        // It really was -11868, reported by the item's status KVO observer.
        let errors = server.http.requests(path: "/api/playback/client-event", method: "POST")
            .compactMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] }
            .filter { $0["event"] as? String == "media-error" }
        XCTAssertEqual(errors.first?["code"] as? Int, PlaybackFallback.noCompatibleAlternates)
        _ = await playback.stop()
        server.http.stop()
    }

    /// 'fmt?' (copied audio the device cannot decode) cannot be produced by
    /// this fixture, so the failure is synthetic; everything after it is real:
    /// release, a second resolve with audioEncode, a real item that plays.
    func testAudioEncodeFallbackResolvesAgainAndPlays() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let channel = channel()
        let playback = PlaybackModel(channel: channel, client: try server.client())
        playback.start()
        try await waitFor("first stream playing") { isPlaying(playback) }
        let fmt = [PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11800),
                   PlayerErrorCode(domain: NSOSStatusErrorDomain, code: PlaybackFallback.unsupportedAudioFormat)]
        playback.playbackFailed(detail: "Synthetic 'fmt?'", codeName: AVFoundationErrorDomain, code: -11800, errorCodes: fmt)
        try await waitFor("second resolve") { server.resolves.count == 2 }
        let bodies = server.resolveBodies()
        XCTAssertNil(bodies[0]["audioEncode"])
        XCTAssertEqual(bodies[1]["audioEncode"] as? Bool, true)
        XCTAssertEqual(bodies[1]["force"] as? Bool, false)
        XCTAssertEqual(server.http.requests(path: "/api/playback/s1", method: "DELETE").count, 1, "the failed session is released first")
        try await waitFor("second stream playing") { itemPath(playback) == "/api/transcode/s2/master.m3u8" && isPlaying(playback) }
        XCTAssertNil(playback.error)
        XCTAssertTrue(AudioEncodeMemory.contains(channel.identityKey))
        _ = await playback.stop()
        server.http.stop()
    }

    private func harnessRecording() throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":4242,"title":"Harness","status":"completed","duration_sec":3600}"#.utf8))
    }

    private static let oneBreak = #"{"status":"completed","markers":[{"id":1,"startMs":1000,"endMs":2000,"type":"ad"}]}"#

    /// Audit R07: a markers request that takes 10 s must not delay the picture,
    /// and once the 3 s budget is spent there are simply no breaks.
    func testRecordingStartsWhileMarkersAreStillHanging() async throws {
        try requireFixture()
        let server = try FakePigTVServer(markers: .init(status: 200, contentType: "application/json",
                                                        body: Data(Self.oneBreak.utf8), delay: 10))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        let began = Date()
        playback.start()
        try await waitFor("the recording to play", timeout: 6) { playback.hasPlayed }
        let toPlay = Date().timeIntervalSince(began)
        print("R07 timing: playing after \(String(format: "%.2f", toPlay)) s with markers delayed 10 s")
        XCTAssertLessThan(toPlay, 3, "markers held the picture back")
        XCTAssertTrue(playback.ready)
        XCTAssertTrue(playback.breaks.isEmpty)
        try await Task.sleep(for: .seconds(3.5))
        XCTAssertTrue(playback.breaks.isEmpty, "markers past the budget are ignored")
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// Markers that arrive after playback began are still applied.
    func testLateMarkersAreStillApplied() async throws {
        try requireFixture()
        let server = try FakePigTVServer(markers: .init(status: 200, contentType: "application/json",
                                                        body: Data(Self.oneBreak.utf8), delay: 2))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        playback.autoSkip = false
        let began = Date()
        playback.start()
        try await waitFor("the recording to play") { playback.hasPlayed }
        let toPlay = Date().timeIntervalSince(began)
        print("R07 timing: playing after \(String(format: "%.2f", toPlay)) s with markers delayed 2 s")
        XCTAssertLessThan(toPlay, 2, "playback waited for the markers")
        XCTAssertTrue(playback.breaks.isEmpty, "markers cannot have arrived yet")
        try await waitFor("the late markers", timeout: 6) { playback.breaks.count == 1 }
        await playback.stop()
        server.http.stop()
    }

    /// A failing markers endpoint still plays, with no breaks.
    func testRecordingPlaysWhenMarkersFail() async throws {
        try requireFixture()
        let server = try FakePigTVServer(markers: .json(#"{"error":"boom"}"#, status: 500))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        playback.start()
        try await waitFor("the recording to play") { playback.hasPlayed }
        XCTAssertTrue(playback.breaks.isEmpty)
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// Cancelling (Back) before the markers arrive installs nothing late.
    func testStopBeforeMarkersArriveInstallsNothing() async throws {
        try requireFixture()
        let server = try FakePigTVServer(markers: .init(status: 200, contentType: "application/json",
                                                        body: Data(Self.oneBreak.utf8), delay: 1))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        playback.start()
        await playback.stop()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertTrue(playback.breaks.isEmpty)
        XCTAssertNil(playback.player.currentItem)
        XCTAssertFalse(playback.ready)
        server.http.stop()
    }

    /// A recording (C-E HLS answer) through RecordingPlayerModel: the item
    /// status KVO observer and the periodic time observer (main queue,
    /// MainActor.assumeIsolated) both run; the time observer notices the
    /// fixture's 1–2 s ad break.
    func testRecordingReallyPlaysAndTheTimeObserverTicks() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":4242,"title":"Harness","status":"completed","duration_sec":3600}"#.utf8))
        let autoSkip = UserDefaults.standard.object(forKey: "pigtv.recordings.autoSkip")
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer {
            UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
            UserDefaults.standard.set(autoSkip, forKey: "pigtv.recordings.autoSkip")
        }
        let playback = RecordingPlayerModel(recording: recording, client: try server.client())
        playback.autoSkip = false
        playback.start()
        try await waitFor("recording ready") { playback.ready }
        // Raw AVPlayer state can lead the KVO callback's hop to the main actor.
        // Wait for the model's published state too, using the same bounded deadline.
        try await waitFor("recording playing and observed by the model") {
            playback.hasPlayed && playback.player.timeControlStatus == .playing
                && playback.player.currentItem?.status == .readyToPlay
        }
        try await waitFor("the break markers") { playback.breaks.count == 1 }
        XCTAssertTrue(playback.hasPlayed)
        try await waitFor("the periodic observer to see the break") { playback.inBreak != nil }
        XCTAssertNotNil(playback.timeline())
        XCTAssertNil(playback.error)
        await playback.stop()
        XCTAssertNil(playback.player.currentItem)
        server.http.stop()
    }

    // MARK: iPad offline downloads

    /// The fixture's init segment and media segments, end to end: a fragmented MP4 file, as a downloaded recording is.
    private func downloadedFile() throws -> URL {
        let parts = ["fixture-init.mp4", "fixture-seg0.m4s", "fixture-seg1.m4s", "fixture-seg2.m4s"]
        let data = parts.compactMap { HLSFixture.contents[$0] }.reduce(Data(), +)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("download-\(UUID().uuidString).mp4")
        try data.write(to: file)
        return file
    }

    /// A downloaded recording plays its file on this device: nothing is prepared or fetched from the server, the saved
    /// markers are its breaks, and its position is still asked for and saved (signed in, online).
    func testADownloadedRecordingPlaysItsFileWithItsSavedBreaks() async throws {
        try requireFixture()
        let server = try FakePigTVServer(markers: .init(status: 500, contentType: "application/json", body: Data("{}".utf8)))
        let file = try downloadedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let markers = try JSONDecoder().decode([CommercialBreak].self, from: Data(#"[{"id":9,"startMs":1000,"endMs":2000,"type":"ad"}]"#.utf8))
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(),
                                            download: RecordingOfflineMedia(file: file, markers: markers))
        playback.autoSkip = false
        playback.start()
        try await waitFor("the downloaded file to play") { playback.hasPlayed && playback.player.timeControlStatus == .playing }
        XCTAssertEqual((playback.player.currentItem?.asset as? AVURLAsset)?.url, file)
        XCTAssertEqual(playback.breaks.map(\.id), [9], "the saved breaks, not the server's")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/playback").isEmpty, "nothing prepared on the server")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/markers").isEmpty)
        XCTAssertEqual(server.http.requests(path: "/api/recordings/4242/position", method: "GET").count, 1)
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// From the Offline screen: the file plays with this device's saved position offered, and the server is never asked
    /// anything (no position, no saves).
    func testAnOfflinePlayAsksTheServerNothing() async throws {
        try requireFixture()
        let failPuts = Locked(true)
        let server = try FakePigTVServer(
            position: .init(status: 200, contentType: "application/json", body: Data(#"{"position_sec":100,"watched":false}"#.utf8)),
            routes: .init(answer: { request in
                guard request.method == "PUT", request.path == "/api/recordings/4242/position" else { return nil }
                return failPuts.value ? .json(#"{"error":"down"}"#, status: 500) : .json("{}")
            }))
        let file = try downloadedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let key = Self.resumeKey(server, 4242)
        UserDefaults.standard.set(30.0, forKey: key)
        UserDefaults.standard.removeObject(forKey: RecordingResume.offlineKey(key))
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: RecordingResume.offlineKey(key))
        }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(),
                                            download: RecordingOfflineMedia(file: file, markers: [], offline: true))
        playback.start()
        try await waitFor("the resume question", timeout: 8) { playback.resumePrompt != nil }
        XCTAssertEqual(playback.resumePrompt, 30, "this device's position, not the server's")
        playback.chooseResume(false)
        try await waitFor("the offline file to play") { playback.hasPlayed }
        try await Task.sleep(for: .seconds(1.5))
        await playback.stop()
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/position").isEmpty, "never asked or saved")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/playback").isEmpty)
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/markers").isEmpty)
        // Codex review of 412 (M6): the offline position waits for the next signed-in play, which offers it over the
        // server's (100) and sends it.
        XCTAssertNotNil(RecordingResume.pending(key), "kept for the server")
        RecordingResume.setPending(40, resumeKey: key) // as if watched offline for 40 s

        // Codex final check of 419 (M6): the server refuses the send; the viewer starts over and closes while this play's
        // own saves fail too. Nothing is lost: what is kept for the server is the newest position.
        let failing = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(),
                                           download: RecordingOfflineMedia(file: file, markers: []))
        failing.start()
        try await waitFor("the resume question online", timeout: 8) { failing.resumePrompt != nil }
        XCTAssertEqual(failing.resumePrompt, 40, "the offline position, not the server's older one")
        try await waitFor("the offline position sent (and refused)", timeout: 8) {
            !self.server(server, putsTo: "/api/recordings/4242/position").isEmpty
        }
        failing.chooseResume(false) // Start over
        try await waitFor("the file to play from the start") { failing.hasPlayed }
        try await Task.sleep(for: .seconds(1.5))
        await failing.stop()
        // Codex round 5 of #374: a downloaded recording played signed in keeps its own latest position too while its sends
        // fail (it plays from the file with no connection): the newest position is the one kept, never lost.
        let kept = try XCTUnwrap(RecordingResume.pending(key), "a refused send keeps a position for the server")
        XCTAssertLessThan(kept.position, 40, "this play's own, newer than the offline 40 it started over from")
        XCTAssertEqual(UserDefaults.standard.double(forKey: key), kept.position, accuracy: 0.01)

        // The next signed-in play, with the server answering: the kept position is sent, then settled.
        failPuts.value = false
        let sentBefore = self.server(server, putsTo: "/api/recordings/4242/position").count
        let online = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(),
                                          download: RecordingOfflineMedia(file: file, markers: []))
        online.start()
        try await waitFor("the kept position taken by the server", timeout: 8) {
            !self.server(server, putsTo: "/api/recordings/4242/position").dropFirst(sentBefore).isEmpty
        }
        let first = try XCTUnwrap(self.server(server, putsTo: "/api/recordings/4242/position").dropFirst(sentBefore).first)
        XCTAssertFalse(String(decoding: first.body, as: UTF8.self).contains(#""position_sec":40}"#), "never the older 40")
        await online.stop()
        server.http.stop()
    }

    /// Codex sign-off of the #374 fixes: the offline position's send and this play's own sends go one at a time, the
    /// offline one first, so a slow offline send can never land after (and undo) a newer position of this play.
    func testASlowOfflineSendNeverLandsAfterThePlaysOwnPosition() async throws {
        try requireFixture()
        let arrivals = Locked<[(body: String, at: Date)]>([])
        let server = try FakePigTVServer(
            position: .init(status: 200, contentType: "application/json", body: Data(#"{"position_sec":100,"watched":false}"#.utf8)),
            routes: .init(answer: { request in
                guard request.method == "PUT", request.path == "/api/recordings/4242/position" else { return nil }
                let body = String(decoding: request.body, as: UTF8.self)
                arrivals.value.append((body, Date()))
                var answer = LocalHTTPServer.Response.json("{}")
                if body.contains(#""position_sec":40}"#) { answer.delay = 2 } // the offline send is slow
                return answer
            }))
        let file = try downloadedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let key = Self.resumeKey(server, 4242)
        UserDefaults.standard.set(40.0, forKey: key)
        RecordingResume.setPending(40, resumeKey: key)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: RecordingResume.offlineKey(key))
        }
        let online = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(),
                                          download: RecordingOfflineMedia(file: file, markers: []))
        online.start()
        try await waitFor("the resume question", timeout: 8) { online.resumePrompt != nil }
        online.chooseResume(false) // Start over: this play's own positions are newer than the offline 40
        try await waitFor("the file to play") { online.hasPlayed }
        try await Task.sleep(for: .seconds(1.5))
        await online.stop()
        let puts = arrivals.value
        let offline = try XCTUnwrap(puts.firstIndex { $0.body.contains(#""position_sec":40}"#) }, "the offline position sent")
        XCTAssertEqual(offline, 0, "the offline position goes first")
        XCTAssertGreaterThan(puts.count, 1, "this play's own position sent too")
        for later in puts.dropFirst() {
            XCTAssertGreaterThanOrEqual(later.at.timeIntervalSince(puts[0].at), 1.9, "sent only once the offline send was answered")
        }
        XCTAssertFalse(puts.last?.body.contains(#""position_sec":40}"#) ?? true, "the last position the server took is this play's")
        server.http.stop()
    }

    private func server(_ server: FakePigTVServer, putsTo path: String) -> [LocalHTTPServer.Request] {
        server.http.requests(path: path, method: "PUT")
    }

    // MARK: C-L watch a recording from its start while it records (server 0218)

    private static let liveWatch = #"{"url":"/api/recordings/4243/master.m3u8","container":"hls","recording":true,"videoRange":"SDR","fps":"25/1","durationSec":6}"#

    /// 1.5.0 (R4): Resume chosen on the card before the player: it plays from that position with no question of its own
    /// and never asks the server where it was (the server's 100 s would otherwise be offered). Before: the player always
    /// asked again.
    func testResumeFromTheCardPlaysThereWithoutAsking() async throws {
        try requireFixture()
        let server = try FakePigTVServer(
            position: .init(status: 200, contentType: "application/json", body: Data(#"{"position_sec":100,"watched":false}"#.utf8)))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(), resumeAt: 3)
        playback.autoSkip = false
        playback.start()
        try await waitFor("the recording to play from the card's position", timeout: 8) { playback.hasPlayed }
        XCTAssertNil(playback.resumePrompt, "the card already asked")
        // The fixture's segments are 2 s: a seek to 3 s lands on the 2 s keyframe (the Mac gate, 13 Dec); one from the
        // start is near 0 at its first picture.
        XCTAssertGreaterThanOrEqual(playback.player.currentTime().seconds, 1.9, "it did not carry on from the card's position")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4242/position", method: "GET").isEmpty,
                      "the position was asked for again")
        await playback.stop()
        server.http.stop()
    }

    /// #541's fake: a recording whose media (not its playlist) never arrives while `held`; each held ask waits 120 s. While
    /// `broken` its playlist is refused, so the player itself fails.
    private func heldMediaServer(_ held: Locked<Bool>, broken: Locked<Bool> = Locked(false), position: LocalHTTPServer.Response? = nil,
                                 watch: (@Sendable (Int) -> LocalHTTPServer.Response)? = nil) throws -> FakePigTVServer {
        try FakePigTVServer(watch: watch, position: position, routes: .init(answer: { request in
            if broken.value, request.path.hasPrefix("/api/recordings/"), request.path.hasSuffix(".m3u8") { return .notFound }
            guard held.value, request.path.hasPrefix("/api/recordings/"), let name = request.path.split(separator: "/").last.map(String.init),
                  !name.hasSuffix(".m3u8"), let data = HLSFixture.contents[name] else { return nil }
            return .init(status: 200, contentType: HLSFixture.contentType(name), body: data, delay: 120)
        }))
    }

    /// #541: a recording that never starts (its media never arrives, the player reports nothing) stayed on "Loading
    /// recording…" for ever. Now it ends in an error, and Try again plays from the position the viewer had chosen,
    /// without asking again.
    func testARecordingThatNeverStartsOffersTryAgainAndCarriesOnThere() async throws {
        try requireFixture()
        let held = Locked(true)
        let broken = Locked(false)
        let server = try heldMediaServer(held, broken: broken, position: .json(#"{"position_sec":100,"watched":false}"#))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        // The server's 100 s is asked about; the viewer starts over, so Try again must not go to it or ask again.
        let playback = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the resume question") { playback.resumePrompt != nil }
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertNil(playback.error, "the viewer's thinking time is not the recording's")
        playback.chooseResume(false)
        try await waitFor("the error", timeout: 10) { playback.error != nil }
        XCTAssertTrue(playback.canRetry)
        XCTAssertFalse(playback.hasPlayed)
        // The first Try again reaches the player and fails there: the choice still holds for the next.
        playback.startTimeout = 30
        broken.value = true
        playback.retry()
        try await waitFor("the player's own failure", timeout: 15) { playback.error != nil || playback.resumePrompt != nil }
        XCTAssertNil(playback.resumePrompt, "it was already answered")
        try await waitFor("Try again") { playback.canRetry }
        broken.value = false
        held.value = false
        playback.retry()
        try await waitFor("the recording to play after Try again", timeout: 15) { playback.hasPlayed || playback.resumePrompt != nil }
        XCTAssertNil(playback.resumePrompt, "it was already answered")
        XCTAssertNil(playback.error)
        XCTAssertLessThan(playback.player.currentTime().seconds, 2.5, "from the start, as chosen")
        await playback.stop()

        // Resume chosen from the question: its seek waits for the media, and is timed though nothing has played yet.
        held.value = true
        let asked = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        asked.startTimeout = 2
        asked.start()
        try await waitFor("the second resume question") { asked.resumePrompt != nil }
        asked.chooseResume(true)
        try await waitFor("the error after Resume", timeout: 10) { asked.error != nil }
        XCTAssertTrue(asked.canRetry)
        await asked.stop()

        // Resume chosen on the card (3 s: the fixture's keyframe before it is at 2 s): the seek itself waits for the media
        // and is still waiting at the time limit. The place kept so far (4.5 s) is not replaced by one never watched.
        held.value = true
        let key = Self.resumeKey(server, 4242)
        UserDefaults.standard.set(4.5, forKey: key)
        let sent = self.server(server, putsTo: "/api/recordings/4242/position").count
        let resumed = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(), resumeAt: 3)
        resumed.autoSkip = false
        resumed.startTimeout = 2
        resumed.start()
        try await waitFor("the error of the resumed one", timeout: 10) { resumed.error != nil }
        XCTAssertTrue(resumed.canRetry)
        XCTAssertNil(resumed.player.currentItem, "that start is over, its seek with it")
        XCTAssertEqual(UserDefaults.standard.double(forKey: key), 4.5, "nothing was watched")
        XCTAssertEqual(self.server(server, putsTo: "/api/recordings/4242/position").count, sent, "nor told to the server")
        held.value = false
        resumed.startTimeout = 30
        resumed.retry()
        try await waitFor("the resumed one to play", timeout: 15) { resumed.hasPlayed }
        XCTAssertGreaterThanOrEqual(resumed.player.currentTime().seconds, 1.9, "it carries on where it was to begin")
        await resumed.stop()
        server.http.stop()
    }

    /// TRIAL ONLY: how often a pause made as the time runs out is not seen, and what the player's rate did.
    func testDiagLatePause() async throws {
        try requireFixture()
        let held = Locked(true)
        let server = try heldMediaServer(held)
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        var failed = [0, 0]
        for n in 0..<60 {
            let settle = 0
            UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
            let late = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
            late.startTimeout = 2
            let began = Date()
            var seen: [String] = []
            func note(_ what: String) {
                seen.append(String(format: "%.3f %@ rate %.0f status %d", Date().timeIntervalSince(began), what, late.player.rate,
                                   late.player.timeControlStatus.rawValue))
            }
            late.start()
            try await waitFor("the player to be handed the recording") { late.ready }
            note("ready")
            if settle == 1 {
                try await waitFor("waiting") { late.player.timeControlStatus == .waitingToPlayAtSpecifiedRate }
                try await Task.sleep(for: .milliseconds(300))
            }
            usleep(2_500_000)
            note("held")
            late.pause()
            note("paused")
            for _ in 0..<40 {
                await Task.yield()
                note(late.error == nil ? "-" : "ERROR")
                if late.error != nil { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            if late.error != nil { failed[settle] += 1 }
            var short: [String] = []
            for line in seen where short.last?.split(separator: " ", maxSplits: 1).last != line.split(separator: " ", maxSplits: 1).last { short.append(line) }
            if late.error != nil || n < 4 { print("DIAG \(n) settle \(settle): " + short.joined(separator: " | ")) }
            await late.stop()
        }
        print("DIAG SUM failed without settling \(failed[0]) of 60, with \(failed[1]) of 60")
        server.http.stop()
    }

    /// #541: a pause before the first picture is the viewer's and is not timed; playing on begins the wait again. Once a
    /// recording has played, no start wait is left to end it.
    func testTheStartWaitFollowsThePlayer() async throws {
        try requireFixture()
        let held = Locked(true)
        let server = try heldMediaServer(held)
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        let paused = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        paused.startTimeout = 3
        paused.start()
        try await waitFor("the player to be handed the recording") { paused.ready }
        paused.pause()
        try await Task.sleep(for: .seconds(4.5))
        XCTAssertNil(paused.error, "a pause is not timed")
        paused.play()
        try await waitFor("the error once it is to play again", timeout: 10) { paused.error != nil }
        await paused.stop()
        XCTAssertTrue(self.server(server, putsTo: "/api/recordings/4242/position").isEmpty, "closing it saves no place either")

        // Paused as the time runs out: the main thread is held past the limit, so the end of the wait is already queued
        // when the pause is made and runs before the player's report of it.
        let late = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        late.startTimeout = 2
        late.start()
        try await waitFor("the player to be handed the recording") { late.ready }
        usleep(2_500_000)
        late.pause()
        try await Task.sleep(for: .seconds(1))
        XCTAssertNil(late.error, "the pause came first")
        XCTAssertNotNil(late.player.currentItem, "the recording is still there to play on")
        late.play()
        try await waitFor("the error once that one is to play again", timeout: 10) { late.error != nil }
        await late.stop()

        held.value = false
        let playing = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        playing.startTimeout = 3
        playing.start()
        try await waitFor("the recording to play") { playing.hasPlayed }
        playing.pause()
        try await Task.sleep(for: .seconds(4))
        XCTAssertNil(playing.error, "it has played")
        await playing.stop()
        server.http.stop()
    }

    /// PigTV #685: a pause made as the time runs out is kept whatever the player still says of itself. Its late report of
    /// having been asked to play, which comes only now and then, is stood in for by setting its rate behind the model's back.
    func testAPauseAsTheStartWaitRunsOutIsKept() async throws {
        try requireFixture()
        let server = try heldMediaServer(Locked(true))
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }
        for pause in [{ $0.pause() }, { $0.togglePause() }] as [(RecordingPlayerModel) -> Void] {
            let late = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
            late.startTimeout = 2
            late.start()
            try await waitFor("the player to be handed the recording") { late.ready }
            usleep(2_500_000) // the end of the wait is queued behind this
            pause(late)
            late.player.rate = 1
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertNil(late.error, "the pause came first")
            XCTAssertNotNil(late.player.currentItem, "the recording is still there to play on")
            // Still to play as far as the player goes, so the wait has begun again and ends as any does.
            try await waitFor("the error of the new wait", timeout: 10) { late.error != nil }
            await late.stop()
        }
        server.http.stop()
    }

    /// #541: the same for a recording watched while it is being made, whose own restarts do not hide the error.
    func testALiveRecordingThatNeverStartsOffersTryAgain() async throws {
        try requireFixture()
        let held = Locked(true)
        let server = try heldMediaServer(held, watch: { _ in .json(Self.liveWatch) })
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(), client: try server.client(), fromStart: true)
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the error", timeout: 10) { playback.error != nil }
        // A failure of the live playlist that is told late does not start it again beneath the error.
        let asked = server.http.requests(path: "/api/recordings/4243/watch").count
        playback.handleLiveStreamEnded()
        try await Task.sleep(for: .seconds(1))
        XCTAssertNotNil(playback.error)
        XCTAssertTrue(playback.canRetry)
        XCTAssertEqual(server.http.requests(path: "/api/recordings/4243/watch").count, asked, "not started again by itself")
        held.value = false
        playback.startTimeout = 30
        playback.retry()
        try await waitFor("the live recording to play after Try again", timeout: 15) { playback.hasPlayed }
        XCTAssertTrue(playback.watchingLive)
        await playback.stop()
        server.http.stop()
    }

    /// #541's fake live recording: its playlist is `repeats` × 6 s long and takes `delay` to answer; its media never
    /// arrives while `held`.
    private func growingLiveServer(repeats: Locked<Int>, delay: Locked<Double>, held: Locked<Bool>) throws -> FakePigTVServer {
        try FakePigTVServer(watch: { _ in
            .json(#"{"url":"/api/recordings/4243/growing.m3u8","container":"hls","recording":true,"videoRange":"SDR","fps":"25/1","durationSec":90}"#)
        }, routes: .init(answer: { request in
            guard request.path.hasPrefix("/api/recordings/"), let name = request.path.split(separator: "/").last.map(String.init) else { return nil }
            if name == "growing.m3u8" {
                return .init(status: 200, contentType: HLSFixture.contentType(name), body: HLSFixture.longPlaylist(repeats: repeats.value),
                             delay: delay.value)
            }
            guard held.value, let data = HLSFixture.contents[name] else { return nil }
            return .init(status: 200, contentType: HLSFixture.contentType(name), body: data, delay: 120)
        }))
    }

    /// #541 (Codex round 2): Watch from live has one wait for the live point and the first picture together, not one after
    /// the other (here the playlist takes 5 of the 6 s, so a second wait could not end before 11 s). Try again then joins live.
    func testWatchFromLiveHasOneWaitForItsFirstPicture() async throws {
        try requireFixture()
        let delay = Locked(5.0), held = Locked(true)
        let server = try growingLiveServer(repeats: Locked(15), delay: delay, held: held)
        let playback = RecordingPlayerModel(recording: try inProgressRecording(), client: try server.client(), fromLive: true)
        playback.startTimeout = 6
        playback.start()
        try await waitFor("the error", timeout: 9.5) { playback.error != nil }
        XCTAssertTrue(playback.canRetry)
        delay.value = 0
        held.value = false
        playback.startTimeout = 30
        playback.retry()
        try await waitFor("the live recording to play after Try again", timeout: 20) { playback.hasPlayed }
        XCTAssertGreaterThan(playback.player.currentTime().seconds, 55, "at the live point, not the start")
        await playback.stop()
        server.http.stop()
    }

    /// #541 (Codex round 2): a live join that found the live point but never played finds it again on the next start: here
    /// the recording has grown from 90 s to 180 s by then (its live point from 60 s to 150 s).
    func testALiveJoinThatNeverPlayedJoinsTheNewLivePoint() async throws {
        try requireFixture()
        let repeats = Locked(15)
        let server = try growingLiveServer(repeats: repeats, delay: Locked(0), held: Locked(false))
        let playback = RecordingPlayerModel(recording: try inProgressRecording(), client: try server.client(), fromLive: true)
        // Ended the moment it is ready: this runs before the player can report that it plays.
        let ended = Locked(false)
        let ready = playback.$ready.filter { $0 }.first().sink { _ in
            Task { @MainActor in
                XCTAssertFalse(playback.hasPlayed)
                repeats.value = 30
                ended.value = true
                playback.handleLiveStreamEnded()
            }
        }
        playback.start()
        try await waitFor("the live recording to play", timeout: 25) { ended.value && playback.hasPlayed }
        XCTAssertGreaterThan(playback.player.currentTime().seconds, 140, "the live point now, not the one found before")
        XCTAssertNil(playback.error)
        ready.cancel()
        await playback.stop()
        server.http.stop()
    }

    /// A1 (build 47): with the position request failing (the fake has
    /// no route: 404), the local fallback is this server and account's only. Another account's
    /// saved position for the same recording id is never offered; this account's is.
    func testLocalResumeFallbackIsScopedToTheAccount() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let mine = try XCTUnwrap(try server.client(accountID: 1).localResumeKey(4242))
        let theirs = try XCTUnwrap(try server.client(accountID: 2).localResumeKey(4242))
        UserDefaults.standard.set(600.0, forKey: mine)
        UserDefaults.standard.removeObject(forKey: theirs)
        defer { [mine, theirs].forEach(UserDefaults.standard.removeObject(forKey:)) }

        let other = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(accountID: 2))
        other.start()
        try await waitFor("the other account's recording to play", timeout: 8) { other.hasPlayed }
        XCTAssertNil(other.resumePrompt, "another account's position is not offered")
        await other.stop()

        let own = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(accountID: 1))
        own.start()
        try await waitFor("the resume question", timeout: 8) { own.resumePrompt != nil }
        XCTAssertEqual(own.resumePrompt, 600)
        await own.stop()
        server.http.stop()
    }

    /// #345 (Codex sign-off): from a Sport card (from the beginning) a recording starts without asking for its saved
    /// position, even when that answer is slow; the ordinary Play still waits for it and offers Resume.
    func testFromTheBeginningNeverWaitsForTheSavedPosition() async throws {
        try requireFixture()
        // The saved position does not answer until the test lets it, so a play that waited for it would never start (#444:
        // not a time limit, which a busy Mac can miss).
        let held = Locked(true)
        var position = LocalHTTPServer.Response.json(#"{"position_sec":600,"watched":false}"#)
        position.held = held
        let server = try FakePigTVServer(position: position)
        defer { held.value = false; server.http.stop() }
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4242)) }

        let sport = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client(), fromBeginning: true)
        sport.start()
        try await waitFor("the Sport card's recording to play, the saved position still unanswered", timeout: 20) { sport.hasPlayed }
        XCTAssertNil(sport.resumePrompt)
        XCTAssertEqual(server.http.requests(path: "/api/recordings/4242/position").count, 0, "never asked")
        await sport.stop()

        held.value = false
        let ordinary = RecordingPlayerModel(recording: try harnessRecording(), client: try server.client())
        ordinary.start()
        try await waitFor("the resume question", timeout: 8) { ordinary.resumePrompt != nil }
        XCTAssertEqual(ordinary.resumePrompt, 600)
        await ordinary.stop()
    }

    private func inProgressRecording() throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":4243,"title":"Early Start","status":"recording","watch_live":true}"#.utf8))
    }

    private func recordingItemPath(_ playback: RecordingPlayerModel) -> String? {
        (playback.player.currentItem?.asset as? AVURLAsset)?.url.path
    }

    /// "Watch from start": the server's 202 is polled, then the live master
    /// playlist plays from the beginning, with no resume question even when a
    /// position is saved, and the display mode comes from the answer.
    func testWatchFromStartPlaysTheLivePlaylistFromTheBeginning() async throws {
        try requireFixture()
        let server = try FakePigTVServer(watch: { n in
            n == 1 ? .json(#"{"status":"preparing","retryAfterSec":1}"#, status: 202) : .json(Self.liveWatch)
        })
        UserDefaults.standard.set(3.0, forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(),
                                            client: try server.client(), fromStart: true)
        playback.start()
        try await waitFor("the live recording to play", timeout: 12) { playback.hasPlayed }
        XCTAssertNil(playback.resumePrompt, "from the start means no resume question")
        XCTAssertTrue(playback.watchingLive)
        XCTAssertEqual(recordingItemPath(playback), "/api/recordings/4243/master.m3u8")
        XCTAssertEqual(server.http.requests(path: "/api/recordings/4243/watch").count, 2, "the 202 was polled once")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4243/playback").isEmpty, "the file was not asked for")
        XCTAssertLessThan(playback.player.currentTime().seconds, 2.5, "it starts at the beginning")
        #if os(tvOS)
        XCTAssertNotNil(playback.displayCriteria, "the TV's display mode comes from the answer")
        #endif
        XCTAssertNil(playback.error)
        await playback.stop()
        XCTAssertNil(playback.player.currentItem)
        server.http.stop()
    }

    /// #17: "Play from live" asks for the same live playlist (never the file), with no resume question even when a
    /// position is saved; where it joins is `RecordingLiveEdge` (this fixture is shorter than the hold: its start).
    func testPlayFromLivePlaysTheLivePlaylistWithoutAResumeQuestion() async throws {
        try requireFixture()
        let server = try FakePigTVServer(watch: { _ in .json(Self.liveWatch) })
        UserDefaults.standard.set(3.0, forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(),
                                            client: try server.client(), fromLive: true)
        playback.start()
        try await waitFor("the live recording to play", timeout: 12) { playback.hasPlayed }
        XCTAssertNil(playback.resumePrompt, "joining live is not a resume question")
        XCTAssertTrue(playback.watchingLive)
        XCTAssertEqual(recordingItemPath(playback), "/api/recordings/4243/master.m3u8")
        XCTAssertTrue(server.http.requests(path: "/api/recordings/4243/playback").isEmpty, "the file was not asked for")
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// #17 (Apple 150 Codex round 1, medium): the join waited 5 s for the playlist and then silently started at 0, and an
    /// initial failure retried with continueAt 0 (the start). Now a slow playlist (6 s) and a failed first ask both still
    /// join near the live edge of a 90 s recording (60 s), never at its start.
    func testPlayFromLiveJoinsTheEdgeAfterASlowOrFailedFirstLoad() async throws {
        try requireFixture()
        for name in ["long-plain", "long-slow", "long-fail1"] {
            let server = try FakePigTVServer(watch: { _ in
                .json(#"{"url":"/api/recordings/4243/\#(name).m3u8","container":"hls","recording":true,"videoRange":"SDR","fps":"25/1","durationSec":90}"#)
            })
            let playback = RecordingPlayerModel(recording: try inProgressRecording(),
                                                client: try server.client(), fromLive: true)
            playback.start()
            try await waitFor("\(name) to play", timeout: 20) { playback.hasPlayed }
            XCTAssertGreaterThan(playback.player.currentTime().seconds, 55, "\(name): near the live edge, not the start")
            XCTAssertNil(playback.error, name)
            await playback.stop()
            server.http.stop()
        }
    }

    /// #335: a recording still being made, watched from its start (90 s long: its live point at 60 s), offers Go to live;
    /// the jump lands at the live point, is then no longer offered, and Back to returns to exactly where it was.
    func testGoToLiveJumpsToTheLivePointAndBackToReturns() async throws {
        try requireFixture()
        let server = try FakePigTVServer(watch: { _ in
            .json(#"{"url":"/api/recordings/4243/long-plain.m3u8","container":"hls","recording":true,"videoRange":"SDR","fps":"25/1","durationSec":90}"#)
        })
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(), client: try server.client(), fromStart: true)
        playback.start()
        try await waitFor("the live recording to play", timeout: 20) { playback.hasPlayed }
        XCTAssertTrue(playback.watchingLive)
        try await waitFor("Go to live to be offered", timeout: 10) { playback.canGoLive }
        playback.player.pause()
        let before = playback.player.currentTime().seconds
        XCTAssertLessThan(before, 20, "from its start")
        playback.goLive()
        XCTAssertEqual(playback.goLiveUndo?.position, before)
        try await waitFor("the jump to the live point", timeout: 10) { playback.player.currentTime().seconds > 55 }
        XCTAssertFalse(playback.canGoLive, "at the live point it is not offered")
        playback.undoGoLive()
        XCTAssertNil(playback.goLiveUndo)
        try await waitFor("Back to", timeout: 10) { abs(playback.player.currentTime().seconds - before) < 0.5 }
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// Finished meanwhile (409 finished): the file plays from its start, still
    /// without asking where to resume.
    func testWatchFromStartOfAFinishedRecordingPlaysTheFile() async throws {
        try requireFixture()
        let server = try FakePigTVServer(watch: { _ in .json(#"{"error":"Recording is finished: play it instead","finished":true}"#, status: 409) })
        UserDefaults.standard.set(3.0, forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(),
                                            client: try server.client(), fromStart: true)
        playback.start()
        try await waitFor("the finished file to play", timeout: 12) { playback.hasPlayed }
        XCTAssertNil(playback.resumePrompt)
        XCTAssertFalse(playback.watchingLive)
        XCTAssertEqual(recordingItemPath(playback), "/api/recordings/4243/stream.m3u8", "the playback route's answer")
        await playback.stop()
        server.http.stop()
    }

    /// #345 (Codex sign-off): a Sport card's in-progress route (from the start, no live) never asks for the saved
    /// position, neither on the live playlist nor on its finished-file fallback.
    func testTheSportInProgressRouteNeverAsksForTheSavedPosition() async throws {
        try requireFixture()
        let position = LocalHTTPServer.Response.json(#"{"position_sec":600,"watched":false}"#)
        let live = try FakePigTVServer(watch: { _ in .json(Self.liveWatch) }, position: position)
        let onLive = RecordingPlayerModel(recording: try inProgressRecording(), client: try live.client(), fromStart: true, noLive: true)
        onLive.start()
        try await waitFor("the live recording to play", timeout: 12) { onLive.hasPlayed }
        XCTAssertEqual(live.http.requests(path: "/api/recordings/4243/position").count, 0, "the live playlist")
        await onLive.stop()
        live.http.stop()

        let finished = try FakePigTVServer(watch: { _ in .json(#"{"error":"Recording is finished: play it instead","finished":true}"#, status: 409) },
                                           position: position)
        let onFile = RecordingPlayerModel(recording: try inProgressRecording(), client: try finished.client(), fromStart: true, noLive: true)
        onFile.start()
        try await waitFor("the finished file to play", timeout: 12) { onFile.hasPlayed }
        XCTAssertNil(onFile.resumePrompt)
        XCTAssertEqual(finished.http.requests(path: "/api/recordings/4243/position").count, 0, "the finished-file fallback")
        await onFile.stop()
        finished.http.stop()
    }

    /// The live playlist goes away (the recording finished and its segments
    /// were removed): the player asks again and carries on in the file.
    func testLivePlaylistEndingSwitchesToTheFinishedFile() async throws {
        try requireFixture()
        let finished = Locked(false)
        let server = try FakePigTVServer(watch: { _ in
            finished.value ? .json(#"{"error":"Recording is finished: play it instead","finished":true}"#, status: 409) : .json(Self.liveWatch)
        })
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        let playback = RecordingPlayerModel(recording: try inProgressRecording(),
                                            client: try server.client(), fromStart: true)
        playback.start()
        try await waitFor("the live recording to play", timeout: 12) { playback.hasPlayed }
        XCTAssertTrue(playback.watchingLive)
        finished.value = true
        playback.handleLiveStreamEnded()
        try await waitFor("the file to play", timeout: 12) {
            self.recordingItemPath(playback) == "/api/recordings/4243/stream.m3u8" && playback.hasPlayed
        }
        XCTAssertFalse(playback.watchingLive)
        XCTAssertNil(playback.resumePrompt, "carrying on is not a resume question")
        XCTAssertNil(playback.error)
        await playback.stop()
        server.http.stop()
    }

    /// PigTV #616: the live playlist may need starting again now and then in a long match: only restarts with no good
    /// stretch of playing between them end it.
    func testLiveRestartsAreForgottenOnceItPlaysWell() async throws {
        try requireFixture()
        let server = try growingLiveServer(repeats: Locked(15), delay: Locked(0), held: Locked(false)) // 90 s of it
        defer { server.http.stop() }
        UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243))
        defer { UserDefaults.standard.removeObject(forKey: Self.resumeKey(server, 4243)) }
        for playsWell in [true, false] {
            let playback = RecordingPlayerModel(recording: try inProgressRecording(), client: try server.client(), fromStart: true)
            playback.forgetsRestartsAfter = playsWell ? 1 : 60
            playback.start()
            for n in 0...RecordingPlayerModel.maxLiveRestarts {
                try await waitFor("the live recording to play, start \(n)", timeout: 12) { playback.hasPlayed }
                let from = playback.player.currentTime().seconds
                try await waitFor("2 s of it") { playback.player.currentTime().seconds > from + 2 }
                playback.handleLiveStreamEnded()
            }
            XCTAssertEqual(playback.error == nil, playsWell)
            await playback.stop()
        }
    }

    /// C-I: selecting a sport event plays its best channel (the first in
    /// `channels`) with the event's channels as the zap list, for real.
    func testSelectingASportEventPlaysItsBestChannel() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let client = try server.client()
        let browse = BrowseModel(client: client)
        let app = AppModel()
        app.configureClientForTesting(client, browse: browse)
        await browse.sport.load()
        let event = try XCTUnwrap(browse.sport.live.first)
        channelKeys += event.channels.map { browse.playable($0).identityKey }
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.channel.id, "1:701")
        XCTAssertEqual(app.zapList.map(\.id), ["1:701", "1:702", "2:88"])
        playback.start()
        try await waitFor("the best channel playing") { isPlaying(playback) }
        let body = try XCTUnwrap(server.resolveBodies().first)
        XCTAssertEqual(body["channelId"] as? String, "701")
        XCTAssertEqual(body["sourceId"] as? Int, 1)
        XCTAssertEqual(body["force"] as? Bool, false)
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/master.m3u8")
        XCTAssertNil(playback.error)
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 (item 12, Q7 B): a fake whose resolve fails for the channels in `failing` (by `channelId`), or whose
    /// stream for them never delivers (`hangs`: the session's media waits 120 s); every other resolve succeeds.
    private func sportServer(failing: Set<String>, hangs: Bool = false) throws -> FakePigTVServer {
        try FakePigTVServer(resolve: { count, request in
            let body = (try? JSONSerialization.jsonObject(with: request.body) as? [String: Any]) ?? [:]
            guard failing.contains(body["channelId"] as? String ?? "") else { return FakePigTVServer.decision(session: "s\(count)") }
            return hangs ? FakePigTVServer.decision(session: "hang\(count)")
                : .json(#"{"error":"This channel is not available right now."}"#, status: 503)
        })
    }

    private func sportApp(_ server: FakePigTVServer) async throws -> (AppModel, BrowseModel, SportEvent) {
        let client = try server.client()
        let browse = BrowseModel(client: client)
        let app = AppModel()
        app.configureClientForTesting(client, browse: browse)
        await browse.sport.load()
        let event = try XCTUnwrap(browse.sport.live.first)
        channelKeys += event.channels.map { browse.playable($0).identityKey }
        return (app, browse, event)
    }

    /// 1.12.0 Codex R1 #7: the quiet step-down is the Apple TV's alone (Q7 B); the touch apps play a game as before.
    private func requireStepDown() throws {
        #if !os(tvOS)
        throw XCTSkip("the step-down is the Apple TV's")
        #endif
    }

    /// 1.12.0 (item 12, Q7 B, Mark): Select on a game plays the best feed at once (the tuning card); when it fails to
    /// start (here its resolve), the next feed plays quietly: the same play, no error, never forced. Before this change
    /// the play stopped on "This channel couldn't start" with the game's other feeds untried.
    func testASportPlayStepsDownQuietlyWhenTheBestFeedsResolveFails() async throws {
        try requireFixture()
        try requireStepDown()
        let server = try sportServer(failing: ["701"])
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.channel.id, "1:701", "the best feed, at once")
        playback.start()
        try await waitFor("the next feed playing") { isPlaying(playback) }
        XCTAssertEqual(playback.channel.id, "1:702")
        XCTAssertNil(playback.error, "quietly")
        XCTAssertTrue(app.playback === playback, "the same play")
        let bodies = server.resolveBodies()
        XCTAssertEqual(bodies.map { $0["channelId"] as? String }, ["701", "702"])
        XCTAssertEqual(bodies.map { $0["force"] as? Bool }, [false, false], "never forced")
        XCTAssertEqual(itemPath(playback), "/api/transcode/s2/master.m3u8")
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 (item 12, Q7 B): a best feed whose resolve answers but whose stream never shows a picture (the start
    /// deadline) also steps down, its session released before the next resolve.
    func testASportPlayStepsDownWhenTheBestFeedNeverShowsAPicture() async throws {
        try requireFixture()
        try requireStepDown()
        let server = try sportServer(failing: ["701"], hangs: true)
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the next feed playing", timeout: 20) { isPlaying(playback) }
        XCTAssertEqual(playback.channel.id, "1:702")
        XCTAssertNil(playback.error)
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701", "702"])
        XCTAssertEqual(server.http.requests(path: "/api/playback/hang1", method: "DELETE").count, 1,
                       "the failed feed's session is released")
        // 1.12.0 Codex R1 #15: before the next feed's resolve, by the fake server's own request log (a count alone would
        // pass with the release after it).
        let log = server.http.requests.map { "\($0.method) \($0.path)" }
        let release = try XCTUnwrap(log.firstIndex(of: "DELETE /api/playback/hang1"))
        let resolves = log.indices.filter { log[$0] == "POST /api/playback/resolve" }
        XCTAssertEqual(resolves.count, 2)
        XCTAssertLessThan(release, try XCTUnwrap(resolves.last), "the failed session is released before the second resolve")
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R1 #6: a failed feed's session that the server will not release stays on the release path: the play
    /// stops on the error with the feeds it never resolved still ahead of it. Before, each failed release used up the next
    /// feed (here 2:88) without resolving it.
    func testAStepDownWhoseReleaseFailsUsesUpNoFeed() async throws {
        try requireFixture()
        try requireStepDown()
        let server = try FakePigTVServer(resolve: { count, _ in FakePigTVServer.decision(session: count == 1 ? "hang1" : "s\(count)") },
                                         routes: .init(answer: { request in
            request.method == "DELETE" && request.path == "/api/playback/hang1"
                ? .json(#"{"error":"The stream could not be released."}"#, status: 500) : nil
        }))
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the error", timeout: 20) { playback.error != nil }
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701"], "no feed resolved past the release")
        XCTAssertEqual(playback.stepDown.map { $0.channel.id }, ["2:88"], "a feed not tried is not used up")
        XCTAssertTrue(playback.canRetry)
        await app.endPlayback(playback, reportingFailure: false)
        server.http.stop()
    }

    /// 1.12.0 Codex R1 #6: a server fallback (#348) that plays one of the game's other feeds takes it off the step-down:
    /// when it fails to start, the next feed is the one after it. Before, the adopted feed (1:702) was tried again.
    func testAStepDownNeverRetriesTheFeedAServerFallbackPlayed() async throws {
        try requireFixture()
        try requireStepDown()
        let fallback = #"{"strategy":"transcode","url":"/api/transcode/hang1/master.m3u8","sessionId":"hang1","container":"hls","videoMode":"copy","info":{"fps":"25/1","video":"h264","width":320,"height":180},"fallback":{"reason":"placeholder","from":{"sourceId":1,"id":"701","name":"ESPN UHD"},"to":{"sourceId":1,"id":"702","name":"ESPN HD"}}}"#
        let server = try FakePigTVServer(resolve: { count, _ in
            count == 1 ? .json(fallback) : FakePigTVServer.decision(session: "s\(count)")
        })
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the next feed playing", timeout: 20) { isPlaying(playback) }
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701", "88"], "1:702 was the fallback's")
        XCTAssertEqual(playback.channel.id, "2:88")
        XCTAssertNil(playback.error)
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R1 #7: a feed whose airing of the game has ended by the time its resolve would go (checked again just
    /// before it) is never tuned: here every feed's airing ends while the failed feed's session is released, so the play
    /// stops on the error with nothing past the first resolve. Before, the step-down kept the list made at the press.
    func testAStepDownNeverTunesAFeedWhoseAiringEndedMeanwhile() async throws {
        try requireFixture()
        try requireStepDown()
        let released = Locked(false)
        let server = try FakePigTVServer(resolve: { count, _ in FakePigTVServer.decision(session: count == 1 ? "hang1" : "s\(count)") },
                                         routes: .init(answer: { request in
            if request.method == "DELETE", request.path == "/api/playback/hang1" { released.value = true }
            return nil
        }))
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.stepDown.map { $0.channel.id }, ["1:702", "2:88"])
        let over = event.end.addingTimeInterval(60)
        playback.clock = { released.value ? over : Date() }
        playback.startTimeout = 2
        playback.start()
        try await waitFor("the error", timeout: 20) { playback.error != nil }
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701"], "no feed tuned outside its airing")
        XCTAssertFalse(playback.canRetry, "Try again would tune it")
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2: the fake's live game with each feed's own airing (C-I's per-channel `start`/`end`): 1:701 and
    /// 1:702 air it until 30 minutes from `now`, 2:88 until 110 minutes from now.
    private static func feedsEndingApart(now: Date) -> String {
        let t = (now.timeIntervalSince1970 * 1000).rounded()
        func ms(_ minutes: Double) -> String { String(Int64(t + minutes * 60_000)) }
        return #"""
        {"now":\#(Int64(t)),"events":[
         {"id":"nfl-1","title":"Kansas City Chiefs vs Buffalo Bills","league":"NFL","start":\#(ms(-70)),"end":\#(ms(110)),"live":true,
          "channels":[{"sourceId":1,"id":"701","stableId":"espn-uhd","name":"ESPN UHD","quality":"UHD","start":\#(ms(-70)),"end":\#(ms(30))},
                      {"sourceId":1,"id":"702","stableId":"espn","name":"ESPN HD","quality":"HD","start":\#(ms(-70)),"end":\#(ms(30))},
                      {"sourceId":2,"id":"88","name":"NFL Network","quality":"HD","start":\#(ms(-70)),"end":\#(ms(110))}]}
        ]}
        """#
    }

    /// 1.12.0 Codex R2 #2: a takeover the viewer confirms is for the feed that met the conflict. Here 1:702 (stepped to)
    /// answers a viewer conflict, and its airing ends before the viewer confirms: the step-down moves to 2:88, which is
    /// resolved unforced. Before, the confirmed `force: true` went with 2:88's resolve, taking over a stream for a feed the
    /// viewer never agreed to.
    func testATakeoverConfirmedForOneFeedNeverForcesAnother() async throws {
        try requireFixture()
        try requireStepDown()
        let server = try FakePigTVServer(resolve: { count, _ in
            switch count {
            case 1: return .json(#"{"error":"This channel is not available right now."}"#, status: 503)
            case 2: return .json(#"{"conflict":{"type":"viewer-in-progress","message":"Another device is watching."}}"#, status: 409)
            default: return FakePigTVServer.decision(session: "s\(count)")
            }
        }, sportEvents: Self.feedsEndingApart(now: Date()))
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.stepDown.map { $0.channel.id }, ["1:702", "2:88"])
        playback.start()
        try await waitFor("the takeover question") { playback.viewerConflict != nil }
        XCTAssertEqual(playback.channel.id, "1:702", "the conflict is 1:702's")
        let later = Date().addingTimeInterval(40 * 60) // 1:702's airing has ended; 2:88's has not
        playback.clock = { later }
        playback.confirmViewerStop()
        try await waitFor("the next feed playing", timeout: 15) { isPlaying(playback) }
        XCTAssertEqual(playback.channel.id, "2:88")
        let bodies = server.resolveBodies()
        XCTAssertEqual(bodies.map { $0["channelId"] as? String }, ["701", "702", "88"])
        XCTAssertEqual(bodies.map { $0["force"] as? Bool }, [false, false, false], "the consent was 1:702's alone")
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2 #2 (control): confirmed for the feed still airing, the takeover forces that feed, once.
    func testATakeoverConfirmedForTheSameFeedForcesIt() async throws {
        try requireFixture()
        let server = try FakePigTVServer(resolve: { count, _ in
            count == 1 ? .json(#"{"conflict":{"type":"viewer-in-progress","message":"Another device is watching."}}"#, status: 409)
                : FakePigTVServer.decision(session: "s\(count)")
        }, sportEvents: Self.feedsEndingApart(now: Date()))
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.start()
        try await waitFor("the takeover question") { playback.viewerConflict != nil }
        playback.confirmViewerStop()
        try await waitFor("the feed playing", timeout: 15) { isPlaying(playback) }
        let bodies = server.resolveBodies()
        XCTAssertEqual(bodies.map { $0["channelId"] as? String }, ["701", "701"])
        XCTAssertEqual(bodies.map { $0["force"] as? Bool }, [false, true])
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2 #5: the automatic choice carries its airing: a switch to the game whose airing ends while the
    /// previous play's stream is released (here every feed's) tunes nothing. Before, only a stepped-to feed was checked,
    /// so the first feed resolved after its airing had ended.
    func testTheAutomaticFeedIsNotTunedWhenItsAiringEndsDuringTheRelease() async throws {
        try requireFixture()
        let released = Locked(false)
        let server = try FakePigTVServer(routes: .init(answer: { request in
            if request.method == "DELETE", request.path == "/api/playback/s1" { released.value = true }
            return nil
        }))
        let (app, _, event) = try await sportApp(server)
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        first.start()
        try await waitFor("the channel playing") { isPlaying(first) }
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertFalse(playback === first)
        XCTAssertEqual(playback.channel.id, "1:701", "the automatic choice")
        let over = event.end.addingTimeInterval(60)
        playback.clock = { released.value ? over : Date() }
        playback.start()
        try await waitFor("the error", timeout: 15) { playback.error != nil }
        XCTAssertTrue(released.value, "checked after the release")
        XCTAssertEqual(server.resolves.count, 1, "only the first channel's resolve: the game's feed was never tuned")
        XCTAssertFalse(playback.canRetry, "Try again would tune it")
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2 #5: a Quality choice is another feed of the game only while that feed airs it: after its airing
    /// it is refused at the press (the match plays on, the player says so), and a switch whose airing ends during the
    /// release tunes nothing. Before, the Quality list switched straight to the channel, whatever it now showed.
    func testAQualityChoicePlaysAnotherFeedOnlyWhileItAirsTheGame() async throws {
        try requireFixture()
        let released = Locked(false)
        let server = try FakePigTVServer(routes: .init(answer: { request in
            if request.method == "DELETE", request.path == "/api/playback/s1" { released.value = true }
            return nil
        }))
        let (app, browse, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playing = try XCTUnwrap(app.playback)
        playing.start()
        try await waitFor("the best feed playing") { isPlaying(playing) }
        let other = browse.playable(event.channels[1])
        let over = event.end.addingTimeInterval(60)

        XCTAssertFalse(app.switchFeed(to: other, now: over), "its airing of the game has ended")
        XCTAssertTrue(app.playback === playing, "the match plays on")
        XCTAssertEqual(app.playerNotice, PlayerQualityList.notAiring(other.name))
        XCTAssertEqual(server.resolves.count, 1)

        XCTAssertTrue(app.switchFeed(to: other))
        let switched = try XCTUnwrap(app.playback)
        XCTAssertEqual(switched.channel.id, "1:702")
        switched.clock = { released.value ? over : Date() }
        switched.start()
        try await waitFor("the error", timeout: 15) { switched.error != nil }
        XCTAssertTrue(released.value, "checked after the release")
        XCTAssertEqual(server.resolves.count, 1, "nothing tuned outside the feed's airing")
        await app.endPlayback(switched)
        server.http.stop()
    }

    /// 1.12.0 Codex V1 (R1 #11): the Guide's Watch on plays its choice once the card has gone, checked again then: a feed
    /// whose airing of the game ended during the close plays nothing, and one still airing it is tuned only inside that
    /// airing (here it ends while the resolve waits for nothing but the clock). Before, the play after the close named the
    /// channel with no airing constraint, so an expired feed was tuned whatever it now showed.
    func testTheGuidesWatchOnIsCheckedAgainAfterTheCardCloses() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let (app, _, event) = try await sportApp(server)
        let over = event.end.addingTimeInterval(60)

        XCTAssertFalse(app.playWatchOn(event, channel: event.channels[1], now: over), "its airing ended during the close")
        XCTAssertNil(app.playback, "nothing plays")

        XCTAssertTrue(app.playWatchOn(event, channel: event.channels[1]))
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.channel.id, "1:702")
        XCTAssertNil(app.sportPlay, "the Guide's play lists channels")
        XCTAssertNotNil(playback.feedAiring, "the chosen feed's airing goes with the play")
        playback.clock = { over }
        playback.start()
        try await waitFor("the error") { playback.error != nil }
        XCTAssertEqual(server.resolves.count, 0, "nothing tuned outside the feed's airing")
        XCTAssertFalse(playback.canRetry)
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2 #7: a rate-limited resolve (429) is not the feed's failure: the play shows the error with every
    /// other feed still ahead of it. Before, any resolve error moved on, so a server-wide refusal used up every feed.
    func testARateLimitedResolveNeverStepsDown() async throws {
        try requireStepDown()
        let server = try FakePigTVServer(resolve: { _, _ in
            .json(#"{"error":"Too many attempts","retryAfterSec":60}"#, status: 429)
        })
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.start()
        try await waitFor("the error") { playback.error != nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701"], "no other feed resolved")
        XCTAssertEqual(playback.channel.id, "1:701")
        XCTAssertEqual(playback.stepDown.map { $0.channel.id }, ["1:702", "2:88"], "no feed used up")
        XCTAssertTrue(playback.canRetry)
        XCTAssertTrue(PlaybackModel.isFeedFailure(PigTVError.serverMessage("This channel is not available right now.", status: 503)))
        XCTAssertTrue(PlaybackModel.isFeedFailure(PigTVError.serverMessage("The provider refused this channel (HTTP 403).", status: 502)))
        let others: [Error] = [PigTVError.rateLimited(retryAfterSec: 60), PigTVError.unauthorised, PigTVError.forbidden,
                               PigTVError.http(500), PigTVError.http(404), PigTVError.decoding,
                               URLError(.notConnectedToInternet)]
        for other in others {
            XCTAssertFalse(PlaybackModel.isFeedFailure(other), "\(other)")
        }
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 Codex R2 #7: the step-down is for the start alone. After the match has played, a failure and then Try
    /// again whose resolve fails stays on the feed playing, with the error. Before, the queue outlived the first picture
    /// and Try again (which starts the play afresh) stepped quietly to another feed.
    func testAMidGameFailureThenTryAgainNeverStepsDown() async throws {
        try requireFixture()
        try requireStepDown()
        let failing = Locked(false)
        let server = try FakePigTVServer(resolve: { count, request in
            let body = (try? JSONSerialization.jsonObject(with: request.body) as? [String: Any]) ?? [:]
            return failing.value && body["channelId"] as? String == "701"
                ? .json(#"{"error":"This channel is not available right now."}"#, status: 503)
                : FakePigTVServer.decision(session: "s\(count)")
        })
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.recoveryDelays = [] // no automatic reconnect: the failure is shown at once
        playback.start()
        try await waitFor("the best feed playing") { isPlaying(playback) }
        // PigTV #516: AVPlayer says it plays before the play has heard of it (its observer comes back through the main actor), so
        // failing the play at once would fail it before its first picture.
        try await waitFor("the step-down cleared at the first picture") { playback.stepDown.isEmpty }

        failing.value = true
        playback.playbackFailed(detail: "The stream stopped.", codeName: "StallTimeout")
        XCTAssertNotNil(playback.error)
        XCTAssertTrue(playback.canRetry)
        playback.retry()
        try await waitFor("Try again's failure", timeout: 15) { server.resolves.count == 2 && playback.error != nil }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701", "701"], "no step-down")
        XCTAssertEqual(playback.channel.id, "1:701")
        XCTAssertTrue(playback.canRetry)
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 (item 12, Q7 B): only when every feed fails is the error shown, after the last one.
    func testASportPlayShowsTheErrorOnlyWhenEveryFeedFails() async throws {
        try requireStepDown()
        let server = try sportServer(failing: ["701", "702", "88"])
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        playback.start()
        try await waitFor("the error") { playback.error != nil }
        XCTAssertEqual(server.resolveBodies().map { $0["channelId"] as? String }, ["701", "702", "88"])
        XCTAssertEqual(playback.channel.id, "2:88", "the last feed tried")
        XCTAssertTrue(playback.canRetry)
        await app.endPlayback(playback)
        server.http.stop()
    }

    /// 1.12.0 (item 12, Q7 B): a feed chosen in the player's Quality list is kept for that game: its next Watch plays it
    /// while it still airs; a channel named by a choice plays alone (no step-down).
    func testASportPlayPrefersTheFeedKeptForTheGame() async throws {
        let server = try sportServer(failing: [])
        let (app, _, event) = try await sportApp(server)
        app.chosenFeeds[event.id] = "1:702"
        app.playSportEvent(event)
        let playback = try XCTUnwrap(app.playback)
        XCTAssertEqual(playback.channel.id, "1:702", "the kept feed")
        #if os(tvOS)
        XCTAssertEqual(playback.stepDown.map { $0.channel.id }, ["1:701", "2:88"], "then the best, and the rest")
        #else
        XCTAssertTrue(playback.stepDown.isEmpty, "Codex R1 #7: no automatic step-down on the touch apps")
        #endif
        await app.endPlayback(playback)
        app.playSportEvent(event, channel: event.channels[2])
        let named = try XCTUnwrap(app.playback)
        XCTAssertEqual(named.channel.id, "2:88")
        XCTAssertTrue(named.stepDown.isEmpty, "a named channel is the viewer's choice")
        await app.endPlayback(named)
        server.http.stop()
    }

    /// Channel switching as the app does it: the old model is stopped (and
    /// its session released) before the new one resolves, and the new one
    /// really plays.
    func testSwitchingChannelsReleasesThenPlaysTheNext() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        first.start()
        try await waitFor("first channel playing") { isPlaying(first) }
        app.switchPlayback(to: channel())
        let second = try XCTUnwrap(app.playback)
        XCTAssertFalse(first === second)
        second.start()
        try await waitFor("second channel playing") { isPlaying(second) }
        let order = server.http.requests.map { "\($0.method) \($0.path)" }
        let released = try XCTUnwrap(order.firstIndex(of: "DELETE /api/playback/s1"))
        let resolved = try XCTUnwrap(order.lastIndex(of: "POST /api/playback/resolve"))
        XCTAssertLessThan(released, resolved, "release before the next resolve (one provider stream)")
        await app.endPlayback(second)
        server.http.stop()
    }

    // MARK: A play asked for while a closed one is still being released (#613)

    /// The first resolve takes `delay` to answer: long enough to close the player while it still says Tuning.
    private func slowFirstServer(delay: TimeInterval = 1.5) throws -> FakePigTVServer {
        try FakePigTVServer(resolve: { count, _ in
            var answer = FakePigTVServer.decision(session: "s\(count)")
            if count == 1 { answer.delay = delay }
            return answer
        })
    }

    /// The player screen appears (`PlayerScreen.onAppear`).
    private func showPlayer(_ app: AppModel, _ playback: PlaybackModel) {
        app.playerAppeared(playback)
        playback.start()
    }

    /// Close on the tuning card: the cover goes at once, and its `onDisappear` ends the play.
    @discardableResult
    private func closePlayer(_ app: AppModel, _ playback: PlaybackModel) -> Task<Void, Never> {
        app.playerPresented = false
        return Task { _ = await app.endPlayback(playback) }
    }

    /// `first` is tuning and its player has just been closed; `second` was asked for next.
    private func assertTheNextPlayTakesOver(_ app: AppModel, _ server: FakePigTVServer, first: PlaybackModel, closed: Task<Void, Never>,
                                            file: StaticString = #filePath, line: UInt = #line) async throws -> PlaybackModel {
        let second = try XCTUnwrap(app.playback, file: file, line: line)
        XCTAssertFalse(first === second, "the choice made a play of its own", file: file, line: line)
        XCTAssertTrue(app.playerPresented, "its player opens at once", file: file, line: line)
        guard first !== second, app.playerPresented else { return second }
        XCTAssertFalse(app.playerShown, "and is watched until it has appeared", file: file, line: line)
        showPlayer(app, second)
        try await waitFor("the second play", timeout: 20) { isPlaying(second) }
        await closed.value
        XCTAssertTrue(app.playback === second, "the closed play's end leaves it alone", file: file, line: line)
        XCTAssertTrue(app.playerPresented, file: file, line: line)
        let order = server.http.requests.map { "\($0.method) \($0.path)" }
        let released = try XCTUnwrap(order.firstIndex(of: "DELETE /api/playback/s1"), file: file, line: line)
        let resolved = try XCTUnwrap(order.lastIndex(of: "POST /api/playback/resolve"), file: file, line: line)
        XCTAssertLessThan(released, resolved, "the closed play's stream goes first", file: file, line: line)
        XCTAssertEqual(server.resolves.count, 2, file: file, line: line)
        return second
    }

    /// Before, the press did nothing until the closed play's resolve had answered and its stream was released.
    func testAChannelChosenWhileAClosedOneStillTunesPlays() async throws {
        try requireFixture()
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        let wanted = channel()
        app.beginPlayback(wanted)
        XCTAssertEqual(app.playback?.channel.id, wanted.id)
        let second = try await assertTheNextPlayTakesOver(app, server, first: first, closed: closed)
        await app.endPlayback(second)
        XCTAssertNil(app.playback)
        XCTAssertFalse(app.playbackBusy, "and the next Watch works")
    }

    /// C-AD: a tapped alert does not wait for a closed play's release before it opens its page.
    func testATappedAlertDoesNotWaitForAClosedPlaysRelease() async throws {
        try requireFixture()
        let server = try slowFirstServer(delay: 5)
        defer { server.http.stop() }
        let delay = AppModel.coverCloseDelay
        AppModel.coverCloseDelay = .milliseconds(50)
        defer { AppModel.coverCloseDelay = delay }
        let app = AppModel()
        let client = try server.client()
        let browse = BrowseModel(client: client, accountID: 1)
        app.configureClientForTesting(client, browse: browse)
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        let asked = Date()
        await app.arrive(AlertTap(kind: "providerDown"), in: browse, app.handoffGeneration)
        XCTAssertLessThan(Date().timeIntervalSince(asked), 3)
        XCTAssertEqual(app.requestedTab, "settings")
        await closed.value
    }

    func testTheSameChannelChosenAgainWhileItsClosedPlayStillTunesPlays() async throws {
        try requireFixture()
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        let same = channel()
        app.beginPlayback(same)
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        app.beginPlayback(same)
        let second = try await assertTheNextPlayTakesOver(app, server, first: first, closed: closed)
        await app.endPlayback(second)
    }

    /// Before, a game chosen then was switched to with no player on screen: nothing started it, and every later live play
    /// was refused until the app went to the background.
    func testAGameChosenWhileAClosedChannelStillTunesPlays() async throws {
        try requireFixture()
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let (app, _, event) = try await sportApp(server)
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        app.playSportEvent(event)
        XCTAssertEqual(app.playback?.channel.id, "1:701")
        let second = try await assertTheNextPlayTakesOver(app, server, first: first, closed: closed)
        XCTAssertEqual(app.zapList.map(\.id), ["1:701", "1:702", "2:88"], "the game's channels, kept when the closed play ended")
        XCTAssertEqual(app.sportPlay?.eventID, event.id)
        await app.endPlayback(second)
        XCTAssertFalse(app.playbackBusy)
    }

    /// The game itself, closed while tuning and chosen again.
    func testAGameChosenAgainWhileItsClosedPlayStillTunesPlays() async throws {
        try requireFixture()
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        app.playSportEvent(event)
        let second = try await assertTheNextPlayTakesOver(app, server, first: first, closed: closed)
        XCTAssertEqual(app.sportPlay?.eventID, event.id)
        await app.endPlayback(second)
    }

    /// Closed and chosen twice before the first stream is released: only the last choice is tuned.
    func testTheLatestChoiceWinsWhileAClosedPlayIsReleased() async throws {
        try requireFixture()
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        closePlayer(app, first)
        app.beginPlayback(channel())
        let second = try XCTUnwrap(app.playback)
        XCTAssertFalse(first === second)
        showPlayer(app, second)
        let closed = closePlayer(app, second)
        let wanted = channel()
        app.beginPlayback(wanted)
        XCTAssertEqual(app.playback?.channel.id, wanted.id)
        let third = try await assertTheNextPlayTakesOver(app, server, first: second, closed: closed)
        XCTAssertEqual(server.resolves.count, 2, "the one closed before its turn was never tuned")
        await app.endPlayback(third)
    }

    /// What a closed play listed goes with its player, not with its release: the next play never inherits it. And with no
    /// player on screen there is nothing to switch.
    func testAClosedPlayLeavesNoListAndIsNeverSwitchedFrom() async throws {
        let server = try slowFirstServer()
        defer { server.http.stop() }
        let (app, _, event) = try await sportApp(server)
        app.playSportEvent(event)
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        app.playerPresented = false
        XCTAssertTrue(app.zapList.isEmpty, "gone as the cover starts to close, before its onDisappear ends the play")
        XCTAssertNil(app.sportPlay)
        let closed = closePlayer(app, first)
        XCTAssertTrue(app.playback === first, "control: still being released")
        XCTAssertFalse(app.switchPlayback(to: channel()))
        XCTAssertTrue(app.playback === first)
        await closed.value
        XCTAssertNil(app.playback)
        XCTAssertFalse(app.playbackBusy)
    }

    /// Codex review of #613: a link that comes while a closed play is being released waits for the pages to close, and that
    /// release can fail meanwhile. Its play then resolves nothing: it shows the failure, and Try again releases first.
    func testALinkWhoseClosedPlayCannotBeReleasedResolvesNothingUntilItIs() async throws {
        try await assertNothingResolvesBeforeTheClosedPlayIsReleased { _, _ in }
    }

    /// Second Codex round: nor does a newer choice that overtakes the waiting link after that release failed.
    func testAWatchThatOvertakesTheLinkAnswersForTheUnreleasedPlayToo() async throws {
        try await assertNothingResolvesBeforeTheClosedPlayIsReleased { app, wanted in app.beginPlayback(wanted) }
    }

    func testANewerLinkThatOvertakesTheLinkAnswersForTheUnreleasedPlayToo() async throws {
        try await assertNothingResolvesBeforeTheClosedPlayIsReleased { app, wanted in
            AppModel.coverCloseDelay = .milliseconds(50)
            app.playOverCovers { $0.beginPlayback(wanted) }
        }
    }

    private func assertNothingResolvesBeforeTheClosedPlayIsReleased(
        overtakenBy newer: (AppModel, Channel) -> Void) async throws {
        try requireFixture()
        let refuse = Locked(true)
        let server = try FakePigTVServer(resolve: { count, _ in
            var answer = FakePigTVServer.decision(session: "s\(count)")
            if count == 1 { answer.delay = 0.5 }
            return answer
        }, routes: .init(answer: { request in
            request.method == "DELETE" && request.path == "/api/playback/s1" && refuse.value
                ? .json(#"{"error":"The stream could not be released."}"#, status: 500) : nil
        }))
        defer { server.http.stop() }
        let delay = AppModel.coverCloseDelay
        AppModel.coverCloseDelay = .seconds(3)
        defer { AppModel.coverCloseDelay = delay }
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        let linked = channel()
        app.playOverCovers { $0.beginPlayback(linked) }
        await closed.value
        XCTAssertNil(app.playback, "control: the closed play ended before the pages had closed")
        XCTAssertNotNil(app.error, "control: its release failed")
        newer(app, channel())
        try await waitFor("the link's play") { app.playback != nil }
        let second = try XCTUnwrap(app.playback)
        XCTAssertNil(app.error, "said in the player instead")
        showPlayer(app, second)
        try await waitFor("the release failure", timeout: 15) { second.error != nil }
        XCTAssertEqual(server.resolves.count, 1, "no resolve while the first stream may still exist")
        XCTAssertTrue(second.canRetry)
        refuse.value = false
        second.retry()
        try await waitFor("the link's channel playing", timeout: 15) { isPlaying(second) }
        XCTAssertEqual(server.resolves.count, 2)
        await app.endPlayback(second)
    }

    /// PigTV #616: that link was cancelled (the app left, say), and the next Watch, however much later, opened on the old
    /// failure though the server was well again. It asks for that release once more, then plays.
    func testAWatchLongAfterACancelledLinkPlays() async throws {
        try requireFixture()
        let refuse = Locked(true)
        let server = try FakePigTVServer(resolve: { count, _ in
            var answer = FakePigTVServer.decision(session: "s\(count)")
            if count == 1 { answer.delay = 0.5 }
            return answer
        }, routes: .init(answer: { request in
            request.method == "DELETE" && request.path == "/api/playback/s1" && refuse.value
                ? .json(#"{"error":"The stream could not be released."}"#, status: 500) : nil
        }))
        defer { server.http.stop() }
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        showPlayer(app, first)
        try await waitFor("the first resolve") { server.resolves.count == 1 }
        let closed = closePlayer(app, first)
        app.playOverCovers { $0.beginPlayback(self.channel()) }
        app.cancelHandoff()
        await closed.value
        XCTAssertNil(app.playback)
        XCTAssertNotNil(app.error, "control: its release failed")
        refuse.value = false
        app.beginPlayback(channel())
        let second = try XCTUnwrap(app.playback)
        showPlayer(app, second)
        try await waitFor("the channel playing, or an error") { isPlaying(second) || second.error != nil }
        XCTAssertNil(second.error)
        let order = server.http.requests.map { "\($0.method) \($0.path)" }
        let released = try XCTUnwrap(order.lastIndex(of: "DELETE /api/playback/s1"))
        let resolved = try XCTUnwrap(order.lastIndex(of: "POST /api/playback/resolve"))
        XCTAssertLessThan(released, resolved, "released before the next resolve")
        await app.endPlayback(second)
    }

    /// 1.12.0 Codex R2 #6: a switch (the Quality list's among them) whose previous stream the server does not confirm
    /// releasing resolves nothing: the new play shows the release's failure with Try again, which releases that stream
    /// again first and only then resolves. Before, the stop's answer was dropped and the next resolve went out while the
    /// old provider session still existed.
    func testASwitchWhoseReleaseFailsResolvesNothingUntilTryAgainReleasesIt() async throws {
        try requireFixture()
        let refuse = Locked(true)
        let server = try FakePigTVServer(routes: .init(answer: { request in
            request.method == "DELETE" && request.path == "/api/playback/s1" && refuse.value
                ? .json(#"{"error":"The stream could not be released."}"#, status: 500) : nil
        }))
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        first.start()
        try await waitFor("first channel playing") { isPlaying(first) }
        app.switchPlayback(to: channel())
        let second = try XCTUnwrap(app.playback)
        second.start()
        try await waitFor("the release failure", timeout: 15) { second.error != nil }
        XCTAssertEqual(server.resolves.count, 1, "no resolve after a release the server did not confirm")
        XCTAssertTrue(second.canRetry)
        XCTAssertFalse(second.ready)

        refuse.value = false
        second.retry()
        try await waitFor("second channel playing", timeout: 15) { isPlaying(second) }
        XCTAssertNil(second.error)
        let order = server.http.requests.map { "\($0.method) \($0.path)" }
        XCTAssertEqual(order.filter { $0 == "DELETE /api/playback/s1" }.count, 2, "Try again released it again")
        let released = try XCTUnwrap(order.lastIndex(of: "DELETE /api/playback/s1"))
        let resolved = try XCTUnwrap(order.lastIndex(of: "POST /api/playback/resolve"))
        XCTAssertLessThan(released, resolved, "released before the next resolve")
        XCTAssertEqual(server.resolves.count, 2)
        await app.endPlayback(second)
        server.http.stop()
    }

    /// 1.12.0 Codex V1 (R2 #6): A plays, B replaces it, and C replaces B while B still waits for A's release, which the
    /// server refuses. B takes over A's session even though it was superseded, its stop releases it again and answers with
    /// that failure, so C resolves nothing and offers Try again, which releases A's stream before its resolve. Before, B
    /// left without A's session, its stop reported success, and C resolved while A's provider session still existed.
    func testAChainOfSwitchesResolvesNothingWhileTheFirstStreamIsUnreleased() async throws {
        try requireFixture()
        let refuse = Locked(true)
        let server = try FakePigTVServer(routes: .init(answer: { request in
            guard request.method == "DELETE", request.path == "/api/playback/s1", refuse.value else { return nil }
            var answer = LocalHTTPServer.Response.json(#"{"error":"The stream could not be released."}"#, status: 500)
            answer.delay = 0.5 // B is superseded while it waits
            return answer
        }))
        let app = AppModel()
        app.configureClientForTesting(try server.client())
        app.beginPlayback(channel())
        let first = try XCTUnwrap(app.playback)
        first.start()
        try await waitFor("first channel playing") { isPlaying(first) }
        app.switchPlayback(to: channel())
        let second = try XCTUnwrap(app.playback)
        second.start()
        app.switchPlayback(to: channel())
        let third = try XCTUnwrap(app.playback)
        XCTAssertFalse(third === second)
        third.start()
        try await waitFor("the release failure", timeout: 15) { third.error != nil }
        XCTAssertEqual(server.resolves.count, 1, "neither B nor C resolved while A's stream was not released")
        XCTAssertNil(second.error, "B was superseded: the failure is C's to show")
        XCTAssertTrue(third.canRetry)
        XCTAssertFalse(third.ready)

        refuse.value = false
        third.retry()
        try await waitFor("C playing", timeout: 15) { isPlaying(third) }
        let order = server.http.requests.map { "\($0.method) \($0.path)" }
        XCTAssertEqual(order.filter { $0 == "DELETE /api/playback/s1" }.count, 3, "A's stop, B's stop, then C's Try again")
        let released = try XCTUnwrap(order.lastIndex(of: "DELETE /api/playback/s1"))
        let resolved = try XCTUnwrap(order.lastIndex(of: "POST /api/playback/resolve"))
        XCTAssertLessThan(released, resolved, "released before C's resolve")
        XCTAssertEqual(server.resolves.count, 2)
        await app.endPlayback(third)
        server.http.stop()
    }

    /// #6: a start that never shows a picture keeps the tuning card (hasPlayed stays false), then after the start
    /// timeout reports `start-timeout` (not a media error) and offers Retry instead of a black screen for ever.
    func testNothingPlayingWithinTheStartTimeoutFailsTheStart() async throws {
        try requireFixture()
        let server = try FakePigTVServer(resolve: { count, _ in FakePigTVServer.decision(session: "hang\(count)") })
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.startTimeout = 2
        playback.start()
        try await waitFor("item installed") { playback.ready }
        XCTAssertFalse(playback.hasPlayed, "no picture yet: the tuning card still covers the player")
        try await waitFor("the start to time out", timeout: 8) { playback.error != nil }
        XCTAssertFalse(playback.hasPlayed)
        XCTAssertTrue(playback.canRetry)
        XCTAssertTrue(playback.error?.hasPrefix("This channel couldn’t start playing") == true, playback.error ?? "")
        try await waitFor("the start-timeout report") { !server.clientEventBodies("start-timeout").isEmpty }
        let reports = server.clientEventBodies("start-timeout")
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports.first?["waitedSec"] as? Double, 2)
        XCTAssertEqual(reports.first?["path"] as? String, "/api/transcode/hang1/master.m3u8")
        XCTAssertTrue(server.clientEventBodies("media-error").isEmpty, "one report per failed start")
        XCTAssertEqual(server.resolves.count, 1, "a failed first start waits for Retry")
        _ = await playback.stop()
        server.http.stop()
    }

    /// #6: a mid-play wait shows "Buffering…" after `bufferingAfter`; past the stall timeout it is a failure that
    /// reports a media error and recovers with a new resolve, instead of a frozen picture with no cue.
    func testAMidPlayStallShowsBufferingThenRecovers() async throws {
        try requireFixture()
        let server = try FakePigTVServer(resolve: { count, _ in FakePigTVServer.decision(session: count == 1 ? "stall1" : "s\(count)") })
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.bufferingAfter = 0.5
        playback.stallTimeout = 3
        playback.start()
        try await waitFor("first picture") { playback.hasPlayed }
        XCTAssertFalse(playback.buffering)
        try await waitFor("buffering once the last segment hangs", timeout: 10) { playback.buffering }
        XCTAssertNil(playback.error)
        try await waitFor("a second resolve after the stall timeout", timeout: 8) { server.resolves.count == 2 }
        try await waitFor("the recovered play") { isPlaying(playback) && itemPath(playback) == "/api/transcode/s2/master.m3u8" }
        XCTAssertFalse(playback.buffering)
        XCTAssertNil(playback.error)
        try await waitFor("the media-error report") { !server.clientEventBodies("media-error").isEmpty }
        XCTAssertEqual(server.clientEventBodies("media-error").first?["codeName"] as? String, "StallTimeout")
        XCTAssertEqual(server.resolveBodies().last?["force"] as? Bool, false)
        _ = await playback.stop()
        server.http.stop()
    }

    /// #6: the viewer's pause is not a stall: no Buffering…, no timeout.
    func testAPauseIsNeverTimedOut() async throws {
        try requireFixture()
        let server = try FakePigTVServer()
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.bufferingAfter = 0.2
        playback.stallTimeout = 1
        playback.startTimeout = 1
        playback.start()
        try await waitFor("playing") { isPlaying(playback) }
        playback.player.pause()
        try await Task.sleep(for: .seconds(2))
        XCTAssertFalse(playback.buffering)
        XCTAssertNil(playback.error)
        XCTAssertEqual(server.resolves.count, 1)
        XCTAssertTrue(server.clientEventBodies("start-timeout").isEmpty)
        _ = await playback.stop()
        server.http.stop()
    }

    /// #131: a pause before the first picture suspends the start timeout; playing again re-arms it.
    func testAPauseBeforeTheFirstPictureSuspendsTheStartTimeout() async throws {
        try requireFixture()
        let server = try FakePigTVServer(resolve: { count, _ in FakePigTVServer.decision(session: "hang\(count)") })
        let playback = PlaybackModel(channel: channel(), client: try server.client())
        playback.startTimeout = 1.5
        playback.start()
        try await waitFor("item installed") { playback.ready }
        playback.player.pause()
        try await Task.sleep(for: .seconds(3))
        XCTAssertNil(playback.error, "paused, not hung")
        XCTAssertTrue(server.clientEventBodies("start-timeout").isEmpty)
        playback.player.play()
        try await waitFor("the re-armed start timeout", timeout: 6) { playback.error != nil }
        try await waitFor("the start-timeout report") { server.clientEventBodies("start-timeout").count == 1 }
        _ = await playback.stop()
        server.http.stop()
    }
}
