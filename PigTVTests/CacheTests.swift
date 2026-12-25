import XCTest
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import PlayerUI
@testable import SportCore

// R14: private caches are per server and account, artwork is keyed by
// canonical URL, fetched once, bounded; Home sees same-id changes.
private final class LogoProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [URL] = []
    nonisolated(unsafe) static var body = Data("logo".utf8)
    nonisolated(unsafe) static var declareLength = true
    /// Addresses whose query holds this are answered 502.
    nonisolated(unsafe) static var refusing: String?
    /// While set, answers wait for `release()` instead of a fixed beat: the sharing tests then hold the one fetch open
    /// for as long as they need (the iPhone simulator's slower start made a 0.1 s overlap a race).
    nonisolated(unsafe) static var holding = false
    nonisolated(unsafe) private static var held: [() -> Void] = []
    private static let lock = NSLock()
    static func reset(body: Data = Data("logo".utf8), declareLength: Bool = true) {
        lock.lock(); requests = []; self.body = body; self.declareLength = declareLength; holding = false; held = []; refusing = nil; lock.unlock()
    }
    /// Answers every held request, and stops holding.
    static func release() {
        lock.lock(); let answers = held; held = []; holding = false; lock.unlock()
        answers.forEach { $0() }
    }
    static var count: Int { lock.lock(); defer { lock.unlock() }; return requests.count }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.requests.append(request.url!); let body = Self.body, declare = Self.declareLength, refusing = Self.refusing
        Self.lock.unlock()
        let refused = refusing.map { request.url?.query()?.contains($0) == true } ?? false
        var headers = ["Content-Type": "image/png"]
        if declare { headers["Content-Length"] = String(body.count) }
        let response = HTTPURLResponse(url: request.url!, statusCode: refused ? 502 : 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        let answer = { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        Self.lock.lock()
        let hold = Self.holding
        if hold { Self.held.append(answer) }
        Self.lock.unlock()
        // Deliver after a beat so concurrent callers overlap (or when released, while holding).
        if !hold { DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { answer() } }
    }
    override func stopLoading() {}
}

@MainActor
final class CacheTests: XCTestCase {
    private var temp: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("CacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        LogoProtocol.reset()
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: temp) }

    private func client(_ server: String = "http://one.local:3000", token: String? = "t", info: ServerInfo? = nil) throws -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LogoProtocol.self]
        return APIClient(address: try ServerAddress(server), token: token, session: URLSession(configuration: configuration),
                         info: info, artworkStore: ArtworkDiskStore(directory: temp.appendingPathComponent("art")))
    }

    // MARK: Keys and scopes

    func testRelativeLogosOnTwoServersHaveDifferentKeysAndTokensAreIgnored() throws {
        let a = try ServerAddress("http://one.local:3000"), b = try ServerAddress("http://two.local:3000")
        let keyA = try XCTUnwrap(ArtworkKey.key(logo: "/api/logo/7", address: a))
        let keyB = try XCTUnwrap(ArtworkKey.key(logo: "/api/logo/7", address: b))
        XCTAssertNotEqual(keyA, keyB)
        XCTAssertEqual(ArtworkKey.key(logo: "/api/logo/7?token=abc&size=full", address: a),
                       ArtworkKey.key(logo: "/api/logo/7?size=full&token=zzz", address: a))
        XCTAssertEqual(keyA, ArtworkKey.key(logo: "/api/logo/7?token=abc", address: a))
        XCTAssertNil(ArtworkKey.key(logo: "", address: a))
    }

    func testDecodedCacheKeepsTwoServersApart() throws {
        let a = try ServerAddress("http://one.local:3000"), b = try ServerAddress("http://two.local:3000")
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        ChannelArtwork.preload(image, for: "/api/logo/cache-test", address: a)
        XCTAssertNotNil(ChannelArtwork.cachedImage(for: "/api/logo/cache-test", address: a))
        XCTAssertNil(ChannelArtwork.cachedImage(for: "/api/logo/cache-test", address: b))
    }

    // MARK: Light pages (PigTV#673)

    private func info(logoOnLight: Bool?) throws -> ServerInfo {
        let flag = logoOnLight.map { #","logoOnLight":\#($0)"# } ?? ""
        return try JSONDecoder().decode(ServerInfo.self, from: Data(
            #"{"name":"PigTV","version":"4.28.0","apiVersion":1,"features":{"library":true\#(flag)}}"#.utf8))
    }

    /// Fails before #673: there was no light-page logo, so the Broncos' white horse sat on a white page.
    func testALightPagesLogoIsAskedForOnlyOnAServerThatHasIt() throws {
        let new = try client(info: info(logoOnLight: true))
        XCTAssertEqual(new.logoOnLight("/api/logo/den"), "/api/logo/den?on=light")
        XCTAssertEqual(new.logoOnLight("/api/logo/den?size=full"), "/api/logo/den?size=full&on=light")
        XCTAssertNotEqual(new.artworkKey("/api/logo/den?on=light"), new.artworkKey("/api/logo/den"), "both versions are kept")
        XCTAssertNil(new.logoOnLight("https://logos.example/den.png"), "only the server's own logos have two versions")
        XCTAssertNil(try client(info: info(logoOnLight: nil)).logoOnLight("/api/logo/den"), "an older server: today's logo")
        XCTAssertNil(try client(info: info(logoOnLight: false)).logoOnLight("/api/logo/den"))
        XCTAssertNil(try client().logoOnLight("/api/logo/den"), "nothing known of the server yet")
    }

    /// The whole decision a badge makes: the light address only on a light card, never in dark appearance or on a dark tint.
    func testABadgeAsksForTheLightLogoOnlyOnALightCard() throws {
        let client = try client(info: info(logoOnLight: true)), logo = "/api/logo/den"
        func light(_ ground: PigLogoContrast.Ground, dark: Bool, surface: PigLogoContrast.RGB? = nil) -> String? {
            SportBadge.wanted(logo: logo, surface: surface, ground: ground, league: "NFL", dark: dark, client: client).light
        }
        XCTAssertEqual(light(.surface, dark: false), logo + "?on=light")
        XCTAssertNil(light(.surface, dark: true))
        XCTAssertNil(light(.media, dark: false), "the phone's banner is dark in either appearance")
        XCTAssertNil(light(.leagueCard, dark: false, surface: PigLogoContrast.RGB(red: 0.2, green: 0.1, blue: 0.1)))
        XCTAssertNil(SportBadge.wanted(logo: nil, surface: nil, ground: .surface, league: "NFL", dark: false, client: client).light)
    }

    /// A badge draws the light-page logo when it can be had, else the plain one: never nothing.
    func testABadgeFallsBackToThePlainLogoWhenTheLightOneCannotBeHad() async throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let client = try client(info: info(logoOnLight: true))
        func asked() -> [String] { LogoProtocol.requests.map { $0.path() + ($0.query().map { "?" + $0 } ?? "") } }

        LogoProtocol.reset(body: png)
        let first = "/api/logo/light-\(UUID().uuidString)"
        let drawn = await SportBadge.load(first, light: client.logoOnLight(first), client: client)
        XCTAssertNotNil(drawn)
        XCTAssertEqual(asked(), [first + "?on=light"], "the plain logo is not fetched as well")

        LogoProtocol.reset(body: png)
        LogoProtocol.refusing = "on=light"
        let second = "/api/logo/light-\(UUID().uuidString)"
        let fallback = await SportBadge.load(second, light: client.logoOnLight(second), client: client)
        XCTAssertNotNil(fallback, "the light one failed: the plain logo is drawn")
        XCTAssertEqual(asked(), [second + "?on=light", second])
        LogoProtocol.reset()
    }

    func testGuideCacheIsPerAccountAndDeletedOnRetire() throws {
        let address = try ServerAddress("http://one.local:3000")
        let dir = temp.appendingPathComponent("guide")
        let a = GuideCacheStore(scope: CacheScope(address: address, accountID: 1), directory: dir)
        let b = GuideCacheStore(scope: CacheScope(address: address, accountID: 2), directory: dir)
        let other = GuideCacheStore(scope: CacheScope(address: try ServerAddress("http://two.local:3000"), accountID: 1), directory: dir)
        XCTAssertTrue(a.save(Data("A".utf8)))
        XCTAssertNil(b.load(), "account B never reads account A's guide")
        XCTAssertNil(other.load(), "nor does another server")
        XCTAssertEqual(a.load(), Data("A".utf8))
        a.retire()
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.fileURL.path))
    }

    func testLateSaveAfterSignOutIsDroppedAndNeverReachesTheNextSession() throws {
        let address = try ServerAddress("http://one.local:3000")
        let dir = temp.appendingPathComponent("guide")
        let old = GuideCacheStore(scope: CacheScope(address: address, accountID: 1), directory: dir)
        old.retire()
        let next = GuideCacheStore(scope: CacheScope(address: address, accountID: 1), directory: dir)
        XCTAssertFalse(old.save(Data("late".utf8)))
        XCTAssertNil(next.load())
        XCTAssertNil(old.load())
    }

    func testBrowseModelRetireDeletesItsGuideCache() throws {
        let address = try ServerAddress("http://one.local:3000")
        let dir = temp.appendingPathComponent("guide")
        let model = BrowseModel(client: APIClient(address: address, token: "t"), accountID: 5, guideCacheDirectory: dir)
        let probe = GuideCacheStore(scope: CacheScope(address: address, accountID: 5), directory: dir)
        probe.save(Data("x".utf8))
        model.retirePrivateCaches()
        XCTAssertFalse(FileManager.default.fileExists(atPath: probe.fileURL.path))
    }

    // MARK: Fetching

    func testConcurrentRequestsForOneLogoMakeOneFetch() async throws {
        let client = try client()
        LogoProtocol.holding = true
        let results = try await withThrowingTaskGroup(of: Data?.self) { group in
            for _ in 0..<6 { group.addTask { @MainActor in try await client.artworkData("/api/logo/1?token=x") } }
            // The fetch is held open until all six have certainly asked (a second fetch would have started by then).
            try await holdOpen()
            var all: [Data?] = []
            for try await value in group { all.append(value) }
            return all
        }
        XCTAssertEqual(LogoProtocol.count, 1)
        XCTAssertTrue(results.allSatisfy { $0 == Data("logo".utf8) })
        _ = try await client.artworkData("/api/logo/1")
        XCTAssertEqual(LogoProtocol.count, 1, "served from memory afterwards")
    }

    func testCancellingOneAwaiterDoesNotCancelTheSharedFetch() async throws {
        let client = try client()
        LogoProtocol.holding = true
        let first = Task { @MainActor in try await client.artworkData("/api/logo/2") }
        let second = Task { @MainActor in try await client.artworkData("/api/logo/2") }
        // 1.6.1 (B1): the cancellation lands once both callers wait on the one open fetch. Cancelled at once, it could land
        // before either had run (iPhone under load), which tests another order than the one named here.
        let end = Date().addingTimeInterval(10)
        while LogoProtocol.count == 0 && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        for _ in 0..<5 { await Task.yield() }
        first.cancel()
        try await holdOpen()
        let data = try await second.value
        XCTAssertEqual(data, Data("logo".utf8))
        XCTAssertEqual(LogoProtocol.count, 1)
    }

    /// Waits (polling, up to 10 s) for the held fetch to reach the protocol, gives any second fetch a full second to
    /// show itself, then answers.
    private func holdOpen() async throws {
        let end = Date().addingTimeInterval(10)
        while LogoProtocol.count == 0 && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(LogoProtocol.count, 0, "the shared fetch reached the network")
        try await Task.sleep(for: .seconds(1))
        LogoProtocol.release()
    }

    func testOversizedResponsesAreRejectedWithAndWithoutContentLength() async throws {
        for declare in [true, false] {
            LogoProtocol.reset(body: Data(repeating: 7, count: 5_000), declareLength: declare)
            let client = try client()
            client.artworkMaxBytes = 1_000
            let data = try await client.artworkData("/api/logo/big\(declare)")
            XCTAssertNil(data)
        }
    }

    // MARK: Disk

    func testPruneRemovesTheOldestPastTheSizeCapAndAnythingPastTheAgeCap() throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("prune"))
        // A fixed instant, not the wall clock: every date and the prune's `now` are exact, whatever the machine's load.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ages: [(String, TimeInterval)] = [("a", 3_000), ("b", 2_000), ("c", 1_000), ("stale", 40 * 24 * 3600)]
        for (key, age) in ages {
            store.write(Data(repeating: 1, count: 100), key: key)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)],
                                                  ofItemAtPath: store.fileURL(forKey: key).path)
        }
        store.prune(maxBytes: 200, maxAge: ArtworkDiskStore.maxAge, now: now)
        let exists = { (key: String) in FileManager.default.fileExists(atPath: store.fileURL(forKey: key).path) }
        XCTAssertFalse(exists("stale"))
        XCTAssertFalse(exists("a"), "oldest goes first")
        XCTAssertTrue(exists("b") && exists("c"))
    }

    func testReadingRefreshesRecencySoItSurvivesPruning() throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("lru"))
        let now = Date()
        for (key, age) in [("old", 3_000.0), ("new", 1_000.0)] {
            store.write(Data(repeating: 1, count: 100), key: key)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)],
                                                  ofItemAtPath: store.fileURL(forKey: key).path)
        }
        XCTAssertNotNil(store.read(key: "old", now: now))
        store.prune(maxBytes: 100, maxAge: ArtworkDiskStore.maxAge, now: now)
        XCTAssertNotNil(store.read(key: "old", now: now))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(forKey: "new").path))
    }

    // MARK: A5 (build 48): the cap holds during use, not only at launch

    private func folderBytes(_ store: ArtworkDiskStore) -> Int {
        let urls = (try? FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    /// #221: whether 40 quick writes coalesced depended on the runner's speed (CI's slow runner listed the folder 27
    /// times). The first prune pass is now held until every write has been made, so the test proves the coalescing
    /// itself: the writes made during a pass are taken by that prune's next pass, never by a prune each.
    func testWritesPastTheCapArePrunedWithoutANewStoreAndPrunesAreCoalesced() async throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("budget"), limit: 10_000)
        let release = DispatchSemaphore(value: 0)
        // Held at the first file it removes. The hook is global, and the app's own store prunes in the background whenever the
        // system gets to it: only a removal in this test's folder is held (#444).
        let mine = temp.lastPathComponent, gaveUp = Locked(false)
        ArtworkDiskStore.beforeRemoving = { url in
            guard url.pathComponents.contains(mine) else { return }
            if release.wait(timeout: .now() + 60) == .timedOut { gaveUp.value = true }
            release.signal()
        }
        defer { ArtworkDiskStore.beforeRemoving = nil; release.signal() }
        for i in 0..<40 { store.write(Data(repeating: UInt8(i), count: 1_000), key: "logo\(i)") }
        release.signal()
        await store.budget.idle()
        XCTAssertFalse(gaveUp.value, "the first pass was held until every write was in")
        XCTAssertLessThanOrEqual(folderBytes(store), 10_000, "the cap holds while the app runs")
        XCTAssertNotNil(store.read(key: "logo39"), "the newest is kept")
        XCTAssertLessThanOrEqual(store.budget.prunes, 3, "the folder is listed per prune, not per image (\(store.budget.prunes))")
        XCTAssertEqual(store.budget.counted, folderBytes(store), "the running count matches the disk")
    }

    func testConcurrentWritesStayBoundedAndARecentlyReadLogoSurvives() async throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("budget-concurrent"), limit: 20_000)
        store.write(Data(repeating: 7, count: 1_000), key: "favourite")
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<60 {
                group.addTask {
                    store.write(Data(repeating: UInt8(i % 250), count: 1_000), key: "logo\(i)")
                    if i % 10 == 0 { _ = store.read(key: "favourite", now: Date().addingTimeInterval(3600)) } // kept in use
                }
            }
        }
        await store.budget.idle()
        XCTAssertLessThanOrEqual(folderBytes(store), 20_000)
        XCTAssertNotNil(store.read(key: "favourite"), "least recently used goes first: the one in use stays")
    }

    // MARK: A5-R (build 53): replacement, removal and the count are one change at a time

    /// Pauses a write of `key` between reading the old size and replacing the file (once), and
    /// reports when another change has to wait for it. Scheduling barriers: no timers.
    private final class ReplaceBarrier: @unchecked Sendable {
        let arrived = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let progress = DispatchSemaphore(value: 0)   // another change waited, or finished
        private let lock = NSLock()
        private var armed = true

        init(key: String) {
            ArtworkDiskStore.beforeReplacing = { [self] written in
                guard written == key, self.lock.withLock({ () -> Bool in defer { self.armed = false }; return self.armed }) else { return }
                self.arrived.signal()
                self.resume.wait()
            }
            ArtworkBudget.waitingForFiles = { [self] in self.progress.signal() }
        }

        func remove() {
            ArtworkDiskStore.beforeReplacing = nil
            ArtworkBudget.waitingForFiles = nil
        }
    }

    private nonisolated static func block(_ semaphore: DispatchSemaphore) { semaphore.wait() }
    private nonisolated static func block(_ semaphore: DispatchSemaphore, atMost seconds: TimeInterval) -> Bool {
        semaphore.wait(timeout: .now() + seconds) == .success
    }

    private func wait(_ semaphore: DispatchSemaphore) async {
        await Task.detached { Self.block(semaphore) }.value
    }

    func testAPruneBetweenAReplacementsSizeReadAndItsWriteLeavesTheCountEqualToTheDisk() async throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("budget-replace"), limit: 1_500)
        store.write(Data(repeating: 1, count: 1_000), key: "old")
        await store.budget.idle()
        XCTAssertEqual(store.budget.counted, 1_000)
        _ = store.read(key: "old", now: Date().addingTimeInterval(-60)) // the least recently used
        let barrier = ReplaceBarrier(key: "old")
        defer { barrier.remove() }

        let replacing = Task.detached { store.write(Data(repeating: 2, count: 1_000), key: "old") }
        await wait(barrier.arrived) // the old size is read; the replacement has not been written
        let other = Task.detached {
            store.write(Data(repeating: 3, count: 1_000), key: "new") // crosses the cap: a prune
            barrier.progress.signal()
        }
        await wait(barrier.progress) // it waited for the replacement, or it ran (and started its prune)
        await store.budget.idle()    // a prune it started has removed what it could
        barrier.resume.signal()
        await replacing.value
        await other.value
        await store.budget.idle()

        XCTAssertEqual(store.budget.counted, folderBytes(store), "the count is what is on disk")
        XCTAssertLessThanOrEqual(folderBytes(store), store.limit, "and the cap holds once no prune runs")
    }

    func testTwoWritersOfTheSameKeyAreCountedOnce() async throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("budget-same-key"), limit: 100_000)
        store.write(Data(repeating: 9, count: 500), key: "seed")
        await store.budget.idle() // counted from here on
        let barrier = ReplaceBarrier(key: "same")
        defer { barrier.remove() }

        let first = Task.detached { store.write(Data(repeating: 1, count: 1_000), key: "same") }
        await wait(barrier.arrived) // it read "no file yet"
        let second = Task.detached {
            store.write(Data(repeating: 2, count: 1_000), key: "same")
            barrier.progress.signal()
        }
        await wait(barrier.progress)
        barrier.resume.signal()
        await first.value
        await second.value
        await store.budget.idle()

        XCTAssertEqual(folderBytes(store), 1_500)
        XCTAssertEqual(store.budget.counted, 1_500, "one file of 1000 bytes, counted once")
    }

    func testAfterManyConcurrentWritersAndPrunesTheCountIsTheDiskAndUnderTheCap() async throws {
        let store = ArtworkDiskStore(directory: temp.appendingPathComponent("budget-eventual"), limit: 8_000)
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<80 {
                group.addTask { store.write(Data(repeating: UInt8(i % 250), count: 700 + (i % 5) * 100), key: "logo\(i % 25)") }
                if i % 20 == 0 { group.addTask { _ = store.prune(maxBytes: 8_000) } }
            }
        }
        await store.budget.idle()
        XCTAssertEqual(store.budget.counted, folderBytes(store), "the count is what is on disk")
        XCTAssertLessThanOrEqual(folderBytes(store), 8_000)
    }

    // MARK: A5-R2 (build 54): a write during a pass that removed nothing still gets a pass

    func testAWriteThatCrossesTheCapWhileAnEmptyPassEndsIsStillPruned() async throws {
        let directory = temp.appendingPathComponent("budget-pass-end")
        let store = ArtworkDiskStore(directory: directory, limit: 1_500)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 1_000).write(to: store.fileURL(forKey: "first")) // left by the previous launch
        let arrived = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0), gaveUp = Locked(false)
        // The hook is global, and the app's own store prunes in the background whenever the system gets to it: only the
        // prune this test starts is held (#444).
        ArtworkBudget.afterPass = {
            guard PruneUnderTest.running else { return }
            arrived.signal()
            if resume.wait(timeout: .now() + 60) == .timedOut { gaveUp.value = true }
            resume.signal()
        }
        defer { ArtworkBudget.afterPass = nil; resume.signal() }

        XCTAssertTrue(store.budget.begin()) // the launch prune, as `shared` starts it
        let pruning = Task.detached { PruneUnderTest.$running.withValue(true) { store.pruneLoop() } }
        let held = await Task.detached { Self.block(arrived, atMost: 60) }.value
        XCTAssertTrue(held, "its pass listed 1000 bytes and removed nothing; not yet finished")
        store.write(Data(repeating: 2, count: 1_000), key: "second") // crosses the cap; its own claim is refused
        XCTAssertEqual(store.budget.counted, 2_000)
        resume.signal()
        await pruning.value
        XCTAssertFalse(gaveUp.value, "the pass was held until the write was in")
        await store.budget.idle()

        XCTAssertLessThanOrEqual(folderBytes(store), store.limit, "the cap holds on disk")
        XCTAssertEqual(store.budget.counted, folderBytes(store))
    }

    // MARK: R5-A1 (build 55): a removal counts the file it removes, read then, not the size it was listed with

    /// Pauses a prune once between listing a file and removing it, while a write replaces that file.
    /// The listing's URL carries the size it was listed with (prefetched resource values).
    private func replaceDuringRemoval(listed: Int, replacement: Int, limit: Int, name: String) async throws -> ArtworkDiskStore {
        let directory = temp.appendingPathComponent(name)
        let store = ArtworkDiskStore(directory: directory, limit: limit)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(repeating: 1, count: listed).write(to: store.fileURL(forKey: "a"), options: .atomic) // left by the previous launch
        let arrived = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let once = OnceFlag()
        let mine = temp.lastPathComponent // not a removal by the app's own store (#444)
        ArtworkDiskStore.beforeRemoving = { url in if url.pathComponents.contains(mine), once.take() { arrived.signal(); resume.wait() } }
        defer { ArtworkDiskStore.beforeRemoving = nil }

        XCTAssertTrue(store.budget.begin()) // the launch prune: counts the folder, lists "a", decides to remove it
        let pruning = Task.detached { store.pruneLoop() }
        await wait(arrived)
        store.write(Data(repeating: 2, count: replacement), key: "a") // replaced after the listing
        XCTAssertEqual(store.budget.counted, replacement)
        resume.signal()
        await pruning.value
        await store.budget.idle()
        XCTAssertEqual(store.budget.counted, folderBytes(store), "the removal counted the file it removed")
        return store
    }

    func testAFileThatShrankAfterItWasListedIsCountedAtItsSizeWhenRemoved() async throws {
        let store = try await replaceDuringRemoval(listed: 2_000, replacement: 500, limit: 1_500, name: "budget-shrank")
        store.write(Data(repeating: 3, count: 2_000), key: "b") // crosses the cap: it must be seen to
        await store.budget.idle()
        XCTAssertEqual(store.budget.counted, folderBytes(store))
        XCTAssertLessThanOrEqual(folderBytes(store), store.limit, "the cap holds on disk")
    }

    func testAFileThatGrewAfterItWasListedIsCountedAtItsSizeWhenRemoved() async throws {
        let store = try await replaceDuringRemoval(listed: 600, replacement: 2_000, limit: 500, name: "budget-grew")
        store.write(Data(repeating: 3, count: 400), key: "b") // under the cap: no prune needed
        await store.budget.idle()
        XCTAssertEqual(store.budget.counted, 400)
        XCTAssertEqual(folderBytes(store), 400)
    }

    func testFilesThatCannotBeDeletedEndThePruneInsteadOfLooping() async throws {
        let directory = temp.appendingPathComponent("budget-locked")
        let roomy = ArtworkDiskStore(directory: directory, limit: 100_000)
        for key in ["a", "b", "c"] { roomy.write(Data(repeating: 1, count: 1_000), key: key) }
        await roomy.budget.idle()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path) // removals fail
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }

        let store = ArtworkDiskStore(directory: directory, limit: 1_500) // over its cap, nothing deletable
        XCTAssertTrue(store.budget.begin())
        let ended = expectation(description: "the prune ends")
        Task.detached { store.pruneLoop(); ended.fulfill() }
        await fulfillment(of: [ended], timeout: 20) // a guard against a hang, not the proof: one pass, then it stops
        await store.budget.idle()
        XCTAssertEqual(store.budget.prunes, 1, "no pass after one that removed nothing with nothing written")
        XCTAssertEqual(store.budget.counted, 3_000)
    }

    // MARK: Home

    func testARecordingWhoseStatusChangesWithTheSameIDIsNotEqualAndChangesHomesRows() throws {
        func recording(_ status: String, native: String?) throws -> Recording {
            let nativeJSON = native.map { "\"\($0)\"" } ?? "null"
            return try JSONDecoder().decode(Recording.self, from: Data(
                #"{"id":9,"title":"Show","status":"\#(status)","native_status":\#(nativeJSON)}"#.utf8))
        }
        let preparing = try recording("completed", native: "preparing"), ready = try recording("completed", native: "ready")
        XCTAssertEqual(preparing.id, ready.id)
        XCTAssertNotEqual([preparing], [ready], "a view's onChange(of: recordings) fires")
        XCTAssertEqual([preparing], [try recording("completed", native: "preparing")], "and not for an identical publish")
        XCTAssertTrue(preparing.isPreparingForPlayback)
        XCTAssertFalse(ready.isPreparingForPlayback)
    }
}

/// Tests: true inside the prune a test started itself, whatever other store prunes meanwhile.
private enum PruneUnderTest {
    @TaskLocal static var running = false
}

/// Tests: true the first time only.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false
    func take() -> Bool { lock.withLock { defer { taken = true }; return !taken } }
}

