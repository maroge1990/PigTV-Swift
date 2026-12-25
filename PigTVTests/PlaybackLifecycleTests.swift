import XCTest
import AVFoundation
import UIKit
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

// URLProtocol intercepts every request, including unexpected routes. No fixture
// can fall through to a real server. Tests run serially in the shared scheme.
private final class SyntheticServer: @unchecked Sendable {
    struct Reply {
        var status: Int
        var json: String
        var delay: TimeInterval = 0
    }
    private let lock = NSLock()
    private var requests: [(path: String, method: String, body: Data)] = []
    private let handler: @Sendable (String, String, Int) -> Reply

    init(_ handler: @escaping @Sendable (String, String, Int) -> Reply) { self.handler = handler }

    func receive(_ request: URLRequest) -> Reply {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let size = stream.read(&bytes, maxLength: bytes.count)
                if size <= 0 { break }
                body.append(contentsOf: bytes.prefix(size))
            }
        }
        return lock.withLock {
            let path = request.url!.path
            let method = request.httpMethod ?? "GET"
            requests.append((path, method, body))
            return handler(path, method, requests.filter { $0.path == path }.count)
        }
    }

    var captured: [(path: String, method: String, body: Data)] { lock.withLock { requests } }
}

private final class SyntheticProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var server: SyntheticServer!
    private let lock = NSRecursiveLock()
    private var cancelled = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let reply = Self.server.receive(request)
        DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) { [self] in
            lock.withLock {
                guard !cancelled else { return }
                let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                    httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(reply.json.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }
    override func stopLoading() { lock.withLock { cancelled = true } }
}

@MainActor
final class PlaybackLifecycleTests: XCTestCase {
    private let viewer = #"{"conflict":{"type":"viewer-in-progress","message":"Another device is watching."}}"#

    private func client(_ server: SyntheticServer, modern: Bool = false, address: String = "https://fixture.invalid") throws -> APIClient {
        SyntheticProtocol.server = server
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SyntheticProtocol.self]
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.7.0","build":"0503","apiVersion":1,"features":{"library":true,"playbackResolve":true,"recordingPlaybackPolling":true,"epgLogoFallback":true,"playbackTerminalStatus":true}}"#.utf8))
        return APIClient(address: try ServerAddress(address), token: "fixture",
            session: URLSession(configuration: configuration), info: modern ? info : nil)
    }

    private func model(_ client: APIClient) -> PlaybackModel {
        PlaybackModel(channel: Channel(rawID: "42", sourceId: 1, name: "Synthetic",
            logo: nil, category: nil, now: nil, next: nil), client: client)
    }

    private func eventually(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<1500 { // up to 15 s: a busy Mac needs it, and it ends as soon as the condition holds (#444)
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Condition did not become true", file: file, line: line)
    }

    func testConfirmedTakeoverNeverReleasesOrResolves() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 200, json: #"{"status":"taken-over"}"#) }
        let playback = model(try client(server, modern: true))
        await playback.recoverAfterFailure(session: "removed")
        XCTAssertEqual(server.captured.map(\.path), ["/api/playback/removed/terminal-status"])
        XCTAssertEqual(playback.error, "Playback moved to another device.")
        XCTAssertFalse(playback.canRetry)
        _ = await playback.stop()
        XCTAssertEqual(server.captured.count, 1)
    }

    func testNormalExpiryStillResolvesOnce() async throws {
        let server = SyntheticServer { path, _, _ in
            path.hasSuffix("terminal-status") ? .init(status: 200, json: #"{"status":"none"}"#) : .init(status: 503, json: "{}")
        }
        let playback = model(try client(server, modern: true))
        await playback.recoverAfterFailure(session: "expired")
        try await eventually { playback.error != nil }
        XCTAssertEqual(server.captured.map(\.path), ["/api/playback/expired/terminal-status", "/api/playback/resolve"])
        _ = await playback.stop()
    }

    func testDismissDuringTerminalCheckCannotChangeStoppedPlayer() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 200, json: #"{"status":"taken-over"}"#, delay: 0.1) }
        let playback = model(try client(server, modern: true))
        let recovery = Task { await playback.recoverAfterFailure(session: "removed") }
        try await eventually { server.captured.count == 1 }
        _ = await playback.stop()
        await recovery.value
        XCTAssertNil(playback.error)
        XCTAssertEqual(server.captured.count, 1)
    }

    func testViewerTakeoverRequiresExplicitAction() async throws {
        let viewer = viewer
        let server = SyntheticServer { _, _, _ in .init(status: 409, json: viewer) }
        let playback = model(try client(server))
        playback.start()
        try await eventually { playback.viewerConflict != nil }
        XCTAssertEqual(server.captured.count, 1)
        let first = try JSONSerialization.jsonObject(with: server.captured[0].body) as! [String: Any]
        XCTAssertEqual(first["force"] as? Bool, false)
        playback.start() // a repeated appearance cannot bypass a conflict prompt
        XCTAssertEqual(server.captured.count, 1)
        playback.confirmViewerStop()
        try await eventually { server.captured.count == 2 && playback.viewerConflict != nil }
        let confirmed = try JSONSerialization.jsonObject(with: server.captured[1].body) as! [String: Any]
        XCTAssertEqual(confirmed["force"] as? Bool, true)
        _ = await playback.stop()
    }

    /// #5: simultaneous failure signals are one failure; a reconnect whose resolve keeps failing tries again up to
    /// the window's three re-resolves (never forced), then shows the error with Retry.
    func testRepeatedFailureSignalsAreOneFailureAndReResolvesAreBounded() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 503, json: "{}") }
        let playback = model(try client(server))
        playback.recoveryDelays = [0, 0, 0]
        playback.playbackStarted() // AVPlayer's playing signal, without real media.
        playback.playbackFailed(detail: "Synthetic failure")
        playback.playbackFailed(detail: "Duplicate failure")
        try await eventually { playback.error != nil }
        XCTAssertEqual(server.captured.count, 3, "three re-resolves in the window, then the error")
        XCTAssertTrue(playback.canRetry)
        XCTAssertFalse(playback.reconnecting)
        XCTAssertTrue(playback.error!.contains("The stream ended"))
        for request in server.captured {
            let body = try JSONSerialization.jsonObject(with: request.body) as! [String: Any]
            XCTAssertEqual(body["force"] as? Bool, false)
        }
        playback.playbackFailed(detail: "Another signal")
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(server.captured.count, 3)
        playback.retry()
        try await eventually { server.captured.count == 4 && playback.error != nil }
        _ = await playback.stop()
    }

    /// #139: a reconnect's resolve that fails for a permanent reason shows the error at once, without retries.
    func testPermanentResolveErrorsAreNotRetried() async throws {
        for status in [401, 403, 404, 409] {
            let server = SyntheticServer { _, _, _ in .init(status: status, json: #"{"error":"no"}"#) }
            let playback = model(try client(server))
            playback.recoveryDelays = [0, 0, 0]
            playback.playbackStarted()
            playback.playbackFailed(detail: "Synthetic failure")
            try await eventually { playback.error != nil }
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(server.captured.filter { $0.path == "/api/playback/resolve" }.count, 1, "HTTP \(status) is not retried")
            _ = await playback.stop()
        }
        XCTAssertNil(PlaybackModel.retryWait(after: PigTVError.decoding))
        XCTAssertEqual(PlaybackModel.retryWait(after: PigTVError.http(503)), 0)
        XCTAssertEqual(PlaybackModel.retryWait(after: URLError(.timedOut)), 0)
        XCTAssertNil(PlaybackModel.retryWait(after: PigTVError.rateLimited(retryAfterSec: 120)))
    }

    /// #147: a provider timeout the server explains in a sentence (shown to the viewer) is still a 5xx: retried.
    func testAShownProviderTimeoutIsRetried() async throws {
        for status in [500, 503] {
            let server = SyntheticServer { _, _, _ in
                .init(status: status, json: #"{"error":"The provider did not respond in time. It may be busy; try again in a few seconds."}"#)
            }
            let playback = model(try client(server))
            playback.recoveryDelays = [0, 0, 0]
            playback.playbackStarted()
            playback.playbackFailed(detail: "Synthetic failure")
            try await eventually { server.captured.filter { $0.path == "/api/playback/resolve" }.count >= 2 }
            _ = await playback.stop()
        }
        XCTAssertEqual(PlaybackModel.retryWait(after: PigTVError.serverMessage("The provider did not respond in time.", status: 500)), 0)
        XCTAssertNil(PlaybackModel.retryWait(after: PigTVError.serverMessage("The provider refused this channel (HTTP 403).", status: 404)))
    }

    /// #153: a channel the provider no longer has (its 404, sent wrapped in HTTP 500) is not retried: the viewer sees why at once.
    func testAMissingChannelIsNotRetriedThoughSentAs500() async throws {
        let server = SyntheticServer { _, _, _ in
            .init(status: 500, json: #"{"error":"This channel is not available from the provider (HTTP 404). It may be offline or have moved; a playlist sync may help."}"#)
        }
        let playback = model(try client(server))
        playback.recoveryDelays = [0, 0, 0]
        playback.playbackStarted()
        playback.playbackFailed(detail: "Synthetic failure")
        try await eventually { playback.error != nil }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(server.captured.filter { $0.path == "/api/playback/resolve" }.count, 1, "a missing channel is not retried")
        _ = await playback.stop()
        for lasting in ["This channel is not available. It may have been removed from the playlist; a playlist sync may help.",
                        "This channel is not available: the playlist has no stream address for it."] {
            XCTAssertNil(PlaybackModel.retryWait(after: PigTVError.serverMessage(lasting, status: 500)), lasting)
        }
        for passing in ["This channel is not available right now: its stream could not be opened. Try again in a few seconds.",
                        "The provider refused this channel (HTTP 502): its server had a problem. Try again in a few seconds.",
                        "The provider did not respond (connection refused). Its server may be down; try again shortly."] {
            XCTAssertEqual(PlaybackModel.retryWait(after: PigTVError.serverMessage(passing, status: 500)), 0, passing)
        }
    }

    /// #139: a 429 is retried no sooner than its retry-after.
    func testARateLimitedReconnectWaitsItsRetryAfter() async throws {
        let times = Locked<[Date]>([])
        let server = SyntheticServer { _, _, count in
            times.value.append(Date())
            return count == 1 ? .init(status: 429, json: #"{"error":"slow down","retryAfterSec":1}"#) : .init(status: 503, json: "{}")
        }
        let playback = model(try client(server))
        playback.recoveryDelays = [0, 0, 0]
        playback.playbackStarted()
        playback.playbackFailed(detail: "Synthetic failure")
        for _ in 0..<750 where server.captured.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        let t = times.value
        XCTAssertGreaterThanOrEqual(t.count, 2)
        XCTAssertGreaterThanOrEqual(t[1].timeIntervalSince(t[0]), 0.95, "the retry waited for the server's retry-after")
        _ = await playback.stop()
    }

    /// #140: when the old session could not be released, the next recovery still asks whether it was taken over,
    /// and a takeover stops it instead of resolving again.
    func testARetryAfterAFailedReleaseStillChecksForATakeover() async throws {
        let server = SyntheticServer { path, method, count in
            switch (method, path) {
            case ("POST", "/api/playback/resolve"):
                return count == 1 ? .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls"}"#)
                    : .init(status: 503, json: "{}")
            case ("DELETE", "/api/playback/s1"):
                return count <= 2 ? .init(status: 500, json: "{}") : .init(status: 200, json: #"{"success":true}"#)
            case ("GET", "/api/playback/s1/terminal-status"):
                return .init(status: 200, json: count == 1 ? #"{"status":"none"}"# : #"{"status":"taken-over"}"#)
            default:
                return .init(status: 404, json: "{}")
            }
        }
        let playback = model(try client(server, modern: true))
        playback.recoveryDelays = [0, 0.2, 0.2]
        playback.start()
        try await eventually { playback.ready }
        playback.playbackStarted()
        playback.playbackFailed(detail: "Synthetic failure")
        try await eventually { playback.error == "Playback moved to another device." }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(server.captured.filter { $0.path == "/api/playback/resolve" }.count, 1, "no resolve after the takeover")
        _ = await playback.stop()
    }

    /// #5: the re-resolves are spaced 0 / 3 / 10 s (scaled down here), with the Reconnecting card meanwhile.
    func testReResolvesAreSpacedOut() async throws {
        let times = Locked<[Date]>([])
        let server = SyntheticServer { _, _, _ in times.value.append(Date()); return .init(status: 503, json: "{}") }
        let playback = model(try client(server))
        playback.recoveryDelays = [0, 0.3, 0.6]
        playback.playbackStarted()
        let began = Date()
        playback.playbackFailed(detail: "Synthetic failure")
        try await eventually { server.captured.count == 2 }
        XCTAssertTrue(playback.reconnecting)
        XCTAssertNil(playback.error)
        for _ in 0..<750 where playback.error == nil { try await Task.sleep(for: .milliseconds(20)) }
        let t = times.value
        XCTAssertEqual(t.count, 3)
        XCTAssertLessThan(t[0].timeIntervalSince(began), 0.25, "the first re-resolve is immediate")
        XCTAssertGreaterThanOrEqual(t[1].timeIntervalSince(t[0]), 0.3)
        XCTAssertGreaterThanOrEqual(t[2].timeIntervalSince(t[1]), 0.6)
        XCTAssertNotNil(playback.error)
        _ = await playback.stop()
    }

    /// #5: going Back during the wait before a re-resolve issues nothing.
    func testStoppingDuringTheRecoveryWaitPreventsResolve() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 503, json: "{}") }
        let playback = model(try client(server))
        playback.recoveryDelays = [0, 0.3, 0.3]
        playback.playbackStarted()
        playback.playbackFailed(detail: "Synthetic failure")
        try await eventually { server.captured.count == 1 }
        _ = await playback.stop()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(server.captured.count, 1)
    }

    func testRecoveryConflictDoesNotForceTakeover() async throws {
        let viewer = viewer
        let server = SyntheticServer { _, _, _ in .init(status: 409, json: viewer) }
        let playback = model(try client(server))
        playback.playbackStarted()
        playback.playbackFailed(detail: "Session expired")
        try await eventually { playback.viewerConflict != nil }
        XCTAssertEqual(server.captured.count, 1)
        XCTAssertNil(playback.error)
        XCTAssertFalse(playback.reconnecting)
        _ = await playback.stop()
        playback.confirmViewerStop()
        playback.retry()
        XCTAssertEqual(server.captured.count, 1)
    }

    // #36 (Apple 400): the play-start carries zapMs, the press (the model is made then) to the first .playing, the wait
    // before the resolve included; once per play: a second play-start of the same play (a fallback item) has none.
    private func playStarts(_ server: SyntheticServer) -> [[String: Any]] {
        server.captured.filter { $0.path == "/api/playback/client-event" }
            .compactMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] }
            .filter { $0["event"] as? String == "play-start" }
    }

    func testThePlayStartCarriesTheWaitFromThePressOncePerPlay() async throws {
        let server = SyntheticServer { path, _, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls"}"#, delay: 0.2)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server, address: quietHost))
        try await Task.sleep(for: .milliseconds(300)) // where a channel change waits for the previous stream's release
        playback.start()
        try await eventually { playback.ready }
        playback.playbackStarted()
        playback.playbackStarted() // still playing: nothing more
        try await eventually { self.playStarts(server).count == 1 }
        let first = playStarts(server)[0]
        let zap = try XCTUnwrap(first["zapMs"] as? Int, "the play-start carries zapMs")
        let total = try XCTUnwrap(first["totalMs"] as? Double)
        XCTAssertGreaterThanOrEqual(zap, 500, "from the press, not the resolve")
        XCTAssertGreaterThan(Double(zap), total + 250, "it includes the wait before the resolve that totalMs leaves out")
        // After the play has played, the same play's next item (the stream-playlist fallback) reports its own start,
        // without zapMs.
        let noAlternates = [PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11868)]
        playback.playbackFailed(detail: "Synthetic", codeName: AVFoundationErrorDomain, code: -11868, errorCodes: noAlternates)
        playback.playbackStarted()
        try await eventually { self.playStarts(server).count == 2 }
        XCTAssertNil(playStarts(server)[1]["zapMs"], "one zapMs per play")
        _ = await playback.stop()
    }

    /// #36 (Apple 401, 400 Codex round 1): a fallback before any picture is still the viewer's wait: the play-start of
    /// the first picture, from the fallback item, carries zapMs, once.
    func testAFallbackBeforeTheFirstPictureCarriesZapOnce() async throws {
        let server = SyntheticServer { path, _, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls"}"#)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server, address: quietHost))
        try await Task.sleep(for: .milliseconds(200))
        playback.start()
        try await eventually { playback.ready }
        let noAlternates = [PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11868)]
        playback.playbackFailed(detail: "Synthetic", codeName: AVFoundationErrorDomain, code: -11868, errorCodes: noAlternates)
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/stream.m3u8")
        playback.playbackStarted()
        playback.playbackStarted()
        try await eventually { self.playStarts(server).count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(playStarts(server).count, 1)
        let zap = try XCTUnwrap(playStarts(server)[0]["zapMs"] as? Int, "the fallback's first picture carries zapMs")
        XCTAssertGreaterThanOrEqual(zap, 200)
        _ = await playback.stop()
    }

    /// #36 (Apple 401, 400 Codex round 1): a Watch that waits for its page to close is timed from the press.
    func testADeferredWatchIsTimedFromThePressNotThePageClosing() async throws {
        let app = AppModel()
        app.configureClientForTesting(try client(SyntheticServer { _, _, _ in .init(status: 200, json: "{}") }))
        app.presenter.present(.channelSchedule(GuideChannel(rawID: "b", sourceId: 1, name: "B", logo: nil, category: nil, programmes: [])))
        let pressed = ZapClock.now()
        app.playAfterClosingPages { app.beginPlayback(Channel(rawID: "a", sourceId: 1, name: "A", logo: nil, category: nil, now: nil, next: nil)) }
        XCTAssertNil(app.playback, "the play waits for the page")
        try await Task.sleep(for: .milliseconds(250))
        app.presenter.didDismiss()
        let model = try XCTUnwrap(app.playback)
        let start = try XCTUnwrap(model.zapClock.pressedAt)
        XCTAssertEqual(start, pressed, accuracy: 0.05, "the clock starts at the press")
        XCTAssertGreaterThanOrEqual(ZapClock.now() - start, 0.25, "the page's closing is in the wait")
        await app.endPlayback(model)
    }

    #if os(tvOS)
    // #35 (Apple 401, 399 Codex round 1): a mode inherited from the previous channel never outlives the tuning of a play
    // with no criteria; a conflict's decision screen gives it back too.
    private final class Recorder { var sent: [String] = []; var resume: CheckedContinuation<Void, Never>? }
    private let noInfo = #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls"}"#
    private func hdr() -> (AVDisplayCriteria, DisplayMode) {
        let mode = DisplayMode.make(videoMode: "copy", info: ResolveStreamInfo(fps: "50/1", videoRange: "PQ"))!
        return (mode.criteria()!, mode)
    }

    /// An HDR 50 Hz channel's view showed its mode, then a channel change handed it to `next`. Returns the window.
    private func inheritHDR(to next: PlaybackModel, _ recorder: Recorder) -> UIWindow {
        let hold = TVDisplayModeHold.shared
        hold.resetForTesting()
        hold.setCriteria = { _, criteria in recorder.sent.append(criteria == nil ? "default" : "mode") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let old = PlayerLayerView.LayerView()
        let oldID = UUID()
        old.play = oldID
        let (criteria, mode) = hdr()
        old.mode = mode
        old.criteria = criteria
        window.addSubview(old)
        hold.handOver(from: oldID, to: next.id)
        old.removeFromSuperview()
        return window
    }

    private func restoreHold() {
        TVDisplayModeHold.shared.setCriteria = TVDisplayModeHold.displayManager
        TVDisplayModeHold.shared.resetForTesting()
    }

    private struct NoCriteria: Error {}

    func testAnInheritedModeIsClearedWhenTheNextItemHasNoCriteriaOrTheirLoadFails() async throws {
        defer { restoreHold() }
        for fails in [false, true] {
            let noInfo = noInfo
            let server = SyntheticServer { path, _, _ in
                path == "/api/playback/resolve" ? .init(status: 200, json: noInfo) : .init(status: 200, json: #"{"success":true}"#)
            }
            let next = model(try client(server, address: quietHost))
            let recorder = Recorder()
            let window = inheritHDR(to: next, recorder) // the hold keeps the window weakly, as the app's lives on
            next.assetCriteriaLoader = { _ in if fails { throw NoCriteria() }; return nil }
            next.start()
            try await eventually { recorder.sent == ["mode", "default"] }
            _ = await next.stop()
            XCTAssertEqual(recorder.sent, ["mode", "default"], fails ? "a failed load" : "none")
            withExtendedLifetime(window) {}
        }
    }

    func testCriteriaThatNeverArriveGiveTheModeBackAtTheFirstPictureAndALateAnswerStillApplies() async throws {
        defer { restoreHold() }
        let noInfo = noInfo
        let server = SyntheticServer { path, _, _ in
            path == "/api/playback/resolve" ? .init(status: 200, json: noInfo) : .init(status: 200, json: #"{"success":true}"#)
        }
        let next = model(try client(server, address: quietHost))
        let recorder = Recorder()
        let window = inheritHDR(to: next, recorder)
        let (late, _) = hdr()
        next.assetCriteriaLoader = { _ in
            await withCheckedContinuation { recorder.resume = $0 }
            return late
        }
        let view = PlayerLayerView.LayerView()
        view.play = next.id
        window.addSubview(view)
        let bind = Invalidations.following(next, reads: { _ = next.displayCriteria }) { view.criteria = next.displayCriteria }
        next.start()
        try await eventually { next.ready && recorder.resume != nil }
        XCTAssertEqual(recorder.sent, ["mode"], "still tuning: the previous mode holds")
        next.playbackStarted()
        XCTAssertEqual(recorder.sent, ["mode", "default"], "the first picture with criteria still unknown")
        recorder.resume?.resume()
        try await eventually { next.displayCriteria != nil && view.criteria != nil }
        XCTAssertEqual(recorder.sent, ["mode", "default", "mode"], "the current item's late answer applies")
        bind.stop()
        view.removeFromSuperview()
        _ = await next.stop()
    }

    func testALateAnswerForAReplacedItemIsDropped() async throws {
        defer { restoreHold() }
        let noInfo = noInfo
        let server = SyntheticServer { path, _, _ in
            path == "/api/playback/resolve" ? .init(status: 200, json: noInfo) : .init(status: 200, json: #"{"success":true}"#)
        }
        let next = model(try client(server, address: quietHost))
        let recorder = Recorder()
        let window = inheritHDR(to: next, recorder)
        let (late, _) = hdr()
        next.assetCriteriaLoader = { _ in
            await withCheckedContinuation { recorder.resume = $0 }
            return late
        }
        let view = PlayerLayerView.LayerView()
        view.play = next.id
        window.addSubview(view)
        let bind = Invalidations.following(next, reads: { _ = next.displayCriteria }) { view.criteria = next.displayCriteria }
        next.start()
        try await eventually { next.ready && recorder.resume != nil }
        let noAlternates = [PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11868)]
        next.playbackFailed(detail: "Synthetic", codeName: AVFoundationErrorDomain, code: -11868, errorCodes: noAlternates)
        XCTAssertEqual(recorder.sent, ["mode", "default"])
        recorder.resume?.resume()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(next.displayCriteria, "the replaced item's answer is not the current item's")
        XCTAssertEqual(recorder.sent, ["mode", "default"])
        bind.stop()
        view.removeFromSuperview()
        _ = await next.stop()
    }

    func testAConflictAfterAChannelChangeGivesTheModeBack() async throws {
        defer { restoreHold() }
        let recording = #"{"conflict":{"type":"recording-in-progress","scheduleId":9,"title":"News","channelName":"One","endsAt":1893456000000}}"#
        let viewer = viewer
        for body in [viewer, recording] {
            let server = SyntheticServer { _, _, _ in .init(status: 409, json: body) }
            let next = model(try client(server))
            let recorder = Recorder()
            let window = inheritHDR(to: next, recorder) // the hold keeps the window weakly, as the app's lives on
            next.start()
            try await eventually { next.viewerConflict != nil || next.recordingConflict != nil }
            XCTAssertEqual(body == viewer ? next.viewerConflict != nil : next.recordingConflict != nil, true)
            XCTAssertEqual(recorder.sent, ["mode", "default"], "the decision screen shows no picture")
            _ = await next.stop()
            withExtendedLifetime(window) {}
        }
    }
    #endif

    func testAPlayThatNeverPlaysSendsNoZapAndAChannelChangeStartsItsOwnClock() async throws {
        let server = SyntheticServer { path, _, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls"}"#)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server, address: quietHost))
        playback.start()
        try await eventually { playback.ready }
        _ = await playback.stop()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(playStarts(server).isEmpty, "no picture, no play-start, no zapMs")
        XCTAssertFalse(playback.zapClock.reported)

        let app = AppModel()
        app.configureClientForTesting(try client(SyntheticServer { _, _, _ in .init(status: 200, json: "{}") }))
        app.beginPlayback(Channel(rawID: "a", sourceId: 1, name: "A", logo: nil, category: nil, now: nil, next: nil))
        let firstPress = try XCTUnwrap(app.playback?.zapClock.pressedAt)
        try await Task.sleep(for: .milliseconds(100))
        let changed = ZapClock.now()
        app.switchPlayback(to: Channel(rawID: "b", sourceId: 1, name: "B", logo: nil, category: nil, now: nil, next: nil))
        let secondPress = try XCTUnwrap(app.playback?.zapClock.pressedAt)
        XCTAssertGreaterThanOrEqual(secondPress, changed, "the channel change's clock starts at the change")
        XCTAssertGreaterThan(secondPress - firstPress, 0.09)
        if let playing = app.playback { await app.endPlayback(playing) }
    }

    func testInitialMediaFailureDoesNotAutomaticallyResolve() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 500, json: "{}") }
        let playback = model(try client(server))
        playback.playbackFailed(detail: "Route: transcode. PlayerError -1")
        XCTAssertTrue(playback.error!.contains("couldn’t start playing"))
        XCTAssertFalse(playback.error!.contains("PlayerError"), "#280: no code on the screen")
        XCTAssertTrue(playback.canRetry)
        playback.start() // a repeated appearance is not a manual Retry
        XCTAssertTrue(server.captured.isEmpty)
        _ = await playback.stop()
    }

    func testDismissedResolveReleasesLateSessionWithoutInstallingMedia() async throws {
        let server = SyntheticServer { path, method, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/late/stream.m3u8","sessionId":"late","container":"hls"}"#, delay: 0.1)
            }
            return .init(status: method == "DELETE" ? 200 : 500, json: #"{"success":true}"#)
        }
        let playback = model(try client(server))
        playback.start()
        try await eventually { !server.captured.isEmpty }
        let warning = await playback.stop()
        XCTAssertNil(warning)
        XCTAssertFalse(playback.ready)
        XCTAssertNil(playback.player.currentItem)
        XCTAssertEqual(server.captured.map(\.path), ["/api/playback/resolve", "/api/playback/late"])
        XCTAssertEqual(server.captured.last?.method, "DELETE")
        playback.start()
        XCTAssertEqual(server.captured.count, 2)
    }

    // Build 27: the item is installed and played as soon as the resolve
    // answers; the display mode comes from the decision, not an asset load
    // (which on the device held every start for ~3 s).
    func testStartInstallsTheItemWithoutWaitingForDisplayCriteria() async throws {
        let server = SyntheticServer { path, _, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls","videoMode":"copy","info":{"fps":"50/1","videoRange":"PQ","video":"hevc","width":3840,"height":2160}}"#)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server))
        var installedAt: Date?
        let watch = Invalidations.following(playback, reads: { _ = playback.ready }) {
            if playback.ready, installedAt == nil { installedAt = Date() }
        }
        let began = Date()
        playback.start()
        try await eventually { installedAt != nil }
        XCTAssertLessThan(installedAt!.timeIntervalSince(began), 1.5)
        #if os(tvOS)
        XCTAssertNotNil(playback.displayCriteria)
        #endif
        watch.stop()
        _ = await playback.stop()
    }

    // Build 27 fallbacks. The media host is an unanswered documentation
    // address (TEST-NET-1), so the real player item stays loading and only
    // the synthetic failures below drive the model.
    private let quietHost = "https://192.0.2.1"

    private func itemPath(_ playback: PlaybackModel) -> String? {
        (playback.player.currentItem?.asset as? AVURLAsset)?.url.path
    }
    private func itemQuery(_ playback: PlaybackModel) -> String? {
        (playback.player.currentItem?.asset as? AVURLAsset)?.url.query
    }

    func testNoCompatibleAlternatesPlaysTheStreamPlaylistOnce() async throws {
        let server = SyntheticServer { path, _, _ in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s1/master.m3u8","sessionId":"s1","container":"hls","videoMode":"copy","info":{"fps":"50/1","videoRange":"PQ"}}"#)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server, address: quietHost))
        playback.start()
        try await eventually { playback.player.currentItem != nil }
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/master.m3u8")
        let noAlternates = [PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11868)]
        playback.playbackFailed(detail: "Synthetic", codeName: AVFoundationErrorDomain, code: -11868, errorCodes: noAlternates)
        XCTAssertEqual(itemPath(playback), "/api/transcode/s1/stream.m3u8", "the same session's media playlist")
        XCTAssertEqual(itemQuery(playback), "token=fixture")
        XCTAssertTrue(playback.ready)
        XCTAssertNil(playback.error)
        #if os(tvOS)
        XCTAssertNil(playback.displayCriteria, "no display criteria for the fallback")
        #endif
        // A second failure is not retried again and resolves nothing.
        playback.playbackFailed(detail: "Synthetic", codeName: AVFoundationErrorDomain, code: -11868, errorCodes: noAlternates)
        XCTAssertNotNil(playback.error)
        XCTAssertTrue(playback.canRetry)
        try await Task.sleep(for: .milliseconds(50))
        // The player's conflict poll may get one request out before the failure stops it, and its diagnostics are posted;
        // it resolves nothing.
        XCTAssertEqual(server.captured.map(\.path).filter { !["/api/playback/conflict", "/api/playback/client-event"].contains($0) },
                       ["/api/playback/resolve"])
        _ = await playback.stop()
    }

    func testUnsupportedAudioFormatResolvesOnceWithAudioEncodeAndRemembers() async throws {
        let channelKey = "1:42"
        var remembered = UserDefaults.standard.stringArray(forKey: AudioEncodeMemory.key) ?? []
        remembered.removeAll { $0 == channelKey }
        UserDefaults.standard.set(remembered, forKey: AudioEncodeMemory.key)
        defer {
            let left = (UserDefaults.standard.stringArray(forKey: AudioEncodeMemory.key) ?? []).filter { $0 != channelKey }
            UserDefaults.standard.set(left, forKey: AudioEncodeMemory.key)
        }
        let server = SyntheticServer { path, _, count in
            if path == "/api/playback/resolve" {
                return .init(status: 200, json: #"{"strategy":"transcode","url":"/api/transcode/s\#(count)/stream.m3u8","sessionId":"s\#(count)","container":"hls","videoMode":"copy"}"#)
            }
            return .init(status: 200, json: #"{"success":true}"#)
        }
        let playback = model(try client(server, address: quietHost))
        playback.start()
        try await eventually { playback.player.currentItem != nil }
        let fmt = [PlayerErrorCode(domain: "CoreMediaErrorDomain", code: 1718449215)]
        playback.playbackFailed(detail: "Synthetic", codeName: "PlayerError", code: 1718449215, errorCodes: fmt)
        try await eventually { itemPath(playback) == "/api/transcode/s2/stream.m3u8" }
        let resolves = server.captured.filter { $0.path == "/api/playback/resolve" }
        XCTAssertEqual(resolves.count, 2)
        let first = try JSONSerialization.jsonObject(with: resolves[0].body) as! [String: Any]
        let second = try JSONSerialization.jsonObject(with: resolves[1].body) as! [String: Any]
        XCTAssertNil(first["audioEncode"])
        XCTAssertEqual(second["audioEncode"] as? Bool, true)
        XCTAssertEqual(second["force"] as? Bool, false, "a fallback never forces")
        XCTAssertTrue(server.captured.contains { $0.path == "/api/playback/s1" && $0.method == "DELETE" }, "the failed session is released first")
        XCTAssertTrue(AudioEncodeMemory.contains(channelKey))
        // The same error again: no third resolve.
        playback.playbackFailed(detail: "Synthetic", codeName: "PlayerError", code: 1718449215, errorCodes: fmt)
        XCTAssertNotNil(playback.error)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(server.captured.filter { $0.path == "/api/playback/resolve" }.count, 2)
        _ = await playback.stop()

        // A later play of the channel asks for audioEncode straight away.
        let later = model(try client(server, address: quietHost))
        later.start()
        try await eventually { server.captured.filter { $0.path == "/api/playback/resolve" }.count == 3 }
        let third = try JSONSerialization.jsonObject(with: server.captured.filter { $0.path == "/api/playback/resolve" }[2].body) as! [String: Any]
        XCTAssertEqual(third["audioEncode"] as? Bool, true)
        _ = await later.stop()
    }

    func testFallbackClassificationAndStreamURL() {
        XCTAssertEqual(PlaybackFallback.for([PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11868)]), .streamPlaylist)
        XCTAssertEqual(PlaybackFallback.for([PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11800),
                                             PlayerErrorCode(domain: NSOSStatusErrorDomain, code: 1718449215)]), .audioEncode)
        XCTAssertNil(PlaybackFallback.for([PlayerErrorCode(domain: NSURLErrorDomain, code: -11868)]))
        XCTAssertNil(PlaybackFallback.for([PlayerErrorCode(domain: AVFoundationErrorDomain, code: -11800)]))
        XCTAssertNil(PlaybackFallback.for([]))
        let master = URL(string: "http://tv.lan:3000/api/transcode/abc/master.m3u8?token=a%2Bb")!
        XCTAssertEqual(PlaybackModel.streamPlaylistURL(for: master)?.absoluteString, "http://tv.lan:3000/api/transcode/abc/stream.m3u8?token=a%2Bb")
        XCTAssertNil(PlaybackModel.streamPlaylistURL(for: URL(string: "http://tv.lan/api/transcode/abc/stream.m3u8")!))
    }

    func testStoppingBeforeRecoveryTaskRunsPreventsResolve() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 500, json: "{}") }
        let playback = model(try client(server))
        playback.playbackStarted()
        playback.playbackFailed(detail: "Expired")
        _ = await playback.stop()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(server.captured.isEmpty)
    }

    /// Whether a recording is paused lives in its AVPlayer, which tells no view: the model does, at each of its own changes.
    func testPausingARecordingRedrawsWhatShowsIt() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 200, json: "{}") }
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":12,"title":"Synthetic","status":"completed"}"#.utf8))
        let playback = RecordingPlayerModel(recording: recording, client: try client(server, modern: true))
        for change in [playback.play, playback.pause, playback.togglePause] {
            let redraws = await Invalidations.during(observing: [playback], reads: { _ = playback.paused }) { change() }
            XCTAssertGreaterThan(redraws, 0)
        }
        await playback.stop()
    }

    func testRecordingDismissDuringPreparationStopsPolling() async throws {
        let server = SyntheticServer { path, _, _ in
            if path.hasSuffix("markers") { return .init(status: 200, json: #"{"markers":[]}"#) }
            return .init(status: 202, json: #"{"status":"preparing","retryAfterSec":1}"#)
        }
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":12,"title":"Synthetic","status":"completed"}"#.utf8))
        let playback = RecordingPlayerModel(recording: recording, client: try client(server, modern: true))
        playback.start()
        try await eventually { playback.preparing }
        await playback.stop()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(server.captured.filter { $0.path.hasSuffix("playback") }.count, 1)
        XCTAssertNil(playback.player.currentItem)
        XCTAssertFalse(playback.ready)
        XCTAssertNil(playback.error)
    }

    func testRecordingDismissDuringResponseNeverStartsMedia() async throws {
        let server = SyntheticServer { path, _, _ in
            if path.hasSuffix("markers") { return .init(status: 200, json: #"{"markers":[]}"#) }
            return .init(status: 200, json: #"{"url":"/api/recordings/12/media.mp4","container":"mp4"}"#, delay: 0.2)
        }
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":12,"title":"Synthetic","status":"completed"}"#.utf8))
        let playback = RecordingPlayerModel(recording: recording, client: try client(server, modern: true))
        playback.start()
        try await eventually { server.captured.contains { $0.path == "/api/recordings/12/playback" } }
        await playback.stop()
        XCTAssertNil(playback.player.currentItem)
        XCTAssertFalse(playback.ready)
    }

    func testRecordingPreparationFailureRequiresExplicitRetry() async throws {
        let server = SyntheticServer { path, _, _ in
            if path.hasSuffix("markers") { return .init(status: 200, json: #"{"markers":[]}"#) }
            return .init(status: 500, json: #"{"status":"failed","reason":"file-missing"}"#)
        }
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":12,"title":"Synthetic","status":"completed"}"#.utf8))
        let playback = RecordingPlayerModel(recording: recording, client: try client(server, modern: true))
        playback.start()
        try await eventually { playback.canRetry }
        XCTAssertTrue(playback.error!.contains("missing"))
        playback.start()
        XCTAssertEqual(server.captured.filter { $0.path.hasSuffix("playback") }.count, 1)
        playback.retry()
        try await eventually { server.captured.filter { $0.path.hasSuffix("playback") }.count == 2 && playback.canRetry }
        await playback.stop()
    }

    // A1.2: "Last channel" memory. switchPlayback only ever builds
    // PlaybackModels and stops the outgoing one (never-started, so no
    // network call), so a plain client with no synthetic server is enough.
    func testAppModelRemembersPreviousChannelAndCanReturnToIt() throws {
        let app = AppModel()
        app.configureClientForTesting(try client(SyntheticServer { _, _, _ in .init(status: 200, json: "{}") }))
        let a = Channel(rawID: "a", sourceId: 1, name: "A", logo: nil, category: nil, now: nil, next: nil)
        let b = Channel(rawID: "b", sourceId: 1, name: "B", logo: nil, category: nil, now: nil, next: nil)
        let c = Channel(rawID: "c", sourceId: 1, name: "C", logo: nil, category: nil, now: nil, next: nil)
        app.beginPlayback(a)
        XCTAssertNil(app.previousChannel, "No previous channel until a switch happens")
        app.switchPlayback(to: b)
        XCTAssertEqual(app.previousChannel?.id, a.id)
        XCTAssertEqual(app.playback?.channel.id, b.id)
        app.switchPlayback(to: c)
        XCTAssertEqual(app.previousChannel?.id, b.id, "The memory tracks the most recent switch, not the original channel")
        app.returnToPreviousChannel()
        XCTAssertEqual(app.playback?.channel.id, b.id, "Returning swaps back to the remembered channel")
        XCTAssertEqual(app.previousChannel?.id, c.id, "Returning is itself a switch, so it updates the memory in turn")
    }

    func testAWaitingScheduleIsNotRecording() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 500, json: "{}") }
        let browse = BrowseModel(client: try client(server, modern: true))
        browse.schedules = try JSONDecoder().decode([ScheduledRecording].self, from: Data(#"[{"id":7,"title":"Show","channel_name":"Synthetic","program_start":1000,"program_end":3000,"status":"waiting"}]"#.utf8))
        XCTAssertTrue(browse.recordingChannels.isEmpty)
        XCTAssertEqual(browse.scheduledKeys.count, 1)
    }

    // Test block 1.9: starting a channel crashed with -[AVPlayerItem
    // setExternalMetadata:] unrecognized selector once AVKit was no longer
    // loaded on tvOS. Setting metadata must never crash, whether or not AVKit
    // provides the property.
    func testSettingExternalMetadataNeverCrashes() {
        let item = AVPlayerItem(url: URL(string: "http://127.0.0.1:1/master.m3u8")!)
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = "Test" as NSString
        PlaybackModel.setExternalMetadata([title], on: item)
    }

    // MARK: #268 sync marker (Labs › Sync marker button)

    /// The event carries what the player knows: its time, the live edge, how far behind it plays, its rate and whether it
    /// is still building its hold, with the watched time and stalls.
    func testASyncMarkerCarriesThePlayersState() throws {
        let event = SyncMarker.event(.init(currentTime: 1_000, seekableEnd: 1_031.5, watchedSec: 1_800, stalls: 3,
                                           rate: 0.97, catchingUp: true))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        XCTAssertEqual(json["event"] as? String, "av-desync")
        XCTAssertEqual(json["currentTime"] as? Double, 1_000)
        XCTAssertEqual(json["bufferedEnd"] as? Double, 1_031.5)
        XCTAssertEqual(json["behindLive"] as? Double, 31.5)
        XCTAssertEqual(json["watchedSec"] as? Double, 1_800)
        XCTAssertEqual(json["stalls"] as? Int, 3)
        XCTAssertEqual(json["rate"] as? Double, 0.97)
        XCTAssertEqual(json["catchingUp"] as? Bool, true)
        // Nothing known (no item yet): no times and no distance, never a NaN.
        let empty = SyncMarker.event(.init(currentTime: .nan, seekableEnd: nil, watchedSec: 0, stalls: 0, rate: 0, catchingUp: false))
        let bare = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(empty)) as? [String: Any])
        XCTAssertNil(bare["currentTime"]); XCTAssertNil(bare["bufferedEnd"]); XCTAssertNil(bare["behindLive"])
        XCTAssertEqual(bare["catchingUp"] as? Bool, false)
    }

    func testOneSyncMarkerEveryTenSeconds() {
        var gate = SyncMarker.Gate()
        let t0 = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(gate.accept(at: t0))
        XCTAssertFalse(gate.accept(at: t0.addingTimeInterval(1)))
        XCTAssertFalse(gate.accept(at: t0.addingTimeInterval(9.9)))
        XCTAssertTrue(gate.accept(at: t0.addingTimeInterval(10)), "ten seconds on, the next is sent")
        XCTAssertFalse(gate.accept(at: t0.addingTimeInterval(15)), "counted from the last one sent, not the last press")
        XCTAssertTrue(gate.accept(at: t0.addingTimeInterval(20.5)))
    }

    /// Pressed twice within 10 s, the player sends one av-desync event to the client-event route, and nothing else.
    func testPressingTheSyncMarkerTwiceSendsOneEvent() async throws {
        let server = SyntheticServer { _, _, _ in .init(status: 200, json: "{}") }
        let playback = model(try client(server, modern: true))
        let t0 = Date()
        XCTAssertTrue(playback.markSoundOutOfStep(now: t0))
        XCTAssertFalse(playback.markSoundOutOfStep(now: t0.addingTimeInterval(4)), "ignored")
        try await eventually { server.captured.contains { $0.path == "/api/playback/client-event" } }
        try await Task.sleep(for: .milliseconds(200))
        let sent = server.captured.filter { $0.path == "/api/playback/client-event" }
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(server.captured.count, 1, "nothing else is asked: playback is untouched")
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(sent.first).body) as? [String: Any])
        XCTAssertEqual(json["event"] as? String, "av-desync")
        XCTAssertEqual(json["catchingUp"] as? Bool, false)
        XCTAssertEqual(json["rate"] as? Double, 0)
        XCTAssertEqual(json["stalls"] as? Int, 0)
        XCTAssertTrue(playback.markSoundOutOfStep(now: t0.addingTimeInterval(11)), "after 10 s, another")
        // Sent before the test ends: left on its way, it reached the next test's server (#444).
        try await eventually { server.captured.filter { $0.path == "/api/playback/client-event" }.count == 2 }
    }

    #if os(tvOS)
    // The TV switches display mode through UIWindow.avDisplayManager, an AVKit
    // category. If AVKit stops being loaded, that call crashes at channel start.
    func testAVKitCategoriesAreAvailableOnTV() {
        XCTAssertTrue(UIWindow.instancesRespond(to: NSSelectorFromString("avDisplayManager")),
                      "AVKit is not loaded: display-mode switching would crash")
        XCTAssertTrue(AVPlayerItem.instancesRespond(to: NSSelectorFromString("setExternalMetadata:")))
    }
    #endif
}
