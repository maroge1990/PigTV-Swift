import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import SportCore

/// Codex review of Apple 383-385 (one high, three mediums), Apple 386. Each test fails on 385.
/// 1 (high): a staged refresh moved `window` and `guideLoadedUntil` before its pages came; a failed page then let the next
///   pass mark the old rows fresh against the new day. Now the day, its edge, the version and the rows change together.
/// 2: a freshness pass while a staged refresh was still paging restarted it; now it is joined, and a stopped one resumes.
/// 3: two overlapping resets both went on under the newer generation; now only the newest proceeds, with its own version.
/// 4: the small first page could be exported to the Top Shelf; now the snapshot builder never uses it.
@MainActor
final class GuideLoadReviewTests: XCTestCase {
    private var cacheDirectory: URL!

    override func setUp() {
        super.setUp()
        ReviewServer.reset()
        cacheDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("guide-review-\(UUID().uuidString)")
    }

    override func tearDown() {
        ReviewServer.reset()
        BrowseModel.guidePageRetryDelaysOverride = nil
        try? FileManager.default.removeItem(at: cacheDirectory)
        super.tearDown()
    }

    private func model() throws -> BrowseModel {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReviewServer.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture",
                               session: URLSession(configuration: configuration))
        let m = BrowseModel(client: client, guideCacheDirectory: cacheDirectory)
        m.publishesTopShelf = false
        return m
    }

    private func eventually(_ seconds: Double = 15, _ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Condition did not become true", file: file, line: line)
    }

    private var today: Date { GuideNavigation.rounded(Date()).addingTimeInterval(-GuideNavigation.leadIn) }

    /// A guide whose day no longer covers the next 12 hours (so a refresh is due even with the version unchanged).
    private func loadedOldGuide() async throws -> BrowseModel {
        let m = try model()
        m.window = today.addingTimeInterval(-13 * 3600)
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guide.count, 1250)
        return m
    }

    // MARK: 1 (high)

    func testAFailedStagedRefreshLeavesTheOldDayAndTheNextPassLoadsInsteadOfMarkingFresh() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try await loadedOldGuide()
        let oldWindow = m.window, oldUntil = m.guideLoadedUntil, oldLoadedAt = m.guideLoadedAt
        let oldRows = m.guide.map(\.programmes)
        ReviewServer.failCursor = "500" // the refresh's page 2; the server version stays "review-1"
        await m.refreshGuideIfStale(maxAge: 0)
        try await eventually { !m.guidePagingActive }
        XCTAssertNotNil(m.guideError)
        XCTAssertEqual(m.window, oldWindow, "the day moves only with its rows")
        XCTAssertEqual(m.guideLoadedUntil, oldUntil)
        XCTAssertEqual(m.guideLoadedAt, oldLoadedAt)
        XCTAssertEqual(m.guide.map(\.programmes), oldRows)
        // The next pass: the version is unchanged, but the guide on screen does not cover the next 12 hours: it must load.
        ReviewServer.failCursor = nil
        let asked = ReviewServer.guideRequests
        await m.refreshGuideIfStale(maxAge: 0)
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertGreaterThan(ReviewServer.guideRequests, asked, "not marked fresh: the pass loaded")
        XCTAssertNil(m.guideError)
        XCTAssertEqual(m.window, today)
        XCTAssertEqual(m.guideLoadedUntil, today.addingTimeInterval(GuideNavigation.loadedDuration))
        XCTAssertEqual(m.guide[1249].programmes, ProductionGuideFixture.channels(count: 1250, window: today)[1249].programmes)
    }

    // MARK: 2

    func testAFreshnessPassDuringAStagedRefreshJoinsItAndAStoppedOneResumes() async throws {
        let m = try await loadedOldGuide()
        ReviewServer.version = "review-2"
        ReviewServer.holdCursor = "500"
        await m.refreshGuideIfStale(maxAge: 0)
        try await eventually { ReviewServer.held }
        let asked = ReviewServer.guideRequests // 3 for the load, 2 so far for the refresh
        await m.refreshGuideIfStale(maxAge: 0) // the minute's pass while page 2 is in flight
        XCTAssertEqual(ReviewServer.guideRequests, asked, "the pass joined the paging, asking nothing")
        ReviewServer.holdCursor = nil
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(ReviewServer.guideRequests, 6, "the refresh was never restarted")
        XCTAssertEqual(m.window, today)
        XCTAssertEqual(m.guideCacheVersion, "review-2")

        // A refresh stopped by a failed page: the next pass resumes from its cursor (page 2, then 3), not from page 1.
        BrowseModel.guidePageRetryDelaysOverride = []
        let again = try await loadedOldGuide()
        ReviewServer.version = "review-3"
        ReviewServer.failCursor = "500"
        let before = ReviewServer.guideRequests
        await again.refreshGuideIfStale(maxAge: 0)
        try await eventually { !again.guidePagingActive }
        XCTAssertNotNil(again.guideError)
        ReviewServer.failCursor = nil
        await again.refreshGuideIfStale(maxAge: 0)
        try await eventually { !again.guidePagingActive && !again.guideHasMore }
        XCTAssertEqual(ReviewServer.guideRequests - before, 2 + 2, "page 1, page 2 failed; then page 2 and page 3")
        XCTAssertEqual(again.guideCacheVersion, "review-3")
        XCTAssertEqual(again.window, today)
    }

    // MARK: 3

    func testOverlappingResetsLetOnlyTheNewestProceedWithItsOwnVersion() async throws {
        let m = try model()
        m.window = today
        ReviewServer.holdFirstVersion = true
        ReviewServer.versions = ["review-old", "review-new"]
        let first = Task { await m.loadGuide() }
        try await eventually { ReviewServer.versionRequests == 1 }
        let second = Task { await m.loadGuide() } // its version is answered at once
        await second.value
        ReviewServer.holdFirstVersion = false // the first load's version answer arrives last
        await first.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(ReviewServer.guideRequests, 3, "one load paged the guide")
        XCTAssertEqual(m.guideCacheVersion, "review-new", "the load that proceeded committed its own version")
        XCTAssertEqual(m.guide.count, 1250)
    }

    // MARK: 4

    func testTheSmallFirstPageIsNeverExportedToTheTopShelf() async throws {
        let m = try model()
        BrowseModel.guidePageRetryDelaysOverride = []
        ReviewServer.holdFullPages = true
        ReviewServer.failFullPages = true // an answer is made when its request arrives: this held one will fail
        let launch = Task { await m.loadInitialGuide() }
        try await eventually { !m.guide.isEmpty }
        XCTAssertTrue(m.guideIsPreview)
        XCTAssertNil(m.topShelfSnapshot(), "nothing is built from the small page")
        // A favourite on the small page: its entry comes from the favourites answer's own slots, not the small page.
        let row = m.guide[2]
        let mine = Channel(rawID: row.rawID, sourceId: row.sourceId, name: row.name, logo: nil, category: nil,
                           now: nil, next: nil, stableId: row.stableId)
        m.favourites = [mine]
        XCTAssertEqual(m.topShelfSnapshot()?.channels.first?.programmes.count, 0, "the favourite's own (empty) slots")
        m.favourites = []
        // The full load fails: still nothing built (an earlier snapshot is left as it was).
        ReviewServer.holdFullPages = false
        await launch.value
        try await eventually { !m.guideBusy }
        XCTAssertNil(m.topShelfSnapshot())
        // After a successful load the normal snapshot is built from the full guide.
        ReviewServer.failFullPages = false
        await m.retryGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let built = try XCTUnwrap(m.topShelfSnapshot())
        XCTAssertEqual(built.kind, "channels")
        XCTAssertEqual(built.channels.first?.id, m.guide.first?.rawID)
        XCTAssertFalse(built.channels.first?.programmes.isEmpty ?? true)
    }

    // MARK: Codex review of 1.18.1 (high, #393)

    /// A day chip or Jump to outside the loaded data (GuideView's reload, rows kept): the asked day, its loaded edge and its
    /// rows change together when its first page arrives; while it is slow nothing moves. Fails on 1.18.1's first cut, where
    /// `window` and `guideLoadedUntil` moved before the request was answered.
    func testAJumpsDayAndLoadedEdgeMoveOnlyWithItsFirstPage() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let oldWindow = m.window, oldUntil = m.guideLoadedUntil, oldVersion = m.guideProgrammesVersion
        let jumpDay = today.addingTimeInterval(2 * 24 * 3600)
        ReviewServer.holdFullPages = true
        let jump = Task { await m.loadGuide(keepVisible: true, day: jumpDay) }
        try await eventually { ReviewServer.held }
        XCTAssertEqual(m.guideAskedWindow, jumpDay)
        XCTAssertEqual(m.window, oldWindow, "slow: the old day stays")
        XCTAssertEqual(m.guideLoadedUntil, oldUntil)
        XCTAssertEqual(m.guide.count, 1250, "its rows kept")
        XCTAssertEqual(m.guideProgrammesVersion, oldVersion)
        ReviewServer.holdFullPages = false
        try await eventually { m.window == jumpDay }
        // Codex round 2 (high): the same channels (count, ids) with a new day's programmes: the Guide is told with the day.
        XCTAssertGreaterThan(m.guideProgrammesVersion, oldVersion, "told as a programme change with the day")
        await jump.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertNil(m.guideAskedWindow)
        XCTAssertEqual(m.window, jumpDay)
        XCTAssertEqual(m.guideLoadedUntil, jumpDay.addingTimeInterval(GuideNavigation.loadedDuration))
        XCTAssertEqual(m.guide[0].programmes, ProductionGuideFixture.channels(count: 1250, window: jumpDay)[0].programmes)
    }

    /// The same jump whose first page fails: the old day, its edge and its rows stay (with the error), and Try again asks
    /// for the jumped-to day again.
    func testAFailedJumpLeavesTheOldDayAndTryAgainAsksForTheJumpsDay() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let oldWindow = m.window, oldUntil = m.guideLoadedUntil, oldRows = m.guide.map(\.programmes)
        let jumpDay = today.addingTimeInterval(2 * 24 * 3600)
        ReviewServer.failFullPages = true
        await m.loadGuide(keepVisible: true, day: jumpDay)
        XCTAssertNotNil(m.guideError)
        XCTAssertEqual(m.window, oldWindow, "failed: the old day stays")
        XCTAssertEqual(m.guideLoadedUntil, oldUntil)
        XCTAssertEqual(m.guide.map(\.programmes), oldRows)
        await m.extendGuideForward()
        XCTAssertEqual(m.guideLoadedUntil, oldUntil, "nothing extends the old day under a pending jump")
        ReviewServer.failFullPages = false
        await m.retryGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertNil(m.guideError)
        XCTAssertEqual(m.window, jumpDay, "Try again asked for the jump's day")
        XCTAssertEqual(m.guideLoadedUntil, jumpDay.addingTimeInterval(GuideNavigation.loadedDuration))
    }

    /// Codex round 2 (medium): a failed jump, then a freshness pass on the stale old day: the pass asks for the jump's day,
    /// never today's, so the asked day is not lost.
    func testAFreshnessPassAfterAFailedJumpAsksForTheJumpsDay() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try await loadedOldGuide()
        let jumpDay = today.addingTimeInterval(2 * 24 * 3600)
        ReviewServer.failFullPages = true
        await m.loadGuide(keepVisible: true, day: jumpDay)
        XCTAssertNotNil(m.guideError)
        XCTAssertEqual(m.guideAskedWindow, jumpDay)
        ReviewServer.failFullPages = false
        await m.refreshGuideIfStale(maxAge: 0)
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertNil(m.guideError)
        XCTAssertEqual(m.window, jumpDay, "the pass loaded the jump's day, not today's")
    }

    /// Codex validation of 1.18.1 (medium): a jump made while the launch's small page shows, whose first page fails (so
    /// the small page is cleared): the launch's recovery and Try again load the jump's day, never today's.
    func testAFailedJumpFromTheLaunchPreviewIsLoadedByTheRecoveryAndTryAgain() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        for viaTryAgain in [false, true] {
            ReviewServer.reset()
            let m = try model()
            m.window = today
            ReviewServer.holdFullPages = true
            let launch = Task { await m.loadGuide(reset: true, preview: true) }
            try await eventually { m.guideIsPreview && !m.guide.isEmpty }
            let jumpDay = today.addingTimeInterval(2 * 24 * 3600)
            ReviewServer.failFullPages = true
            ReviewServer.holdFullPages = false
            await m.loadGuide(keepVisible: true, day: jumpDay)
            await launch.value
            XCTAssertNotNil(m.guideError)
            XCTAssertTrue(m.guide.isEmpty, "the small page never stands in for a failed load")
            XCTAssertEqual(m.guideAskedWindow, jumpDay)
            // Codex validation (medium): the first recovery fails too (the outage goes on); the day stays asked for.
            if viaTryAgain { await m.retryGuide() } else { await m.loadInitialGuide() }
            XCTAssertNotNil(m.guideError)
            XCTAssertEqual(m.guideAskedWindow, jumpDay, "still asked for after a failed recovery")
            ReviewServer.failFullPages = false
            if viaTryAgain { await m.retryGuide() } else { await m.loadInitialGuide() }
            try await eventually { !m.guidePagingActive && !m.guideHasMore && !m.guide.isEmpty }
            XCTAssertEqual(m.window, jumpDay, viaTryAgain ? "Try again" : "the launch's recovery")
            XCTAssertNil(m.guideError)
            XCTAssertNil(m.guideAskedWindow, "its first page came: nothing is asked for any more")
        }
    }

    // MARK: Review of 386 (mediums)

    /// A freshness pass awaiting its version answer while the user jumps to another day: the late answer must not start a
    /// reset that cancels the jump's paging (the viewport on the jumped-to day with rows of today). Fails on 386.
    func testAFreshnessAnswerArrivingAfterAJumpLeavesTheJumpsLoadAlone() async throws {
        let m = try await loadedOldGuide() // version request 0
        ReviewServer.version = "review-2" // changed: the old pass will want a reload
        ReviewServer.holdVersionIndex = 1
        let pass = Task { await m.refreshGuideIfStale(maxAge: 0) }
        try await eventually { ReviewServer.versionRequests == 2 && ReviewServer.held }
        // Jump to… tomorrow (GuideView's needsReload): its own reset, with its page 2 held so it is still paging.
        let jumpDay = today.addingTimeInterval(24 * 3600)
        ReviewServer.holdCursor = "500"
        m.window = jumpDay
        let jump = Task { await m.loadGuide(keepVisible: true) }
        try await eventually { ReviewServer.versionRequests == 3 && ReviewServer.guideRequests == 3 + 2 }
        ReviewServer.holdVersionIndex = nil // the freshness pass's answer arrives now, late, while the jump pages
        try await Task.sleep(for: .milliseconds(300))
        ReviewServer.holdCursor = nil // (on 386 the pass's own staged load would wait here for its page 2 too)
        await pass.value
        await jump.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(ReviewServer.guideRequests, 3 + 3, "only the jump's load paged after the setup")
        XCTAssertEqual(m.window, jumpDay, "the jump's day stays")
        XCTAssertEqual(m.guide.count, 1250)
        XCTAssertEqual(m.guide[1249].programmes, ProductionGuideFixture.channels(count: 1250, window: jumpDay)[1249].programmes,
                       "rows of the jumped-to day")
    }

    /// Review of 387-388 (medium): a launch from the saved guide awaits its version answer; meanwhile the user jumps to
    /// another day. The late (changed) answer must not make the launch start its own reset, which took the jump's
    /// generation, threw its pending first page away and fetched page one again. Fails on 388.
    func testALateCachedVersionAnswerLeavesAJumpsPendingFirstPageAlone() async throws {
        // A saved guide for today (the first model's full load saves it).
        let saver = try model()
        saver.window = today
        await saver.loadGuide() // version request 0
        try await eventually { !saver.guidePagingActive && !saver.guideHasMore }
        // Written by a low-priority task, which a busy Mac can leave waiting past 15 s (#444).
        try await eventually(60) { !((try? FileManager.default.contentsOfDirectory(at: self.cacheDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.isEmpty }
        let m = try model()
        ReviewServer.version = "review-2" // changed: the saved guide is not marked fresh
        ReviewServer.holdVersionIndex = 1 // the launch's version check of its saved guide
        let launch = Task { await m.loadInitialGuide() }
        try await eventually { ReviewServer.versionRequests == 2 && !m.guide.isEmpty }
        XCTAssertTrue(m.fromCache)
        // Jump to… tomorrow, its first page held.
        let asked = ReviewServer.guideRequests
        let jumpDay = today.addingTimeInterval(24 * 3600)
        ReviewServer.holdFullPages = true
        m.window = jumpDay
        let jump = Task { await m.loadGuide(keepVisible: true) }
        try await eventually { ReviewServer.guideRequests == asked + 1 }
        ReviewServer.holdVersionIndex = nil // the saved guide's answer arrives now, late
        try await Task.sleep(for: .milliseconds(300))
        ReviewServer.holdFullPages = false
        await launch.value
        await jump.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(ReviewServer.guideRequests - asked, 3, "only the jump fetched its pages (page one once)")
        XCTAssertEqual(m.window, jumpDay)
        XCTAssertEqual(m.guide[1249].programmes, ProductionGuideFixture.channels(count: 1250, window: jumpDay)[1249].programmes)
    }

    /// Codex sign-off of 389 (medium): the saved guide being read (held here) when the user jumps to another day: the read
    /// used to publish the saved day and its channel ids over the jump's load (page two then asked with the saved day,
    /// and the saved ids filtered rows out of the jump's first page). Now nothing of it is published. Fails on 390.
    func testASavedGuideReadDuringAJumpPublishesNothing() async throws {
        let saver = try model()
        saver.window = today
        await saver.loadGuide()
        try await eventually { !saver.guidePagingActive && !saver.guideHasMore }
        // Written by a low-priority task, which a busy Mac can leave waiting past 15 s (#444).
        try await eventually(60) { !((try? FileManager.default.contentsOfDirectory(at: self.cacheDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.isEmpty }
        let m = try model()
        let gate = ReadGate()
        BrowseModel.cacheReadGateForTesting = { gate.wait() }
        defer { BrowseModel.cacheReadGateForTesting = nil }
        let launch = Task { await m.loadInitialGuide() }
        try await eventually { gate.reached }
        // Jump to… tomorrow while the saved guide is being read, its first page held.
        let asked = ReviewServer.guideRequests
        let jumpDay = today.addingTimeInterval(24 * 3600)
        ReviewServer.holdFullPages = true
        m.window = jumpDay
        let jump = Task { await m.loadGuide(keepVisible: true) }
        try await eventually { ReviewServer.guideRequests == asked + 1 }
        gate.open() // the saved guide is decoded now
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.window, jumpDay, "the saved day replaced the jump's")
        XCTAssertTrue(m.guide.isEmpty, "the saved rows were published over the jump's load")
        XCTAssertFalse(m.fromCache)
        ReviewServer.holdFullPages = false
        await launch.value
        await jump.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(ReviewServer.guideRequests - asked, 3, "only the jump fetched its pages")
        XCTAssertEqual(m.window, jumpDay)
        XCTAssertEqual(m.guide.count, 1250, "every row of the jump's pages")
        XCTAssertEqual(m.guide[1249].programmes, ProductionGuideFixture.channels(count: 1250, window: jumpDay)[1249].programmes)
    }

    // MARK: What is on now while the Guide shows a later day (PigTV #639)

    private func jump(_ m: BrowseModel, to day: Date) async throws {
        await m.loadGuide(keepVisible: true, day: day)
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.window, day)
    }

    /// The jump's rows took today's programmes away from the player as well as from the grid: a channel played after it had
    /// nothing on now. Kept through a second jump, until the Guide is back on today.
    func testAJumpToALaterDayKeepsWhatIsOnNow() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let channel = m.asChannel(m.guide[1249])
        func onNow() -> GuideProgramme? { GuideNavigation.programme(in: m.programmes(for: channel), at: Date()) }
        let expected = try XCTUnwrap(onNow())
        for days in [1.0, 2.0] {
            try await jump(m, to: today.addingTimeInterval(days * 24 * 3600 + 3 * 3600))
            XCTAssertEqual(onNow(), expected, "\(days) days ahead")
            XCTAssertNil(GuideNavigation.programme(in: m.guide[1249].programmes, at: Date()), "the grid has the asked day alone")
        }
        // A freshness pass with nothing new leaves the Guide on its day, and what is on now known.
        let asked = ReviewServer.guideRequests
        await m.refreshGuideIfStale(maxAge: 0)
        XCTAssertEqual(ReviewServer.guideRequests, asked)
        XCTAssertEqual(onNow(), expected)
        try await jump(m, to: today)
        XCTAssertEqual(m.programmes(for: channel), m.guide[1249].programmes, "back on today: the row's own")
    }

    /// #392: with a later day in the Guide, a channel's card and page began at that day: nothing on now, no rest of today.
    func testAChannelsCardHasTodayWhateverDayTheGuideShows() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let before = m.programmes(of: m.guide[1249])
        let expected = try XCTUnwrap(GuideNavigation.programme(in: before, at: Date()))
        let later = today.addingTimeInterval(2 * 24 * 3600 + 3 * 3600)
        try await jump(m, to: later)
        let row = m.guide[1249]
        XCTAssertFalse(row.programmes.isEmpty)
        let list = m.schedule(of: row)
        let card = GuideChannelCardSchedule.make(list, now: Date())
        XCTAssertEqual(card.onNow, expected)
        let coming = card.programmes
        XCTAssertTrue(before.filter { $0.end > Date() }.allSatisfy(coming.contains), "the rest of today")
        XCTAssertTrue(row.programmes.allSatisfy(coming.contains), "and the day the Guide shows")
        XCTAssertEqual(Set(list.map(\.startTime)).count, list.count, "each once")
        try await jump(m, to: today)
        XCTAssertEqual(m.schedule(of: m.guide[1249]), m.guide[1249].programmes, "back on today: the row's own")
    }

    /// #392 (review): an entry days long, on since before now, does not hide today's programmes or make them read as gone.
    func testAnEntryDaysLongLeavesTodayAlone() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let coming = try XCTUnwrap(GuideNavigation.ordered(m.guide[1249].programmes).first { $0.start > Date() })
        try await jump(m, to: today.addingTimeInterval(2 * 24 * 3600))
        let row = m.guide[1249]
        let long = GuideProgramme(title: "All week", description: nil, startTime: (Date().timeIntervalSince1970 - 90_000) * 1000,
                                  endTime: m.window.addingTimeInterval(24 * 3600).timeIntervalSince1970 * 1000)
        let filled = GuideChannel(rawID: row.rawID, sourceId: row.sourceId, name: row.name, logo: row.logo, category: row.category,
                                  programmes: [long] + row.programmes, stableId: row.stableId)
        m.guide = [filled]
        XCTAssertTrue(m.schedule(of: filled).contains(coming))
        XCTAssertEqual(GuideAiring.current(coming, in: m.programmes(of: filled, near: coming)), coming)
    }

    /// #392 (review): the days between today and the one the Guide shows are not loaded. Today's last programme has no "Next
    /// on" from the later day, and one from between, found by Search, has not gone from the guide.
    func testNothingFollowsAcrossTheDaysThatAreNotLoaded() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let last = try XCTUnwrap(m.guide[1249].programmes.max { $0.startTime < $1.startTime })
        let later = today.addingTimeInterval(4 * 24 * 3600)
        try await jump(m, to: later)
        let row = m.guide[1249]
        XCTAssertNil(GuideProgrammeCardText.next(after: last, in: m.programmes(of: row, near: last)))
        let between = later.addingTimeInterval(-36 * 3600).timeIntervalSince1970 * 1000
        let found = GuideProgramme(title: "A film found", description: nil, startTime: between, endTime: between + 3_600_000)
        XCTAssertEqual(GuideAiring.current(found, in: m.programmes(of: row, near: found)), found)
        let shown = try XCTUnwrap(row.programmes.first)
        XCTAssertNotNil(GuideProgrammeCardText.next(after: shown, in: m.programmes(of: row, near: shown)))

        // One of the later day that began before its first hour, moved five minutes by an update, is followed there.
        let early = GuideProgramme(title: shown.title, description: shown.description, startTime: shown.startTime - 300_000, endTime: shown.endTime,
                                   subtitle: shown.subtitle, episode: shown.episode)
        XCTAssertEqual(GuideAiring.current(early, in: m.programmes(of: row, near: early))?.startTime, shown.startTime)
    }

    /// #392 (review): a programme of today, opened while the Guide shows a later day, is not bound to the booking of the one
    /// before it, which the server has moved into its slot: Cancel there would cancel the other.
    func testAMovedBookingIsNotTheOneOfTheProgrammeWhoseSlotItTook() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let list = GuideNavigation.ordered(m.guide[1249].programmes)
        let pair = try XCTUnwrap(zip(list, list.dropFirst()).first { $0.title != $1.title && $0.start > Date() })
        try await jump(m, to: today.addingTimeInterval(2 * 24 * 3600))
        let row = m.guide[1249]
        func booked(_ title: String) throws -> ScheduledRecording {
            let json: [String: Any] = ["id": 4, "title": title, "channel_name": row.name, "source_id": row.sourceId, "channel_item_id": row.rawID,
                                       "program_start": Int64(pair.1.startTime), "program_end": Int64(pair.1.endTime), "status": "scheduled"]
            return try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: json))
        }
        m.schedules = [try booked(pair.0.title)]
        XCTAssertNil(m.activeSchedule(channel: row, programme: pair.1))
        m.schedules = [try booked(pair.1.title)]
        XCTAssertEqual(m.activeSchedule(channel: row, programme: pair.1)?.id, 4, "its own")

        // One from the days between, an hour before the later day, whose slot took a booking of that day's.
        let shown = try XCTUnwrap(GuideNavigation.ordered(row.programmes).first)
        let found = GuideProgramme(title: "A film found", description: nil, startTime: shown.startTime - 7_200_000, endTime: shown.startTime - 3_600_000)
        let moved: [String: Any] = ["id": 5, "title": shown.title, "channel_name": row.name, "source_id": row.sourceId, "channel_item_id": row.rawID,
                                    "program_start": Int64(found.startTime), "program_end": Int64(found.endTime), "status": "scheduled"]
        m.schedules = [try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: moved))]
        XCTAssertNil(m.activeSchedule(channel: row, programme: found))
    }

    /// Today is read again beside the later day, which stays on screen: when what was kept ends soon, when the later day came
    /// from a changed guide, and when today's own load had stopped short (Codex, #639).
    func testTodayIsReadAgainBesideTheLaterDay() async throws {
        let later = today.addingTimeInterval(24 * 3600 + 3 * 3600)
        func known(_ m: BrowseModel, after hours: Double) -> Bool {
            GuideNavigation.programme(in: m.programmes(for: m.asChannel(m.guide[1249])), at: Date().addingTimeInterval(hours * 3600)) != nil
        }
        let ending = try model()
        ending.window = today.addingTimeInterval(-19 * 3600) // loaded until 3 hours from now
        await ending.loadGuide()
        try await eventually { !ending.guidePagingActive && !ending.guideHasMore }
        try await jump(ending, to: later)
        try await eventually { known(ending, after: 10) }
        XCTAssertEqual(ending.window, later)

        let changed = try model()
        changed.window = today
        await changed.loadGuide()
        try await eventually { !changed.guidePagingActive && !changed.guideHasMore }
        ReviewServer.version = "review-2"
        let asked = ReviewServer.guideRequests
        try await jump(changed, to: later)
        try await eventually { ReviewServer.guideRequests == asked + 6 }
        try await Task.sleep(for: .milliseconds(300))
        await changed.refreshGuideIfStale()
        XCTAssertEqual(ReviewServer.guideRequests, asked + 6, "the later day's three pages and today's, once")
        XCTAssertEqual(changed.window, later)

        let cut = try model()
        cut.window = today
        BrowseModel.guidePageRetryDelaysOverride = []
        ReviewServer.failCursor = "500" // today's second page never came
        await cut.loadGuide()
        try await eventually { !cut.guidePagingActive }
        XCTAssertEqual(cut.guide.count, 500)
        ReviewServer.failCursor = nil
        try await jump(cut, to: later)
        try await eventually { cut.guide.count == 1250 && known(cut, after: 0) }
        XCTAssertEqual(cut.window, later)

        // The later day's own load stops too: the next pass still reads today (Codex, round 2).
        let stopped = try model()
        stopped.window = today
        ReviewServer.failCursor = "500"
        await stopped.loadGuide()
        try await eventually { !stopped.guidePagingActive }
        ReviewServer.failsOnlyLaterDays = true
        await stopped.loadGuide(keepVisible: true, day: later)
        try await eventually { !stopped.guidePagingActive }
        XCTAssertTrue(stopped.guideHasMore)
        let last = ProductionGuideFixture.channels(count: 1250, window: today)[1249]
        await stopped.refreshGuideIfStale()
        try await eventually { GuideNavigation.programme(in: stopped.programmes(for: stopped.asChannel(last)), at: Date()) != nil }
        XCTAssertEqual(stopped.window, later)
    }

    /// A read of today that fails is not asked for again on every pass (Codex, round 2).
    func testAFailedReadOfTodayIsNotRepeatedByEveryPass() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        ReviewServer.version = "review-2"
        ReviewServer.failCursor = "500"
        ReviewServer.failsOnlyToday = true
        let asked = ReviewServer.guideRequests
        try await jump(m, to: today.addingTimeInterval(27 * 3600))
        try await eventually { ReviewServer.guideRequests == asked + 5 } // the later day's three, today's first two
        for _ in 0..<3 { await m.refreshGuideIfStale() }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(ReviewServer.guideRequests, asked + 5, "not asked again by the next passes")
        try await jump(m, to: today.addingTimeInterval(51 * 3600))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(ReviewServer.guideRequests, asked + 8, "nor by another jump: its own three pages")
        // Its wait over: from the page that failed.
        GuideData.todayRetry = -1
        defer { GuideData.todayRetry = 5 * 60 }
        let again = try model()
        again.window = today
        ReviewServer.failCursor = nil
        await again.loadGuide()
        try await eventually { !again.guidePagingActive && !again.guideHasMore }
        ReviewServer.version = "review-3"
        ReviewServer.failCursor = "500"
        let before = ReviewServer.guideRequests
        try await jump(again, to: today.addingTimeInterval(27 * 3600))
        try await eventually { ReviewServer.guideRequests == before + 5 }
        try await Task.sleep(for: .milliseconds(300))
        ReviewServer.failCursor = nil
        await again.refreshGuideIfStale()
        try await eventually { ReviewServer.guideRequests == before + 7 }
        try await Task.sleep(for: .milliseconds(300))
        await again.refreshGuideIfStale()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(ReviewServer.guideRequests, before + 7, "the page that failed and the last one, then nothing more")
    }

    /// A later day from a changed guide whose load stops part-way still has a whole but older today read again, also while the
    /// version cannot be asked (Codex, the check after round 2).
    func testAWholeTodayOlderThanAStoppedLaterDayIsReadAgain() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        for answers in [true, false] {
            ReviewServer.reset()
            let m = try model()
            m.window = today
            await m.loadGuide()
            try await eventually { !m.guidePagingActive && !m.guideHasMore }
            ReviewServer.version = "review-2"
            ReviewServer.failCursor = "500"
            ReviewServer.failsOnlyLaterDays = true
            await m.loadGuide(keepVisible: true, day: today.addingTimeInterval(27 * 3600))
            try await eventually { !m.guidePagingActive }
            XCTAssertTrue(m.guideHasMore)
            ReviewServer.failsVersion = !answers
            let asked = ReviewServer.guideRequests
            await m.refreshGuideIfStale()
            try await eventually { ReviewServer.guideRequests == asked + 4 }
            try await Task.sleep(for: .milliseconds(300))
            await m.refreshGuideIfStale()
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(ReviewServer.guideRequests, asked + 5, "today's three pages, once; the later day's stopped page at each pass")
        }
    }

    /// The later day was saved over today's guide, and the next launch could not use it.
    func testAJumpToALaterDayLeavesTheSavedGuide() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        // Written by a low-priority task, which a busy Mac can leave waiting past 15 s (#444).
        try await eventually(60) { !((try? FileManager.default.contentsOfDirectory(at: self.cacheDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.isEmpty }
        try await jump(m, to: today.addingTimeInterval(24 * 3600))
        try await Task.sleep(for: .seconds(2)) // a save of the later day would be written by now
        let next = try model()
        await next.guideData.loadCachedGuide()
        XCTAssertEqual(next.guide.count, 1250)
        XCTAssertEqual(next.window, today)
    }

    /// #643: the refresh of an old guide went to today under a viewer who was looking at a later day.
    func testARefreshOfAnOldGuideKeepsTheLaterDay() async throws {
        let later = today.addingTimeInterval(27 * 3600)
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        try await jump(m, to: later)
        ReviewServer.version = "review-2"
        await m.refreshGuideIfStale(maxAge: 0)
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guideCacheVersion, "review-2")
        XCTAssertEqual(m.window, later)
    }

    // MARK: #640: a page that fails part-way

    /// The channels after it stayed missing until Try again, or for four hours.
    func testALoadThatStoppedCarriesOnAtTheNextPass() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        ReviewServer.failCursor = "500"
        await m.loadGuide()
        try await eventually { !m.guidePagingActive }
        XCTAssertEqual(m.guide.count, 500)
        ReviewServer.failCursor = nil
        let asked = ReviewServer.guideRequests
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guide.count, 1250)
        XCTAssertNil(m.guideError)
        XCTAssertEqual(ReviewServer.guideRequests, asked + 2, "from the page that failed")
        await m.refreshGuideIfStale()
        XCTAssertEqual(ReviewServer.guideRequests, asked + 2, "whole: nothing more to ask")
    }

    /// Its cursor is a place in the guide it came from: a changed one is loaded again, behind the channels on screen.
    func testAStoppedLoadOfAGuideThatChangedIsLoadedAgainWhole() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        ReviewServer.failCursor = "500"
        await m.loadGuide()
        try await eventually { !m.guidePagingActive }
        ReviewServer.version = "review-2"
        let asked = ReviewServer.guideRequests
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive }
        XCTAssertEqual(m.guide.count, 500, "the second stopped too: what was here stays")
        ReviewServer.failCursor = nil
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(ReviewServer.guideRequests, asked + 4, "two of the new guide's, the second failing; then its last two")
        XCTAssertEqual(m.guide.count, 1250)
        XCTAssertEqual(m.guideCacheVersion, "review-2")
    }

    /// Its reload can fail on the first page: still due at the next pass, not in four hours. So is a staged one's.
    func testAReloadThatFailsAtOnceIsAskedForAgainAtTheNextPass() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        ReviewServer.failCursor = "500"
        await m.loadGuide()
        try await eventually { !m.guidePagingActive }
        ReviewServer.version = "review-2"
        ReviewServer.failFullPages = true
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive }
        XCTAssertEqual(m.guide.count, 500)
        XCTAssertFalse(m.guideHasMore)
        ReviewServer.failFullPages = false // page 1 comes, page 2 not; then the guide changes again
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive }
        XCTAssertTrue(m.guideHasMore)
        ReviewServer.version = "review-3"
        ReviewServer.failCursor = nil
        let asked = ReviewServer.guideRequests
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guide.count, 1250)
        XCTAssertEqual(ReviewServer.guideRequests, asked + 3, "the third guide's, whole: never pages of two")
        XCTAssertEqual(m.guideCacheVersion, "review-3")
    }

    /// Back on today, a channel whose page is still to come keeps what is on now.
    func testAJumpBackToTodayKnowsWhatIsOnNowBeforeEveryPageIsHere() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let channel = m.asChannel(m.guide[1249])
        try await jump(m, to: today.addingTimeInterval(27 * 3600))
        ReviewServer.failCursor = "500"
        await m.loadGuide(keepVisible: true, day: today)
        try await eventually { !m.guidePagingActive }
        XCTAssertNotNil(GuideNavigation.programme(in: m.programmes(for: channel), at: Date()))
    }

    /// A jump left the first page's 500 channels, and for good when the second failed.
    func testAJumpNeverHasFewerChannelsThanBefore() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let ids = m.guide.map(\.id), tomorrow = today.addingTimeInterval(27 * 3600)
        ReviewServer.failCursor = "500"
        await m.loadGuide(keepVisible: true, day: tomorrow)
        XCTAssertEqual(m.guide.map(\.id), ids, "after its first page")
        try await eventually { !m.guidePagingActive }
        XCTAssertNotNil(m.guideError)
        XCTAssertEqual(m.window, tomorrow)
        XCTAssertEqual(m.guide.map(\.id), ids)
        XCTAssertEqual(m.guide.last?.programmes, [], "never the old day's under the new one")
        ReviewServer.failCursor = "1000"
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive }
        XCTAssertEqual(m.guide.map(\.id), ids, "the second page in its place")
        XCTAssertEqual(m.guide.dropFirst(999).first?.programmes.isEmpty, false)
        ReviewServer.failCursor = nil
        let told = m.guideProgrammesVersion
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guide.map(\.id), ids)
        XCTAssertEqual(m.guide.last?.programmes, ProductionGuideFixture.channels(count: 1250, window: tomorrow)[1249].programmes)
        XCTAssertGreaterThan(m.guideProgrammesVersion, told, "the same channels: the Guide is told")
    }

    /// The saved guide a launch opens with stays whole until the new one is.
    func testALaunchWithASavedGuideNeverHasFewerChannels() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let first = try model()
        first.window = today
        await first.loadGuide()
        try await eventually { !first.guidePagingActive && !first.guideHasMore }
        try await eventually(60) { !((try? FileManager.default.contentsOfDirectory(at: self.cacheDirectory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.isEmpty }
        ReviewServer.version = "review-2"
        ReviewServer.failCursor = "500"
        let m = try model()
        await m.loadInitialGuide()
        XCTAssertEqual(m.guide.count, 1250)
        try await eventually { !m.guidePagingActive }
        XCTAssertNotNil(m.guideError)
        XCTAssertEqual(m.guide.count, 1250, "the new guide's second page failed")
        ReviewServer.failCursor = nil
        await m.refreshGuideIfStale()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertEqual(m.guide.count, 1250)
        XCTAssertFalse(m.fromCache)
        XCTAssertEqual(m.guideCacheVersion, "review-2")
    }

    /// #643: with a later day in the Guide the Top Shelf offered its programmes as what is next.
    func testTheTopShelfHasTodaysProgrammesWhateverDayTheGuideShows() async throws {
        let m = try model()
        m.window = today
        await m.loadGuide()
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        let now = Date()
        let before = try XCTUnwrap(m.topShelfSnapshot(now: now)).channels.map { $0.programmes.map(\.start) }
        try await jump(m, to: today.addingTimeInterval(51 * 3600))
        XCTAssertEqual(try XCTUnwrap(m.topShelfSnapshot(now: now)).channels.map { $0.programmes.map(\.start) }, before)
    }

    /// A favourite whose page had not come before the jump: today's are not known, so the later day's are not offered.
    func testTheTopShelfNeverOffersALaterDaysProgrammesAsNext() async throws {
        BrowseModel.guidePageRetryDelaysOverride = []
        let m = try model()
        m.window = today
        ReviewServer.failCursor = "500"
        await m.loadGuide()
        try await eventually { !m.guidePagingActive }
        ReviewServer.failCursor = nil
        let later = today.addingTimeInterval(51 * 3600)
        try await jump(m, to: later)
        let row = m.guide[1249]
        XCTAssertFalse(row.programmes.isEmpty)
        m.favourites = [Channel(rawID: row.rawID, sourceId: row.sourceId, name: row.name, logo: nil, category: nil,
                                now: nil, next: nil, stableId: row.stableId)]
        let shown = try XCTUnwrap(m.topShelfSnapshot()).channels.flatMap(\.programmes)
        XCTAssertTrue(shown.allSatisfy { $0.start < today.addingTimeInterval(24 * 3600) }, "\(shown)")
        m.favourites = []
    }

    /// The Top Shelf's card logos during the launch's small first page: a favourite with a different logo from its preview
    /// row draws its own (the snapshot already uses its own slots). Fails on 386 (the preview row's logo).
    func testTopShelfLogosNeverComeFromTheSmallFirstPage() async throws {
        let m = try model()
        BrowseModel.guidePageRetryDelaysOverride = []
        ReviewServer.holdFullPages = true
        let launch = Task { await m.loadInitialGuide() }
        try await eventually { !m.guide.isEmpty }
        XCTAssertTrue(m.guideIsPreview)
        let row = m.guide[2]
        let rowLogo = try XCTUnwrap(m.logo(for: row))
        let mine = Channel(rawID: row.rawID, sourceId: row.sourceId, name: row.name, logo: "/api/logo/favourite-own",
                           category: nil, now: nil, next: nil, stableId: row.stableId)
        m.favourites = [mine]
        let snapshot = try XCTUnwrap(m.topShelfSnapshot())
        let sources = m.topShelfLogoSources(for: snapshot)
        XCTAssertNotEqual(sources[mine.id], rowLogo, "the preview row's logo")
        XCTAssertEqual(sources[mine.id], "/api/logo/favourite-own")
        // Once the full guide is on screen, the guide row's logo is used again (as before).
        ReviewServer.holdFullPages = false
        await launch.value
        try await eventually { !m.guidePagingActive && !m.guideHasMore }
        XCTAssertFalse(m.guideIsPreview)
        let full = try XCTUnwrap(m.topShelfSnapshot())
        XCTAssertEqual(m.topShelfLogoSources(for: full)[mine.id], m.guideChannel(id: mine.id).flatMap { m.logo(for: $0) })
        m.favourites = []
    }
}

/// Holds a background read until opened.
private final class ReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var hasReached = false
    var reached: Bool { lock.withLock { hasReached } }
    func open() { lock.withLock { isOpen = true } }
    func wait() {
        lock.withLock { hasReached = true }
        while !lock.withLock({ isOpen }) { usleep(5000) }
    }
}

/// `ProductionGuideFixture`'s guide (1,250 channels, pages of 500) with a version that can change (or answer in turn,
/// the first held back), a page that can fail or be held by its cursor, and the full pages (limit 500) held or failed.
private final class ReviewServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests = 0
    nonisolated(unsafe) private static var versionAsks = 0
    nonisolated(unsafe) private static var holding = false
    nonisolated(unsafe) static var version = "review-1"
    nonisolated(unsafe) static var versions: [String] = []
    nonisolated(unsafe) static var holdFirstVersion = false
    /// The version request with this index (0 = the first since `reset`) is held until this is nil again.
    nonisolated(unsafe) static var holdVersionIndex: Int?
    nonisolated(unsafe) static var failCursor: String?
    /// `failCursor` counts for a day that starts later than now alone, or for one that does not.
    nonisolated(unsafe) static var failsOnlyLaterDays = false
    nonisolated(unsafe) static var failsOnlyToday = false
    nonisolated(unsafe) static var failsVersion = false
    nonisolated(unsafe) static var holdCursor: String?
    nonisolated(unsafe) static var holdFullPages = false
    nonisolated(unsafe) static var failFullPages = false

    static var guideRequests: Int { lock.withLock { requests } }
    static var versionRequests: Int { lock.withLock { versionAsks } }
    static var held: Bool { lock.withLock { holding } }
    static func reset() {
        lock.withLock { requests = 0; versionAsks = 0; holding = false }
        version = "review-1"; versions = []; holdFirstVersion = false; holdVersionIndex = nil; failCursor = nil; holdCursor = nil
        holdFullPages = false; failFullPages = false; failsOnlyLaterDays = false; failsOnlyToday = false; failsVersion = false
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        var status = 200
        var body = Data(#"{"error":"not found"}"#.utf8)
        var wait: () -> Bool = { false }
        if url.path == "/api/library/guide/version" {
            let index = Self.lock.withLock { () -> Int in Self.versionAsks += 1; return Self.versionAsks - 1 }
            let answer = index < Self.versions.count ? Self.versions[index] : Self.version
            body = Data(#"{"version":"\#(answer)"}"#.utf8)
            if Self.failsVersion { status = 500 }
            if index == 0 && !Self.versions.isEmpty { wait = { Self.holdFirstVersion } }
            if index == Self.holdVersionIndex { wait = { Self.holdVersionIndex != nil } }
        } else if url.path == "/api/library/guide" {
            Self.lock.withLock { Self.requests += 1 }
            var query: [String: String] = [:]
            for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] { query[item.name] = item.value }
            let full = query["limit"] == "500"
            let later = (query["start"].flatMap(Double.init) ?? 0) > Date().timeIntervalSince1970 * 1000
            if let fail = Self.failCursor, query["cursor"] == fail, later ? !Self.failsOnlyToday : !Self.failsOnlyLaterDays {
                status = 500
                body = Data(#"{"error":"down"}"#.utf8)
            } else if full && Self.failFullPages {
                status = 500
                body = Data(#"{"error":"down"}"#.utf8)
            } else {
                body = ProductionGuideFixture.pageJSON(query: query, total: 1250)
            }
            if let hold = Self.holdCursor, query["cursor"] == hold { wait = { Self.holdCursor != nil } }
            if full && Self.holdFullPages { wait = { Self.holdFullPages } }
        } else {
            status = 404
        }
        let answer = { [self] in
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        guard wait() else { answer(); return }
        DispatchQueue.global().async {
            Self.lock.withLock { Self.holding = true }
            while wait() { usleep(5000) }
            Self.lock.withLock { Self.holding = false }
            answer()
        }
    }
    override func stopLoading() {}
}
