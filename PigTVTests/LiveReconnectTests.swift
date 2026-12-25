import XCTest
import AVFoundation
@testable import PigBase
@testable import PigState
@testable import PlayerCore

/// PigTV #616: what a live play keeps when its stream is reconnected, with AVPlayer really playing the bundled fixture.
@MainActor
final class LiveReconnectTests: XCTestCase {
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

    /// The fixture with English and French subtitles.
    private func subtitledServer() throws -> FakePigTVServer {
        try FakePigTVServer(routes: .init(answer: { request in
            guard request.path.hasPrefix("/api/transcode/"), let name = request.path.split(separator: "/").last.map(String.init) else { return nil }
            func text(_ text: String, _ type: String) -> LocalHTTPServer.Response {
                .init(status: 200, contentType: type, body: Data(text.utf8))
            }
            let playlist = "application/vnd.apple.mpegurl"
            switch name {
            case "master.m3u8":
                let master = String(decoding: HLSFixture.contents[name] ?? Data(), as: UTF8.self)
                let lines = master.split(separator: "\n").flatMap { line -> [String] in
                    guard line.hasPrefix("#EXT-X-STREAM-INF") else { return [String(line)] }
                    return [("English", "en", "YES"), ("French", "fr", "NO")].map {
                        #"#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="\#($0.0)",LANGUAGE="\#($0.1)",DEFAULT=\#($0.2),AUTOSELECT=YES,URI="subs-\#($0.1).m3u8""#
                    } + [String(line) + #",SUBTITLES="subs""#]
                }
                return text(lines.joined(separator: "\n") + "\n", playlist)
            case "subs-en.m3u8", "subs-fr.m3u8":
                return text("#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:6\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:6.0,\n"
                            + name.replacingOccurrences(of: "m3u8", with: "vtt") + "\n#EXT-X-ENDLIST\n", playlist)
            case "subs-en.vtt", "subs-fr.vtt":
                return text("WEBVTT\n\n00:00.000 --> 00:06.000\n\(name)\n", "text/vtt")
            default: return nil
            }
        }))
    }

    /// Before, a reconnect put the subtitles (and the sound) back on the stream's own choice.
    func testTheViewersSubtitlesAreChosenAgainAfterAReconnect() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        let server = try subtitledServer()
        defer { server.http.stop() }
        let channel = Channel(rawID: "harness-subs", sourceId: 1, name: "Harness", logo: nil, category: nil, now: nil, next: nil)
        let playback = PlaybackModel(channel: channel, client: try server.client())
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        await playback.loadTracks()
        let french = try XCTUnwrap(playback.subtitleTracks.first { $0.name.hasPrefix("French") }, "\(playback.subtitleTracks)")
        XCTAssertFalse(french.selected)
        playback.selectTrack(french.id)
        XCTAssertEqual(playback.subtitleTracks.first(where: \.selected)?.id, french.id, "control: chosen")
        let first = playback.player.currentItem

        playback.playbackFailed(detail: "Synthetic stop")
        XCTAssertTrue(playback.subtitleTracks.isEmpty, "the old stream's choices are never offered for the new one")
        try await waitFor("the reconnect") { playback.player.currentItem != nil && playback.player.currentItem !== first && !playback.reconnecting }
        try await waitFor("the subtitles read again, by itself") { !playback.subtitleTracks.isEmpty }
        XCTAssertEqual(playback.subtitleTracks.first(where: \.selected)?.name, french.name)

        // Off is a choice too.
        playback.selectTrack(PlaybackModel.subtitleOffID)
        let second = playback.player.currentItem
        playback.playbackFailed(detail: "Synthetic stop")
        try await waitFor("the second reconnect") { playback.player.currentItem != nil && playback.player.currentItem !== second && !playback.reconnecting }
        try await waitFor("the subtitles read again") { !playback.subtitleTracks.isEmpty }
        XCTAssertEqual(playback.subtitleTracks.first(where: \.selected)?.id, PlaybackModel.subtitleOffID)
        _ = await playback.stop()
    }

    /// PigTV #616: played on after half an hour's pause, the stream starts again as a reconnect does, whatever the old one's
    /// player says first: before, the player's view went, and Picture in Picture with it.
    func testAfterHalfAnHoursPauseItReconnects() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let channel = Channel(rawID: "harness-long", sourceId: 1, name: "Harness", logo: nil, category: nil, now: nil, next: nil)
        let playback = PlaybackModel(channel: channel, client: try server.client())
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        let first = playback.player.currentItem
        playback.livePauseChanged(paused: true, now: Date().addingTimeInterval(-31 * 60))
        playback.timeControlChanged(.playing)
        XCTAssertTrue(playback.reconnecting)
        XCTAssertFalse(playback.ready)
        try await waitFor("the new stream playing") { !playback.reconnecting && playback.player.currentItem !== first }
        XCTAssertNil(playback.error)
        XCTAssertNotNil(playback.player.currentItem)
        _ = await playback.stop()
    }

    /// PigTV #616: the Apple TV player's icon kept its own idea of a pause: one it had not made itself (a call, Siri, the
    /// stream started again after a long pause) left it wrong until the next press.
    func testThePausedIconFollowsThePlayer() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let channel = Channel(rawID: "harness-paused", sourceId: 1, name: "Harness", logo: nil, category: nil, now: nil, next: nil)
        let playback = PlaybackModel(channel: channel, client: try server.client())
        playback.start()
        try await waitFor("playing") { playback.hasPlayed }
        XCTAssertFalse(playback.paused)
        playback.player.pause() // not by the player's own button
        try await waitFor("the pause shown") { playback.paused }
        playback.player.play()
        try await waitFor("playing on shown") { !playback.paused }
        playback.pause()
        XCTAssertTrue(playback.paused, "the button's own at once")
        try await waitFor("the pause seen") { playback.isLivePaused }
        // Played on after 31 minutes: the stream is started again, and it is not paused.
        playback.livePauseChanged(paused: false, now: Date().addingTimeInterval(31 * 60))
        XCTAssertFalse(playback.paused)
        _ = await playback.stop()
    }
}
