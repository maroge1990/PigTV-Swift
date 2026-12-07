import Foundation
import Observation
import CryptoKit

// iPad (and iPhone) offline downloads: a finished recording's playback file (the same MP4 the player streams,
// `recordings/{id}/playback` → `media.mp4`) downloaded to this device in a background URLSession, so it plays later with no
// network. Downloads go on over Wi-Fi only, carry on while the app is in the background or suspended, and resume after an
// interruption (the server answers with an ETag and Last-Modified and honours If-Range). Each download belongs to one
// server and account (its scope); Sign out deletes them all. The files live in Application Support (never purged by the
// system), excluded from backups.

/// What the player needs to play a downloaded recording.
nonisolated struct RecordingOfflineMedia: Sendable, Equatable {
    let file: URL
    let markers: [CommercialBreak]
    /// Opened from the Offline screen: ask the server nothing (no position, no saves).
    var offline = false
}

/// One downloaded (or downloading) recording, as saved in the manifest.
nonisolated struct RecordingDownload: Codable, Equatable, Identifiable, Sendable {
    enum State: String, Codable, Sendable {
        /// The server is preparing the file (`recordings/{id}/playback?async=1`).
        case preparing
        case downloading
        case failed
        case done
    }

    let recording: Recording
    /// `RecordingDownloadRules.scope`: the server and account it belongs to.
    let scope: String
    var state: State
    var received: Int64 = 0
    var expected: Int64 = 0
    var markers: [CommercialBreak] = []
    /// The file's name in the downloads folder once done.
    var fileName: String?
    /// Why it failed, in words for the viewer.
    var problem: String?
    /// An interrupted transfer that can carry on where it stopped (its resume data is saved beside the manifest).
    var resumable = false
    var added = Date()
    var finished: Date?

    var id: String { RecordingDownloadRules.key(scope: scope, id: recording.id) }
    var fraction: Double? { expected > 0 ? min(1, max(0, Double(received) / Double(expected))) : nil }
}

/// The pure rules (`RecordingDownloadsTests`).
nonisolated enum RecordingDownloadRules {
    /// Space left on the device after a download, so it never fills the iPad.
    static let reserveBytes: Int64 = 1_000_000_000

    /// A server and account: the same text whatever spelling of the address was typed (`ServerAddress` is canonical).
    static func scope(address: ServerAddress, accountID: Int) -> String { "\(address.url.absoluteString)|\(accountID)" }
    static func key(scope: String, id: Int) -> String { "\(scope)#\(id)" }
    /// The account a scope names (the Offline screen's player keeps that account's saved positions).
    static func accountID(scope: String) -> Int? { scope.split(separator: "|").last.flatMap { Int($0) } }
    /// Is `scope` one of this server's accounts?
    static func scope(_ scope: String, isOn address: ServerAddress) -> Bool { scope.hasPrefix("\(address.url.absoluteString)|") }

    /// A file name with nothing of the server or account in it.
    static func fileName(key: String, ext: String = "mp4") -> String {
        let hash = SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\(hash).\(ext)"
    }

    /// Only a finished recording can be downloaded.
    static func canDownload(_ recording: Recording) -> Bool { recording.status == "completed" }

    /// Room for `expected` bytes and the reserve. An unknown size (0) is allowed while the reserve is free.
    static func hasRoom(expected: Int64, available: Int64?) -> Bool {
        guard let available else { return true }
        return available - max(0, expected) >= reserveBytes
    }

    /// Only a whole file (200) or the rest of one (206) is kept.
    static func accepts(status: Int) -> Bool { status == 200 || status == 206 }

    /// The words for a refused answer.
    static func problem(status: Int) -> String {
        switch status {
        case 401, 403: "The server refused the download. Sign in again, then try again."
        case 404: "This recording is no longer on the server."
        case 409: "This recording isn’t finished yet."
        case 503: "The recordings folder isn’t responding. Try again later."
        default: "The server couldn’t send this recording. Try again."
        }
    }

    /// The break markers worth keeping: valid ad breaks in order (what the player skips).
    static func adBreaks(_ markers: [CommercialBreak]) -> [CommercialBreak] {
        markers.filter { $0.valid && $0.type == "ad" }.sorted { $0.startMs < $1.startMs }
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// The line under a download's title.
    static func status(_ item: RecordingDownload) -> String {
        switch item.state {
        case .preparing: return "Preparing on the server…"
        case .downloading:
            guard let fraction = item.fraction else { return "Downloading…" }
            return "Downloading \(Int((fraction * 100).rounded(.down)))% · \(bytes(item.received)) of \(bytes(item.expected))"
        case .failed: return item.problem ?? "Download stopped"
        case .done: return "Downloaded · \(bytes(item.received))"
        }
    }

    /// Newest first: in progress, then the downloaded ones by when they finished.
    static func ordered(_ items: [RecordingDownload]) -> [RecordingDownload] {
        items.sorted { a, b in
            let aActive = a.state != .done, bActive = b.state != .done
            if aActive != bActive { return aActive }
            return (a.finished ?? a.added) > (b.finished ?? b.added)
        }
    }

    /// After a relaunch: a download the system no longer has a task for stopped (resumable when its data was kept); one
    /// still being prepared lost its wait. Done and failed ones are as they were.
    static func reconciled(_ item: RecordingDownload, hasTask: Bool, hasResumeData: Bool) -> RecordingDownload {
        var item = item
        switch item.state {
        case .downloading where !hasTask, .preparing:
            item.state = .failed
            item.resumable = hasResumeData
            item.problem = hasResumeData ? "Paused. Tap to carry on." : "The download was interrupted. Try again."
        default: break
        }
        return item
    }
}

/// The manifest and files on disk (no networking: `RecordingDownloadsTests` uses a temporary folder).
nonisolated struct RecordingDownloadStore: Sendable {
    let folder: URL

    static var standard: RecordingDownloadStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RecordingDownloadStore(folder: base.appendingPathComponent("Downloads", isDirectory: true))
    }

    private var manifest: URL { folder.appendingPathComponent("manifest.json") }

    func prepare() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = folder
        try? url.setResourceValues(values)
    }

    func load() -> [RecordingDownload] {
        guard let data = try? Data(contentsOf: manifest) else { return [] }
        let decoder = JSONDecoder()
        return (try? decoder.decode([RecordingDownload].self, from: data)) ?? []
    }

    func save(_ items: [RecordingDownload]) {
        prepare()
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: manifest, options: .atomic)
    }

    func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    func resumeDataURL(key: String) -> URL { file(RecordingDownloadRules.fileName(key: key, ext: "resume")) }

    /// Moves a finished download into place (synchronously: the system deletes `location` when the delegate returns).
    func adopt(_ location: URL, key: String) throws -> (name: String, size: Int64) {
        prepare()
        let name = RecordingDownloadRules.fileName(key: key)
        let target = file(name)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: location, to: target)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = target
        try? url.setResourceValues(values)
        let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0
        return (name, size)
    }

    func remove(_ item: RecordingDownload) {
        if let name = item.fileName { try? FileManager.default.removeItem(at: file(name)) }
        try? FileManager.default.removeItem(at: resumeDataURL(key: item.id))
    }

    func saveResumeData(_ data: Data, key: String) {
        prepare()
        try? data.write(to: resumeDataURL(key: key), options: .atomic)
    }

    func resumeData(key: String) -> Data? { try? Data(contentsOf: resumeDataURL(key: key)) }
    func clearResumeData(key: String) { try? FileManager.default.removeItem(at: resumeDataURL(key: key)) }

    /// Free space for a download the viewer asked for (the "important" figure, which counts what iOS can clear).
    func availableBytes() -> Int64? {
        #if os(iOS)
        prepare()
        return (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        #else
        return nil // no downloads on the Apple TV
        #endif
    }
}

/// The app's downloads: one background URLSession for the life of the app (iOS reconnects it after a relaunch).
@MainActor
@Observable
final class RecordingDownloads {
    static let shared = RecordingDownloads()
    static let sessionIdentifier = "au.markrogers.PigTV.recording-downloads"

    /// By key (`RecordingDownloadRules.key`).
    private(set) var items: [String: RecordingDownload] = [:]

    @ObservationIgnored private let store: RecordingDownloadStore
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var preparing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var activated = false
    /// Given by the app delegate when iOS wakes the app for this session's events; called once they are handled.
    @ObservationIgnored var backgroundCompletion: (() -> Void)?

    init(store: RecordingDownloadStore = .standard) {
        self.store = store
        for item in store.load() { items[item.id] = item }
    }

    /// Reconnects the background session and its running tasks (at launch, and when iOS wakes the app for it).
    func activate() {
        guard !activated else { return }
        activated = true
        let session = makeSession()
        self.session = session
        session.getAllTasks { [weak self] all in
            guard let self else { return }
            let running = all.compactMap { task -> (String, URLSessionDownloadTask)? in
                guard let task = task as? URLSessionDownloadTask, let key = task.taskDescription else { return nil }
                return (key, task)
            }
            Task { @MainActor in self.reattach(running) }
        }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.allowsCellularAccess = false // a recording is gigabytes: Wi-Fi only
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        configuration.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: configuration, delegate: RecordingDownloadDelegate(owner: self, store: store), delegateQueue: nil)
    }

    private func reattach(_ running: [(String, URLSessionDownloadTask)]) {
        for (key, task) in running {
            if items[key]?.state == .downloading || items[key]?.state == .preparing {
                tasks[key] = task
                items[key]?.state = .downloading
            } else {
                task.cancel() // a download removed while the app was not running
            }
        }
        // A download started since launch (still being prepared, or its task just made) is left alone.
        for (key, item) in items where tasks[key] == nil && preparing[key] == nil {
            items[key] = RecordingDownloadRules.reconciled(item, hasTask: false, hasResumeData: store.resumeData(key: key) != nil)
        }
        save()
    }

    // MARK: Reading

    func list(scope: String) -> [RecordingDownload] {
        RecordingDownloadRules.ordered(items.values.filter { $0.scope == scope })
    }

    /// Every account's on one server (the Offline screen, where who is signed in is not known).
    func list(server address: ServerAddress) -> [RecordingDownload] {
        RecordingDownloadRules.ordered(items.values.filter { RecordingDownloadRules.scope($0.scope, isOn: address) })
    }

    func item(_ recording: Recording, client: APIClient) -> RecordingDownload? {
        guard let scope = Self.scope(client) else { return nil }
        return items[RecordingDownloadRules.key(scope: scope, id: recording.id)]
    }

    /// The media for a finished download whose file is still there.
    func media(_ item: RecordingDownload, offline: Bool = false) -> RecordingOfflineMedia? {
        guard item.state == .done, let name = item.fileName else { return nil }
        let file = store.file(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return RecordingOfflineMedia(file: file, markers: item.markers, offline: offline)
    }

    /// What Play uses for a finished recording downloaded to this device (nil: stream it as ever). Never on the Apple TV,
    /// which has no downloads.
    func media(for recording: Recording, client: APIClient) -> RecordingOfflineMedia? {
        #if os(iOS)
        item(recording, client: client).flatMap { media($0) }
        #else
        nil
        #endif
    }

    static func scope(_ client: APIClient) -> String? {
        client.accountID.map { RecordingDownloadRules.scope(address: client.address, accountID: $0) }
    }

    // MARK: Changing

    /// Starts (or restarts) a download: the server prepares the file, then the transfer runs in the background.
    func download(_ recording: Recording, client: APIClient) {
        activate()
        guard RecordingDownloadRules.canDownload(recording), let scope = Self.scope(client) else { return }
        let key = RecordingDownloadRules.key(scope: scope, id: recording.id)
        if let existing = items[key], existing.state != .failed { return }
        if let existing = items[key], existing.resumable, let data = store.resumeData(key: key), let session {
            store.clearResumeData(key: key)
            var item = existing
            item.state = .downloading
            item.problem = nil
            item.resumable = false
            items[key] = item
            save()
            start(session.downloadTask(withResumeData: data), key: key, expected: item.expected)
            return
        }
        let expected = Int64(recording.file_size_bytes ?? 0)
        var item = RecordingDownload(recording: recording, scope: scope, state: .preparing, expected: expected)
        guard RecordingDownloadRules.hasRoom(expected: expected, available: store.availableBytes()) else {
            item.state = .failed
            item.problem = "Not enough space on this device: it needs \(RecordingDownloadRules.bytes(expected + RecordingDownloadRules.reserveBytes)) free."
            items[key] = item
            save()
            return
        }
        items[key] = item
        save()
        preparing[key]?.cancel()
        preparing[key] = Task { [weak self] in
            do {
                // The same preparation as Play (async=1, polled), then the markers (a nicety: a failure keeps none).
                let playback = try await client.recordingPlayback(id: recording.id)
                let markers: RecordingMarkers? = try? await client.request("recordings/\(recording.id)/markers")
                try Task.checkCancellation()
                let request = try client.recordingDownloadRequest(playback.url)
                guard let self, self.items[key]?.state == .preparing, let session = self.session else { return }
                self.preparing[key] = nil
                self.items[key]?.markers = RecordingDownloadRules.adBreaks(markers?.markers ?? [])
                self.items[key]?.state = .downloading
                self.save()
                self.start(session.downloadTask(with: request), key: key, expected: expected)
            } catch {
                guard let self, !Task.isCancelled, self.items[key]?.state == .preparing else { return }
                self.preparing[key] = nil
                let fallback = "The server couldn’t prepare this recording. Try again."
                self.fail(key, UserMessage.text(for: error, otherwise: fallback) ?? fallback)
            }
        }
    }

    private func start(_ task: URLSessionDownloadTask, key: String, expected: Int64) {
        task.taskDescription = key
        if expected > 0 { task.countOfBytesClientExpectsToReceive = expected }
        tasks[key] = task
        task.resume()
    }

    /// Stops and deletes a download, whatever state it is in.
    func remove(_ item: RecordingDownload) {
        preparing.removeValue(forKey: item.id)?.cancel()
        tasks.removeValue(forKey: item.id)?.cancel()
        store.remove(item)
        items[item.id] = nil
        save()
    }

    /// Sign out: every download goes.
    func removeAll() {
        for item in Array(items.values) { remove(item) }
    }

    private func save() { store.save(Array(items.values)) }

    private func fail(_ key: String, _ problem: String, resumable: Bool = false) {
        guard items[key] != nil else { return }
        items[key]?.state = .failed
        items[key]?.problem = problem
        items[key]?.resumable = resumable
        save()
    }

    // MARK: The session's delegate (on the main actor)

    fileprivate func progressed(_ key: String, received: Int64, expected: Int64) {
        guard var item = items[key], item.state == .downloading else { return }
        let total = expected > 0 ? expected : item.expected
        // Redrawn at most every 0.5 % (a multi-gigabyte file reports thousands of times a second).
        if total > 0, item.expected == total, abs(Double(received - item.received)) < Double(total) / 200, received < total { return }
        item.received = received
        item.expected = total
        items[key] = item
    }

    fileprivate func finished(_ key: String, name: String, size: Int64) {
        tasks[key] = nil
        store.clearResumeData(key: key)
        guard var item = items[key] else { // removed meanwhile: the file goes too
            try? FileManager.default.removeItem(at: store.file(name))
            return
        }
        item.state = .done
        item.fileName = name
        item.received = size
        item.expected = size
        item.problem = nil
        item.resumable = false
        item.finished = Date()
        items[key] = item
        save()
    }

    fileprivate func refused(_ key: String, status: Int) {
        tasks[key] = nil
        fail(key, RecordingDownloadRules.problem(status: status))
    }

    fileprivate func stopped(_ key: String, error: Error, resumeData: Data?) {
        tasks[key] = nil
        guard items[key]?.state == .downloading else { return }
        if let resumeData {
            store.saveResumeData(resumeData, key: key)
            fail(key, "Paused: the connection to the server was lost. Tap to carry on.", resumable: true)
        } else {
            let fallback = "The download stopped. Try again."
            fail(key, UserMessage.text(for: error, otherwise: fallback) ?? fallback)
        }
    }

    fileprivate func eventsFinished() {
        backgroundCompletion?()
        backgroundCompletion = nil
    }
}

/// URLSession calls this on its own queue (Swift 6: nonisolated, hopping to the main actor). The finished file is moved
/// before returning, as the system deletes it then.
nonisolated final class RecordingDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private weak var owner: RecordingDownloads?
    private let store: RecordingDownloadStore

    @MainActor init(owner: RecordingDownloads, store: RecordingDownloadStore) {
        self.owner = owner
        self.store = store
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = downloadTask.taskDescription else { return }
        let owner = owner
        Task { @MainActor in owner?.progressed(key, received: totalBytesWritten, expected: totalBytesExpectedToWrite) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let owner = owner
        guard RecordingDownloadRules.accepts(status: status) else {
            Task { @MainActor in owner?.refused(key, status: status) }
            return
        }
        do {
            let (name, size) = try store.adopt(location, key: key)
            Task { @MainActor in owner?.finished(key, name: name, size: size) }
        } catch {
            Task { @MainActor in owner?.stopped(key, error: error, resumeData: nil) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled,
           nsError.userInfo[NSURLSessionDownloadTaskResumeData] == nil { return } // removed by the viewer
        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let owner = owner, failure: Error = error
        Task { @MainActor in owner?.stopped(key, error: failure, resumeData: resumeData) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let owner = owner
        Task { @MainActor in owner?.eventsFinished() }
    }
}
