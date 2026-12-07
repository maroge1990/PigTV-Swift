import XCTest
@testable import PigTV

/// iPad offline downloads: the rules, the manifest on disk, and what the downloads model reads back (no network: the
/// background session is never made here).
@MainActor
final class RecordingDownloadsTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        try await super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("downloads-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func recording(_ id: Int, status: String = "completed", size: Double? = 2_000_000_000) throws -> Recording {
        let size = size.map { ",\"file_size_bytes\":\($0)" } ?? ""
        return try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(id),"title":"Game \#(id)","channel_name":"Fox","started_at":1765000000000,"status":"\#(status)"\#(size)}"#.utf8))
    }

    private let address = try! ServerAddress("http://PigTV.local:3000")

    func testScopeIsTheServerAndAccountAndNamesItsAccount() throws {
        let scope = RecordingDownloadRules.scope(address: address, accountID: 7)
        XCTAssertEqual(scope, RecordingDownloadRules.scope(address: try ServerAddress("http://pigtv.local:3000/"), accountID: 7),
                       "one server however its address was typed")
        XCTAssertNotEqual(scope, RecordingDownloadRules.scope(address: address, accountID: 8))
        XCTAssertEqual(RecordingDownloadRules.accountID(scope: scope), 7)
        XCTAssertTrue(RecordingDownloadRules.scope(scope, isOn: address))
        XCTAssertFalse(RecordingDownloadRules.scope(scope, isOn: try ServerAddress("http://pigtv.local:3001")))
    }

    func testTheFileNameCarriesNothingOfTheServerOrAccount() {
        let key = RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 7), id: 42)
        let name = RecordingDownloadRules.fileName(key: key)
        XCTAssertTrue(name.hasSuffix(".mp4"))
        XCTAssertFalse(name.contains("pigtv"))
        XCTAssertFalse(name.contains("42"))
        XCTAssertEqual(name, RecordingDownloadRules.fileName(key: key), "stable")
        XCTAssertNotEqual(name, RecordingDownloadRules.fileName(key: key + "1"))
    }

    func testOnlyAFinishedRecordingCanBeDownloaded() throws {
        XCTAssertTrue(RecordingDownloadRules.canDownload(try recording(1)))
        XCTAssertFalse(RecordingDownloadRules.canDownload(try recording(1, status: "recording")))
        XCTAssertFalse(RecordingDownloadRules.canDownload(try recording(1, status: "failed")))
    }

    func testADownloadNeedsItsSizeAndTheReserveFree() {
        let gb: Int64 = 1_000_000_000
        XCTAssertTrue(RecordingDownloadRules.hasRoom(expected: 4 * gb, available: 5 * gb))
        XCTAssertFalse(RecordingDownloadRules.hasRoom(expected: 4 * gb, available: 5 * gb - 1))
        XCTAssertTrue(RecordingDownloadRules.hasRoom(expected: 0, available: 2 * gb), "an unknown size needs the reserve only")
        XCTAssertFalse(RecordingDownloadRules.hasRoom(expected: 0, available: gb / 2))
        XCTAssertTrue(RecordingDownloadRules.hasRoom(expected: 4 * gb, available: nil), "unknown free space does not block")
    }

    func testOnlyAWholeFileOrItsRestIsKept() {
        XCTAssertTrue(RecordingDownloadRules.accepts(status: 200))
        XCTAssertTrue(RecordingDownloadRules.accepts(status: 206))
        for status in [0, 204, 304, 401, 404, 409, 416, 500, 503] {
            XCTAssertFalse(RecordingDownloadRules.accepts(status: status), "\(status)")
        }
        XCTAssertTrue(RecordingDownloadRules.problem(status: 401).contains("Sign in"))
        XCTAssertTrue(RecordingDownloadRules.problem(status: 404).contains("no longer"))
    }

    func testOnlyValidAdBreaksAreKeptInOrder() throws {
        let markers = try JSONDecoder().decode([CommercialBreak].self, from: Data(#"""
        [{"id":3,"startMs":90000,"endMs":120000,"type":"ad"},{"id":1,"startMs":10000,"endMs":20000,"type":"ad"},
         {"id":2,"startMs":30000,"endMs":25000,"type":"ad"},{"id":4,"startMs":40000,"endMs":50000,"type":"intro"}]
        """#.utf8))
        XCTAssertEqual(RecordingDownloadRules.adBreaks(markers).map(\.id), [1, 3])
    }

    func testStatusWords() throws {
        var item = RecordingDownload(recording: try recording(1), scope: "s", state: .downloading, received: 500_000_000, expected: 2_000_000_000)
        XCTAssertTrue(RecordingDownloadRules.status(item).hasPrefix("Downloading 25%"))
        item.state = .preparing
        XCTAssertEqual(RecordingDownloadRules.status(item), "Preparing on the server…")
        item.state = .failed
        item.problem = "No Wi-Fi"
        XCTAssertEqual(RecordingDownloadRules.status(item), "No Wi-Fi")
        item.state = .done
        XCTAssertTrue(RecordingDownloadRules.status(item).hasPrefix("Downloaded"))
    }

    func testInProgressFirstThenNewestFinished() throws {
        let now = Date()
        var old = RecordingDownload(recording: try recording(1), scope: "s", state: .done)
        old.finished = now.addingTimeInterval(-3600)
        var new = RecordingDownload(recording: try recording(2), scope: "s", state: .done)
        new.finished = now
        let running = RecordingDownload(recording: try recording(3), scope: "s", state: .downloading, added: now.addingTimeInterval(-7200))
        XCTAssertEqual(RecordingDownloadRules.ordered([old, running, new]).map(\.recording.id), [3, 2, 1])
    }

    /// After a relaunch, a download with no system task stopped: resumable when its data was kept, else to try again. A
    /// preparation in flight is lost. Finished and failed ones are left as they were.
    func testRelaunchReconcilesWhatTheSystemNoLongerRuns() throws {
        let base = RecordingDownload(recording: try recording(1), scope: "s", state: .downloading)
        XCTAssertEqual(RecordingDownloadRules.reconciled(base, hasTask: true, hasResumeData: false), base)
        let paused = RecordingDownloadRules.reconciled(base, hasTask: false, hasResumeData: true)
        XCTAssertEqual(paused.state, .failed)
        XCTAssertTrue(paused.resumable)
        let lost = RecordingDownloadRules.reconciled(base, hasTask: false, hasResumeData: false)
        XCTAssertEqual(lost.state, .failed)
        XCTAssertFalse(lost.resumable)
        var preparing = base
        preparing.state = .preparing
        XCTAssertEqual(RecordingDownloadRules.reconciled(preparing, hasTask: false, hasResumeData: false).state, .failed)
        var done = base
        done.state = .done
        XCTAssertEqual(RecordingDownloadRules.reconciled(done, hasTask: false, hasResumeData: false), done)
    }

    // MARK: On disk

    func testTheManifestKeepsEverythingTheOfflinePlayerNeeds() throws {
        let store = RecordingDownloadStore(folder: folder)
        let markers = try JSONDecoder().decode([CommercialBreak].self, from: Data(#"[{"id":1,"startMs":10000,"endMs":20000,"type":"ad"}]"#.utf8))
        var item = RecordingDownload(recording: try recording(5), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .done, received: 1234, expected: 1234, markers: markers)
        item.fileName = "x.mp4"
        item.finished = Date(timeIntervalSince1970: 1_765_000_000)
        store.save([item])
        let loaded = store.load()
        XCTAssertEqual(loaded, [item])
        XCTAssertEqual(loaded.first?.recording.title, "Game 5")
        XCTAssertEqual(loaded.first?.recording.channel_name, "Fox")
        XCTAssertEqual(loaded.first?.markers.first?.endMs, 20000)
        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true, "downloads never go into iCloud backups")
    }

    func testAdoptMovesTheFileIntoPlaceAndRemoveDeletesIt() throws {
        let store = RecordingDownloadStore(folder: folder)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 7, count: 4096).write(to: source)
        let key = RecordingDownloadRules.key(scope: "s|1", id: 9)
        let (name, size) = try store.adopt(source, key: key)
        XCTAssertEqual(size, 4096)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))
        store.saveResumeData(Data([1, 2, 3]), key: key)
        XCTAssertEqual(store.resumeData(key: key), Data([1, 2, 3]))

        var item = RecordingDownload(recording: try recording(9), scope: "s|1", state: .done)
        item.fileName = name
        store.remove(item)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(name).path))
        XCTAssertNil(store.resumeData(key: key))
    }

    /// The model reads the manifest at start, lists one account's downloads (or a server's, offline), plays only a file
    /// that is still there, and Remove deletes the entry and the file.
    func testTheModelListsPlaysAndRemoves() throws {
        let store = RecordingDownloadStore(folder: folder)
        let mine = RecordingDownloadRules.scope(address: address, accountID: 1)
        let other = RecordingDownloadRules.scope(address: try ServerAddress("http://elsewhere:3000"), accountID: 1)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 1, count: 10).write(to: source)
        var kept = RecordingDownload(recording: try recording(1), scope: mine, state: .done)
        kept.fileName = try store.adopt(source, key: kept.id).name
        var gone = RecordingDownload(recording: try recording(2), scope: mine, state: .done)
        gone.fileName = "missing.mp4"
        let elsewhere = RecordingDownload(recording: try recording(3), scope: other, state: .failed)
        store.save([kept, gone, elsewhere])

        let model = RecordingDownloads(store: store)
        XCTAssertEqual(Set(model.list(scope: mine).map(\.recording.id)), [1, 2])
        XCTAssertEqual(Set(model.list(server: address).map(\.recording.id)), [1, 2])
        XCTAssertEqual(model.list(scope: other).map(\.recording.id), [3])

        let client = APIClient(address: address, token: "t", accountID: 1)
        XCTAssertEqual(model.item(try recording(1), client: client)?.state, .done)
        XCTAssertNil(model.item(try recording(1), client: APIClient(address: address, token: "t", accountID: 2)), "another account's")
        let media = try XCTUnwrap(model.media(kept, offline: true))
        XCTAssertEqual(media.file, store.file(kept.fileName!))
        XCTAssertTrue(media.offline)
        XCTAssertNil(model.media(gone), "a file that has gone plays from the server instead")
        XCTAssertNil(model.media(elsewhere), "only a finished download plays")

        model.remove(kept)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(kept.fileName!).path))
        XCTAssertEqual(Set(RecordingDownloads(store: store).list(scope: mine).map(\.recording.id)), [2], "saved")
        model.removeAll()
        XCTAssertTrue(RecordingDownloads(store: store).items.isEmpty)
    }

    /// The download request stays on the server, under its recordings, with the token as a header and never in the URL.
    func testTheDownloadRequestCarriesTheTokenAsAHeaderOnly() throws {
        let client = APIClient(address: address, token: "secret", accountID: 1)
        let request = try client.recordingDownloadRequest("/api/recordings/5/media.mp4")
        XCTAssertEqual(request.url?.absoluteString, "http://pigtv.local:3000/api/recordings/5/media.mp4")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        for refused in ["http://evil.example/api/recordings/5/media.mp4", "/api/proxy/stream", "/api/recordings/5/media.mp4?token=x",
                        "/api/recordings/../auth/me"] {
            XCTAssertThrowsError(try client.recordingDownloadRequest(refused), refused)
        }
    }

    #if os(iOS)
    func testTheButtonAndFooterWords() throws {
        var item = RecordingDownload(recording: try recording(1), scope: "s", state: .preparing)
        XCTAssertEqual(RecordingDownloadsText.progress(item), "Preparing…")
        item.state = .downloading
        item.expected = 1000
        item.received = 999
        XCTAssertEqual(RecordingDownloadsText.progress(item), "Downloading 99%")
        item.state = .done
        item.received = 1_500_000_000
        XCTAssertTrue(RecordingDownloadsText.footer([item]).contains("Wi-Fi"))
    }
    #endif
}
