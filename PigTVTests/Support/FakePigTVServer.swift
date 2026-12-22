import Foundation
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SettingsUI
@testable import SportCore

/// The bundled HLS fixture (PigTVTests/Fixtures/HLS): 6 s of testsrc2 + a
/// 440 Hz tone, H.264 Main 320×180 25 fps + AAC-LC, three 2 s fMP4 segments,
/// `stream.m3u8` (media playlist) and `master.m3u8` (one variant with
/// FRAME-RATE and VIDEO-RANGE=SDR, as the server's buildMasterPlaylist).
enum HLSFixture {
    static let files = ["master.m3u8", "stream.m3u8", "fixture-init.mp4",
                        "fixture-seg0.m4s", "fixture-seg1.m4s", "fixture-seg2.m4s"]

    /// File name → contents, read once from the test bundle.
    static let contents: [String: Data] = {
        let bundle = Bundle(for: BundleToken.self)
        var found: [String: Data] = [:]
        // Synchronized folders may copy resources flat or keep the folder;
        // look for each name anywhere in the bundle.
        let enumerator = FileManager.default.enumerator(at: bundle.bundleURL, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            if files.contains(url.lastPathComponent), found[url.lastPathComponent] == nil {
                found[url.lastPathComponent] = try? Data(contentsOf: url)
            }
        }
        return found
    }()

    static var isComplete: Bool { files.allSatisfy { contents[$0] != nil } }

    /// The master playlist with another VIDEO-RANGE (e.g. "PQ").
    static func master(videoRange: String) -> Data {
        let text = String(decoding: contents["master.m3u8"] ?? Data(), as: UTF8.self)
        return Data(text.replacingOccurrences(of: "VIDEO-RANGE=SDR", with: "VIDEO-RANGE=\(videoRange)").utf8)
    }

    /// #17: a 90 s playlist (the three segments 15 times, a discontinuity before each repeat), so a live-edge join is
    /// told apart from the start (its target is 60 s).
    static func longPlaylist(repeats: Int = 15) -> Data {
        var text = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-PLAYLIST-TYPE:VOD\n"
        for n in 0..<repeats {
            if n > 0 { text += "#EXT-X-DISCONTINUITY\n" }
            text += "#EXT-X-MAP:URI=\"fixture-init.mp4\"\n"
            for s in 0..<3 { text += "#EXTINF:2.000000,\nfixture-seg\(s).m4s\n" }
        }
        return Data((text + "#EXT-X-ENDLIST\n").utf8)
    }

    static func contentType(_ name: String) -> String {
        if name.hasSuffix(".m3u8") { return "application/vnd.apple.mpegurl" }
        if name.hasSuffix(".mp4") { return "video/mp4" }
        return "video/iso.segment"
    }

    private final class BundleToken {}
}

/// A minimal PigTV server for real-playback tests, on one LocalHTTPServer:
/// - `POST /api/playback/resolve` → the decision `resolve` returns (by default,
///   session `s<n>` pointing at `/api/transcode/s<n>/master.m3u8`);
/// - `GET /api/transcode/<session>/<file>` → the HLS fixture (any session;
///   a session whose name contains `pq` serves a VIDEO-RANGE=PQ master; in a
///   session containing `hang` no media arrives (init and segments wait 120 s),
///   and in one containing `stall` the last segment does, so play stops after 4 s);
/// - `GET /api/playback/conflict` → `null`;
/// - `POST /api/playback/client-event`, `POST /api/playback/conflict/decline`,
///   `DELETE /api/playback/<session>` → `{"success":true}`;
/// - recordings: `GET /api/recordings/<id>/playback` →
///   `{url: …/<id>/stream.m3u8, container: "hls"}`, `…/markers` → one ad
///   break 1–2 s, and `/api/recordings/<id>/<file>` → the fixture.
/// - C-L: `GET /api/recordings/<id>/watch` → `watch(n)` for the n-th request
///   (404 when nil); its live URL can point at the same fixture files.
/// - C-I: `GET /api/sports/events` → `sportEvents` (by default
///   `sportEventsJSON(now:)`, a realistic answer around the server's start).
/// - R11: `POST /api/playback/warm` → `warm` (default 204, "nothing warmed"; pass a
///   200 `{"warm":true,"ttlSec":90,"refreshed":false}`, optionally with a `delay`).
///   A 200 remembers the channel, and the default resolve then answers that
///   channel's next resolve with `"warm":true` (top level and in `info`), as
///   the server's adoption does.
/// - `markers:` replaces the markers answer (e.g. with a `delay`, or a 500).
/// Anything else is a 404, and every request is recorded.
final class FakePigTVServer: @unchecked Sendable {
    let http: LocalHTTPServer

    /// #37 (C-W): how the fake answers `POST /api/playback/{id}/pause` (the n-th ask, its body). A struct, not a bare
    /// closure parameter, so a test's trailing closure still means `resolve`.
    struct PauseAnswer: Sendable {
        let answer: @Sendable (Int, String) -> LocalHTTPServer.Response
    }

    /// #54: answers a test gives first (nil: the fake's own). A struct, as `PauseAnswer`.
    struct Routes: Sendable {
        let answer: @Sendable (LocalHTTPServer.Request) -> LocalHTTPServer.Response?
    }

    /// `resolve(n)` builds the n-th resolve answer (1-based) as JSON.
    init(resolve: (@Sendable (Int, LocalHTTPServer.Request) -> LocalHTTPServer.Response)? = nil,
         sportEvents: String? = nil,
         reminders: String? = nil,
         markers: LocalHTTPServer.Response? = nil,
         warm: LocalHTTPServer.Response = .init(status: 204, contentType: "application/json", body: Data()),
         watch: (@Sendable (Int) -> LocalHTTPServer.Response)? = nil,
         livePause: PauseAnswer? = nil,
         position: LocalHTTPServer.Response? = nil,
         routes: Routes? = nil) throws {
        let counter = Locked(0)
        let watchCount = Locked(0)
        let longCount = Locked(0)
        let pauseCount = Locked(0)
        let warmed = Locked<Set<String>>([])
        let resolve = resolve ?? { count, request in
            FakePigTVServer.decision(session: "s\(count)", warm: warmed.value.contains(FakePigTVServer.channelKey(request.body)))
        }
        let sport = sportEvents ?? FakePigTVServer.sportEventsJSON(now: Date())
        http = try LocalHTTPServer { request in
            if let answer = routes?.answer(request) { return answer }
            if request.method == "GET", request.path == "/api/sports/events" { return .json(sport) }
            if request.method == "POST", request.path == "/api/playback/warm" {
                if warm.status == 200 { warmed.value.insert(FakePigTVServer.channelKey(request.body)) }
                return warm
            }
            // C-K: `GET /api/providers/reminders` (404 when the fake has none).
            if request.method == "GET", request.path == "/api/providers/reminders", let reminders { return .json(reminders) }
            // #345: `GET /api/recordings/:id/position` (404 unless given, e.g. with a `delay`).
            if request.method == "GET", request.path.hasPrefix("/api/recordings/"), request.path.hasSuffix("/position"),
               let position { return position }
            if request.method == "GET", request.path.hasPrefix("/api/recordings/"), request.path.hasSuffix("/watch") {
                guard let watch else { return .notFound }
                watchCount.value += 1
                return watch(watchCount.value)
            }
            // #37 (C-W): POST /api/playback/{id}/pause, the n-th ask and its body.
            if request.method == "POST", request.path.hasPrefix("/api/playback/"), request.path.hasSuffix("/pause"), let livePause {
                pauseCount.value += 1
                return livePause.answer(pauseCount.value, String(decoding: request.body, as: UTF8.self))
            }
            // #17: `long-plain.m3u8`, `long-slow.m3u8` (6 s to answer), `long-fail1.m3u8` (the first ask fails).
            if request.method == "GET", request.path.hasPrefix("/api/recordings/"), let name = request.path.split(separator: "/").last,
               name.hasPrefix("long-"), name.hasSuffix(".m3u8") {
                longCount.value += 1
                if name == "long-fail1.m3u8", longCount.value == 1 { return .json(#"{"error":"Not being recorded"}"#, status: 500) }
                return .init(status: 200, contentType: HLSFixture.contentType(String(name)), body: HLSFixture.longPlaylist(),
                             delay: name == "long-slow.m3u8" ? 6 : 0)
            }
            return FakePigTVServer.route(request, counter: counter, markers: markers, resolve: resolve)
        }
    }

    /// A realistic C-I answer (times in ms, live first then upcoming,
    /// channels best first) with odd bits a tolerant decoder must survive:
    /// an unknown quality, a numeric id, a channel missing its name, an
    /// event without channels and one without a league.
    static func sportEventsJSON(now: Date) -> String {
        let t = (now.timeIntervalSince1970 * 1000).rounded()
        let m = 60_000.0
        func ms(_ minutes: Double) -> String { String(Int64(t + minutes * m)) }
        return #"""
        {"now":\#(Int64(t)),"events":[
         {"id":"nfl-1","title":"Kansas City Chiefs vs Buffalo Bills","league":"NFL","start":\#(ms(-70)),"end":\#(ms(110)),"live":true,
          "channels":[{"sourceId":1,"id":"701","stableId":"espn-uhd","name":"ESPN UHD","number":701,"logo":"/api/logo/701","quality":"UHD"},
                      {"sourceId":1,"id":"702","stableId":"espn","name":"ESPN HD","number":702,"logo":null,"quality":"HD"},
                      {"sourceId":2,"id":"88","stableId":null,"name":"NFL Network","number":null,"logo":null,"quality":"8K"},
                      {"sourceId":2,"id":"89","number":90}]},
         {"id":"afl-1","title":"AFL: Collingwood v Carlton","league":"AFL","start":\#(ms(-20)),"end":\#(ms(100)),"live":true,
          "channels":[{"sourceId":1,"id":504,"name":"Fox Footy","number":504,"quality":"HD"}]},
         {"id":"nrl-1","title":"NRL: Storm v Panthers","league":"NRL","start":\#(ms(25)),"end":\#(ms(145)),"live":false,
          "channels":[{"sourceId":1,"id":"505","name":"Fox League","quality":null},{"sourceId":1,"id":"9","name":"Nine","quality":"SD"}]},
         {"id":"f1-1","title":"F1: Singapore Grand Prix","start":\#(ms(200)),"end":\#(ms(320)),"live":false,
          "channels":[{"sourceId":1,"id":"506","name":"Fox Sports 506","quality":"hd"}]},
         {"id":"empty","title":"Nowhere Cup","league":"Other","start":\#(ms(30)),"end":\#(ms(90)),"live":false,"channels":[]},
         {"id":"broken","title":null,"start":"soon"}
        ]}
        """#
    }

    /// "<sourceId>:<channelId>" of a resolve or warm body.
    private static func channelKey(_ body: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        return "\(json["sourceId"] as? Int ?? -1):\(json["channelId"] as? String ?? "")"
    }

    var warms: [LocalHTTPServer.Request] { http.requests(path: "/api/playback/warm", method: "POST") }

    func warmBodies() -> [[String: Any]] {
        warms.compactMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] }
    }

    /// Client-event bodies of one kind (e.g. "play-start"), as JSON objects.
    func clientEventBodies(_ name: String) -> [[String: Any]] {
        http.requests(path: "/api/playback/client-event", method: "POST").compactMap {
            try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any]
        }.filter { $0["event"] as? String == name }
    }

    var resolves: [LocalHTTPServer.Request] { http.requests(path: "/api/playback/resolve", method: "POST") }

    /// Resolve bodies as JSON objects, in order.
    func resolveBodies() -> [[String: Any]] {
        resolves.compactMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] }
    }

    /// Client events (`event` names) in the order received.
    func clientEvents() -> [String] {
        http.requests(path: "/api/playback/client-event", method: "POST").compactMap {
            (try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any])?["event"] as? String
        }
    }

    /// Server info for a current server. `extraFeatures` is spliced into `features` (e.g. `"providers":true`).
    /// `warmingEnabled` (R11) is the admin's top-level setting; nil leaves it out (off).
    @MainActor static func info(extraFeatures: String = "", warmingEnabled: Bool? = nil) throws -> ServerInfo {
        let extra = extraFeatures.isEmpty ? "" : "," + extraFeatures
        let top = warmingEnabled.map { #","warmingEnabled":\#($0)"# } ?? ""
        return try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1\#(top),"features":{"library":true,"playbackResolve":true,"viewerConflict":true\#(extra)}}"#.utf8))
    }

    /// An APIClient for this server (token "fixture").
    @MainActor func client(extraFeatures: String = "", warmingEnabled: Bool? = nil, accountID: Int? = 1) throws -> APIClient {
        APIClient(address: try ServerAddress(http.baseURL), token: "fixture",
                  info: try Self.info(extraFeatures: extraFeatures, warmingEnabled: warmingEnabled), accountID: accountID)
    }

    static func decision(session: String, playlist: String = "master.m3u8", fps: String? = "25/1",
                         videoRange: String? = nil, provider: String? = nil, warm: Bool = false) -> LocalHTTPServer.Response {
        var info: [String] = warm ? [#""warm":true"#] : []
        if let fps { info.append(#""fps":"\#(fps)""#) }
        if let videoRange { info.append(#""videoRange":"\#(videoRange)""#) }
        info.append(#""video":"h264","width":320,"height":180"#)
        return .json(#"{"strategy":"transcode","url":"/api/transcode/\#(session)/\#(playlist)","sessionId":"\#(session)","container":"hls","videoMode":"copy","info":{\#(info.joined(separator: ","))}\#(provider.map { #","provider":"# + $0 } ?? "")\#(warm ? #","warm":true"# : "")}"#)
    }

    private static func route(_ request: LocalHTTPServer.Request, counter: Locked<Int>, markers: LocalHTTPServer.Response?,
                              resolve: @Sendable (Int, LocalHTTPServer.Request) -> LocalHTTPServer.Response) -> LocalHTTPServer.Response {
        let path = request.path
        switch (request.method, path) {
        case ("POST", "/api/playback/resolve"):
            counter.value += 1
            return resolve(counter.value, request)
        case ("GET", "/api/playback/conflict"):
            return .json("null")
        case ("POST", "/api/playback/client-event"), ("POST", "/api/playback/conflict/decline"):
            return .json(#"{"success":true}"#)
        default:
            break
        }
        let parts = path.split(separator: "/").map(String.init)
        if request.method == "DELETE", parts.count == 3, parts[0] == "api", parts[1] == "playback" {
            return .json(#"{"success":true}"#)
        }
        if request.method == "GET", parts.count == 4, parts[0] == "api", parts[1] == "recordings" {
            let id = parts[2]
            switch parts[3] {
            case "playback":
                return .json(#"{"url":"/api/recordings/\#(id)/stream.m3u8","container":"hls","durationSec":6,"inProgress":false}"#)
            case "markers":
                if let markers { return markers }
                return .json(#"{"status":"completed","markers":[{"id":1,"startMs":1000,"endMs":2000,"type":"ad"}]}"#)
            default:
                if let data = HLSFixture.contents[parts[3]] {
                    return .init(status: 200, contentType: HLSFixture.contentType(parts[3]), body: data)
                }
            }
        }
        if ["GET", "HEAD"].contains(request.method), parts.count == 4, parts[0] == "api", parts[1] == "transcode" {
            let session = parts[2]
            let name = parts[3]
            if name == "master.m3u8", session.contains("pq") {
                return .init(status: 200, contentType: HLSFixture.contentType(name), body: HLSFixture.master(videoRange: "PQ"))
            }
            if let data = HLSFixture.contents[name] {
                let hangs = (session.contains("hang") && !name.hasSuffix(".m3u8"))
                    || (session.contains("stall") && name == "fixture-seg2.m4s")
                return .init(status: 200, contentType: HLSFixture.contentType(name), body: data, delay: hangs ? 120 : 0)
            }
        }
        return .notFound
    }
}
