import XCTest
import Foundation
@testable import PigBase
@testable import PlayerCore
@testable import SportCore
@testable import SportUI

/// The preferences route as scripted: GET answers the stored value; PUT answers `putStatus` (200 stores the change).
private final class PreferencesRoutes: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) static var stored = #"{"avoidSpoilers":false,"scoreDelaySeconds":30,"revision":3}"#
    nonisolated(unsafe) static var putStatus = 200
    nonisolated(unsafe) static var getStatus = 200
    nonisolated(unsafe) static var puts: [String] = []
    nonisolated(unsafe) static var gets = 0
    /// Seconds the next GET waits before it answers (with the value stored when it arrived); 0: at once.
    nonisolated(unsafe) static var holdNextGet: Double = 0
    /// What the held GET answers instead of the stored value (another device's later save); nil: the stored value.
    nonisolated(unsafe) static var heldReply: String?
    private var held: (status: Int, reply: Data)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        if request.httpMethod == "GET" { Self.gets += 1 }
        if request.httpMethod == "GET", Self.holdNextGet > 0 {
            let hold = Self.holdNextGet
            Self.holdNextGet = 0
            held = (Self.getStatus, Data((Self.heldReply ?? Self.stored).utf8))
            Self.heldReply = nil
            Self.lock.unlock()
            let thread = Thread.current
            DispatchQueue.global().asyncAfter(deadline: .now() + hold) { [self] in
                perform(#selector(answerHeld), on: thread, with: nil, waitUntilDone: false,
                        modes: [RunLoop.Mode.default.rawValue])
            }
            return
        }
        var status = request.httpMethod == "GET" ? Self.getStatus : 200
        if request.httpMethod == "PUT" {
            let body = request.httpBody ?? request.httpBodyStream.map { stream -> Data in
                stream.open(); defer { stream.close() }
                var data = Data(); var buffer = [UInt8](repeating: 0, count: 1024)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: 1024); if n <= 0 { break }; data.append(buffer, count: n) }
                return data
            } ?? Data()
            Self.puts.append(String(decoding: body, as: UTF8.self))
            status = Self.putStatus
            if status == 200, let sent = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let seconds = sent["scoreDelaySeconds"] as? Int, let revision = sent["revision"] as? Int {
                Self.stored = #"{"avoidSpoilers":false,"scoreDelaySeconds":\#(seconds),"revision":\#(revision + 1)}"#
            }
        }
        let reply = status == 200 ? Data(Self.stored.utf8) : Data(#"{"error":"revision"}"#.utf8)
        Self.lock.unlock()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply)
        client?.urlProtocolDidFinishLoading(self)
    }
    @objc private func answerHeld() {
        guard let held else { return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: held.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: held.reply)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// D-44 batch 6 (Apple 130): Settings › Sport's Score delay (C-O `sports/preferences`) and the logos beside your sports.
@MainActor
final class SettingsSportTests: XCTestCase {
    private func setting(features: String = #"{"sportFront":true}"#) throws -> ScoreDelaySetting {
        PreferencesRoutes.stored = #"{"avoidSpoilers":false,"scoreDelaySeconds":30,"revision":3}"#
        PreferencesRoutes.putStatus = 200
        PreferencesRoutes.getStatus = 200
        PreferencesRoutes.puts = []
        PreferencesRoutes.gets = 0
        PreferencesRoutes.holdNextGet = 0
        PreferencesRoutes.heldReply = nil
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreferencesRoutes.self]
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"3.9.0","build":"0503","apiVersion":1,"features":\#(features)}"#.utf8))
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration), info: info)
        return ScoreDelaySetting(client: client)
    }

    /// Review M1 (build 193): a server with its score collector off answers 404: no Score delay row and no error; any other
    /// failure shows the row with its error; a 200 shows the row with the delay.
    func testA404HidesTheDelayRowAndOtherFailuresShowTheError() async throws {
        let ok = try setting()
        await ok.load()
        XCTAssertTrue(ok.shown)
        XCTAssertEqual(ok.preferences?.scoreDelaySeconds, 30)
        XCTAssertEqual(ok.message, "")

        let off = try setting()
        PreferencesRoutes.getStatus = 404
        await off.load()
        XCTAssertFalse(off.shown, "scores off: no Score delay on this server")
        XCTAssertNil(off.preferences)
        XCTAssertEqual(off.message, "", "not an error")

        let broken = try setting()
        PreferencesRoutes.getStatus = 500
        await broken.load()
        XCTAssertTrue(broken.shown)
        XCTAssertEqual(broken.message, "The score delay could not be loaded.")
    }

    /// #278 ("seen on the way"): the server answers `sports/preferences` only while its score collector or the dashboard is on
    /// (`/api/info` features `sportFront` / `sportsDashboard`); with both off it was asked anyway and answered 404 every time
    /// Settings › Sport opened. The client now takes the flags' word and does not ask.
    func testNoRequestIsSentWhenTheServerKeepsNoScoreDelay() async throws {
        let off = try setting(features: #"{"sportFront":false,"sportsDashboard":false}"#)
        await off.load()
        XCTAssertEqual(PreferencesRoutes.gets, 0, "no request for a route the server has switched off")
        XCTAssertFalse(off.shown)
        XCTAssertEqual(off.message, "")

        let dashboardOnly = try setting(features: #"{"sportsDashboard":true}"#)
        await dashboardOnly.load()
        XCTAssertEqual(PreferencesRoutes.gets, 1, "control: the dashboard flag alone opens it")
        XCTAssertTrue(dashboardOnly.shown)
    }

    /// Codex review of Apple 1 (medium): a server whose `/api/info` leaves both flags out has said nothing, so the request
    /// and its 404 fallback still decide; only both flags explicitly `false` skip it.
    func testAServerThatOmitsTheFlagsIsStillAsked() async throws {
        let silent = try setting(features: "{}")
        await silent.load()
        XCTAssertEqual(PreferencesRoutes.gets, 1, "no flags: unknown, so ask")
        XCTAssertTrue(silent.shown)
        XCTAssertEqual(silent.preferences?.scoreDelaySeconds, 30)

        let oneOff = try setting(features: #"{"sportFront":false}"#)
        await oneOff.load()
        XCTAssertEqual(PreferencesRoutes.gets, 1, "one flag false, the other unknown: ask")
        XCTAssertTrue(oneOff.shown)
    }

    func testTheDelayStepsInTensWithinZeroToThreeHundred() {
        XCTAssertEqual(ScoreDelay.stepped(30, by: 10), 40)
        XCTAssertEqual(ScoreDelay.stepped(5, by: -10), 0)
        XCTAssertEqual(ScoreDelay.stepped(295, by: 10), 300)
        XCTAssertEqual(ScoreDelay.text(30), "30 s")
    }

    func testAStepSavesWithTheRevisionItRead() async throws {
        let delay = try setting()
        await delay.load()
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 30)
        await delay.step(10)
        XCTAssertEqual(PreferencesRoutes.puts.count, 1)
        let sent = try JSONSerialization.jsonObject(with: Data(PreferencesRoutes.puts[0].utf8)) as? [String: Any]
        XCTAssertEqual(sent?["revision"] as? Int, 3)
        XCTAssertEqual(sent?["scoreDelaySeconds"] as? Int, 40)
        XCTAssertNil(sent?["avoidSpoilers"], "only the delay is sent")
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 40)
        XCTAssertEqual(delay.preferences?.revision, 4)
        XCTAssertEqual(delay.message, "")
    }

    /// Codex validation of 479 (finding B): a read that began before a save and answers after it (the old value and
    /// revision) leaves the saved value and revision in place.
    func testAnOldReadAnsweringAfterASaveLeavesTheSavedValue() async throws {
        let delay = try setting()
        await delay.load()
        XCTAssertEqual(delay.preferences?.revision, 3)
        PreferencesRoutes.holdNextGet = 1.5
        let refresh = Task { await delay.load() }
        let sent = await waitFor { PreferencesRoutes.gets == 2 }
        XCTAssertTrue(sent, "the refresh's GET was not sent")
        await delay.step(10)
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 40, "control: the save applied")
        XCTAssertEqual(delay.preferences?.revision, 4)
        await refresh.value
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 40, "the old read did not undo the save")
        XCTAssertEqual(delay.preferences?.revision, 4)
    }

    /// Codex validation of 480 (finding B): the rule is the revision, not the order: a read that began before the save
    /// but answers another device's later save (revision 5, after our revision 4) is kept.
    func testAReadStartedBeforeASaveThatAnswersANewerRevisionIsKept() async throws {
        let delay = try setting()
        await delay.load()
        PreferencesRoutes.holdNextGet = 1.5
        PreferencesRoutes.heldReply = #"{"avoidSpoilers":false,"scoreDelaySeconds":90,"revision":5}"#
        let refresh = Task { await delay.load() }
        let sent = await waitFor { PreferencesRoutes.gets == 2 }
        XCTAssertTrue(sent, "the refresh's GET was not sent")
        await delay.step(10)
        XCTAssertEqual(delay.preferences?.revision, 4, "control: our save applied first")
        await refresh.value
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 90, "the newer revision is shown")
        XCTAssertEqual(delay.preferences?.revision, 5)
    }

    private func waitFor(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    func testARefusedStepReadsTheDelayAgainAndSaysSo() async throws {
        let delay = try setting()
        await delay.load()
        PreferencesRoutes.stored = #"{"avoidSpoilers":false,"scoreDelaySeconds":120,"revision":9}"#
        PreferencesRoutes.putStatus = 409
        await delay.step(-10)
        XCTAssertEqual(delay.preferences?.scoreDelaySeconds, 120, "the value now on the server")
        XCTAssertEqual(delay.message, "Changed on another device: this is the delay now.")
    }

    func testFollowedNamesTakeTheFrontPagesCachedLogosElseAMonogram() throws {
        let follows = try JSONDecoder().decode([SportFront.Follow].self, from: Data(#"""
        [{"league":"Premier League","name":"Liverpool","logo":"/api/logo/abc","state":"none","sport":"Football"},
         {"league":"NRL","name":"Arsenal","logo":"/api/logo/zzz","state":"none","sport":"Rugby league"},
         {"league":"Cricket","name":"Australia","logo":"https://elsewhere.example/a.png","state":"none"}]
        """#.utf8))
        let football = SportFollows.Entry(sport: "Football", leagues: ["Premier League"], teams: ["liverpool", "Arsenal"])
        XCTAssertEqual(SettingsSportLogos.names(football, follows: follows),
                       [.init(name: "liverpool", logo: "/api/logo/abc"), .init(name: "Arsenal", logo: nil)],
                       "matched by name in the same sport; another sport's Arsenal is not this one")
        let cricket = SportFollows.Entry(sport: "Cricket", leagues: ["Cricket"], teams: ["Australia"])
        XCTAssertEqual(SettingsSportLogos.names(cricket, follows: follows), [.init(name: "Australia", logo: nil)],
                       "an older server's follow matches by league; only same-server cached logos are drawn")
    }

    /// 1.12.0 (Codex R2 #1): `SportSettingsSection.destination` is static, so it cannot read the instance's
    /// `frontFollows` (an iOS compile error); the caller passes them. The iPad split view's sport page gets them too.
    func testTheTouchSportRoutesAreGivenTheCachedFollows() throws {
        let section = try SourceFiles.text("SportFollowSettingsView.swift")
        let start = try XCTUnwrap(section.range(of: "static func destination(")).lowerBound
        let destination = String(section[start...].prefix(700))
        XCTAssertTrue(destination.contains("me: String?, frontFollows: [SportFront.Follow]) -> some View"),
                      "the static route takes the follows as an argument")
        let settings = try SourceFiles.text("SettingsView.swift")
        XCTAssertTrue(settings.contains("SportSettingsSection.destination(route, model: model, delay: delay, me: me, frontFollows: frontFollows)"),
                      "the pushed route (iPhone) passes the page's follows")
        let step = try XCTUnwrap(settings.range(of: "private func stepView(")).lowerBound
        let stepView = String(settings[step...].prefix(700))
        XCTAssertTrue(stepView.contains("frontFollows: model.browse?.sportFront.front?.follows ?? []"),
                      "the iPad split view's sport page takes the cached follows, not the empty default")
    }
}
