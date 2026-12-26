import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import SportCore

/// What the parts of `BrowseModel` (guide, recordings, sport) share, written before they became separate objects: the
/// session's end and its fixture flag reach the recordings, sign-out reaches the saved guide, and each keeps its own age.
/// A part holding a copy of any of these instead of the one the others read fails here.
@MainActor
final class BrowseModelCrossingTests: XCTestCase {
    private func model(_ handler: @escaping LocalHTTPServer.Handler) throws -> (BrowseModel, LocalHTTPServer) {
        let http = try LocalHTTPServer(handler: handler)
        let model = BrowseModel(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1), accountID: 1)
        model.publishesTopShelf = false
        return (model, http)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func testARecordingsAnswerAfterSignOutAsksForNothingMore() async throws {
        let log = Locked<[String]>([])
        let held = Locked(true)
        let (model, http) = try model { request in
            log.value.append(request.path)
            var answer = LocalHTTPServer.Response.json("[]")
            if request.path == "/api/recordings" { answer.held = held }
            return answer
        }
        defer { http.stop() }
        let load = Task { await model.loadRecordings() }
        await waitUntil { log.value.count == 2 }
        model.retirePrivateCaches()
        held.value = false
        await load.value
        XCTAssertEqual(log.value.sorted(), ["/api/recordings", "/api/recordings/scheduled"],
                       "the two asked for together before the sign-out (#620), nothing on a retired session's token")
        XCTAssertFalse(model.recordingStore.loaded)
        XCTAssertNil(model.recordingsError, "a sign-out is not a failure")
    }

    func testAfterSignOutTheRecordingsPartStartsNoRequest() async throws {
        let log = Locked<[String]>([])
        let (model, http) = try model { request in log.value.append("\(request.method) \(request.path)"); return .json("[]") }
        defer { http.stop() }
        XCTAssertFalse(model.isRetired)
        model.retirePrivateCaches()
        XCTAssertTrue(model.isRetired)
        await model.loadRecordings()
        XCTAssertNil(model.startRecordingsLoadIfStale(maxAge: 0))
        XCTAssertNil(model.loadRecordings(beganSince: Date()))
        let defaults = await model.loadRecordDefaults()
        XCTAssertNil(defaults)
        let now = Date().timeIntervalSince1970 * 1000
        let programme = GuideProgramme(title: "News", description: nil, startTime: now + 60_000, endTime: now + 3_600_000)
        let channel = GuideChannel(rawID: "one", sourceId: 1, name: "One", logo: nil, category: nil, programmes: [programme])
        let made = await model.schedule(channel: channel, programme: programme, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(log.value, [])
    }

    func testTheOfflineFixtureFlagReachesTheRecordingsPart() async throws {
        let log = Locked<[String]>([])
        let (model, http) = try model { request in log.value.append("\(request.method) \(request.path)"); return .json("[]") }
        defer { http.stop() }
        model.isFixture = true
        await model.loadRecordingsIfStale(maxAge: 0)
        XCTAssertNil(model.startRecordingsLoadIfStale(maxAge: 0))
        let fresh = await model.freshRecordings(maxAge: 0)
        XCTAssertEqual(fresh?.count, 0, "the fixture's own list answers")
        await model.reloadRules()
        model.replayPendingRemovals()
        let defaults = await model.loadRecordDefaults()
        XCTAssertNil(defaults)
        XCTAssertEqual(log.value, [])
    }

    func testRecordingsAndFavouritesAgeSeparately() async throws {
        let log = Locked<[String]>([])
        let (model, http) = try model { request in log.value.append(request.path); return .json("[]") }
        defer { http.stop() }
        await model.loadRecordings()
        await model.loadFavouritesIfStale()
        XCTAssertEqual(log.value.filter { $0 == "/api/library/favourites" }.count, 1, "a recordings load does not make the favourites fresh")
        model.setFavouritesLoaded(at: .distantPast)
        await model.loadRecordingsIfStale()
        XCTAssertEqual(log.value.filter { $0 == "/api/recordings" }.count, 1, "old favourites do not make the recordings stale")
        await model.loadFavouritesIfStale()
        XCTAssertEqual(log.value.filter { $0 == "/api/library/favourites" }.count, 2)
    }

    /// An action's words and its busy flag are one state, whichever part's action set them.
    func testARefusedScheduleSpeaksThroughTheSharedActionState() async throws {
        let (model, http) = try model { _ in .json("[]") }
        defer { http.stop() }
        let past = GuideProgramme(title: "News", description: nil, startTime: 1, endTime: 2)
        let channel = GuideChannel(rawID: "one", sourceId: 1, name: "One", logo: nil, category: nil, programmes: [past])
        let made = await model.schedule(channel: channel, programme: past, before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertNotNil(model.actions.actionError)
        XCTAssertEqual(model.actionError, model.actions.actionError)
        model.actionError = nil
        XCTAssertNil(model.actions.actionError)
        XCTAssertFalse(model.actions.mutationBusy)
    }

    /// Sign-out reaches the guide's own part too: this account's saved guide goes.
    func testSignOutDeletesTheSavedGuide() async throws {
        let http = try LocalHTTPServer { _ in .json("[]") }
        defer { http.stop() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("crossing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let address = try ServerAddress(http.baseURL)
        let store = GuideCacheStore(scope: CacheScope(address: address, accountID: 1), directory: directory)
        store.save(Data("{}".utf8))
        XCTAssertNotNil(store.load())
        let model = BrowseModel(client: APIClient(address: address, token: "fixture", accountID: 1), accountID: 1, guideCacheDirectory: directory)
        model.publishesTopShelf = false
        model.retirePrivateCaches()
        XCTAssertNil(store.load())
    }

    /// Settings › Sport's "Record every game" is answered by the one set of rules, through this model.
    func testSportsSettingsAskThisModelForTheRules() throws {
        let (model, http) = try model { _ in .json("[]") }
        defer { http.stop() }
        XCTAssertTrue(model.sportFollows.ruleOwner === model)
        XCTAssertTrue(model.sportFollows.ruleStore === model.recordingStore)
        XCTAssertTrue(model.sportFront === model.sportFront, "a page's model is made once")
    }

    func testFavouritesJustLoadedAreNotAskedForAgain() async throws {
        let log = Locked<[String]>([])
        let (model, http) = try model { request in log.value.append(request.path); return .json("[]") }
        defer { http.stop() }
        await model.loadFavourites()
        await model.loadFavouritesIfStale()
        XCTAssertEqual(log.value, ["/api/library/favourites"])
    }

    /// The player's channels leave out the guide's divider rows.
    func testThePlayersChannelsLeaveOutTheGuidesHeadings() throws {
        let (model, http) = try model { _ in .json("[]") }
        defer { http.stop() }
        let now = Date().timeIntervalSince1970 * 1000
        func row(_ id: String, _ name: String, _ title: String) -> GuideChannel {
            GuideChannel(rawID: id, sourceId: 1, name: name, logo: nil, category: nil,
                         programmes: [GuideProgramme(title: title, description: nil, startTime: now, endTime: now + 3_600_000)])
        }
        model.guide = [row("a", "### NEWS ###", "###"), row("b", "One", "News")]
        XCTAssertEqual(model.playableChannels(model.guide).map(\.name), ["One"])
    }

    /// Hide scores changed in Settings › Sport: the pages' choice is unknown again and the saved Top Shelf hides its scores
    /// at once, before the choice is read again and the cards are written.
    func testAHideScoresChangeIsForgottenThenHiddenThenWritten() async throws {
        let log = Locked<[String]>([])
        let http = try LocalHTTPServer { request in log.value.append("asked"); return .json(#"{"spoilerFree":false}"#) }
        defer { http.stop() }
        let sport = SportData(session: AccountSession(client: APIClient(address: try ServerAddress(http.baseURL), token: "fixture", accountID: 1)))
        await sport.hideScores.revalidatePreferences()
        XCTAssertTrue(sport.hideScores.preferencesKnown)
        log.value = []
        sport.hideShelfScores = { log.value.append(sport.hideScores.preferencesKnown ? "hidden, old choice kept" : "hidden, choice unknown") }
        sport.exportTopShelf = { log.value.append("written") }
        sport.sportFollows.onSpoilerFreeChange?()
        XCTAssertEqual(log.value.first, "hidden, choice unknown")
        await waitUntil { log.value.last == "written" }
        XCTAssertEqual(log.value.last, "written")
        XCTAssertTrue(log.value.contains("asked"), "the choice is read before the cards are written: \(log.value)")
    }

    /// The Top Shelf hooks are set where the parts are made. What they write is TopShelfTests' and TopShelfGamesTests'; no test
    /// can see the write itself without the Apple TV's shared folder, so the wiring is read from the source.
    func testTheTopShelfHooksAreSet() throws {
        let source = try SourceFiles.text("BrowseModel.swift")
        for line in ["guideData.exportTopShelf = { [weak self] in self?.exportTopShelf() }",
                     "sportData.exportTopShelf = { [weak self] in self?.exportTopShelf() }",
                     "TopShelfExport.hideScores(generation: self.topShelfGeneration)"] {
            XCTAssertTrue(source.contains(line), line)
        }
    }
}
