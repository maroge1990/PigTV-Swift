import XCTest
@testable import GuideUI
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SettingsUI
@testable import SportCore
@testable import SportUI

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

    /// The defaults of a device where account 1 signed in last, at `address` unless told where.
    private func signedInDefaults(_ there: String? = nil) throws -> UserDefaults {
        let address = try there.map { try ServerAddress($0) } ?? address
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 1), forKey: RecordingDownloads.ownerKey)
        return defaults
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

    func testTheFileNameCarriesNothingOfTheServerOrAccountAndIsOnePerAttempt() {
        let key = RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 7), id: 42)
        let name = RecordingDownloadRules.fileName(key: key, attempt: "a")
        XCTAssertTrue(name.hasSuffix(".mp4"))
        XCTAssertFalse(name.contains("pigtv"))
        XCTAssertFalse(name.contains("42"))
        XCTAssertEqual(name, RecordingDownloadRules.fileName(key: key, attempt: "a"), "stable")
        XCTAssertNotEqual(name, RecordingDownloadRules.fileName(key: key, attempt: "b"), "another attempt never shares it")
        XCTAssertNotEqual(name, RecordingDownloadRules.fileName(key: key + "1", attempt: "a"))
    }

    func testATaskSaysWhichDownloadAndAttemptItIs() {
        let key = RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 7), id: 42)
        let description = RecordingDownloadRules.taskDescription(key: key, attempt: "A1")
        let parsed = RecordingDownloadRules.parse(taskDescription: description)
        XCTAssertEqual(parsed?.key, key)
        XCTAssertEqual(parsed?.attempt, "A1")
        XCTAssertNil(RecordingDownloadRules.parse(taskDescription: key), "an older task's description (no attempt)")
        XCTAssertNil(RecordingDownloadRules.parse(taskDescription: nil))
    }

    /// Codex review of 412 (M5): only the recording asked for is kept, never a proxy's page after a redirect.
    func testOnlyTheRecordingAskedForIsKept() throws {
        let asked = URL(string: "http://pigtv.local:3000/api/recordings/5/media.mp4")
        let mp4 = Data([0, 0, 0, 0x20]) + Data("ftypisom".utf8)
        XCTAssertTrue(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "video/mp4", answered: asked, requested: asked, header: mp4))
        XCTAssertTrue(RecordingDownloadRules.acceptsAnswer(status: 206, mimeType: nil, answered: asked, requested: asked, header: mp4))
        let html = Data("<!doctype html>".utf8)
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "text/html", answered: asked, requested: asked, header: html))
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "video/mp4", answered: asked, requested: asked, header: html),
                       "an MP4 by its first box, not only its type")
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "text/html", answered: asked, requested: asked, header: mp4))
        let login = URL(string: "http://pigtv.local:3000/login")
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "video/mp4", answered: login, requested: asked, header: mp4))
        let elsewhere = URL(string: "http://proxy.example/api/recordings/5/media.mp4")
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "video/mp4", answered: elsewhere, requested: asked, header: mp4))
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 302, mimeType: "video/mp4", answered: asked, requested: asked, header: mp4))
        // Codex final check of 419 (M5): the same path with a query is another file (background sessions follow redirects
        // without asking the delegate).
        let variant = URL(string: "http://pigtv.local:3000/api/recordings/5/media.mp4?file=other")
        XCTAssertFalse(RecordingDownloadRules.acceptsAnswer(status: 200, mimeType: "video/mp4", answered: variant, requested: asked, header: mp4))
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
        item.problem = nil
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
        // Codex review of 412 (M3): the attempt's file was moved into place but the manifest not saved: it finished.
        let landed = RecordingDownloadRules.reconciled(base, hasTask: false, hasResumeData: false, fileSize: 4096)
        XCTAssertEqual(landed.state, .done)
        XCTAssertEqual(landed.fileName, RecordingDownloadRules.fileName(key: base.id, attempt: base.attempt))
        XCTAssertEqual(landed.received, 4096)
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
        var item = RecordingDownload(recording: try recording(9), scope: "s|1", state: .done)
        let name = RecordingDownloadRules.fileName(key: key, attempt: item.attempt)
        let size = try store.adopt(source, name: name)
        XCTAssertEqual(size, 4096)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))
        store.saveResumeData(Data([1, 2, 3]), key: key)
        XCTAssertEqual(store.resumeData(key: key), Data([1, 2, 3]))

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
        let keptName = RecordingDownloadRules.fileName(key: kept.id, attempt: kept.attempt)
        _ = try store.adopt(source, name: keptName)
        kept.fileName = keptName
        var gone = RecordingDownload(recording: try recording(2), scope: mine, state: .done)
        gone.fileName = "missing.mp4"
        let elsewhere = RecordingDownload(recording: try recording(3), scope: other, state: .failed)
        store.save([kept, gone, elsewhere])

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(mine, forKey: RecordingDownloads.ownerKey)
        defaults.set(APIClient.fingerprint(token: "t"), forKey: RecordingDownloads.ownerCredentialKey)
        let model = RecordingDownloads(store: store, defaults: defaults)
        XCTAssertEqual(Set(model.list(scope: mine).map(\.recording.id)), [1, 2])
        XCTAssertEqual(Set(model.list(server: address, credential: APIClient.fingerprint(token: "t")).map(\.recording.id)), [1, 2], "the owner's, offline")
        XCTAssertTrue(model.list(server: address, credential: APIClient.fingerprint(token: "other")).isEmpty,
                      "another saved sign-in (Codex sign-off of 412, H2: replaced before the owner was)")
        XCTAssertTrue(model.list(server: address, credential: nil).isEmpty, "no saved sign-in")
        // #645: one from an address whose server is not known yet stays, and is not shown to this account.
        XCTAssertEqual(model.items.count, 3)
        XCTAssertNil(model.item(try recording(3), client: APIClient(address: address, token: "t", accountID: 1)))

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
        XCTAssertEqual(Set(RecordingDownloads(store: store, defaults: defaults).list(scope: mine).map(\.recording.id)), [2], "saved")
    }

    /// Codex review of 412 (H2): the Offline screen shows only the account signed in last; a different account signing in
    /// on the same server never sees the other's downloads, which stay (Mark, 25 Dec 2026).
    func testOnlyTheSignedInAccountsDownloadsAreShown() throws {
        let store = RecordingDownloadStore(folder: folder)
        let first = RecordingDownloadRules.scope(address: address, accountID: 1)
        let second = RecordingDownloadRules.scope(address: address, accountID: 2)
        store.save([RecordingDownload(recording: try recording(1), scope: first, state: .failed),
                    RecordingDownload(recording: try recording(2), scope: second, state: .failed)])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: store, defaults: defaults)
        XCTAssertTrue(model.list(server: address, credential: APIClient.fingerprint(token: "t")).isEmpty, "no owner known: nothing offline")
        model.signedIn(APIClient(address: address, token: "t", accountID: 1))
        XCTAssertEqual(model.list(server: address, credential: APIClient.fingerprint(token: "t")).map(\.recording.id), [1])
        XCTAssertTrue(model.list(server: try ServerAddress("http://elsewhere:3000"), credential: APIClient.fingerprint(token: "t")).isEmpty)
        model.signedIn(APIClient(address: address, token: "t", accountID: 2))
        XCTAssertEqual(model.list(server: address, credential: APIClient.fingerprint(token: "t")).map(\.recording.id), [2])
        XCTAssertEqual(model.items.count, 2)
        XCTAssertEqual(defaults.string(forKey: RecordingDownloads.ownerKey), second)
    }

    // MARK: The same server at another address (#645)

    private func info(_ id: String?) throws -> ServerInfo {
        let id = id.map { ",\"serverId\":\"\($0)\"" } ?? ""
        return try JSONDecoder().decode(ServerInfo.self, from: Data(#"{"name":"PigTV","apiVersion":1,"features":{}\#(id)}"#.utf8))
    }

    private func client(_ address: String, account: Int = 1, server: String?, token: String = "t") throws -> APIClient {
        APIClient(address: try ServerAddress(address), token: token, info: try info(server), accountID: account)
    }

    private let atHome = "http://PigTV.local:3000"
    private let away = "http://100.64.0.9:3000"

    /// A finished download, its file on disk, made by the account signed in at `atHome`.
    private func finished(_ id: Int, account: Int = 1, at there: String? = nil, in store: RecordingDownloadStore) throws -> RecordingDownload {
        let scope = RecordingDownloadRules.scope(address: try ServerAddress(there ?? atHome), accountID: account)
        var item = RecordingDownload(recording: try recording(id), scope: scope, state: .done)
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 1, count: 10).write(to: source)
        _ = try store.adopt(source, name: name)
        item.fileName = name
        return item
    }

    private func onDisk(_ item: RecordingDownload, in store: RecordingDownloadStore) -> Bool {
        FileManager.default.fileExists(atPath: store.file(item.fileName ?? "none").path)
    }

    func testSigningInAtAnotherAddressOfTheSameServerKeepsAndShowsTheDownloads() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: store, defaults: defaults)
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        let tailnet = try client(away, server: "one", token: "new")
        model.signedIn(tailnet, username: "viewer")

        XCTAssertTrue(onDisk(film, in: store))
        XCTAssertEqual(model.list(scope: try XCTUnwrap(RecordingDownloads.scope(tailnet))).map(\.recording.id), [1])
        XCTAssertEqual(model.item(try recording(1), client: tailnet)?.state, .done)
        XCTAssertFalse(model.mayStart(try recording(1), client: tailnet), "it is here already")

        // Offline after a relaunch, by the new sign-in at the new address only.
        let again = RecordingDownloads(store: store, defaults: defaults)
        again.reattach([])
        let there = try ServerAddress(away)
        XCTAssertEqual(again.list(server: there, credential: APIClient.fingerprint(token: "new")).map(\.recording.id), [1])
        XCTAssertTrue(again.list(server: there, credential: APIClient.fingerprint(token: "t")).isEmpty)
        XCTAssertTrue(onDisk(film, in: store))
        // A copy of the server has its id but numbers its own recordings: the same number is not the same recording.
        let other = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":1,"title":"Another","started_at":1766000000000,"status":"completed","file_size_bytes":5}"#.utf8))
        XCTAssertNil(again.item(other, client: tailnet))
        XCTAssertFalse(again.matches(film, client: tailnet, recordings: [other]), "its position never goes to that one")
        XCTAssertTrue(again.matches(film, client: tailnet, recordings: [try recording(1)]))
        XCTAssertFalse(again.matches(film, client: tailnet, recordings: []), "not until this server has shown it has it")
        XCTAssertTrue(again.matches(film, client: try client(atHome, server: "one"), recordings: []), "its own address")
    }

    /// Until both addresses' servers have said who they are, nothing is deleted and nothing is shown.
    func testDownloadsAreKeptUnseenUntilTheServerIsKnown() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: store, defaults: defaults)
        model.signedIn(try client(atHome, server: nil), username: "viewer") // an older server
        let tailnet = try client(away, server: "one")
        model.signedIn(tailnet, username: "viewer")
        let shown = { model.list(scope: RecordingDownloads.scope(tailnet)!).map(\.recording.id) }
        XCTAssertTrue(onDisk(film, in: store))
        XCTAssertTrue(shown().isEmpty)
        XCTAssertNil(model.item(try recording(1), client: tailnet))
        XCTAssertTrue(model.setAsideOthers(), "nothing left to try again")

        let relaunched = RecordingDownloads(store: store, defaults: defaults)
        relaunched.reattach([])
        XCTAssertTrue(onDisk(film, in: store), "a relaunch keeps it too")

        // Back home, the server has its id now: known at both addresses from here on.
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        model.signedIn(try client(atHome, server: nil), username: "viewer") // one answer without it does not forget it
        model.signedIn(tailnet, username: "viewer")
        XCTAssertEqual(shown(), [1])
        XCTAssertTrue(onDisk(film, in: store))
    }

    /// Another account never sees them, whether or not the server gave its id; they are there when their account is back.
    func testAnotherAccountNeverSeesTheDownloadsAndTheyStay() throws {
        for server in ["one", "two", nil] {
            let store = RecordingDownloadStore(folder: folder.appendingPathComponent(server ?? "none", isDirectory: true))
            let film = try finished(1, in: store)
            store.save([film])
            let model = RecordingDownloads(store: store, defaults: try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)")))
            let mine = try client(atHome, server: "one")
            model.signedIn(mine, username: "viewer")
            let next = try client(away, account: 2, server: server)
            model.signedIn(next, username: "sam")
            XCTAssertTrue(model.list(scope: try XCTUnwrap(RecordingDownloads.scope(next))).isEmpty, "server \(server ?? "unknown")")
            XCTAssertNil(model.item(try recording(1), client: next))
            XCTAssertTrue(onDisk(film, in: store))
            model.signedIn(mine, username: "viewer")
            XCTAssertEqual(model.item(try recording(1), client: mine)?.state, .done)
        }
    }

    /// Two copies of a server have one id, and can give the same account number to different people.
    func testTheSameNumberWithAnotherUsernameIsNotTheSameAccount() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let model = RecordingDownloads(store: store, defaults: try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)")))
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        let copy = try client(away, server: "one")
        for name in ["sam", nil] {
            model.signedIn(copy, username: name)
            XCTAssertNil(model.item(try recording(1), client: copy), "never shown to someone else")
            XCTAssertTrue(model.list(scope: try XCTUnwrap(RecordingDownloads.scope(copy))).isEmpty)
            XCTAssertTrue(onDisk(film, in: store))
        }
    }

    /// A server that was given an older copy of its data makes a new id, and an account can be renamed: the saved sign-in it
    /// takes again is the same person's. With a new sign-in nobody can tell, so they are kept and not shown.
    func testTheSameSignInKeepsTheDownloadsWhateverTheServerCallsItselfOrTheAccount() throws {
        for (server, name) in [("two", "viewer"), ("one", "renamed")] {
            let store = RecordingDownloadStore(folder: folder.appendingPathComponent(server, isDirectory: true))
            let film = try finished(1, in: store)
            store.save([film])
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
            let model = RecordingDownloads(store: store, defaults: defaults)
            model.signedIn(try client(atHome, server: "one"), username: "viewer")
            let relaunched = RecordingDownloads(store: store, defaults: defaults)
            let now = try client(atHome, server: server)
            relaunched.signedIn(now, username: name)
            XCTAssertEqual(relaunched.item(try recording(1), client: now)?.state, .done)
            relaunched.signOut()
            let back = try client(away, server: server, token: "new")
            relaunched.signedIn(back, username: name)
            XCTAssertEqual(relaunched.item(try recording(1), client: back)?.state, .done, "known by its new name")
            let old = try client(atHome, server: "one", token: "newer")
            relaunched.signedIn(old, username: "viewer")
            XCTAssertNil(relaunched.item(try recording(1), client: old))
            XCTAssertTrue(onDisk(film, in: store))
        }
    }

    /// The list could not be read while someone else signed in at the same address, with the same number: once it reads,
    /// what is in it is still the first one's (Opus review), and nothing of their sign-in was left.
    func testAListThatReadsAgainIsStillItsOwners() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let mine = try client(atHome, server: "one")
        RecordingDownloads(store: store, defaults: defaults).signedIn(mine, username: "viewer")
        let manifest = folder.appendingPathComponent("manifest.json")
        let good = try Data(contentsOf: manifest)
        try Data("{not json".utf8).write(to: manifest)
        store.saveResumeData(Data([1]), key: film.id)
        let model = RecordingDownloads(store: store, defaults: defaults)
        let sam = try client(atHome, server: "two", token: "sam's")
        model.signedIn(sam, username: "sam")
        XCTAssertNil(store.resumeData(key: film.id))
        try good.write(to: manifest)
        model.retryManifest()
        XCTAssertNil(model.item(try recording(1), client: sam))
        model.signedIn(try client(atHome, server: "one", token: "new"), username: "viewer")
        XCTAssertEqual(model.item(try recording(1), client: mine)?.state, .done)
        XCTAssertTrue(onDisk(film, in: store))
    }

    /// A sign-in made while the list cannot be read is noted on it once it reads (second Opus review): downloads from before
    /// the names were kept never pass to whoever signs in after a Sign out.
    func testAListThatReadsAgainTakesTheNamesOfTheSignInMadeMeanwhile() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let manifest = folder.appendingPathComponent("manifest.json")
        let good = try Data(contentsOf: manifest)
        try Data("{not json".utf8).write(to: manifest)
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults(atHome))
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        try good.write(to: manifest)
        model.retryManifest()
        XCTAssertEqual(store.load().first?.username, "viewer", "saved")
        model.signOut()
        let sam = try client(atHome, server: "two", token: "sam's")
        model.signedIn(sam, username: "sam")
        XCTAssertNil(model.item(try recording(1), client: sam))
        XCTAssertTrue(onDisk(film, in: store))
    }

    /// The same sign-in is given another server id or username while the list cannot be read, or while nothing can be saved,
    /// and the app is started again: its downloads are still its own.
    func testANewNameThatCouldNotBeSavedKeepsTheDownloads() throws {
        for unreadable in [true, false] {
            let store = RecordingDownloadStore(folder: folder.appendingPathComponent("\(unreadable)", isDirectory: true))
            let film = try finished(1, in: store)
            store.save([film])
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
            RecordingDownloads(store: store, defaults: defaults).signedIn(try client(atHome, server: "one"), username: "viewer")
            let manifest = store.folder.appendingPathComponent("manifest.json")
            let good = try Data(contentsOf: manifest)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.folder.path) }
            if unreadable {
                try Data("{not json".utf8).write(to: manifest)
            } else {
                try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.folder.path)
                try Data([1]).write(to: store.outcomesFolder)
            }
            let renamed = try client(atHome, server: "two")
            do {
                let model = RecordingDownloads(store: store, defaults: defaults)
                model.signedIn(renamed, username: "renamed")
            } // and the app is killed
            if unreadable {
                try good.write(to: manifest)
            } else {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.folder.path)
                try FileManager.default.removeItem(at: store.outcomesFolder)
            }
            XCTAssertEqual(store.load().first?.username, "viewer", "nothing was saved")
            let relaunched = RecordingDownloads(store: store, defaults: defaults)
            XCTAssertEqual(relaunched.item(try recording(1), client: renamed)?.state, .done, "unreadable: \(unreadable)")
            XCTAssertEqual(store.load().first?.username, "renamed")
            XCTAssertNil(defaults.array(forKey: RecordingDownloads.formerNamesKey), "the old name is done with")
            XCTAssertTrue(onDisk(film, in: store))
        }
    }

    /// Download pressed for a recording whose key another person's finished film has: that film stays theirs, on disk and in
    /// the saved list, and the new download is this account's.
    func testADownloadNeverReplacesAnotherPersonsFilm() async throws {
        let store = RecordingDownloadStore(folder: folder)
        let there = "http://pigtv.invalid:3000" // asked for real, and never there
        let film = try finished(1, at: there, in: store)
        store.save([film])
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults(there))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        model.testSession = session
        model.signedIn(try client(there, server: "one"), username: "viewer")
        model.signOut()
        let nowhere = try client(there, server: "two", token: "sam's")
        model.signedIn(nowhere, username: "sam")
        model.download(try recording(1), client: nowhere)
        XCTAssertEqual(model.items[film.id]?.username, "sam")
        XCTAssertTrue(onDisk(film, in: store))
        XCTAssertEqual(store.load().first { $0.username == "viewer" }?.fileName, film.fileName)
        XCTAssertEqual(model.unseen, .others(count: 1, bytes: film.received))
        // Removed while the manifest missed the move: it is told by its attempt, so the film does not come back without its file.
        let missed = RecordingDownloadStore(folder: folder.appendingPathComponent("missed", isDirectory: true))
        var old = film
        old.attempt = "once"
        missed.save([old])
        XCTAssertTrue(missed.saveRemoval(key: "a moved key", attempt: "once"))
        XCTAssertTrue(RecordingDownloads(store: missed, defaults: try signedInDefaults(there)).items.isEmpty)
    }

    /// The app was killed as it signed out: the next launch finishes it.
    func testALaunchAfterAHalfDoneSignOutLeavesNoToken() throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent("manifest.json"))
        store.saveResumeData(Data([1]), key: "any")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(true, forKey: RecordingDownloads.signedOutKey)
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 1), forKey: RecordingDownloads.ownerKey) // not yet removed
        let model = RecordingDownloads(store: store, defaults: defaults)
        XCTAssertNil(store.resumeData(key: "any"))
        XCTAssertNil(model.owner)
        let running = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/a.mp4")))
        model.reattach([(RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 1), id: 1), "a", running)])
        XCTAssertNotEqual(running.state, .suspended, "it ran on the sign-in that has ended")
    }

    /// Finished at one address, stopped at the other: the list has the finished one only, and nothing starts again.
    func testAFinishedDownloadStandsForAStoppedOneOfTheOtherAddress() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        let tailnet = try client(away, server: "one")
        let scope = try XCTUnwrap(RecordingDownloads.scope(tailnet))
        store.save([film, RecordingDownload(recording: try recording(1), scope: scope, state: .failed)])
        let model = RecordingDownloads(store: store, defaults: try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)")))
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        model.signedIn(tailnet, username: "viewer")
        XCTAssertEqual(model.list(scope: scope).map(\.id), [film.id])
        XCTAssertFalse(model.mayStart(try recording(1), client: tailnet))
    }

    // MARK: Sign out keeps them (Mark, 25 Dec 2026)

    /// Before: Sign out deleted every download. They stay, seen by nobody, and the same person has them back at this
    /// address, and at another of the same server.
    func testSignOutKeepsTheDownloadsForTheSamePerson() throws {
        for back in [atHome, away] {
            let store = RecordingDownloadStore(folder: folder.appendingPathComponent(UUID().uuidString, isDirectory: true))
            let film = try finished(1, in: store)
            store.save([film])
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
            let model = RecordingDownloads(store: store, defaults: defaults)
            model.signedIn(try client(atHome, server: "one"), username: "viewer")
            XCTAssertEqual(model.ownCount, 1)
            model.signOut()
            XCTAssertNil(model.owner)
            XCTAssertNil(defaults.string(forKey: RecordingDownloads.ownerKey))
            XCTAssertNil(defaults.string(forKey: RecordingDownloads.ownerCredentialKey))
            XCTAssertTrue(onDisk(film, in: store))
            XCTAssertTrue(model.list(server: try ServerAddress(atHome), credential: APIClient.fingerprint(token: "t")).isEmpty, "signed out")
            XCTAssertEqual(model.ownCount, 0)

            let relaunched = RecordingDownloads(store: store, defaults: defaults)
            relaunched.reattach([])
            XCTAssertTrue(onDisk(film, in: store), "a relaunch while signed out keeps it")
            let returned = try client(back, server: "one", token: "new")
            relaunched.signedIn(returned, username: "viewer")
            XCTAssertEqual(relaunched.item(try recording(1), client: returned)?.state, .done, back)
            XCTAssertNil(relaunched.unseen)
        }
    }

    /// Nothing of the sign-in stays: a transfer stops, and the resume data, which holds its token, goes.
    func testSignOutStopsTransfersAndForgetsTheirSignIn() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: try ServerAddress(atHome), accountID: 1)
        var running = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        running.attempt = "now"
        var paused = RecordingDownload(recording: try recording(2), scope: scope, state: .failed)
        paused.resumable = true
        paused.problem = "Paused: the connection to the server was lost. Tap to carry on."
        store.save([running, paused, RecordingDownload(recording: try recording(3), scope: scope, state: .preparing)])
        let model = RecordingDownloads(store: store, defaults: try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)")))
        let home = try client(atHome, server: "one")
        model.signedIn(home, username: "viewer")
        let task = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/media.mp4")))
        model.reattach([(running.id, "now", task)])
        store.saveResumeData(Data([1]), key: paused.id)
        store.saveResumeData(Data([1]), key: "a download no list names")
        model.signOut()
        XCTAssertNotEqual(task.state, .suspended, "cancelled")
        XCTAssertNotEqual(task.state, .running)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasSuffix(".resume") })
        XCTAssertEqual(store.load().map(\.state), [.failed, .failed, .failed], "saved")
        XCTAssertFalse(store.load().contains(where: \.resumable))
        // Its finish arrives late: nothing is kept, and no alert says it finished (C-AD).
        model.onFinished = { XCTFail("told of \($0)") }
        let landed = FileManager.default.temporaryDirectory.appendingPathComponent("landed-\(UUID().uuidString)")
        try Data([2]).write(to: landed)
        model.adopt(landed, key: running.id, attempt: "now")
        XCTAssertEqual(model.items[running.id]?.state, .failed)
        let name = RecordingDownloadRules.fileName(key: running.id, attempt: "now")
        XCTAssertNil(store.size(name))
        model.finished(running.id, attempt: "now", name: name, size: 1)
        XCTAssertEqual(model.items[running.id]?.state, .failed, "nobody is signed in: not theirs to finish")
        model.signedIn(home, username: "viewer")
        XCTAssertEqual(model.item(try recording(2), client: home)?.problem, "The download was interrupted. Try again.")
        XCTAssertTrue(model.mayStart(try recording(1), client: home))
    }

    /// A scan of the session's tasks cancels only those the list does not hold.
    func testSignOutsScanNeverCancelsANewerDownload() throws {
        let store = RecordingDownloadStore(folder: folder)
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .downloading)
        item.attempt = "now"
        store.save([item])
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        let held = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/a.mp4")))
        let stray = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/b.mp4")))
        model.reattach([(item.id, "now", held)])
        model.cancelUnheld([held, stray])
        XCTAssertEqual(held.state, .suspended)
        XCTAssertNotEqual(stray.state, .suspended)
    }

    /// Settings says how many of another account's there are and how large, and deletes those alone.
    func testAnotherAccountsDownloadsAreCountedAndDeleted() throws {
        let store = RecordingDownloadStore(folder: folder)
        let theirs = [try finished(1, in: store), try finished(2, in: store)].map { item in
            var item = item
            item.received = 1_000
            return item
        }
        let stopped = RecordingDownload(recording: try recording(4), scope: theirs[0].scope, state: .failed)
        let own = try finished(3, account: 2, in: store)
        store.save(theirs + [stopped, own])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: store, defaults: defaults)
        model.signedIn(try client(atHome, server: "one"), username: "viewer")
        XCTAssertEqual(model.unseen, .others(count: 1, bytes: own.received))
        model.signOut()
        XCTAssertNil(model.unseen, "nobody is signed in to ask")
        let sam = try client(atHome, account: 2, server: "one")
        model.signedIn(sam, username: "sam")
        let asked = try XCTUnwrap(model.unseen)
        XCTAssertEqual(asked, .others(count: 2, bytes: 2_000), "one that stopped has no file")
        XCTAssertTrue(model.delete(asked))
        XCTAssertNil(model.unseen)
        XCTAssertFalse(onDisk(theirs[0], in: store) || onDisk(theirs[1], in: store))
        XCTAssertEqual(store.load().map(\.id), [own.id], "the stopped one goes with them, this account's stays")
        XCTAssertTrue(onDisk(own, in: store))
    }

    /// Another server at the same address can give its account the same number. Once Sign out keeps the files, the number
    /// and the address alone would show one person's to the other.
    func testAnotherServersAccountAtTheSameAddressSeesNothing() throws {
        let store = RecordingDownloadStore(folder: folder)
        let film = try finished(1, in: store)
        store.save([film])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: store, defaults: defaults)
        let mine = try client(atHome, server: "one")
        model.signedIn(mine, username: "viewer")
        model.signOut()
        // The server's id and the username must both agree (Opus review: either alone showed them), and an older server's
        // missing id does not excuse another username.
        for (server, name) in [("one", "sam"), ("two", "viewer"), (nil, "sam")] as [(String?, String)] {
            let other = try client(atHome, server: server, token: "\(server ?? "")\(name)")
            model.signedIn(other, username: name)
            XCTAssertNil(model.item(try recording(1), client: other), "\(server ?? "no id") \(name)")
            XCTAssertNotNil(model.unseen)
        }
        let sam = try client(atHome, server: "two", token: "sam's")
        model.signedIn(sam, username: "sam")
        XCTAssertNil(model.item(try recording(1), client: sam))
        XCTAssertTrue(model.list(server: try ServerAddress(atHome), credential: APIClient.fingerprint(token: "sam's")).isEmpty)
        XCTAssertEqual(model.unseen, .others(count: 1, bytes: film.received))
        XCTAssertTrue(onDisk(film, in: store))

        let relaunched = RecordingDownloads(store: store, defaults: defaults)
        relaunched.reattach([])
        XCTAssertNil(relaunched.item(try recording(1), client: sam))
        XCTAssertTrue(onDisk(film, in: store))
        relaunched.signedIn(mine, username: "viewer")
        let back = try XCTUnwrap(relaunched.item(try recording(1), client: mine))
        XCTAssertNotNil(relaunched.media(back))

        // Sam downloads their own recording 1: the key is needed, and the first one's film stays, still theirs.
        relaunched.signedIn(sam, username: "sam")
        XCTAssertTrue(relaunched.mayStart(try recording(1), client: sam))
        relaunched.giveWay(at: film.id)
        XCTAssertNil(relaunched.items[film.id])
        XCTAssertTrue(relaunched.setAsideOthers())
        relaunched.signedIn(try client(away, server: "one", token: "new"), username: "viewer")
        let returned = try client(atHome, server: "one", token: "newer")
        relaunched.signedIn(returned, username: "viewer")
        let theirs = try XCTUnwrap(relaunched.item(try recording(1), client: returned))
        XCTAssertNotNil(relaunched.media(theirs))
        XCTAssertEqual(RecordingDownloadRules.address(scope: theirs.scope), RecordingDownloadRules.address(scope: film.scope))
        relaunched.reattach([])
        XCTAssertTrue(onDisk(film, in: store), "the sweep keeps it")
    }

    /// A transfer on its way carries on for the same server, and stops (its entry kept) where the server is not known.
    func testARunningTransferStopsOnlyWhereTheServerIsNotKnown() throws {
        for known in [true, false] {
            let store = RecordingDownloadStore(folder: folder.appendingPathComponent("\(known)", isDirectory: true))
            let scope = RecordingDownloadRules.scope(address: try ServerAddress(atHome), accountID: 1)
            var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
            item.attempt = "now"
            store.save([item])
            let model = RecordingDownloads(store: store, defaults: try signedInDefaults(atHome))
            let home = try client(atHome, server: known ? "one" : nil)
            model.signedIn(home, username: "viewer")
            let task = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/media.mp4")))
            task.taskDescription = RecordingDownloadRules.taskDescription(key: item.id, attempt: "now")
            model.reattach([(item.id, "now", task)])
            model.signedIn(try client(away, server: "one"), username: "viewer")
            model.cancelTheirs([task])
            XCTAssertEqual(task.state == .suspended, known, "stopped only where the server is not known")
            XCTAssertEqual(model.items[item.id]?.state, known ? .downloading : .failed)
            XCTAssertEqual(store.load().first?.state, known ? .downloading : .failed, "saved")
            model.signedIn(home, username: "viewer")
            XCTAssertEqual(model.item(try recording(1), client: home)?.state, known ? .downloading : .failed)
            task.cancel()
        }
    }

    /// One that stopped at the other address starts afresh at this one: its resume data asks the old address.
    func testAStoppedDownloadFromTheOtherAddressStartsAfresh() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: try ServerAddress(atHome), accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .failed)
        item.resumable = true
        store.save([item])
        store.saveResumeData(Data([9]), key: item.id)
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults(atHome))
        let home = try client(atHome, server: "one")
        model.signedIn(home, username: "viewer")
        XCTAssertTrue(model.mayStart(try recording(1), client: home))
        XCTAssertNotNil(store.resumeData(key: item.id), "at its own address it carries on")
        let tailnet = try client(away, server: "one")
        model.signedIn(tailnet, username: "viewer")
        XCTAssertEqual(model.item(try recording(1), client: tailnet)?.state, .failed)
        XCTAssertTrue(model.mayStart(try recording(1), client: tailnet))
        XCTAssertNil(store.resumeData(key: item.id))
        XCTAssertTrue(model.items.isEmpty)
    }

    /// Codex review of 412 (H1): a late callback of an attempt that is no longer current changes nothing, and its file goes.
    func testALateCallbackNeverTakesOverTheCurrentAttempt() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading, expected: 100)
        item.attempt = "new"
        store.save([item])
        let defaults = try signedInDefaults()
        let model = RecordingDownloads(store: store, defaults: defaults)
        store.saveResumeData(Data([9]), key: item.id)

        let oldName = RecordingDownloadRules.fileName(key: item.id, attempt: "old")
        store.prepare()
        try Data([1]).write(to: store.file(oldName))
        model.finished(item.id, attempt: "old", name: oldName, size: 1)
        XCTAssertEqual(model.items[item.id]?.state, .downloading, "the old attempt's finish is not the new one's")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(oldName).path), "its file goes")
        XCTAssertEqual(store.resumeData(key: item.id), Data([9]), "the current attempt's resume data is kept")
        model.stopped(item.id, attempt: "old", error: URLError(.networkConnectionLost), resumeData: nil)
        model.refused(item.id, attempt: "old", status: 404)
        model.progressed(item.id, attempt: "old", received: 99, expected: 100)
        XCTAssertEqual(model.items[item.id]?.state, .downloading)
        XCTAssertEqual(model.items[item.id]?.received, 0)

        let newName = RecordingDownloadRules.fileName(key: item.id, attempt: "new")
        try Data([2, 2]).write(to: store.file(newName))
        model.finished(item.id, attempt: "new", name: newName, size: 2)
        XCTAssertEqual(model.items[item.id]?.state, .done)
        XCTAssertEqual(model.items[item.id]?.fileName, newName)
        XCTAssertNil(store.resumeData(key: item.id))

        // Removed before the finish arrives: the file goes, nothing comes back.
        model.remove(try XCTUnwrap(model.items[item.id]))
        let lateName = RecordingDownloadRules.fileName(key: item.id, attempt: "late")
        store.prepare()
        try Data([3]).write(to: store.file(lateName))
        model.finished(item.id, attempt: "late", name: lateName, size: 1)
        XCTAssertNil(model.items[item.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(lateName).path))
    }

    /// Codex sign-off of 412 (M4): a finished transfer is moved into place only while its attempt is current (checked on
    /// the main actor in the same step), and launch sweeps away any file no entry names.
    func testAFinishedTransferIsAdoptedOnlyWhileCurrentAndStrayFilesAreSwept() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "now"
        store.save([item])
        let defaults = try signedInDefaults()
        let model = RecordingDownloads(store: store, defaults: defaults)
        let tmp = FileManager.default.temporaryDirectory
        let late = tmp.appendingPathComponent("late-\(UUID().uuidString)")
        try Data([1]).write(to: late)
        model.adopt(late, key: item.id, attempt: "gone")
        XCTAssertTrue(FileManager.default.fileExists(atPath: late.path), "not moved: left for the system to delete")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(RecordingDownloadRules.fileName(key: item.id, attempt: "gone")).path))
        let landed = tmp.appendingPathComponent("landed-\(UUID().uuidString)")
        try Data([2, 2, 2]).write(to: landed)
        model.adopt(landed, key: item.id, attempt: "now")
        XCTAssertEqual(model.items[item.id]?.state, .done)
        XCTAssertEqual(model.items[item.id]?.received, 3)

        try Data([9]).write(to: store.file("stray.mp4"))
        store.sweep(keeping: Array(model.items.values))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file("stray.mp4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(model.items[item.id]!.fileName!).path), "named files stay")
        XCTAssertEqual(store.load().count, 1, "the manifest stays")
        try? FileManager.default.removeItem(at: late)
    }

    /// Codex review of 412 (M3): the session can finish delivering before iOS hands over its completion handler (it is
    /// reconnected at launch): the handler is then called as soon as it comes, else once the events are handled.
    func testBackgroundCompletionIsCalledOnceTheEventsAreHandled() throws {
        let defaults = try signedInDefaults()
        let model = RecordingDownloads(store: RecordingDownloadStore(folder: folder), defaults: defaults)
        var calls = 0
        model.eventsFinished()
        model.handleBackgroundEvents { calls += 1 }
        XCTAssertEqual(calls, 1, "already drained: at once")
        model.handleBackgroundEvents { calls += 1 }
        XCTAssertEqual(calls, 1, "not before its events are handled")
        model.eventsFinished()
        XCTAssertEqual(calls, 2)
        model.eventsFinished()
        XCTAssertEqual(calls, 2, "once")
    }

    /// Codex final check of 419 (M3) and its sign-off: a refusal whose manifest save fails is written to its own outcome
    /// file before iOS is told the events are handled, and a relaunch (a new model and new defaults: nothing in memory)
    /// shows the refusal's own words, whichever order the end of the events and the handler come in.
    func testARefusalWhoseManifestSaveFailsIsKeptForTheRelaunch() throws {
        for handlerFirst in [true, false] {
            let folder = self.folder.appendingPathComponent(handlerFirst ? "a" : "b", isDirectory: true)
            let store = RecordingDownloadStore(folder: folder)
            let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
            var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading, expected: 100)
            item.attempt = "now"
            XCTAssertTrue(store.save([item]))
            let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
            model.commitRetryDelay = .milliseconds(1)
            let saved = try blockManifest(folder)

            var calls = 0
            if handlerFirst { model.handleBackgroundEvents { calls += 1 } }
            model.refused(item.id, attempt: "now", status: 403)
            model.eventsFinished()
            if !handlerFirst { model.handleBackgroundEvents { calls += 1 } }
            XCTAssertEqual(calls, 1, "told once the outcome is on disk (handler first: \(handlerFirst))")
            XCTAssertEqual(store.outcomes().first?.problem, RecordingDownloadRules.problem(status: 403), "its own file")

            // Relaunch: the old manifest (still "downloading") is back; the refusal's words win, then the manifest has them.
            try unblockManifest(folder, saved)
            let relaunched = RecordingDownloads(store: store, defaults: try signedInDefaults())
            XCTAssertEqual(relaunched.items[item.id]?.state, .failed)
            XCTAssertEqual(relaunched.items[item.id]?.problem, RecordingDownloadRules.problem(status: 403))
            XCTAssertEqual(store.load().first?.problem, RecordingDownloadRules.problem(status: 403), "folded into the manifest")
            XCTAssertTrue(store.outcomes().isEmpty, "and its file gone")
        }
    }

    /// Codex sign-off of the #374 fixes: when neither the manifest nor the outcome file can be written, iOS is not told at
    /// once; the save is tried again, and the handler comes as soon as one holds (or after the last try).
    func testNoWriteHeldMeansTheHandlerWaitsForARetry() async throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.commitRetryDelay = .milliseconds(200)
        let saved = try blockManifest(folder)
        try Data([1]).write(to: store.outcomesFolder) // the outcome folder's name taken by a file
        var calls = 0
        model.handleBackgroundEvents { calls += 1 }
        model.refused(item.id, attempt: "now", status: 403)
        model.eventsFinished()
        XCTAssertEqual(calls, 0, "nothing on disk yet")
        try unblockManifest(folder, saved) // the disk recovers before the next try
        for _ in 0..<250 where calls == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(calls, 1, "told once a save held")
        XCTAssertEqual(store.load().first?.problem, RecordingDownloadRules.problem(status: 403))

        // Never recovering: the handler still comes after the last try (iOS suspends an app that never answers).
        var second = item
        second.attempt = "two"
        second.state = .downloading
        XCTAssertTrue(store.save([second]))
        let stuck = RecordingDownloads(store: store, defaults: try signedInDefaults())
        stuck.commitRetryDelay = .milliseconds(1)
        _ = try blockManifest(folder)
        var stuckCalls = 0
        stuck.handleBackgroundEvents { stuckCalls += 1 }
        stuck.refused(second.id, attempt: "two", status: 403)
        stuck.eventsFinished()
        for _ in 0..<250 where stuckCalls == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(stuckCalls, 1, "after the last try")
    }

    /// Codex round 4 of #374: while the manifest stays unwritable, a retry writes the outcome's own file once that can be.
    func testARetryWritesTheOutcomeFileWhileTheManifestStaysBlocked() async throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.commitRetryDelay = .milliseconds(200)
        let saved = try blockManifest(folder)
        try Data([1]).write(to: store.outcomesFolder) // the outcome folder's name taken by a file
        var calls = 0
        model.handleBackgroundEvents { calls += 1 }
        model.refused(item.id, attempt: "now", status: 403)
        model.eventsFinished()
        XCTAssertEqual(calls, 0, "nothing on disk yet")
        try FileManager.default.removeItem(at: store.outcomesFolder) // room for the small file; the manifest stays blocked
        for _ in 0..<250 where calls == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(calls, 1, "told once the outcome's own file held")
        XCTAssertEqual(store.outcomes().first?.problem, RecordingDownloadRules.problem(status: 403))
        try unblockManifest(folder, saved)
        let relaunched = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertEqual(relaunched.items[item.id]?.problem, RecordingDownloadRules.problem(status: 403))
    }

    /// Codex round 4 of #374: a finished download removed while the manifest cannot be written stays removed after a
    /// relaunch (its finish was kept in an outcome file, and the old manifest still names that attempt).
    func testARemovalWhileTheManifestIsBlockedStaysRemoved() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        let saved = try blockManifest(folder)
        let landed = FileManager.default.temporaryDirectory.appendingPathComponent("landed-\(UUID().uuidString)")
        try Data([2, 2, 2]).write(to: landed)
        model.adopt(landed, key: item.id, attempt: "now")
        XCTAssertEqual(store.outcomes().first?.state, .done, "the finish is in its own file")
        let done = try XCTUnwrap(model.items[item.id])
        let media = store.file(try XCTUnwrap(done.fileName))
        model.remove(done)
        XCTAssertFalse(FileManager.default.fileExists(atPath: media.path), "the file went")
        try unblockManifest(folder, saved)
        let relaunched = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertNil(relaunched.items[item.id], "not brought back")
        XCTAssertTrue(store.load().isEmpty, "and the manifest says so")
    }

    /// Codex round 5 of #374: a removal that neither the manifest nor its own record can hold removes nothing and says so.
    func testARemovalThatCannotBeSavedRemovesNothing() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 1, count: 10).write(to: source)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .done)
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt)
        _ = try store.adopt(source, name: name)
        item.fileName = name
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        let saved = try blockManifest(folder)
        try Data([1]).write(to: store.outcomesFolder) // the record's folder name taken by a file
        XCTAssertFalse(model.remove(item))
        XCTAssertEqual(model.items[item.id]?.state, .done, "still listed")
        XCTAssertNotNil(model.items[item.id]?.problem, "with a reason")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path), "its file is kept")
        try FileManager.default.removeItem(at: store.outcomesFolder)
        try unblockManifest(folder, saved)
        let relaunched = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertEqual(relaunched.items[item.id]?.state, .done, "and it plays after a relaunch")
    }

    /// Codex round 5 of #374: room for a download counts what the other downloads still need.
    func testRoomCountsTheOtherDownloadsStillToLand() throws {
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var a = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading, expected: 4_000_000_000)
        a.received = 1_000_000_000
        let b = RecordingDownload(recording: try recording(2), scope: scope, state: .preparing, expected: 2_000_000_000)
        let done = RecordingDownload(recording: try recording(3), scope: scope, state: .done, expected: 9_000_000_000)
        let c = RecordingDownload(recording: try recording(4), scope: scope, state: .preparing, expected: 4_000_000_000)
        XCTAssertEqual(RecordingDownloadRules.committed([a, b, done, c], excluding: c.id), 5_000_000_000)
        let others = RecordingDownloadRules.committed([a, b, done, c], excluding: c.id)
        XCTAssertTrue(RecordingDownloadRules.hasRoom(expected: c.expected, available: 6_000_000_000), "alone it fits")
        XCTAssertFalse(RecordingDownloadRules.hasRoom(expected: c.expected + others, available: 6_000_000_000), "not beside the others")
    }

    /// Codex round 5 of #374: a background transfer follows redirects without asking, so the download address is first
    /// checked with a request that refuses them: only the server's own answer counts.
    func testADownloadStartsOnlyWhenTheServerAnswersItsAddressItself() async throws {
        let answer = Locked(LocalHTTPServer.Response(status: 302, contentType: "text/html", body: Data()))
        let server = try FakePigTVServer(routes: .init(answer: { request in
            request.path == "/api/recordings/5/media.mp4" ? answer.value : nil
        }))
        defer { server.http.stop() }
        let client = try server.client()
        let request = try client.recordingDownloadRequest("/api/recordings/5/media.mp4")
        let refused = await client.answersDirectly(request)
        XCTAssertNil(refused, "a redirect: not started")
        answer.value = .init(status: 200, contentType: "video/mp4", body: Data(count: 10))
        let answered = await client.answersDirectly(request)
        XCTAssertEqual(answered, 10, "the real size, from Content-Length")
        let probes = server.http.requests(path: "/api/recordings/5/media.mp4")
        XCTAssertEqual(probes.last?.method, "HEAD", "no body is ever read (Codex round 7: a proxy that drops Range)")
    }

    /// Codex round 6 of #374: each send settles only its own revision: an older send that lands after a newer save never
    /// clears it, and a newer send that fails leaves it waiting.
    func testAnOlderSendNeverSettlesANewerPosition() throws {
        let defaults = try signedInDefaults()
        let key = "pigtv.resume.ab.7"
        let b = try XCTUnwrap(RecordingResume.beginSend(10, resumeKey: key, keep: true, defaults: defaults))
        let c = try XCTUnwrap(RecordingResume.beginSend(20, resumeKey: key, keep: true, defaults: defaults))
        RecordingResume.clearPending(key, revision: b, defaults: defaults) // B taken
        XCTAssertEqual(RecordingResume.pending(key, defaults: defaults)?.position, 20, "C still waits")
        // C fails: nothing clears it; the next play sends 20.
        XCTAssertEqual(RecordingResume.source(server: RecordingPosition(position_sec: 10, watched: false), local: 0,
                                              pending: RecordingResume.pending(key, defaults: defaults)?.position).position, 20)
        RecordingResume.clearPending(key, revision: c, defaults: defaults)
        XCTAssertNil(RecordingResume.pending(key, defaults: defaults))
        // Not a download: a send keeps nothing of its own, and settles an offline position waiting when it was queued.
        RecordingResume.setPending(30, resumeKey: key, defaults: defaults)
        let offline = try XCTUnwrap(RecordingResume.beginSend(5, resumeKey: key, keep: false, defaults: defaults))
        XCTAssertEqual(RecordingResume.pending(key, defaults: defaults)?.position, 30)
        RecordingResume.clearPending(key, revision: offline, defaults: defaults)
        XCTAssertNil(RecordingResume.pending(key, defaults: defaults))
    }

    /// Codex round 6 of #374: a removal that could not be saved shows why on the row.
    func testARowSaysWhenItsRemovalCouldNotBeSaved() throws {
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1), state: .done)
        item.received = 10
        XCTAssertTrue(RecordingDownloadRules.status(item).hasPrefix("Downloaded"))
        item.problem = "This device couldn’t save the change. Free some space, then try again."
        XCTAssertEqual(RecordingDownloadRules.status(item), item.problem)
    }

    /// Codex round 7 of #374: a manifest that is there but cannot be read deletes nothing: no file is swept, nothing is
    /// saved over it, by Sign out either; the viewer can delete it all from Settings.
    func testAnUnreadableManifestDeletesNothing() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 1, count: 10).write(to: source)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .done)
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt)
        _ = try store.adopt(source, name: name)
        item.fileName = name
        XCTAssertTrue(store.save([item]))
        let manifest = folder.appendingPathComponent("manifest.json")
        let garbage = Data("{not json".utf8)
        try garbage.write(to: manifest)
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertTrue(model.manifestUnreadable)
        XCTAssertTrue(model.items.isEmpty)
        model.signOut()
        XCTAssertTrue(model.manifestUnreadable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))

        // The relaunch's reconcile and sweep leave the file and the manifest alone.
        let again = RecordingDownloads(store: store, defaults: try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)")))
        again.reattach([])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path), "its file is kept")
        XCTAssertEqual(try Data(contentsOf: manifest), garbage, "the manifest is not saved over")
        XCTAssertNil(store.read())
        // Signed out, a transfer still running is nobody's.
        let running = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/a.mp4")))
        again.reattach([(item.id, item.attempt, running)])
        XCTAssertEqual(running.state, .suspended, "no owner and no Sign out: it cannot be read yet, so nobody can tell")
        again.signOut()
        again.reattach([(item.id, item.attempt, running)])
        XCTAssertNotEqual(running.state, .suspended)

        XCTAssertEqual(again.unseen, .unreadable)
        XCTAssertTrue(again.delete(.unreadable))
        XCTAssertFalse(again.manifestUnreadable)
        XCTAssertNil(again.unseen)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(name).path))
        XCTAssertEqual(store.read(), [])
        // The list reads again before Delete is pressed: nothing goes.
        try Data([1]).write(to: store.file(name))
        XCTAssertTrue(store.save([item]))
        let readable = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertTrue(readable.delete(.unreadable))
        XCTAssertEqual(readable.items.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))
    }

    /// Codex round 10 of #374: a transfer that finishes while the manifest cannot be read is kept under its attempt's own
    /// name; once the manifest reads again it becomes the download if that attempt is still current, and any other goes.
    func testATransferFinishedWhileTheManifestIsUnreadableIsKeptUntilItReadsAgain() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let manifest = folder.appendingPathComponent("manifest.json")
        let good = try Data(contentsOf: manifest)
        try Data("{not json".utf8).write(to: manifest) // a read fails once
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertTrue(model.manifestUnreadable)
        let tmp = FileManager.default.temporaryDirectory
        let landed = tmp.appendingPathComponent("landed-\(UUID().uuidString)")
        try Data([2, 2, 2]).write(to: landed)
        model.adopt(landed, key: item.id, attempt: "now")
        let stale = tmp.appendingPathComponent("stale-\(UUID().uuidString)")
        try Data([7]).write(to: stale)
        model.adopt(stale, key: item.id, attempt: "gone")
        let kept = store.file(RecordingDownloadRules.fileName(key: item.id, attempt: "now"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "kept before the system deletes it")
        XCTAssertTrue(model.items.isEmpty, "nothing decided while the manifest cannot be read")

        try good.write(to: manifest) // the manifest recovers
        model.retryManifest()
        XCTAssertFalse(model.manifestUnreadable)
        // The session's snapshot can still list the finishing transfer (Codex sign-off of round 10): its kept file wins.
        let finishing = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/media.mp4")))
        model.reattach([(item.id, "now", finishing)])
        XCTAssertEqual(model.items[item.id]?.state, .done)
        XCTAssertEqual(model.items[item.id]?.received, 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(RecordingDownloadRules.fileName(key: item.id, attempt: "gone")).path),
                       "an attempt that is not current goes")
    }

    /// Codex sign-off of round 10 of #374: another account signed in while the list could not be read; once it reads, the
    /// other account's entries stay theirs, a file that landed meanwhile too.
    func testARecoveredListShowsNothingOfAnotherAccount() throws {
        let store = RecordingDownloadStore(folder: folder)
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let manifest = folder.appendingPathComponent("manifest.json")
        let good = try Data(contentsOf: manifest)
        try Data("{not json".utf8).write(to: manifest)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 2), forKey: RecordingDownloads.ownerKey) // signed in since
        let model = RecordingDownloads(store: store, defaults: defaults)
        let landed = FileManager.default.temporaryDirectory.appendingPathComponent("landed-\(UUID().uuidString)")
        try Data([2, 2, 2]).write(to: landed)
        model.adopt(landed, key: item.id, attempt: "now")
        try good.write(to: manifest)
        model.retryManifest()
        model.reattach([])
        XCTAssertNil(model.item(try recording(1), client: APIClient(address: address, token: "t", accountID: 2)))
        XCTAssertEqual(model.unseen, .others(count: 1, bytes: 3))
        XCTAssertEqual(store.load().map(\.state), [.done], "saved")
        XCTAssertNotNil(model.media(try XCTUnwrap(model.items[item.id])), "there for its own account")
    }

    /// Codex rounds 11 and 12 of #374: another account's entry that could not be saved as it was set aside is saved once
    /// the disk can take it, after a relaunch too, with no new sign-in.
    func testAnotherAccountsEntryIsSavedOnceTheDiskRecovers() async throws {
        let store = RecordingDownloadStore(folder: folder)
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 2), forKey: RecordingDownloads.ownerKey)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path) // nothing can be written
        try Data([1]).write(to: store.outcomesFolder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        do { _ = RecordingDownloads(store: store, defaults: defaults) } // the app is killed before its retry holds

        let relaunched = RecordingDownloads(store: store, defaults: defaults)
        relaunched.manifestRetryDelay = .milliseconds(100)
        relaunched.reattach([])
        XCTAssertEqual(relaunched.items[item.id]?.state, .failed)
        XCTAssertEqual(store.load().first?.state, .downloading, "not saved yet")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try FileManager.default.removeItem(at: store.outcomesFolder) // the disk recovers; nobody signs in
        for _ in 0..<750 where store.load().first?.state != .failed { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(store.load().first?.state, .failed)
    }

    /// Codex round 13 of #374: another account signs in while nothing can be written; the old account's transfer stops at
    /// once all the same (it ran on that account's sign-in), and its entry stays, stopped.
    func testAnAccountSwitchStopsTheOtherAccountsTransferEvenWhenNothingCanBeWritten() throws {
        let store = RecordingDownloadStore(folder: folder)
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .downloading)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 1), forKey: RecordingDownloads.ownerKey)
        let model = RecordingDownloads(store: store, defaults: defaults)
        let running = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/media.mp4")))
        model.reattach([(item.id, "now", running)])
        XCTAssertEqual(model.items[item.id]?.state, .downloading)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        try Data([1]).write(to: store.outcomesFolder) // neither the manifest nor an outcome file can be written
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        model.signedIn(APIClient(address: address, token: "t", accountID: 2))
        XCTAssertNotEqual(running.state, .suspended, "the old account's transfer was cancelled")
        XCTAssertNotEqual(running.state, .running)
        XCTAssertEqual(model.items[item.id]?.state, .failed)
    }

    /// Codex round 13 of #374: a removal saved in its own record while the download's file cannot be deleted yet; the file
    /// is deleted once it can be, without a relaunch.
    func testARemovedDownloadsFileIsDeletedOnceItCanBeWithoutARelaunch() async throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .done)
        item.attempt = "now"
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: "now")
        item.fileName = name
        try Data([2, 2, 2]).write(to: store.file(name))
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.manifestRetryDelay = .milliseconds(100)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path) // the sibling stays writable
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        XCTAssertTrue(model.remove(try XCTUnwrap(model.items[item.id])), "the removal is saved in its own record")
        XCTAssertNil(model.items[item.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path), "the file could not be deleted yet")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        for _ in 0..<750 where FileManager.default.fileExists(atPath: store.file(name).path) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(name).path), "deleted once it could be")
    }

    /// Codex round 14 of #374: with the list unreadable, another account's transfer is still stopped (its key names it).
    func testAnotherAccountsTransferStopsEvenWhileTheListCannotBeRead() throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 2), forKey: RecordingDownloads.ownerKey)
        let model = RecordingDownloads(store: store, defaults: defaults)
        XCTAssertTrue(model.manifestUnreadable)
        let theirs = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/a.mp4")))
        let mine = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/b.mp4")))
        model.reattach([(RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 1), id: 1), "a", theirs),
                        (RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 2), id: 1), "b", mine)])
        XCTAssertNotEqual(theirs.state, .suspended, "the other account's transfer was cancelled")
        XCTAssertEqual(mine.state, .suspended, "this account's is left as it is while the list cannot be read")
    }

    /// Codex round 14 of #374: a removal replayed at launch whose files cannot be deleted yet deletes them once it can.
    func testAReplayedRemovalDeletesItsFilesOnceItCan() async throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .done)
        item.attempt = "now"
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: "now")
        item.fileName = name
        try Data([2, 2, 2]).write(to: store.file(name))
        XCTAssertTrue(store.save([item]))
        XCTAssertTrue(store.saveRemoval(key: item.id, attempt: "now")) // saved before the app was killed
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.manifestRetryDelay = .milliseconds(100)
        XCTAssertNil(model.items[item.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        for _ in 0..<750 where FileManager.default.fileExists(atPath: store.file(name).path) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(name).path), "deleted once it could be")
    }

    /// Codex round 14 of #374: a download being prepared when another account signed in, kept because nothing could be
    /// written, can be downloaded again once its own account is back (it no longer waits for the cancelled preparation).
    func testAPreparationStoppedByAnAccountSwitchCanBeDownloadedAgain() throws {
        let store = RecordingDownloadStore(folder: folder)
        let item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .preparing)
        XCTAssertTrue(store.save([item]))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(RecordingDownloadRules.scope(address: address, accountID: 1), forKey: RecordingDownloads.ownerKey)
        let model = RecordingDownloads(store: store, defaults: defaults)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        try Data([1]).write(to: store.outcomesFolder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        model.signedIn(APIClient(address: address, token: "t", accountID: 2))
        XCTAssertNotNil(model.items[item.id])
        model.signedIn(APIClient(address: address, token: "t", accountID: 1))
        XCTAssertEqual(model.items[item.id]?.state, .failed, "not stuck in Preparing: it can be downloaded again")
    }

    /// Codex round 15 of #374: a removed download's file that cannot be deleted, across a relaunch while it still cannot
    /// be, is deleted once it can, without another launch.
    func testALeftoverFileIsDeletedAfterARelaunchWhileStillBlocked() async throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        var item = RecordingDownload(recording: try recording(1), scope: RecordingDownloadRules.scope(address: address, accountID: 1),
                                     state: .done)
        item.attempt = "now"
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: "now")
        item.fileName = name
        try Data([2, 2, 2]).write(to: store.file(name))
        XCTAssertTrue(store.save([item]))
        XCTAssertTrue(store.saveRemoval(key: item.id, attempt: "now"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let defaults = try signedInDefaults()
        do { _ = RecordingDownloads(store: store, defaults: defaults) } // replayed, file still there, then killed
        // The manifest save held (it no longer names the download, and the removal record went): only the leftover record
        // knows the file is still to delete.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        XCTAssertTrue(store.save([]))
        store.clearOutcomes()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        let relaunched = RecordingDownloads(store: store, defaults: defaults)
        relaunched.manifestRetryDelay = .milliseconds(100)
        relaunched.reattach([]) // its one sweep cannot delete it either
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(name).path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        for _ in 0..<750 where FileManager.default.fileExists(atPath: store.file(name).path) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(name).path), "deleted once it could be")
        XCTAssertTrue(store.savedLeftovers().isEmpty, "its record goes with it")
    }

    /// #376: a file that cannot be deleted, whose leftover record cannot be written either, across a relaunch. Before: the
    /// next launch's one sweep failed too, and nothing tried again.
    func testAFileWithNoLeftoverRecordIsDeletedOnceItCanBeAfterARelaunch() async throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var items: [RecordingDownload] = []
        for id in [1, 2] {
            var item = RecordingDownload(recording: try recording(id), scope: scope, state: .done)
            item.attempt = "now"
            item.fileName = RecordingDownloadRules.fileName(key: item.id, attempt: "now")
            try Data([2, 2, 2]).write(to: store.file(try XCTUnwrap(item.fileName)))
            items.append(item)
        }
        XCTAssertTrue(store.save(items))
        let gone = store.file(try XCTUnwrap(items[0].fileName)), kept = store.file(try XCTUnwrap(items[1].fileName))
        try Data([1]).write(to: store.leftoversFolder) // no record can be written there
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: gone.path)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: gone.path)
            try? FileManager.default.removeItem(at: store.leftoversFolder)
        }
        let defaults = try signedInDefaults()
        do {
            let model = RecordingDownloads(store: store, defaults: defaults)
            XCTAssertTrue(model.remove(items[0]))
        } // killed
        XCTAssertEqual(store.load().map(\.id), [items[1].id], "the removal is saved")
        XCTAssertTrue(store.savedLeftovers().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: gone.path), "its file could not be deleted")

        let relaunched = RecordingDownloads(store: store, defaults: defaults)
        relaunched.manifestRetryDelay = .milliseconds(100)
        relaunched.reattach([])
        XCTAssertTrue(FileManager.default.fileExists(atPath: gone.path), "nor by the launch's sweep")
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: gone.path)
        for _ in 0..<250 where FileManager.default.fileExists(atPath: gone.path) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: gone.path), "deleted once it could be")
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "the other download stays")
    }

    /// #376: deleting a list that cannot be read, while one of its files cannot be deleted. Before: the file stayed.
    func testAFileLeftByDeletingAnUnreadableListIsDeletedOnceItCanBe() async throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let film = store.file("film.mp4")
        try Data([2, 2, 2]).write(to: film)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: film.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: film.path) }
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.manifestRetryDelay = .milliseconds(100)
        XCTAssertTrue(model.delete(.unreadable))
        XCTAssertTrue(FileManager.default.fileExists(atPath: film.path))
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: film.path)
        for _ in 0..<250 where FileManager.default.fileExists(atPath: film.path) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: film.path), "deleted once it could be")
    }

    /// Codex round 15 of #374: a scan of the session's tasks applied after a newer sign-in cancels only what is not that
    /// newer account's.
    func testAnOlderTaskScanNeverCancelsTheNewAccountsDownload() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        let model = RecordingDownloads(store: RecordingDownloadStore(folder: folder), defaults: defaults)
        model.signedIn(APIClient(address: address, token: "t", accountID: 1))
        model.signedIn(APIClient(address: address, token: "t", accountID: 2)) // the newer sign-in
        let theirs = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/a.mp4")))
        theirs.taskDescription = RecordingDownloadRules.taskDescription(
            key: RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 1), id: 1), attempt: "a")
        let mine = URLSession.shared.downloadTask(with: try XCTUnwrap(URL(string: "https://example.invalid/b.mp4")))
        mine.taskDescription = RecordingDownloadRules.taskDescription(
            key: RecordingDownloadRules.key(scope: RecordingDownloadRules.scope(address: address, accountID: 2), id: 1), attempt: "b")
        model.cancelTheirs([theirs, mine]) // a scan made before the newer sign-in, applied after it
        XCTAssertNotEqual(theirs.state, .suspended)
        XCTAssertEqual(mine.state, .suspended, "the new account's download is left running")
    }

    /// Codex round 8 of #374: a resumed download keeps the whole file reserved until the transfer says where it carried on.
    func testAResumedDownloadReservesTheWholeFile() throws {
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var paused = RecordingDownload(recording: try recording(1), scope: scope, state: .failed, expected: 4_000_000_000)
        paused.received = 3_000_000_000
        paused.resumable = true
        paused.problem = "Paused"
        let resumed = RecordingDownloadRules.resumed(paused)
        XCTAssertNotEqual(resumed.attempt, paused.attempt)
        XCTAssertEqual(resumed.state, .downloading)
        XCTAssertNil(resumed.problem)
        XCTAssertEqual(RecordingDownloadRules.committed([resumed], excluding: "other"), 4_000_000_000)
    }

    /// Codex round 8 of #374: an unreadable list takes no new download (nothing is asked of the server).
    func testAnUnreadableListTakesNoNewDownload() throws {
        let store = RecordingDownloadStore(folder: folder)
        store.prepare()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        let server = try FakePigTVServer()
        defer { server.http.stop() }
        model.download(try recording(1), client: try server.client())
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(server.http.requests(path: "/api/recordings/1/playback").isEmpty, "nothing asked of the server")
    }

    /// Codex round 8 of #374: a new player asks the server for the position only once the sends queued before it landed.
    func testThePositionIsAskedOnlyAfterTheQueuedSendsLanded() async throws {
        let key = "pigtv.resume.test.\(UUID().uuidString)"
        let order = Locked<[String]>([])
        PositionSends.enqueue(key) {
            try? await Task.sleep(for: .milliseconds(200))
            order.value.append("final PUT")
        }
        await PositionSends.settled(key)
        order.value.append("GET")
        XCTAssertEqual(order.value, ["final PUT", "GET"])
    }

    /// Codex round 9 of #374: only a manifest that is surely not there is an empty list; one that cannot be read is not.
    func testOnlyAMissingManifestIsAnEmptyList() throws {
        let store = RecordingDownloadStore(folder: folder)
        XCTAssertEqual(store.read()?.count, 0, "none yet")
        store.prepare()
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("manifest.json"), withIntermediateDirectories: true)
        XCTAssertNil(store.read(), "there, but not readable")
    }

    /// Codex round 9 of #374: a transfer the system cancelled stops the download (failed, its room given back), never
    /// left "downloading".
    func testASystemCancelStopsTheDownload() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading, expected: 4_000_000_000)
        item.attempt = "now"
        XCTAssertTrue(store.save([item]))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        model.stopped(item.id, attempt: "now", error: URLError(.cancelled), resumeData: nil)
        XCTAssertEqual(model.items[item.id]?.state, .failed)
        XCTAssertEqual(RecordingDownloadRules.committed(Array(model.items.values), excluding: "other"), 0, "its room given back")
    }

    /// Codex round 9 of #374: a downloaded recording's server position gets a few seconds at most.
    func testAPositionLookupGivesUpAfterItsBudget() async {
        let started = Date()
        let slow = await RecordingResume.within(.milliseconds(200)) {
            try? await Task.sleep(for: .seconds(5))
            return RecordingPosition(position_sec: 9, watched: false)
        }
        XCTAssertNil(slow)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        let quick = await RecordingResume.within(.seconds(2)) { RecordingPosition(position_sec: 9, watched: false) }
        XCTAssertEqual(quick?.position_sec, 9)
        let unbounded = await RecordingResume.within(nil) { RecordingPosition(position_sec: 4, watched: false) }
        XCTAssertEqual(unbounded?.position_sec, 4)
    }

    /// Codex round 10 of #374: a lookup waiting for an earlier position send that is held (it ignores cancellation) must
    /// not hold the play past the deadline; the held send still lands, in order, and the late answer is dropped.
    @MainActor
    func testAPositionLookupBehindAHeldSendStillGivesUpAtItsDeadline() async {
        let key = "test.held.\(UUID().uuidString)"
        let held = PositionSends.enqueue(key) {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { c.resume() } // a PUT that stalls, deaf to cancel
            }
        }
        let started = Date()
        let answer = await RecordingResume.within(.milliseconds(200)) {
            await PositionSends.settled(key)
            return RecordingPosition(position_sec: 9, watched: false)
        }
        XCTAssertNil(answer)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.5, "the play waited for the held send")
        await held.value
    }

    /// Codex sign-off of round 10 of #374: a lookup whose cancellation handler stalls still gives way at the deadline.
    func testAPositionLookupWithAStalledCancelHandlerStillGivesUpAtItsDeadline() async throws {
        let released = Locked(false)
        let started = Date()
        let answer = await RecordingResume.within(.milliseconds(200)) {
            await withTaskCancellationHandler {
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() }
                }
                return RecordingPosition(position_sec: 9, watched: false)
            } onCancel: {
                Thread.sleep(forTimeInterval: 2) // a handler that holds whoever cancels
                released.value = true
            }
        }
        XCTAssertNil(answer)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.5, "the play waited for the cancel handler")
        // The handler holds one of the few threads every task shares: given back before the next test (#444).
        for _ in 0..<500 where !released.value { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(released.value)
    }

    /// The manifest can no longer be written: its name is taken by a folder that is not empty. Returns where it was moved.
    private func blockManifest(_ folder: URL) throws -> URL {
        let manifest = folder.appendingPathComponent("manifest.json")
        let saved = folder.appendingPathComponent("manifest.saved-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: manifest, to: saved)
        try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: true)
        try Data([1]).write(to: manifest.appendingPathComponent("x"))
        return saved
    }

    private func unblockManifest(_ folder: URL, _ saved: URL) throws {
        let manifest = folder.appendingPathComponent("manifest.json")
        try FileManager.default.removeItem(at: manifest)
        try FileManager.default.moveItem(at: saved, to: manifest)
    }

    /// An outcome kept for an attempt that is no longer the download's is not applied.
    func testAKeptOutcomeAppliesOnlyToItsOwnAttempt() throws {
        let store = RecordingDownloadStore(folder: folder)
        let scope = RecordingDownloadRules.scope(address: address, accountID: 1)
        var item = RecordingDownload(recording: try recording(1), scope: scope, state: .downloading)
        item.attempt = "new"
        store.save([item])
        var old = item
        old.attempt = "old"
        old.state = .failed
        old.problem = "old"
        XCTAssertTrue(store.saveOutcome(old))
        let model = RecordingDownloads(store: store, defaults: try signedInDefaults())
        XCTAssertEqual(model.items[item.id]?.attempt, "new")
        XCTAssertNil(model.items[item.id]?.problem)
        XCTAssertTrue(store.outcomes().isEmpty, "cleared once the manifest is saved")
    }

    /// Codex review of 412 (M6): a position saved offline wins over the server's on the next signed-in play.
    func testAnOfflinePositionWinsOnceOverTheServers() {
        let server = RecordingPosition(position_sec: 100, watched: false)
        XCTAssertEqual(RecordingResume.source(server: server, local: 10, pending: 30).position, 30)
        XCTAssertEqual(RecordingResume.source(server: server, local: 30, pending: nil).position, 100)
        XCTAssertEqual(RecordingResume.source(server: server, local: 30, pending: 0).position, 100, "nothing saved offline")
        XCTAssertEqual(RecordingResume.offlineKey("pigtv.resume.ab.5"), "pigtv.resume.ab.5.offline")
    }

    /// Codex round 4 of #374: a queued offline send whose position a newer save settled meanwhile sends nothing.
    func testAQueuedOfflineSendSettledMeanwhileSendsNothing() async throws {
        let defaults = try signedInDefaults()
        let key = "pigtv.resume.ab.6"
        RecordingResume.setPending(40, resumeKey: key, defaults: defaults)
        let queued = try XCTUnwrap(RecordingResume.pending(key, defaults: defaults))
        RecordingResume.clearPending(key, revision: queued.revision, defaults: defaults) // a newer save landed first
        var sent: [Double] = []
        await RecordingResume.replay(queued, resumeKey: key, defaults: defaults) { sent.append($0); return true }
        XCTAssertEqual(sent, [], "settled: not sent")
        RecordingResume.setPending(50, resumeKey: key, defaults: defaults)
        let waiting = try XCTUnwrap(RecordingResume.pending(key, defaults: defaults))
        await RecordingResume.replay(waiting, resumeKey: key, defaults: defaults) { sent.append($0); return false }
        XCTAssertEqual(sent, [50])
        XCTAssertNotNil(RecordingResume.pending(key, defaults: defaults), "refused: kept")
        await RecordingResume.replay(waiting, resumeKey: key, defaults: defaults) { sent.append($0); return true }
        XCTAssertNil(RecordingResume.pending(key, defaults: defaults), "taken: cleared")
    }

    /// Codex final check of 419 (M6): the offline position is its own record with a revision; a send clears only the
    /// revision it sent, never a newer offline save.
    func testAnOfflinePositionIsClearedOnlyByTheRevisionSent() throws {
        let defaults = try signedInDefaults()
        let key = "pigtv.resume.ab.5"
        XCTAssertNil(RecordingResume.pending(key, defaults: defaults))
        RecordingResume.setPending(40, resumeKey: key, defaults: defaults)
        let sent = try XCTUnwrap(RecordingResume.pending(key, defaults: defaults))
        XCTAssertEqual(sent.position, 40)
        defaults.set(5.0, forKey: key) // an online play's own save: the offline position is untouched
        XCTAssertEqual(RecordingResume.pending(key, defaults: defaults), sent)
        RecordingResume.setPending(55, resumeKey: key, defaults: defaults) // saved offline again while the send was out
        RecordingResume.clearPending(key, revision: sent.revision, defaults: defaults)
        XCTAssertEqual(RecordingResume.pending(key, defaults: defaults)?.position, 55, "the newer one stays")
        let newer = try XCTUnwrap(RecordingResume.pending(key, defaults: defaults))
        RecordingResume.clearPending(key, revision: newer.revision, defaults: defaults)
        XCTAssertNil(RecordingResume.pending(key, defaults: defaults))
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

    /// 1.12.1 (FIXES.md item D): the button that stops a download says "Stop download", its progress beside; it said
    /// only "Downloading 42%", so nothing told the viewer a press would stop it.
    func testTheStopButtonSaysStopDownload() throws {
        var item = RecordingDownload(recording: try recording(1), scope: "s", state: .preparing)
        XCTAssertEqual(RecordingDownloadsText.stopTitle(item), "Stop download")
        item.state = .downloading
        item.expected = 1000
        item.received = 420
        XCTAssertEqual(RecordingDownloadsText.stopTitle(item), "Stop download · 42%")
        let view = try SourceFiles.text("RecordingDownloadsView.swift")
        XCTAssertTrue(view.contains("Text(RecordingDownloadsText.stopTitle(item))"),
                      "the listing's stop button draws those words")
    }
    #endif
}
