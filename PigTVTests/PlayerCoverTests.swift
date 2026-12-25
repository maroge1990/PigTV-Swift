import AVFoundation
import XCTest
import SwiftUI
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigState
@testable import PlayerUI
@testable import SportCore
@testable import SportUI

/// #301 (batch J review, lows): a recording's own full-screen cover rests the pages beneath it like the live player's,
/// and the Top Shelf is written as the app goes to the background.
@MainActor
final class PlayerCoverTests: XCTestCase {
    func testARecordingPlayerCoversThePagesUntilItCloses() {
        let app = AppModel()
        XCTAssertFalse(app.pagesCovered)
        app.recordingPlayer(presented: true)
        XCTAssertTrue(app.pagesCovered, "a playing recording rests the pages and the minute pass")
        XCTAssertFalse(app.playerPresented, "it is not the live player")
        app.recordingPlayer(presented: false)
        XCTAssertFalse(app.pagesCovered)
        app.recordingPlayer(presented: false)
        app.recordingPlayer(presented: true)
        XCTAssertTrue(app.pagesCovered, "a stray close never leaves a negative count")
    }

    /// Opus review of Apple 1 (medium): a session that ends with a recording's cover up (signed out, or the tree replaced)
    /// may never see its close; the next session's pages must not stay covered, so the count starts again with each one.
    func testANewSessionStartsWithThePagesUncovered() throws {
        let app = AppModel()
        app.recordingPlayer(presented: true)
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture", info: info))
        app.configureClientForTesting(browse.client, browse: browse)
        XCTAssertFalse(app.pagesCovered, "a new session's pages poll: the old cover's count is gone")
    }

    func testTheLivePlayerStillCoversThePages() {
        let app = AppModel()
        app.playerPresented = true
        XCTAssertTrue(app.pagesCovered)
    }

    /// Codex review of #613: a play asked for while the closed player's cover is still moving away gets a player, whenever in
    /// that movement it comes, and is not ended by the old cover's going. The real cover and player screen.
    func testAPlayAskedForWhileTheCoverClosesGetsItsPlayer() async throws {
        try await assertThePlayGetsItsPlayer(switchedAfter: nil)
    }

    /// Codex's check of the second round: so does one switched to before the old cover has gone.
    func testAPlaySwitchedToWhileTheCoverClosesGetsItsPlayer() async throws {
        try await assertThePlayGetsItsPlayer(switchedAfter: 30)
    }

    /// Opus review: and one asked for after the player's own Close, which ends the play before its cover goes.
    func testAPlayAskedForAfterThePlayersOwnCloseGetsItsPlayer() async throws {
        try await assertThePlayGetsItsPlayer(switchedAfter: nil, closedByThePlayer: true)
    }

    private func assertThePlayGetsItsPlayer(switchedAfter: Int?, closedByThePlayer: Bool = false) async throws {
        for wait in [0, 50, 200, 400, 600, 900] {
            let server = try FakePigTVServer(resolve: { count, _ in
                var answer = FakePigTVServer.decision(session: "s\(count)")
                answer.delay = count == 1 && closedByThePlayer ? 0 : 2
                return answer
            })
            defer { server.http.stop() }
            let app = AppModel()
            app.injectHomeFixture()
            let browse = try XCTUnwrap(app.browse)
            app.configureClientForTesting(try server.client(), browse: browse)
            let window = try host(LivePlayerCover(app: app))
            window.frame = window.windowScene?.screen.bounds ?? window.frame
            defer { window.rootViewController = nil; window.isHidden = true }
            app.beginPlayback(browse.asChannel(browse.guide[0]))
            let first = try XCTUnwrap(app.playback)
            try await until { app.playerShown }
            XCTAssertTrue(app.playerShown, "control: the first player opened")
            try await Task.sleep(for: .seconds(1)) // its cover has settled
            if closedByThePlayer {
                await app.endPlayback(first)
                XCTAssertFalse(app.playerPresented, "control: closed")
            } else {
                app.playerPresented = false
            }
            if wait > 0 { try await Task.sleep(for: .milliseconds(wait)) }
            app.beginPlayback(browse.asChannel(browse.guide[1]))
            if let switchedAfter {
                try await Task.sleep(for: .milliseconds(switchedAfter))
                app.switchPlayback(to: browse.asChannel(browse.guide[2]))
            }
            let second = try XCTUnwrap(app.playback)
            XCTAssertFalse(first === second)
            XCTAssertEqual(second.channel.id, browse.asChannel(browse.guide[switchedAfter == nil ? 1 : 2]).id)
            try await Task.sleep(for: .seconds(3))
            XCTAssertTrue(app.playback === second, "\(wait) ms: still the play")
            XCTAssertFalse(second.stopping, "\(wait) ms: not ended by the old cover's going")
            XCTAssertTrue(app.playerShown, "\(wait) ms: its screen appeared")
            XCTAssertTrue(app.playerPresented, "\(wait) ms")
            XCTAssertNotNil(window.rootViewController?.presentedViewController, "\(wait) ms: a player is on screen")
            app.playerPresented = false
            if let left = app.playback { await app.endPlayback(left) }
            try await Task.sleep(for: .seconds(1))
        }
    }

    // MARK: PigTV #687: a closing player keeps the look of its game until it has gone

    /// Going back from a game that is still tuning: the card on its way out is the game's to the end. Before, it became the
    /// ordinary card (channel and programme) as soon as the player began to close.
    func testAClosingTuningCardKeepsItsGame() async throws {
        let server = try FakePigTVServer(resolve: { _, _ in
            var answer = FakePigTVServer.decision(session: "s1")
            answer.delay = 5
            return answer
        })
        defer { server.http.stop() }
        let (app, screen) = try openAGame(server)
        defer { screen.close() }
        try await until { app.playerShown && screen.says("Tuning…") }
        XCTAssertTrue(screen.words.contains { $0.contains("Tuning…") && $0.contains("Green Bay Packers") }, "control: the game's card")
        try await Task.sleep(for: .seconds(1)) // its cover has settled
        let closing = try XCTUnwrap(app.playback)
        app.playerPresented = false // what Menu, Back and Close player do
        let cards = await words(on: screen, for: 0.8) { $0.contains("Tuning…") }
        XCTAssertFalse(cards.isEmpty, "control: the card was still on screen as the player closed")
        XCTAssertEqual(cards.filter { !$0.contains("Green Bay Packers") }, [], "the ordinary card showed")
        XCTAssertNil(app.sportPlay, "the app itself has forgotten the game (#613)")
        // A play that follows takes nothing over from it.
        let browse = try XCTUnwrap(app.browse)
        app.beginPlayback(browse.asChannel(browse.guide[3]))
        let next = try XCTUnwrap(app.playback)
        XCTAssertFalse(next === closing)
        XCTAssertNil(app.sportPlay(of: next))
        app.playerPresented = false
        await app.endPlayback(next)
    }

    #if os(iOS)
    /// The controls of a game that is playing do the same: no ordinary channel buttons on the way out.
    func testAClosingPlayersControlsStayTheGames() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let (app, screen) = try openAGame(server)
        defer { screen.close() }
        let playing = try XCTUnwrap(app.playback)
        try await until { playing.hasPlayed && screen.button("Live games") != nil }
        XCTAssertNotNil(screen.button("Live games"), "control: the game's buttons")
        app.playerPresented = false
        let buttons = await words(on: screen, for: 0.8) { ["Live games", "Channels", "Favourite", "Unfavourite"].contains($0) }
        XCTAssertTrue(buttons.contains("Live games"), "control: the buttons were still on screen as the player closed")
        XCTAssertEqual(buttons.filter { $0 != "Live games" }, [], "the ordinary buttons showed")
        await app.endPlayback(playing)
    }
    #endif

    /// The real cover and player screen, on a live game played from Sport.
    private func openAGame(_ server: FakePigTVServer) throws -> (AppModel, HostedScreen) {
        let app = AppModel()
        app.injectHomeFixture(sportFront: true)
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        let row = browse.guide[0]
        let now = Date().timeIntervalSince1970 * 1000
        let game: [String: Any] = [
            "id": "g1", "league": "NFL", "title": "Packers at Bears", "start": now - 600_000, "status": "live",
            "freshness": "fresh", "progress": ["clock": "5:00", "period": 2], "availability": "matched",
            "broadcastStatus": "on-tv", "events": [], "canWatch": true, "followed": false,
            "channels": [["sourceId": row.sourceId, "id": row.rawID, "name": row.name] as [String: Any]],
            "competitors": [["id": "1", "name": "Green Bay Packers"], ["id": "2", "name": "Chicago Bears"]],
        ]
        let json: [String: Any] = ["now": now, "spoilerFree": false, "scores": "fresh", "sports": [], "follows": [],
                                   "rails": [], "games": [game]]
        let front = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
        browse.sportFront.setFixture(front)
        let screen = try HostedScreen(LivePlayerCover(app: app))
        app.playSportEvent(try XCTUnwrap(SportFrontText.event(front.games[0])))
        XCTAssertNotNil(app.sportPlay, "control: a play from Sport")
        return (app, screen)
    }

    /// Every label on screen that `matches`, read over and over for `seconds`.
    private func words(on screen: HostedScreen, for seconds: Double, _ matches: (String) -> Bool) async -> [String] {
        var seen: [String] = []
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            seen += screen.words.filter(matches)
            try? await Task.sleep(for: .milliseconds(20))
        }
        return seen
    }

    /// PigTV #616: the player's own Close goes at once. Before, the Apple TV's cover stayed, black, until the server had
    /// answered for the stream; a game opened from the Top Shelf waited for that too.
    func testClosingDoesNotWaitForTheServer() async throws {
        let server = try FakePigTVServer(routes: .init(answer: { request in
            guard request.method == "DELETE" else { return nil }
            var answer = LocalHTTPServer.Response.json(#"{"success":true}"#)
            answer.delay = 3
            return answer
        }))
        defer { server.http.stop() }
        for byAGame in [false, true] {
            let app = AppModel()
            app.injectHomeFixture(sportFront: true)
            let browse = try XCTUnwrap(app.browse)
            app.configureClientForTesting(try server.client(), browse: browse)
            app.beginPlayback(browse.asChannel(browse.guide[0]))
            let playing = try XCTUnwrap(app.playback)
            app.playerAppeared(playing)
            playing.start()
            try await until { playing.ready }
            XCTAssertTrue(playing.ready, "control: it has a stream to release")
            if byAGame { app.showGame("espn:football/nfl:401") } else { app.closePlayer(playing) }
            XCTAssertFalse(app.playerPresented, "closed at once")
            if byAGame { XCTAssertEqual(app.requestedTab, AppModel.homeLinkTab, "the game's page too") }
            try await until { playing.stopping }
            XCTAssertTrue(playing.stopping, "and its play ends behind it")
            XCTAssertNotNil(app.playback, "control: the server has not answered yet")
            for _ in 0..<100 where app.playback != nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertNil(app.playback)
        }
    }

    #if os(iOS)
    /// PigTV #616: a reconnect took the player's view away, and Picture in Picture with it. The same view now stays, and
    /// while Picture in Picture shows, so does its last picture until the new stream's.
    func testThePlayersViewStaysThroughAReconnect() async throws {
        guard HLSFixture.isComplete else { throw XCTSkip("no fixture") }
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        let window = try host(LivePlayerCover(app: app))
        window.frame = window.windowScene?.screen.bounds ?? window.frame
        defer { window.rootViewController = nil; window.isHidden = true }
        app.beginPlayback(browse.asChannel(browse.guide[0]))
        let playing = try XCTUnwrap(app.playback)
        try await until { playing.hasPlayed }
        func layerView() -> NativePlayer.LayerView? {
            func find(_ view: UIView) -> NativePlayer.LayerView? {
                view as? NativePlayer.LayerView ?? view.subviews.lazy.compactMap(find).first
            }
            return (window.windowScene?.windows ?? [window]).lazy.compactMap { find($0) }.first
        }
        try await until { layerView() != nil }
        let view = try XCTUnwrap(layerView())
        for inWindow in [false, true] {
            PictureInPictureState.shared.set(active: inWindow)
            defer { PictureInPictureState.shared.set(active: false) }
            let item = try XCTUnwrap(playing.player.currentItem)
            playing.playbackFailed(detail: "Synthetic stop")
            XCTAssertTrue(playing.reconnecting)
            XCTAssertEqual(playing.player.currentItem === item, inWindow)
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(layerView() === view, "the same view while it reconnects")
            try await until { !playing.reconnecting && playing.player.currentItem !== item }
            XCTAssertFalse(playing.reconnecting)
            XCTAssertNotNil(playing.player.currentItem)
            XCTAssertTrue(layerView() === view, "and after it")
            XCTAssertTrue(view.playerLayer.player === playing.player)
        }
        await app.endPlayback(playing)
    }
    #endif

    /// Second Codex round of #613: a player whose window or page tree is taken away with the player still wanted ends its play
    /// and releases its stream, as before.
    func testAPlayerWhoseWindowGoesEndsItsPlay() async throws {
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        app.configureClientForTesting(try server.client(), browse: browse)
        app.beginPlayback(browse.asChannel(browse.guide[0]))
        let window = try host(PlayerHost(app: app))
        try await until { app.playerShown && !server.resolves.isEmpty }
        XCTAssertTrue(app.playerShown, "control: the player is on screen")
        XCTAssertTrue(app.playerPresented)
        window.rootViewController = nil
        window.isHidden = true
        try await until { app.playback == nil }
        XCTAssertNil(app.playback)
        XCTAssertFalse(app.playerPresented)
        XCTAssertTrue(server.http.requests.contains { $0.method == "DELETE" && $0.path == "/api/playback/s1" })
    }

    /// The screen itself reports: presented on appear, not presented once it is gone.
    func testTheRecordingPlayerScreenReportsItsCover() async throws {
        final class Log: @unchecked Sendable { var events: [Bool] = [] }
        let log = Log()
        let client = APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "fixture")
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":30,"title":"The Headlines","status":"completed"}"#.utf8))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let root = RecordingPlayerScreen(recording: recording, client: client)
            .environment(\.pigRecordingPlayerCover, { log.events.append($0) })
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        for _ in 0..<100 where log.events.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(log.events, [true], "appearing marks the pages covered")
        window.rootViewController = nil
        window.isHidden = true
        for _ in 0..<100 where log.events.count < 2 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(log.events, [true, false], "going away clears it")
    }

    func testTheTopShelfIsExportedOnceInTheBackgroundWithNoRequest() async throws {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true,"playbackResolve":true,"channelNumbers":true}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "t", info: info))
        var exports = 0
        AppFreshness.exportOnBackground(browse, export: { _ in exports += 1 }, hold: { _, work in Task { await work() } })
        for _ in 0..<1000 where exports == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(exports, 1)
    }

    /// #313 item 1: the background export holds a background task from before it starts until its snapshot is written.
    func testTheBackgroundExportHoldsABackgroundTaskUntilWritten() async throws {
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{"library":true}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "t", info: info))
        var log: [String] = []
        var write: CheckedContinuation<Void, Never>?
        var held: (@MainActor () async -> Void)?
        AppFreshness.exportOnBackground(browse, export: { _ in
            log.append("export began")
            await withCheckedContinuation { write = $0 }
            log.append("written")
        }, hold: { name, work in
            log.append("held: \(name)")
            held = work
        })
        XCTAssertEqual(log, ["held: PigTV: Top Shelf export"], "the background task is taken before the export starts")
        let work = try XCTUnwrap(held)
        let running = Task { await work(); log.append("released") }
        for _ in 0..<1000 where write == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(log.last, "export began")
        XCTAssertFalse(log.contains("released"), "still held while the snapshot is being written")
        write?.resume()
        await running.value
        XCTAssertEqual(log, ["held: PigTV: Top Shelf export", "export began", "written", "released"])
    }

    // MARK: #313 item 5: ContentView's wiring (`AppRootCover`), which no test exercised

    private func host<V: View>(_ view: V) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        return window
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<750 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// The pages see `pigCoveredByPlayer` follow the live player and a recording's cover, and a recording's screen
    /// reaches the model through `pigRecordingPlayerCover`.
    func testTheRootTellsThePagesWhileAPlayerCoversThem() async throws {
        let app = AppModel()
        final class Seen { var covered: [Bool] = []; var report: (@MainActor (Bool) -> Void)? }
        let seen = Seen()
        let window = try host(CoverProbe(seen: { seen.covered.append($0) }, report: { seen.report = $0 })
            .modifier(AppRootCover(model: app)))
        defer { window.rootViewController = nil; window.isHidden = true }
        try await until { seen.covered == [false] && seen.report != nil }
        XCTAssertEqual(seen.covered, [false], "uncovered at first")
        app.playerPresented = true
        try await until { seen.covered.last == true }
        XCTAssertEqual(seen.covered.last, true, "the live player covers the pages")
        app.playerPresented = false
        try await until { seen.covered.last == false }
        XCTAssertEqual(seen.covered.last, false)
        seen.report?(true)
        XCTAssertTrue(app.pagesCovered, "a recording's screen reaches the model")
        try await until { seen.covered.last == true }
        XCTAssertEqual(seen.covered.last, true, "and the pages are told")
        seen.report?(false)
        XCTAssertFalse(app.pagesCovered)
    }

    /// Going to the background settles the open Undo and exports the Top Shelf once, for the session's guide; other
    /// phases do neither.
    func testGoingToTheBackgroundExportsTheTopShelfOnce() throws {
        let app = AppModel()
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "t", info: info))
        app.configureClientForTesting(browse.client, browse: browse)
        var exported: [ObjectIdentifier] = []
        var committed = false
        app.presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        app.presenter.offerUndo("Recording deleted", commit: { committed = true })
        AppRootCover.sceneChanged(to: .inactive, model: app, exportOnBackground: { exported.append(ObjectIdentifier($0)) })
        XCTAssertTrue(exported.isEmpty)
        XCTAssertFalse(committed)
        AppRootCover.sceneChanged(to: .background, model: app, exportOnBackground: { exported.append(ObjectIdentifier($0)) })
        XCTAssertEqual(exported, [ObjectIdentifier(browse)], "once, for the session's guide")
        XCTAssertTrue(committed, "the open Undo is settled first")
        AppRootCover.sceneChanged(to: .active, model: app, exportOnBackground: { exported.append(ObjectIdentifier($0)) })
        XCTAssertEqual(exported.count, 1)
    }

    /// The minute pass rests while a recording's cover is up (not only the live player's) and runs once it closes.
    func testTheMinutePassRestsWhileARecordingCoversThePages() async throws {
        let app = AppModel()
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "t", info: info))
        app.recordingPlayer(presented: true)
        var passes: [Bool] = []
        let loop = Task { @MainActor in
            await AppRootCover.keepFresh(browse, model: app, sleep: { _ in try await Task.sleep(for: .milliseconds(5)) },
                                         pass: { passes.append($0) })
        }
        defer { loop.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(passes.isEmpty, "no pass while the recording plays")
        app.recordingPlayer(presented: false)
        try await until { !passes.isEmpty }
        XCTAssertEqual(passes.first, false, "a pass once it has closed, with the pages uncovered")
    }

    /// 1.6.2 (Mark: the splash stalled while the app worked under it): on a cold launch the first pass runs under the
    /// splash's still launch frame and, once it and what it started have finished, tells the splash (which then plays);
    /// every later pass waits until the splash has landed. Before (2a4807b) the minute loop knew nothing of the splash:
    /// no `splash` or `settle` (fails to compile there), and its passes ran whenever they fell, under the animation too.
    func testTheLaunchsFirstPassTellsTheSplashAndLaterPassesWaitForItsLanding() async throws {
        let app = AppModel()
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","version":"4.0.0","apiVersion":1,"features":{}}"#.utf8))
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://127.0.0.1:1"), token: "t", info: info))
        let splash = SplashHandoff(playing: true)
        splash.awaitsFreshness = true
        var passes = 0
        var settled = false
        let loop = Task { @MainActor in
            await AppRootCover.keepFresh(browse, model: app, splash: splash,
                                         sleep: { _ in try await Task.sleep(for: .milliseconds(5)) },
                                         pass: { _ in passes += 1 },
                                         settle: { settled = true })
        }
        defer { loop.cancel() }
        try await until { splash.freshnessFinishedAt != nil }
        XCTAssertTrue(settled, "the work the first pass started is waited for")
        XCTAssertNotNil(splash.freshAt, "the splash knows the first pass has finished")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(passes, 1, "no second pass while the splash plays (the minute clock ran out 40 times over)")
        splash.land()
        try await until { passes >= 2 }
        XCTAssertGreaterThanOrEqual(passes, 2, "the next pass once the splash has landed")

        // No splash (a return from the background, or none played): the loop runs as before.
        var plain = 0
        let free = Task { @MainActor in
            await AppRootCover.keepFresh(browse, model: app, splash: SplashHandoff(playing: false),
                                         sleep: { _ in try await Task.sleep(for: .milliseconds(5)) },
                                         pass: { _ in plain += 1 }, settle: { XCTFail("no splash to tell") })
        }
        defer { free.cancel() }
        try await until { plain >= 3 }
        XCTAssertGreaterThanOrEqual(plain, 3)
    }
}

/// Reads what `AppRootCover` puts in the environment.
private struct CoverProbe: View {
    @Environment(\.pigCoveredByPlayer) private var covered
    @Environment(\.pigRecordingPlayerCover) private var cover
    let seen: (Bool) -> Void
    let report: (@escaping @MainActor (Bool) -> Void) -> Void
    var body: some View {
        Color.clear
            .onChange(of: covered, initial: true) { _, value in seen(value) }
            .onAppear { report(cover) }
    }
}

/// ContentView's cover of the live player, over an empty page.
private struct LivePlayerCover: View {
    @Bindable var app: AppModel
    var body: some View {
        Color.black.fullScreenCover(isPresented: $app.playerPresented) { PlayerHost(app: app) }
    }
}
