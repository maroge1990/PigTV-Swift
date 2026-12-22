import XCTest
@testable import PigBase
@testable import RecordingsCore

/// 1.17.0 (Q4): Remove download acts at once with Undo, in place of the "Remove the download?" question. The download
/// leaves the lists at once; Undo puts it back with its file; the toast's end deletes the file. Before 1.17.0 there was
/// no `removeWithUndo` (the card asked first, then removed).
@MainActor
final class RemoveDownloadUndoTests: XCTestCase {
    private var folder: URL!
    private let address = try! ServerAddress("http://PigTV.local:3000")

    override func setUp() async throws {
        try await super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("downloads-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        try await super.tearDown()
    }

    private func presenter() -> AppPresenter {
        let presenter = AppPresenter()
        presenter.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        return presenter
    }

    private func setUpDownload() throws -> (RecordingDownloads, RecordingDownload, RecordingDownloadStore, Recording, APIClient) {
        let store = RecordingDownloadStore(folder: folder)
        let mine = RecordingDownloadRules.scope(address: address, accountID: 1)
        let recording = try JSONDecoder().decode(Recording.self, from: Data(
            #"{"id":5,"title":"Game 5","channel_name":"Fox","started_at":1765000000000,"status":"completed","file_size_bytes":10}"#.utf8))
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-\(UUID().uuidString)")
        try Data(repeating: 1, count: 10).write(to: source)
        var item = RecordingDownload(recording: recording, scope: mine, state: .done)
        let name = RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt)
        _ = try store.adopt(source, name: name)
        item.fileName = name
        store.save([item])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "downloads-\(UUID().uuidString)"))
        defaults.set(mine, forKey: RecordingDownloads.ownerKey)
        defaults.set(APIClient.fingerprint(token: "t"), forKey: RecordingDownloads.ownerCredentialKey)
        let model = RecordingDownloads(store: store, defaults: defaults)
        return (model, item, store, recording, APIClient(address: address, token: "t", accountID: 1))
    }

    func testRemoveHidesAtOnceAndUndoKeepsTheFile() throws {
        let (model, item, store, recording, client) = try setUpDownload()
        let mine = item.scope
        let presenter = presenter()
        model.removeWithUndo(item, presenter: presenter)
        XCTAssertEqual(presenter.pendingUndo?.message, "Download removed: Game 5")
        XCTAssertTrue(model.list(scope: mine).isEmpty, "gone from the list at once, no question")
        XCTAssertNil(model.item(recording, client: client), "and from the recording's card")
        presenter.undoPending()
        XCTAssertEqual(model.list(scope: mine).map(\.recording.id), [5], "back on Undo")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(item.fileName!).path), "with its file")
    }

    /// Codex R1 (medium): Download pressed while the Remove's Undo is up is that Undo: the copy stays, the toast goes.
    func testDownloadDuringTheUndoKeepsTheCopyAndClosesTheToast() throws {
        let (model, item, store, recording, client) = try setUpDownload()
        let presenter = presenter()
        model.removeWithUndo(item, presenter: presenter)
        model.download(recording, client: client)
        XCTAssertNil(presenter.pendingUndo, "the toast is closed as an Undo")
        XCTAssertEqual(model.item(recording, client: client)?.state, .done, "the download is back as it was")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.file(item.fileName!).path), "with its file")
    }

    func testTheToastsEndDeletesTheFile() throws {
        let (model, item, store, _, _) = try setUpDownload()
        let presenter = presenter()
        model.removeWithUndo(item, presenter: presenter)
        presenter.commitPendingUndo()
        XCTAssertTrue(model.list(scope: item.scope).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(item.fileName!).path), "the file goes when the toast ends")
    }
}
