import XCTest
import AVFoundation
import Combine
import SwiftUI
@testable import PigBase
@testable import PigState
@testable import PlayerCore
@testable import PlayerUI
@testable import RecordingsCore

/// A recording that stops, ends or is interrupted once it has played, with AVPlayer really playing the bundled fixture
/// from a socket on 127.0.0.1 (as `RealPlaybackTests`).
@MainActor
final class RecordingStopTests: XCTestCase {
    /// A 90 s recording in 45 two-second pieces, whose pieces from `arriving` on arrive after `hold` seconds.
    private final class File: @unchecked Sendable {
        let arriving = Locked(Int.max)
        /// How long those take, asked for now.
        let hold = Locked(120.0)
        static let pieces = 45

        static var playlist: Data {
            var text = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-PLAYLIST-TYPE:VOD\n"
            for n in 0..<pieces {
                if n % 3 == 0 { text += (n > 0 ? "#EXT-X-DISCONTINUITY\n" : "") + "#EXT-X-MAP:URI=\"fixture-init.mp4\"\n" }
                text += "#EXTINF:2.000000,\npiece-\(n).m4s\n"
            }
            return Data((text + "#EXT-X-ENDLIST\n").utf8)
        }

        func answer(_ request: LocalHTTPServer.Request) -> LocalHTTPServer.Response? {
            guard request.path.hasPrefix("/api/recordings/"),
                  let name = request.path.split(separator: "/").last.map(String.init) else { return nil }
            if name == "playback" {
                return .json(#"{"url":"/api/recordings/4242/file.m3u8","container":"hls"}"#)
            }
            if name == "file.m3u8" { return .init(status: 200, contentType: HLSFixture.contentType(name), body: Self.playlist) }
            guard name.hasPrefix("piece-"), let n = Int(name.dropFirst(6).dropLast(4)),
                  let data = HLSFixture.contents["fixture-seg\(n % 3).m4s"] else { return nil }
            return .init(status: 200, contentType: HLSFixture.contentType(name), body: data, delay: n >= arriving.value ? hold.value : 0)
        }
    }

    private var servers: [FakePigTVServer] = []
    private var keys: [String] = []

    override func setUp() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
    }

    override func tearDown() async throws {
        servers.forEach { $0.http.stop() }
        servers = []
        keys.forEach(UserDefaults.standard.removeObject(forKey:))
        keys = []
    }

    private func server(_ file: File, position: String = #"{"position_sec":0,"watched":false}"#,
                        watch: (@Sendable (Int) -> LocalHTTPServer.Response)? = nil) throws -> FakePigTVServer {
        let server = try FakePigTVServer(watch: watch, position: .json(position), routes: .init(answer: { request in
            request.method == "GET" ? file.answer(request) : nil
        }))
        servers.append(server)
        if let key = try server.client().localResumeKey(4242) {
            keys.append(key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        return server
    }

    private func recording(_ status: String = "completed") throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":4242,"title":"Harness","status":"\#(status)","watch_live":\#(status == "recording"),"duration_sec":90}"#.utf8))
    }

    private func waitFor(_ what: String, timeout: TimeInterval = 20, _ condition: () -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out after \(timeout) s waiting for \(what)", file: file, line: line)
        throw XCTSkip("timed out")
    }

    private func clock(_ playback: RecordingPlayerModel) -> Double { playback.player.currentTime().seconds }

    nonisolated private static func live(recording: Bool) -> String {
        #"{"url":"/api/recordings/4242/file.m3u8","container":"hls","recording":\#(recording),"videoRange":"SDR","fps":"25/1","durationSec":90}"#
    }
    nonisolated private static let finished = #"{"error":"Recording is finished: play it instead","finished":true}"#

    /// PigTV #615: only a play resumed from its card carried on where it was: a Sport card's, Start again and Watch from
    /// start began again at the start, and Play asked about Resume. Every way in now carries on at the same place.
    func testTryAgainCarriesOnWhicheverWayItWasOpened() async throws {
        let ways: [(String, (Recording, APIClient) -> RecordingPlayerModel)] = [
            ("Play", { RecordingPlayerModel(recording: $0, client: $1) }),
            ("a Sport card, or Start again", { RecordingPlayerModel(recording: $0, client: $1, fromBeginning: true) }),
            ("Watch from start, finished since", { RecordingPlayerModel(recording: $0, client: $1, fromStart: true) }),
            ("Resume on the card", { RecordingPlayerModel(recording: $0, client: $1, resumeAt: 20) }),
        ]
        for (way, open) in ways {
            // The server's answer would be asked about (20 s), were it used again.
            let server = try server(File(), position: #"{"position_sec":20,"watched":false}"#,
                                    watch: { _ in .json(Self.finished, status: 409) })
            let playback = open(try recording(), try server.client())
            playback.autoSkip = false
            playback.start()
            try await waitFor("\(way): the start") { playback.hasPlayed || playback.resumePrompt != nil }
            if playback.resumePrompt != nil { playback.chooseResume(false) }
            try await waitFor("\(way): playing") { playback.hasPlayed && playback.timeline() != nil }
            playback.seek(toTime: 50)
            try await waitFor("\(way): past 50 s") { self.clock(playback) > 50.2 }
            playback.fileFailed()
            XCTAssertEqual(playback.error, RecordingPlayerModel.stoppedText, "\(way): it had started")
            XCTAssertTrue(playback.canRetry, way)
            playback.retry()
            try await waitFor("\(way): playing again") { playback.hasPlayed || playback.resumePrompt != nil }
            XCTAssertNil(playback.resumePrompt, "\(way): no question")
            XCTAssertGreaterThan(clock(playback), 47, "\(way): at the same place")
            await playback.stop()
        }
    }

    /// PigTV #614: a finished recording whose file stops arriving mid-play stood still, with nothing said and no way on.
    /// It now says Buffering, then that it stopped, and Try again carries on at the same place.
    func testARecordingWhoseFileStopsArrivingSaysSoAndCarriesOnThere() async throws {
        let file = File()
        file.arriving.value = 4 // 8 s of it
        let server = try server(file)
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client(), fromBeginning: true)
        playback.autoSkip = false
        playback.stallTimeout = 6
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        try await waitFor("Buffering") { playback.buffering }
        XCTAssertNil(playback.error, "not at once: it may come back")
        try await waitFor("the error", timeout: 10) { playback.error != nil }
        XCTAssertEqual(playback.error, RecordingPlayerModel.stoppedText, "it had started")
        XCTAssertTrue(playback.canRetry)
        XCTAssertFalse(playback.buffering)
        XCTAssertNil(playback.player.currentItem, "that play of it is over")
        file.arriving.value = .max
        playback.retry()
        try await waitFor("playing after Try again") { playback.hasPlayed }
        XCTAssertGreaterThan(clock(playback), 3.9, "at the same place")
        await playback.stop()
    }

    /// PigTV #614: a wait that ends in time plays on by itself.
    func testAShortWaitPlaysOn() async throws {
        let file = File()
        file.arriving.value = 4 // 8 s of it, then the next piece after 16 s
        file.hold.value = 16
        let playback = RecordingPlayerModel(recording: try recording(), client: try server(file).client(), fromBeginning: true)
        playback.autoSkip = false
        playback.bufferingAfter = 0.5
        playback.start()
        try await waitFor("Buffering", timeout: 30) { playback.buffering }
        file.arriving.value = .max
        try await waitFor("playing on by itself", timeout: 30) { self.clock(playback) > 9 && !playback.buffering }
        XCTAssertNil(playback.error)
        await playback.stop()
    }

    /// PigTV #614: one still being made waits as long as it takes (its channel may be off for a while): no error, and no
    /// new start, which would have nothing to play.
    func testARecordingStillBeingMadeWaitsForMore() async throws {
        let file = File()
        file.arriving.value = 4
        file.hold.value = 22
        let server = try server(file, watch: { _ in .json(Self.live(recording: true)) })
        let playback = RecordingPlayerModel(recording: try recording("recording"), client: try server.client(), fromStart: true)
        playback.autoSkip = false
        playback.bufferingAfter = 0.5
        playback.stallTimeout = 2
        playback.start()
        try await waitFor("Buffering", timeout: 30) { playback.buffering }
        let item = playback.player.currentItem
        try await Task.sleep(for: .seconds(4))
        XCTAssertNil(playback.error)
        XCTAssertTrue(playback.player.currentItem === item, "not started again")
        file.arriving.value = .max
        try await waitFor("playing on by itself", timeout: 30) { self.clock(playback) > 9 && !playback.buffering }
        await playback.stop()
    }

    /// PigTV #614: a viewer's pause, also one made during a wait, is not timed.
    func testAPauseIsNotTimed() async throws {
        let server = try server(File())
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client(), fromBeginning: true)
        playback.autoSkip = false
        playback.bufferingAfter = 0.2
        playback.stallTimeout = 6
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        playback.pause()
        try await Task.sleep(for: .seconds(7.5))
        XCTAssertNil(playback.error, "a pause is not timed")
        XCTAssertFalse(playback.buffering)
        playback.play()
        let before = clock(playback)
        try await waitFor("playing on") { self.clock(playback) > before + 0.5 }
        XCTAssertNil(playback.error)
        await playback.stop()

        let file = File()
        file.arriving.value = 3
        let waiting = RecordingPlayerModel(recording: try recording(), client: try self.server(file).client(), fromBeginning: true)
        waiting.autoSkip = false
        waiting.bufferingAfter = 0.2
        waiting.stallTimeout = 6
        waiting.start()
        try await waitFor("Buffering") { waiting.buffering }
        waiting.pause()
        try await waitFor("the pause seen") { !waiting.buffering }
        try await Task.sleep(for: .seconds(7))
        XCTAssertNil(waiting.error, "paused during the wait")
        waiting.play()
        try await waitFor("the wait begun again, then over", timeout: 12) { waiting.error != nil }
        await waiting.stop()
    }

    /// PigTV #614: the player reports that it could not play to the end (the item itself has not failed).
    func testAPlayThatCannotReachItsEndIsAStop() async throws {
        let server = try server(File())
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client(), fromBeginning: true)
        playback.autoSkip = false
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        let item = try XCTUnwrap(playback.player.currentItem)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        try await waitFor("the error") { playback.error != nil }
        XCTAssertEqual(playback.error, RecordingPlayerModel.stoppedText)
        XCTAssertTrue(playback.canRetry)
        await playback.stop()
    }

    /// PigTV #628: a finished recording that plays to its end closes the player, its place (the end) sent to the server.
    /// Going too far while looking for a moment does not: it lands 10 s short.
    func testARecordingThatPlaysToItsEndFinishes() async throws {
        let server = try server(File())
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client(), fromBeginning: true)
        playback.autoSkip = false
        playback.start()
        try await waitFor("playing") { playback.hasPlayed && playback.timeline() != nil }
        XCTAssertFalse(playback.finished)
        playback.seek(toTime: 90)
        try await waitFor("the seek") { self.clock(playback) > 70 }
        XCTAssertLessThan(clock(playback), 84)
        XCTAssertFalse(playback.finished)
        try await waitFor("the end", timeout: 30) { playback.finished }
        XCTAssertNil(playback.error)
        await playback.stop()
        let sent = server.http.requests(path: "/api/recordings/4242/position", method: "PUT")
            .compactMap { (try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any])?["position_sec"] as? Double }
        XCTAssertGreaterThan(sent.last ?? 0, 88, "its end is its place, which the server reads as watched")
    }

    /// PigTV #628: one that breaks off short of its length has not ended: the player stays, and says so (#614).
    func testAPlayThatEndsShortOfItsLengthIsAStop() async throws {
        let server = try server(File())
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client(), fromBeginning: true)
        playback.autoSkip = false
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: try XCTUnwrap(playback.player.currentItem))
        try await waitFor("the error") { playback.error != nil || playback.finished }
        XCTAssertFalse(playback.finished)
        XCTAssertEqual(playback.error, RecordingPlayerModel.stoppedText)
        await playback.stop()
    }

    /// PigTV #628: a recording still being made never closes the player at the end of what there is; once the server says
    /// it has finished, or that its file is being made, it does.
    func testARecordingStillBeingMadeDoesNotCloseThePlayer() async throws {
        for ending in [LocalHTTPServer.Response.json(Self.live(recording: false)), .json(Self.finished, status: 409)] {
            let done = Locked(false)
            let server = try server(File(), watch: { _ in done.value ? ending : .json(Self.live(recording: true)) })
            let playback = RecordingPlayerModel(recording: try recording("recording"), client: try server.client(), fromStart: true)
            playback.autoSkip = false
            playback.start()
            try await waitFor("playing") { playback.hasPlayed && playback.timeline() != nil }
            XCTAssertTrue(playback.watchingLive)
            playback.seek(toTime: 87)
            try await waitFor("the end of what there is", timeout: 30) { self.clock(playback) > 89.5 && playback.paused }
            try await waitFor("the server asked") { server.http.requests(path: "/api/recordings/4242/watch").count >= 2 }
            try await Task.sleep(for: .seconds(1))
            XCTAssertFalse(playback.finished, "still being made")
            XCTAssertNil(playback.error)
            done.value = true
            playback.seek(toTime: 87)
            playback.play()
            try await waitFor("the end once nothing more is recorded", timeout: 30) { playback.finished }
            await playback.stop()
        }
    }

    /// PigTV #628: the real screen goes back to its page by itself, once its place has been sent.
    func testTheScreenClosesByItselfAtTheEnd() async throws {
        let server = try server(File())
        let page = Page()
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.rootViewController = UIHostingController(rootView: PageWithPlayer(
            page: page, recording: try recording(), client: try server.client()))
        window.makeKeyAndVisible()
        defer { window.rootViewController = nil; window.isHidden = true }
        page.playing = true
        try await waitFor("the player closing at the end", timeout: 40) { !page.playing }
        try await waitFor("the page told, after the player has stopped") { page.closed }
        XCTAssertFalse(server.http.requests(path: "/api/recordings/4242/position", method: "PUT").isEmpty)
    }

    /// PigTV #628: an offline play that reached its end is not asked "Resume from" its end, which would close at once.
    func testAPlaceAtTheEndIsNotResumed() async throws {
        let server = try server(File(), position: #"{"position_sec":85,"watched":false}"#)
        let playback = RecordingPlayerModel(recording: try recording(), client: try server.client())
        playback.autoSkip = false
        playback.start()
        try await waitFor("playing") { playback.hasPlayed || playback.resumePrompt != nil }
        XCTAssertNil(playback.resumePrompt)
        XCTAssertLessThan(clock(playback), 5, "from the start")
        await playback.stop()
    }
}

@MainActor private final class Page: ObservableObject {
    @Published var playing = false
    var closed = false
}

/// A page that opens the recording player as the app's pages do; it resumes 5 s before the end.
private struct PageWithPlayer: View {
    @ObservedObject var page: Page
    let recording: Recording
    let client: APIClient

    var body: some View {
        Color.gray.fullScreenCover(isPresented: $page.playing) {
            RecordingPlayerScreen(recording: recording, client: client, resumeAt: 85) { page.closed = true }
        }
    }
}
