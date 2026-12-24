import Foundation
import Observation
import CryptoKit
import PigBase
import PigShared
import SportCore

// iPad (and iPhone) offline downloads: a finished recording's playback file (the same MP4 the player streams,
// `recordings/{id}/playback` → `media.mp4`) downloaded to this device in a background URLSession, so it plays later with no
// network. Downloads go on over Wi-Fi only, carry on while the app is in the background or suspended, and resume after an
// interruption (the server answers with a strong ETag and honours If-Range). Each download belongs to one server and
// account (its scope); only the signed-in account's are shown, offline too (the owner, kept beside the saved sign-in), a
// different account signing in removes the others', and Sign out deletes everything. The same server at another address
// (#645, `ServerInfo.serverId`) is the same account's still; where the app cannot tell, the files are kept and not shown.
// The files live in Application Support (never purged by the system), excluded from backups.
//
// Every transfer is an attempt with its own id (in the task's description and the manifest) and its own file name, so a
// late callback of an attempt that was removed or replaced never touches the current one (Codex review of 412, H1).

/// What the player needs to play a downloaded recording.
nonisolated package struct RecordingOfflineMedia: Sendable, Equatable {
    package let file: URL
    package let markers: [CommercialBreak]
    /// Opened from the Offline screen: ask the server nothing (no position, no saves); the position is kept for the next
    /// signed-in play to send (`RecordingResume.offlineKey`).
    package var offline = false
}

/// One downloaded (or downloading) recording, as saved in the manifest.
nonisolated package struct RecordingDownload: Codable, Equatable, Identifiable, Sendable {
    package enum State: String, Codable, Sendable {
        /// The server is preparing the file (`recordings/{id}/playback?async=1`).
        case preparing
        case downloading
        case failed
        case done
    }

    package let recording: Recording
    /// `RecordingDownloadRules.scope`: the server and account it belongs to.
    package let scope: String
    package var state: State
    package var received: Int64 = 0
    package var expected: Int64 = 0
    package var markers: [CommercialBreak] = []
    /// The current attempt: only its callbacks change this entry, and its file is `RecordingDownloadRules.fileName(key:attempt:)`.
    package var attempt = UUID().uuidString
    /// The file's name in the downloads folder once done.
    package var fileName: String?
    /// Why it failed, in words for the viewer.
    package var problem: String?
    /// An interrupted transfer that can carry on where it stopped (its resume data is saved beside the manifest).
    package var resumable = false
    package var added = Date()
    package var finished: Date?

    package var id: String { RecordingDownloadRules.key(scope: scope, id: recording.id) }
    package var fraction: Double? { expected > 0 ? min(1, max(0, Double(received) / Double(expected))) : nil }
}

/// The pure rules (`RecordingDownloadsTests`).
nonisolated package enum RecordingDownloadRules {
    /// Space left on the device after a download, so it never fills the iPad.
    package static let reserveBytes: Int64 = 1_000_000_000

    /// A server and account: the same text whatever spelling of the address was typed (`ServerAddress` is canonical).
    package static func scope(address: ServerAddress, accountID: Int) -> String { "\(address.url.absoluteString)|\(accountID)" }
    package static func key(scope: String, id: Int) -> String { "\(scope)#\(id)" }
    /// The account scope a key names (everything before its last "#").
    package static func scope(key: String) -> String? { key.lastIndex(of: "#").map { String(key[..<$0]) } }
    /// The account a scope names (the Offline screen's player keeps that account's saved positions).
    package static func accountID(scope: String) -> Int? { scope.split(separator: "|").last.flatMap { Int($0) } }
    /// The server's address a scope names (everything before its last "|").
    package static func address(scope: String) -> String? { scope.lastIndex(of: "|").map { String(scope[..<$0]) } }

    package enum Kinship: Equatable, Sendable {
        /// The same account of the same server.
        case same
        /// Another account: its downloads go.
        case other
        /// The same account number at another address, not known to be the same account of the same server: kept, never shown.
        case unknown
    }

    /// Who a scope's account is at any address (server 4.24.0): the server's id and the username together. The number alone
    /// is not enough: two copies of a server have one id and can give a number to different people.
    package static func identity(serverID: String?, username: String?) -> String? {
        guard let serverID, let username, !serverID.isEmpty, !username.isEmpty else { return nil }
        return "\(serverID)|\(username)"
    }

    /// #645: how two scopes are related. `identities`: what each scope's last sign-in gave. Equal ones (and account numbers)
    /// are the same account; different ones prove nothing (one may be from before a backup was restored), so they delete
    /// nothing.
    package static func kinship(_ a: String, _ b: String, identities: [String: String]) -> Kinship {
        if a == b { return .same }
        guard let account = accountID(scope: a), account == accountID(scope: b) else { return .other }
        guard let mine = identities[a], mine == identities[b] else { return .unknown }
        return .same
    }

    /// The same recording, not only the same number: a copy of a server has its id, and goes on to number its own.
    package static func isSame(_ a: Recording, _ b: Recording) -> Bool {
        a.id == b.id && a.title == b.title && a.started_at == b.started_at
    }

    /// Is `scope` one of this server's accounts?
    package static func scope(_ scope: String, isOn address: ServerAddress) -> Bool { scope.hasPrefix("\(address.url.absoluteString)|") }

    /// A file name with nothing of the server or account in it, one per attempt.
    package static func fileName(key: String, attempt: String, ext: String = "mp4") -> String {
        let hash = SHA256.hash(data: Data("\(key)|\(attempt)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\(hash).\(ext)"
    }

    /// A task's description: which download and which attempt it is.
    package static func taskDescription(key: String, attempt: String) -> String { "\(attempt)\n\(key)" }
    package static func parse(taskDescription: String?) -> (key: String, attempt: String)? {
        guard let parts = taskDescription?.split(separator: "\n", maxSplits: 1), parts.count == 2 else { return nil }
        return (String(parts[1]), String(parts[0]))
    }

    /// Only a finished recording can be downloaded.
    package static func canDownload(_ recording: Recording) -> Bool { recording.status == "completed" }

    /// Room for `expected` bytes and the reserve. An unknown size (0) is allowed while the reserve is free.
    package static func hasRoom(expected: Int64, available: Int64?) -> Bool {
        guard let available else { return true }
        return available - max(0, expected) >= reserveBytes
    }

    /// A paused download carrying on: a new attempt, counted from zero until the transfer reports where it carried on, so
    /// the whole file stays reserved meanwhile (Codex round 8 of #374: the server may start it again from the beginning).
    package static func resumed(_ item: RecordingDownload) -> RecordingDownload {
        var item = item
        item.attempt = UUID().uuidString
        item.state = .downloading
        item.received = 0
        item.problem = nil
        item.resumable = false
        return item
    }

    /// The bytes the other downloads still to land will take (Codex round 5 of #374): what is being prepared or
    /// downloaded, less what has arrived. A new or resumed download needs room for these too.
    package static func committed(_ items: [RecordingDownload], excluding key: String) -> Int64 {
        items.filter { $0.id != key && ($0.state == .preparing || $0.state == .downloading) }
            .reduce(0) { $0 + max(0, $1.expected - $1.received) }
    }

    /// Only a whole file (200) or the rest of one (206) is kept.
    package static func accepts(status: Int) -> Bool { status == 200 || status == 206 }

    /// The answer is the recording asked for (Codex review of 412, M5): a 200/206 from the very URL requested, query and all (redirects are
    /// refused; this checks again), an MP4 by its type, and an MP4 by its first box (`ftyp`). A proxy's sign-in page is not.
    package static func acceptsAnswer(status: Int, mimeType: String?, answered: URL?, requested: URL?, header: Data) -> Bool {
        guard accepts(status: status), let answered, let requested,
              answered.scheme == requested.scheme, answered.host == requested.host, answered.port == requested.port,
              answered.path == requested.path, answered.query == requested.query, answered.user == requested.user
        else { return false } // the whole URL, query too: a redirect to another file at the same path is not this one (Codex final check of 419, M5)
        if let mimeType, !["video/mp4", "application/octet-stream"].contains(mimeType.lowercased()) { return false }
        return header.count >= 8 && header.subdata(in: 4..<8) == Data("ftyp".utf8)
    }

    /// The words for a refused answer.
    package static func problem(status: Int) -> String {
        switch status {
        case 401, 403: "The server refused the download. Sign in again, then try again."
        case 404: "This recording is no longer on the server."
        case 409: "This recording isn’t finished yet."
        case 503: "The recordings folder isn’t responding. Try again later."
        default: "The server couldn’t send this recording. Try again."
        }
    }

    /// The break markers worth keeping: valid ad breaks in order (what the player skips).
    package static func adBreaks(_ markers: [CommercialBreak]) -> [CommercialBreak] {
        markers.filter { $0.valid && $0.type == "ad" }.sorted { $0.startMs < $1.startMs }
    }

    package static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// The line under a download's title.
    package static func status(_ item: RecordingDownload) -> String {
        // A change that could not be saved (a removal: Codex round 6 of #374) says so, whatever the state.
        if item.state != .failed, let problem = item.problem { return problem }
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
    package static func ordered(_ items: [RecordingDownload]) -> [RecordingDownload] {
        items.sorted { a, b in
            let aActive = a.state != .done, bActive = b.state != .done
            if aActive != bActive { return aActive }
            return (a.finished ?? a.added) > (b.finished ?? b.added)
        }
    }

    /// After a relaunch: a download whose attempt's file is already in place finished (the manifest was not saved in
    /// time); one the system no longer has a task for stopped (resumable when its data was kept); one still being
    /// prepared lost its wait. Done and failed ones are as they were.
    package static func reconciled(_ item: RecordingDownload, hasTask: Bool, hasResumeData: Bool, fileSize: Int64? = nil) -> RecordingDownload {
        var item = item
        switch item.state {
        case .downloading where !hasTask, .preparing:
            if item.state == .downloading, let fileSize, fileSize > 0 {
                item.state = .done
                item.fileName = fileName(key: item.id, attempt: item.attempt)
                item.received = fileSize
                item.expected = fileSize
                item.finished = item.finished ?? Date()
                item.problem = nil
                item.resumable = false
                return item
            }
            item.state = .failed
            item.resumable = hasResumeData
            item.problem = hasResumeData ? "Paused. Tap to carry on." : "The download was interrupted. Try again."
        default: break
        }
        return item
    }
}

/// The manifest and files on disk (no networking: `RecordingDownloadsTests` uses a temporary folder).
nonisolated package struct RecordingDownloadStore: Sendable {
    package let folder: URL

    package static var standard: RecordingDownloadStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RecordingDownloadStore(folder: base.appendingPathComponent("Downloads", isDirectory: true))
    }

    private var manifest: URL { folder.appendingPathComponent("manifest.json") }

    package func prepare() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = folder
        try? url.setResourceValues(values)
    }

    package func load() -> [RecordingDownload] { read() ?? [] }

    /// The manifest: empty when there is none yet, nil when it is there but cannot be read (Codex round 7 of #374: then
    /// nothing may be reconciled, saved over or swept, or one bad read would delete every download).
    package func read() -> [RecordingDownload]? {
        let data: Data
        do { data = try Data(contentsOf: manifest) } catch {
            // Only a manifest that is surely not there is an empty list (Codex round 9 of #374): any other failure to read
            // it (no access yet, an I/O error) is an unreadable one, which nothing may save over or sweep.
            let code = (error as? CocoaError)?.code
            return code == .fileReadNoSuchFile || code == .fileNoSuchFile ? [] : nil
        }
        return try? JSONDecoder().decode([RecordingDownload].self, from: data)
    }

    /// True once the manifest is on disk (a transfer starts only then: Codex sign-off of 412, M3).
    @discardableResult
    package func save(_ items: [RecordingDownload]) -> Bool {
        prepare()
        guard let data = try? JSONEncoder().encode(items) else { return false }
        do { try data.write(to: manifest, options: .atomic); return true } catch { return false }
    }

    /// Every file in the folder that no entry names (the manifest, its files, its attempts' files and resume data are
    /// kept): what a callback that landed after Sign out or a removal, or a crash between a move and the manifest, left.
    package func sweep(keeping items: [RecordingDownload]) {
        var keep: Set<String> = ["manifest.json"]
        for item in items {
            if let name = item.fileName { keep.insert(name) }
            keep.insert(RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt))
            keep.insert(resumeDataURL(key: item.id).lastPathComponent)
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where !keep.contains(name) { try? FileManager.default.removeItem(at: file(name)) }
    }

    package func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    package func resumeDataURL(key: String) -> URL { file(RecordingDownloadRules.fileName(key: key, attempt: "resume", ext: "resume")) }

    package func size(_ name: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: file(name).path)[.size] as? NSNumber)?.int64Value
    }

    /// The first bytes of a finished transfer (its MP4 check).
    package static func header(_ url: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 12)) ?? Data()
    }

    /// Moves a finished attempt's file into place under its own name (synchronously: the system deletes `location` when the
    /// delegate returns).
    package func adopt(_ location: URL, name: String) throws -> Int64 {
        prepare()
        let target = file(name)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: location, to: target)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = target
        try? url.setResourceValues(values)
        return size(name) ?? 0
    }

    /// Deletes a download's files; true once none is left (Codex round 13 of #374: a deletion that fails is tried again).
    /// `keepResumeData`: a newer attempt of the same recording owns the resume data now.
    @discardableResult
    package func remove(_ item: RecordingDownload, keepResumeData: Bool = false) -> Bool {
        var urls = [file(RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt))]
        if let name = item.fileName { urls.append(file(name)) }
        if !keepResumeData { urls.append(resumeDataURL(key: item.id)) }
        var gone = true
        for url in urls {
            try? FileManager.default.removeItem(at: url)
            if FileManager.default.fileExists(atPath: url.path) { gone = false }
        }
        return gone
    }

    /// Sign out (Codex review of 412, M4): every file in the folder goes, the manifest too, whether it names them or not.
    package func removeEverything() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names { try? FileManager.default.removeItem(at: file(name)) }
        clearOutcomes()
        try? FileManager.default.removeItem(at: leftoversFolder)
    }

    package func saveResumeData(_ data: Data, key: String) {
        prepare()
        try? data.write(to: resumeDataURL(key: key), options: .atomic)
    }

    package func resumeData(key: String) -> Data? { try? Data(contentsOf: resumeDataURL(key: key)) }

    /// Outcomes the manifest missed (Codex sign-off of the #374 fixes, M3): one small file each, beside the downloads
    /// folder (not in it, so a sweep keeps them), written atomically so a true answer means it is on disk.
    package var outcomesFolder: URL { folder.deletingLastPathComponent().appendingPathComponent("\(folder.lastPathComponent).outcomes", isDirectory: true) }

    package func saveOutcome(_ item: RecordingDownload) -> Bool {
        guard let data = try? JSONEncoder().encode(item) else { return false }
        do {
            try FileManager.default.createDirectory(at: outcomesFolder, withIntermediateDirectories: true)
            let name = RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt, ext: "json")
            try data.write(to: outcomesFolder.appendingPathComponent(name), options: .atomic)
            return true
        } catch { return false }
    }

    package func outcomes() -> [RecordingDownload] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: outcomesFolder.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            (try? Data(contentsOf: outcomesFolder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(RecordingDownload.self, from: $0) }
        }
    }

    package func clearOutcomes() { try? FileManager.default.removeItem(at: outcomesFolder) }

    /// Files of a removed download still to delete (Codex round 15 of #374): one record each, beside the downloads folder
    /// (not cleared with the outcomes), until the files are gone, so a relaunch carries on deleting them.
    package var leftoversFolder: URL { folder.deletingLastPathComponent().appendingPathComponent("\(folder.lastPathComponent).leftovers", isDirectory: true) }
    private func leftoverURL(_ item: RecordingDownload) -> URL {
        leftoversFolder.appendingPathComponent(RecordingDownloadRules.fileName(key: item.id, attempt: item.attempt, ext: "leftover"))
    }

    package func saveLeftover(_ item: RecordingDownload) {
        guard let data = try? JSONEncoder().encode(item) else { return }
        try? FileManager.default.createDirectory(at: leftoversFolder, withIntermediateDirectories: true)
        try? data.write(to: leftoverURL(item), options: .atomic)
    }

    package func clearLeftover(_ item: RecordingDownload) { try? FileManager.default.removeItem(at: leftoverURL(item)) }

    package func savedLeftovers() -> [RecordingDownload] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: leftoversFolder.path)) ?? []
        return names.filter { $0.hasSuffix(".leftover") }.compactMap { name in
            (try? Data(contentsOf: leftoversFolder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(RecordingDownload.self, from: $0) }
        }
    }

    /// A removal the manifest missed (Codex round 4 of #374): so a relaunch never brings back an attempt that was removed.
    private struct Removal: Codable { let key: String; let attempt: String }

    package func saveRemoval(key: String, attempt: String) -> Bool {
        guard let data = try? JSONEncoder().encode(Removal(key: key, attempt: attempt)) else { return false }
        do {
            try FileManager.default.createDirectory(at: outcomesFolder, withIntermediateDirectories: true)
            let name = RecordingDownloadRules.fileName(key: key, attempt: attempt, ext: "removed")
            try data.write(to: outcomesFolder.appendingPathComponent(name), options: .atomic)
            return true
        } catch { return false }
    }

    package func removals() -> [(key: String, attempt: String)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: outcomesFolder.path)) ?? []
        return names.filter { $0.hasSuffix(".removed") }.compactMap { name in
            (try? Data(contentsOf: outcomesFolder.appendingPathComponent(name)))
                .flatMap { try? JSONDecoder().decode(Removal.self, from: $0) }.map { ($0.key, $0.attempt) }
        }
    }
    package func clearResumeData(key: String) { try? FileManager.default.removeItem(at: resumeDataURL(key: key)) }

    /// Free space for a download the viewer asked for (the "important" figure, which counts what iOS can clear).
    package func availableBytes() -> Int64? {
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
final package class RecordingDownloads {
    package static let shared = RecordingDownloads()
    package static let sessionIdentifier = "au.markrogers.PigTV.recording-downloads"
    /// C-AD: told of each download as it finishes, by its key.
    @ObservationIgnored package var onFinished: ((String) -> Void)?

    /// By key (`RecordingDownloadRules.key`).
    private(set) package var items: [String: RecordingDownload] = [:]
    /// The scope of the account signed in last on this device, and the saved credential it signed in with (a hash): the
    /// only downloads shown, offline only while the saved sign-in is still that one (Codex review of 412, H2).
    private(set) package var owner: String?
    @ObservationIgnored private var ownerCredential: String?
    /// #645: `RecordingDownloadRules.identity` of each scope, from its last sign-in that gave one.
    @ObservationIgnored private var identities: [String: String] = [:]

    @ObservationIgnored private let store: RecordingDownloadStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var preparing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var activated = false
    @ObservationIgnored private var backgroundCompletion: (() -> Void)?
    /// The session finished delivering before iOS handed over its completion handler (the session is reconnected at
    /// launch, before the app delegate is told): the handler is called as soon as it comes.
    @ObservationIgnored private var eventsDrained = false
    /// An outcome that neither the manifest nor the defaults took: iOS is not told the events are handled until a save
    /// holds it, or a few tries later (iOS suspends an app that never answers).
    private var uncommitted: Bool { !unwritten.isEmpty }
    /// Outcomes neither write held yet, by key: their attempt (each is written again on the next try).
    @ObservationIgnored private var unwritten: [String: String] = [:]
    /// Outcome files written since the last manifest save.
    @ObservationIgnored private var outcomesKept = false
    /// The manifest is there but could not be read: nothing is saved over it, reconciled or swept until Sign out.
    private(set) package var manifestUnreadable = false
    /// 1.17.0 (Q4): the downloads whose Remove waits on its Undo, by key (`removeWithUndo`): hidden, not yet removed.
    private(set) package var removing: Set<String> = []
    @ObservationIgnored package var commitRetryDelay: Duration = .seconds(1)
    package static let ownerKey = "pigtv.downloads.owner"
    package static let ownerCredentialKey = "pigtv.downloads.owner.credential"
    package static let identitiesKey = "pigtv.downloads.identities"

    package init(store: RecordingDownloadStore = .standard, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        owner = defaults.string(forKey: Self.ownerKey)
        ownerCredential = defaults.string(forKey: Self.ownerCredentialKey)
        identities = defaults.dictionary(forKey: Self.identitiesKey) as? [String: String] ?? [:]
        if !loadManifest() { retryManifestLater() }
    }

    /// Reads the manifest into `items`, with the outcomes it missed. False (and `manifestUnreadable`) when it is there but
    /// cannot be read: kept as it is, no outcome applied, nothing saved or swept.
    @discardableResult
    private func loadManifest() -> Bool {
        guard let loaded = store.read() else {
            manifestUnreadable = true
            return false
        }
        manifestUnreadable = false
        for item in loaded { items[item.id] = item }
        for item in store.savedLeftovers() { leftovers["\(item.id)#\(item.attempt)"] = item } // an earlier launch's
        // Outcomes the manifest missed (a finished, refused or stopped transfer whose manifest save failed: Codex final
        // check of 419, M3): each applies only to the attempt it belongs to, and they go once a manifest save holds them.
        let missed = store.outcomes()
        for outcome in missed where items[outcome.id]?.attempt == outcome.attempt { items[outcome.id] = outcome }
        let removed = store.removals()
        for (key, attempt) in removed where items[key]?.attempt == attempt {
            if let item = items[key], !store.remove(item) { keepLeftover(item) } // tried again, after a relaunch too
            items[key] = nil
        }
        if !missed.isEmpty || !removed.isEmpty {
            outcomesKept = true
            save()
        }
        // Another account's entries go after every load (Codex round 12 of #374: a retry kept only in memory dies with the
        // app); one whose removal cannot be saved yet is inert and tried again, as are files a replayed removal left.
        if !purgeOthers() || !leftovers.isEmpty { purgeOthersLater() }
        return true
    }

    /// Codex round 10 of #374: an unreadable manifest is read again while the app runs. Once it reads, the session's tasks
    /// are matched to it again (reattach): a transfer that finished meanwhile was kept under its attempt's own name
    /// (`adopt`), and becomes the download only if that attempt is still the current one; any other is swept.
    package func retryManifest() {
        guard manifestUnreadable, loadManifest() else { return }
        // Another account signed in while the list could not be read (Codex sign-off of round 10): its sign-in removed
        // nothing then, so the recovered entries that are not this account's go now, before anything is matched to them.
        // (loadManifest removed the other account's entries, or keeps trying: they are inert meanwhile, Codex round 11.)
        guard activated, let session else { return } // activate() matches them once it runs
        session.getAllTasks { [weak self] all in
            guard let self else { return }
            let running = all.compactMap { task -> (String, String, URLSessionDownloadTask)? in
                guard let task = task as? URLSessionDownloadTask,
                      let parsed = RecordingDownloadRules.parse(taskDescription: task.taskDescription) else { return nil }
                return (parsed.key, parsed.attempt, task)
            }
            Task { @MainActor in self.reattach(running) }
        }
    }

    @ObservationIgnored package var manifestRetryDelay: Duration = .seconds(5)
    @ObservationIgnored private var purging = false

    /// Is this entry the signed-in account's (or nobody signed in yet)?
    private func ours(_ item: RecordingDownload) -> Bool { owner == nil || kinship(item.scope) == .same }

    /// How a scope is related to the signed-in account's.
    private func kinship(_ scope: String) -> RecordingDownloadRules.Kinship {
        guard let owner else { return .unknown }
        return RecordingDownloadRules.kinship(scope, owner, identities: identities)
    }

    /// Removes every entry of another account; false while any removal could not be saved. #645: one that may be this
    /// account's, reached at another address, is kept; only its transfer stops.
    @discardableResult
    package func purgeOthers() -> Bool {
        var all = true
        for item in Array(items.values) where !ours(item) {
            let kept = kinship(item.scope) == .unknown
            // Its transfer stops at once, whether or not the removal can be saved yet (Codex round 13 of #374): it ran on
            // the other account's sign-in.
            let preparation = preparing.removeValue(forKey: item.id)
            preparation?.cancel()
            let transfer = tasks.removeValue(forKey: item.id)
            transfer?.cancel()
            if preparation != nil || transfer != nil || item.state == .preparing || item.state == .downloading {
                // Kept (removal not saved) it must not wait for a task that is gone: if its account signs in again, it can
                // be downloaded again (Codex round 14 of #374).
                items[item.id]?.state = .failed
                items[item.id]?.resumable = false
                items[item.id]?.problem = "The download was interrupted. Try again."
            }
            if kept {
                if items[item.id] != item { commit(item.id) }
                continue
            }
            if !remove(items[item.id] ?? item) { all = false }
        }
        return all
    }

    /// Files of removed downloads that could not be deleted yet, by key and attempt (Codex round 13 of #374).
    @ObservationIgnored private var leftovers: [String: RecordingDownload] = [:]

    /// A removed download's files that are still there: kept in memory and on disk, deleted again until they go.
    private func keepLeftover(_ item: RecordingDownload) {
        leftovers["\(item.id)#\(item.attempt)"] = item
        store.saveLeftover(item)
    }

    /// Deletes the leftovers' files again; true once none is left.
    private func cleanUp() -> Bool {
        for (slot, item) in leftovers where store.remove(item, keepResumeData: items[item.id] != nil) {
            leftovers[slot] = nil
            store.clearLeftover(item)
        }
        return leftovers.isEmpty
    }

    /// Tries again, until it holds, to remove other accounts' entries and to delete removed downloads' files.
    private func purgeOthersLater() {
        guard !purging else { return }
        purging = true
        Task { @MainActor [weak self] in
            while true {
                guard let delay = self?.manifestRetryDelay else { return }
                try? await Task.sleep(for: delay)
                guard let model = self else { return }
                // Both every time (Codex round 14 of #374): deleting a leftover can free the room a removal needs.
                let purged = model.purgeOthers()
                let cleaned = model.cleanUp()
                if purged && cleaned { model.purging = false; return }
            }
        }
    }
    @ObservationIgnored private var manifestRetrying = false

    private func retryManifestLater() {
        guard manifestUnreadable, !manifestRetrying else { return }
        manifestRetrying = true
        Task { @MainActor [weak self] in
            while true {
                guard let delay = self?.manifestRetryDelay else { return }
                try? await Task.sleep(for: delay)
                guard let model = self else { return }
                model.retryManifest()
                if !model.manifestUnreadable { model.manifestRetrying = false; return }
            }
        }
    }

    /// Reconnects the background session and its running tasks (at launch, and when iOS wakes the app for it).
    package func activate() {
        guard !activated else { return }
        activated = true
        let session = makeSession()
        self.session = session
        session.getAllTasks { [weak self] all in
            guard let self else { return }
            let running = all.compactMap { task -> (String, String, URLSessionDownloadTask)? in
                guard let task = task as? URLSessionDownloadTask,
                      let parsed = RecordingDownloadRules.parse(taskDescription: task.taskDescription) else { return nil }
                return (parsed.key, parsed.attempt, task)
            }
            Task { @MainActor in self.reattach(running) }
        }
    }

    /// iOS woke the app for this session's events: `handler` is called once they are all handled and saved.
    package func handleBackgroundEvents(_ handler: @escaping () -> Void) {
        if eventsDrained {
            eventsDrained = false
            handler()
        } else {
            backgroundCompletion = handler
        }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.allowsCellularAccess = false // a recording is gigabytes: Wi-Fi only
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        configuration.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: configuration, delegate: RecordingDownloadDelegate(owner: self), delegateQueue: nil)
    }

    /// Does a key name the signed-in account?
    private func isOurs(key: String) -> Bool { RecordingDownloadRules.scope(key: key).map { kinship($0) == .same } ?? false }

    package func reattach(_ running: [(String, String, URLSessionDownloadTask)]) {
        // Another account's transfer stops whatever the list says, even while it cannot be read (Codex round 14 of #374):
        // its key names its account, and it ran on that account's sign-in.
        let theirs = { (key: String) in self.owner != nil && !self.isOurs(key: key) }
        for (key, _, task) in running where theirs(key) { task.cancel() }
        guard !manifestUnreadable else { return } // its transfers, files and outcomes are left as they are
        for (key, attempt, task) in running where !theirs(key) {
            // A transfer whose file was already kept under its attempt's name (it finished while the list could not be
            // read: Codex sign-off of round 10) is done, whatever the session's snapshot still says: the reconcile below.
            if store.size(RecordingDownloadRules.fileName(key: key, attempt: attempt)) ?? 0 > 0 { continue }
            if let item = items[key], ours(item), item.attempt == attempt, item.state == .downloading || item.state == .preparing {
                tasks[key] = task
                items[key]?.state = .downloading
            } else {
                task.cancel() // removed, or replaced by a newer attempt, while the app was not running
            }
        }
        // A download started since launch (still being prepared, or its task just made) is left alone.
        for (key, item) in items where tasks[key] == nil && preparing[key] == nil && ours(item) {
            items[key] = RecordingDownloadRules.reconciled(
                item, hasTask: false, hasResumeData: store.resumeData(key: key) != nil,
                fileSize: store.size(RecordingDownloadRules.fileName(key: key, attempt: item.attempt)))
        }
        save()
        store.sweep(keeping: Array(items.values)) // files nothing names (Codex sign-off of 412, M4)
    }

    // MARK: Reading

    package func list(scope: String) -> [RecordingDownload] {
        let theirs = items.values.filter {
            RecordingDownloadRules.kinship($0.scope, scope, identities: identities) == .same && !removing.contains($0.id)
        }
        // #645: a recording finished at one address and stopped at another is there: only the finished one is listed.
        return RecordingDownloadRules.ordered(theirs.filter { item in
            item.state != .failed || !theirs.contains { $0.state == .done && RecordingDownloadRules.isSame($0.recording, item.recording) }
        })
    }

    /// #645: may this listed download be downloaded again, or its position sent, with `client`? One made at another address
    /// only when `recordings` (the server's own) has it: a copy of a server has its id, and numbers its own.
    package func matches(_ item: RecordingDownload, client: APIClient, recordings: [Recording]) -> Bool {
        item.scope == Self.scope(client)
            || recordings.contains { RecordingDownloadRules.isSame($0, item.recording) }
    }

    /// The Offline screen: the downloads of the account signed in last, when it is on this server and the saved sign-in
    /// (`credential`: `APIClient.fingerprint` of the saved token) is still the one it signed in with; nobody else's.
    package func list(server address: ServerAddress, credential: String?) -> [RecordingDownload] {
        guard let owner, RecordingDownloadRules.scope(owner, isOn: address), let credential, credential == ownerCredential else { return [] }
        return list(scope: owner)
    }

    package func item(_ recording: Recording, client: APIClient) -> RecordingDownload? {
        guard let key = self.key(recording, client: client) else { return nil }
        return removing.contains(key) ? nil : items[key]
    }

    /// The key a recording's download has, or would get. #645: one made at another address of this server is this
    /// recording's too, unless this address has one of its own (a finished one counts first).
    private func key(_ recording: Recording, client: APIClient) -> String? {
        guard let scope = Self.scope(client) else { return nil }
        let own = RecordingDownloadRules.key(scope: scope, id: recording.id)
        if items[own]?.state == .done { return own }
        let elsewhere = items.values.filter {
            $0.scope != scope && RecordingDownloadRules.isSame($0.recording, recording)
                && RecordingDownloadRules.kinship($0.scope, scope, identities: identities) == .same
        }.sorted { $0.id < $1.id }
        if let done = elsewhere.first(where: { $0.state == .done }) { return done.id }
        return items[own] == nil ? elsewhere.first?.id ?? own : own
    }

    /// The media for a finished download whose file is still there.
    package func media(_ item: RecordingDownload, offline: Bool = false) -> RecordingOfflineMedia? {
        guard item.state == .done, let name = item.fileName else { return nil }
        let file = store.file(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return RecordingOfflineMedia(file: file, markers: item.markers, offline: offline)
    }

    /// What Play uses for a finished recording downloaded to this device (nil: stream it as ever). Never on the Apple TV,
    /// which has no downloads.
    package func media(for recording: Recording, client: APIClient) -> RecordingOfflineMedia? {
        #if os(iOS)
        item(recording, client: client).flatMap { media($0) }
        #else
        nil
        #endif
    }

    package static func scope(_ client: APIClient) -> String? {
        client.accountID.map { RecordingDownloadRules.scope(address: client.address, accountID: $0) }
    }

    // MARK: Changing

    /// A sign-in finished (restored, typed or paired): its account owns the downloads from now on; any other account's
    /// (the saved sign-in was replaced without Sign out) are removed.
    package func signedIn(_ client: APIClient, username: String? = nil) {
        guard let scope = Self.scope(client) else { return }
        if let identity = RecordingDownloadRules.identity(serverID: client.info?.serverId, username: username), identities[scope] != identity {
            identities[scope] = identity
            defaults.set(identities, forKey: Self.identitiesKey)
        }
        owner = scope
        ownerCredential = client.credentialFingerprint
        defaults.set(scope, forKey: Self.ownerKey)
        defaults.set(ownerCredential, forKey: Self.ownerCredentialKey)
        if !purgeOthers() { purgeOthersLater() }
        cancelOthersTransfers()
    }

    /// Cancels every transfer of the session that names another account (Codex round 14 of #374: with the list unreadable
    /// no entry names them, but their descriptions do).
    private func cancelOthersTransfers() {
        guard let session else { return }
        session.getAllTasks { [weak self] all in
            Task { @MainActor in self?.cancelTheirs(all) }
        }
    }

    /// Cancels the tasks that name another account than the one signed in now (Codex round 15 of #374: read when the scan
    /// is applied, so an older scan never cancels a newer account's download).
    package func cancelTheirs(_ all: [URLSessionTask]) {
        guard owner != nil else { return }
        for task in all {
            guard let parsed = RecordingDownloadRules.parse(taskDescription: task.taskDescription),
                  !isOurs(key: parsed.key) else { continue }
            task.cancel()
        }
    }

    /// May this recording's download start (or start again)? Not while it is there or on its way. #645: one that stopped at
    /// this server's other address goes first, as its resume data asks there: it starts again at this one.
    package func mayStart(_ recording: Recording, client: APIClient) -> Bool {
        guard let key = self.key(recording, client: client), let existing = items[key] else { return true }
        guard existing.state == .failed else { return false }
        return existing.scope == Self.scope(client) || remove(existing)
    }

    /// Starts (or restarts) a download: the server prepares the file, then the transfer runs in the background.
    package func download(_ recording: Recording, client: APIClient) {
        // An unreadable list takes no new download: nothing could be saved, so nothing is asked of the server either.
        guard !manifestUnreadable else { return }
        // 1.17.0 (Q4, Codex R1 medium): Download pressed while that download's Remove waits on its Undo is that Undo: the
        // copy on the device is kept (never deleted before a replacement exists) and the toast goes.
        if let key = self.key(recording, client: client) {
            if removing.contains(key), items[key] != nil {
                restore(key)
                return
            }
        }
        activate()
        guard RecordingDownloadRules.canDownload(recording), let scope = Self.scope(client), let session else { return }
        if owner != scope || ownerCredential != client.credentialFingerprint { signedIn(client) }
        guard mayStart(recording, client: client) else { return }
        let key = RecordingDownloadRules.key(scope: scope, id: recording.id)
        if let existing = items[key], existing.resumable, let data = store.resumeData(key: key) {
            // Room for the whole file (Codex round 6 of #374): a resume the server cannot honour starts again from zero.
            let left = max(0, existing.expected) + RecordingDownloadRules.committed(Array(items.values), excluding: key)
            guard RecordingDownloadRules.hasRoom(expected: left, available: store.availableBytes()) else {
                fail(key, "Not enough space on this device to carry on. Free some space, then try again.", resumable: true)
                return
            }
            let item = RecordingDownloadRules.resumed(existing)
            items[key] = item
            // The resume data stays until the new attempt is saved and started (Codex round 9 of #374).
            guard save() else {
                fail(key, "This device couldn’t save the download. Free some space, then try again.", resumable: true)
                return
            }
            start(session.downloadTask(withResumeData: data), key: key, attempt: item.attempt, expected: item.expected)
            store.clearResumeData(key: key)
            return
        }
        if let existing = items[key] { store.remove(existing) } // a failed attempt's leftovers
        let expected = Int64(recording.file_size_bytes ?? 0)
        var item = RecordingDownload(recording: recording, scope: scope, state: .preparing, expected: expected)
        let others = RecordingDownloadRules.committed(Array(items.values), excluding: key)
        guard RecordingDownloadRules.hasRoom(expected: expected + others, available: store.availableBytes()) else {
            item.state = .failed
            item.problem = "Not enough space on this device: it needs \(RecordingDownloadRules.bytes(expected + RecordingDownloadRules.reserveBytes)) free."
            items[key] = item
            save()
            return
        }
        items[key] = item
        save()
        let attempt = item.attempt
        preparing[key]?.cancel()
        preparing[key] = Task { [weak self] in
            do {
                // The same preparation as Play (async=1, polled), then the markers (a nicety: a failure keeps none).
                let playback = try await client.recordingPlayback(id: recording.id)
                let markers: RecordingMarkers? = try? await client.request("recordings/\(recording.id)/markers")
                try Task.checkCancellation()
                let request = try client.recordingDownloadRequest(playback.url)
                // A background transfer follows redirects without asking (Codex round 5 of #374): the server must answer
                // the download address itself, checked first by a request that never follows one.
                guard let size = await client.answersDirectly(request) else {
                    throw PigTVError.message("The server sent this download somewhere else, so it wasn’t started.")
                }
                try Task.checkCancellation()
                // Still this account's (Codex round 13 of #374: an account switch during the preparation stops it).
                guard let self, self.current(key, attempt), self.items[key]?.state == .preparing,
                      let session = self.session else { return }
                // The real size, from the server's answer (Codex round 6 of #374): room for it and for the other downloads
                // still to land, checked before the transfer starts (iOS may run all of it while the app is suspended).
                let total = size > 0 ? size : expected
                let others = RecordingDownloadRules.committed(Array(self.items.values), excluding: key)
                guard RecordingDownloadRules.hasRoom(expected: total + others, available: self.store.availableBytes()) else {
                    self.preparing[key] = nil
                    self.fail(key, "Not enough space on this device: it needs \(RecordingDownloadRules.bytes(total + others + RecordingDownloadRules.reserveBytes)) free.")
                    return
                }
                self.items[key]?.expected = total
                self.preparing[key] = nil
                self.items[key]?.markers = RecordingDownloadRules.adBreaks(markers?.markers ?? [])
                self.items[key]?.state = .downloading
                guard self.save() else { // never a transfer the manifest does not know about
                    self.fail(key, "This device couldn’t save the download. Free some space, then try again.")
                    return
                }
                self.start(session.downloadTask(with: request), key: key, attempt: attempt, expected: total)
            } catch {
                guard let self, !Task.isCancelled, self.items[key]?.attempt == attempt, self.items[key]?.state == .preparing else { return }
                self.preparing[key] = nil
                let fallback = "The server couldn’t prepare this recording. Try again."
                self.fail(key, UserMessage.text(for: error, otherwise: fallback) ?? fallback)
            }
        }
    }

    private func start(_ task: URLSessionDownloadTask, key: String, attempt: String, expected: Int64) {
        task.taskDescription = RecordingDownloadRules.taskDescription(key: key, attempt: attempt)
        if expected > 0 { task.countOfBytesClientExpectsToReceive = expected }
        tasks[key] = task
        task.resume()
    }

    /// Stops and deletes a download. The removal is on disk before anything goes (Codex rounds 4 and 5 of #374): in the
    /// manifest, else in its own record; when neither can be written, nothing is removed and it says so (false).
    @discardableResult
    package func remove(_ item: RecordingDownload) -> Bool {
        let current = items[item.id] ?? item
        items[item.id] = nil
        if !save() {
            guard store.saveRemoval(key: current.id, attempt: current.attempt) else {
                var kept = current
                kept.problem = "This device couldn’t save the change. Free some space, then try again."
                items[item.id] = kept
                return false
            }
            outcomesKept = true
        }
        preparing.removeValue(forKey: item.id)?.cancel()
        tasks.removeValue(forKey: item.id)?.cancel()
        unwritten[item.id] = nil
        if !store.remove(current) { // removed, but a file is still there: deleted again until it goes
            keepLeftover(current)
            purgeOthersLater()
        }
        return true
    }

    /// 1.17.0 (Q4, iPad): Remove download acts at once with Undo, no question. The download is hidden at once (from every
    /// list, its card's button and Play, which streams meanwhile) and removed when the toast ends (10 s, or the app goes
    /// to the background); Undo shows it again, file and all. Stopping a download in progress is not this (it is at once).
    package func removeWithUndo(_ item: RecordingDownload, presenter: AppPresenter) {
        let key = item.id
        guard items[key] != nil, removing.insert(key).inserted else { return }
        undoPresenter = presenter
        PigHaptic.play(.delete)
        presenter.offerUndo(Self.removedWords(item), key: "download:\(key)", undone: { [weak self] in
            self?.removing.remove(key)
        }) { [weak self] in
            // Gone meanwhile (Sign out, Download pressed again, another removal): nothing left to do.
            guard let self, self.removing.remove(key) != nil, let current = self.items[key] else { return }
            self.remove(current)
        }
    }

    /// The presenter of the last removal's toast, so a Download pressed meanwhile can close it as an Undo.
    @ObservationIgnored private weak var undoPresenter: AppPresenter?

    /// A removal waiting on its Undo is taken back: through the toast when it is that removal's, else directly.
    private func restore(_ key: String) {
        if let presenter = undoPresenter, presenter.pendingUndo?.key == "download:\(key)" { presenter.undoPending() }
        removing.remove(key)
    }

    /// The Undo toast's words: "Download removed: The Chase".
    nonisolated package static func removedWords(_ item: RecordingDownload) -> String { "Download removed: \(item.recording.title)" }

    /// Sign out: every download goes, and every file in the folder with them; the owner is forgotten.
    package func removeAll() {
        removing = []
        for task in preparing.values { task.cancel() }
        for task in tasks.values { task.cancel() }
        preparing = [:]
        tasks = [:]
        items = [:]
        unwritten = [:]
        manifestUnreadable = false // Sign out: everything goes, the unreadable manifest too
        store.removeEverything()
        save()
        owner = nil
        ownerCredential = nil
        defaults.removeObject(forKey: Self.ownerKey)
        defaults.removeObject(forKey: Self.ownerCredentialKey)
        identities = [:]
        defaults.removeObject(forKey: Self.identitiesKey)
    }

    /// The manifest saved; once it is, every outcome kept beside it is in it, and they go.
    @discardableResult
    private func save() -> Bool {
        guard !manifestUnreadable, store.save(Array(items.values)) else { return false }
        if outcomesKept { store.clearOutcomes(); outcomesKept = false }
        return true
    }

    /// A transfer's outcome on disk: in the manifest, else in its own outcome file (Codex final check of 419, M3). False
    /// only when neither write succeeded.
    @discardableResult
    private func commit(_ key: String) -> Bool {
        if save() { unwritten = [:]; return true }
        guard let item = items[key], store.saveOutcome(item) else {
            if let attempt = items[key]?.attempt { unwritten[key] = attempt }
            return false
        }
        unwritten[key] = nil
        outcomesKept = true
        return true
    }

    /// One more try for every outcome not yet on disk: the manifest, else each one's own file (Codex round 4 of #374).
    private func writeAgain() {
        if save() { unwritten = [:]; return }
        for (key, attempt) in unwritten {
            guard let item = items[key], item.attempt == attempt else { unwritten[key] = nil; continue }
            if store.saveOutcome(item) { unwritten[key] = nil; outcomesKept = true }
        }
    }

    private func fail(_ key: String, _ problem: String, resumable: Bool = false) {
        guard items[key] != nil else { return }
        items[key]?.state = .failed
        items[key]?.problem = problem
        items[key]?.resumable = resumable
        commit(key)
    }

    /// Is this callback the current attempt's?
    private func current(_ key: String, _ attempt: String) -> Bool {
        guard let item = items[key] else { return false }
        return item.attempt == attempt && ours(item)
    }

    // MARK: The session's delegate (on the main actor)

    package func progressed(_ key: String, attempt: String, received: Int64, expected: Int64) {
        guard current(key, attempt), var item = items[key], item.state == .downloading else { return }
        let total = expected > 0 ? expected : item.expected
        // The real size, once the server says it: more than was allowed for, and no room for the rest, stops it.
        if total > item.expected,
           !RecordingDownloadRules.hasRoom(expected: total - received + RecordingDownloadRules.committed(Array(items.values), excluding: key),
                                           available: store.availableBytes()) {
            tasks.removeValue(forKey: key)?.cancel()
            fail(key, "Not enough space on this device: it needs \(RecordingDownloadRules.bytes(total - received + RecordingDownloadRules.reserveBytes)) free.")
            return
        }
        // Redrawn at most every 0.5 % (a multi-gigabyte file reports thousands of times a second).
        if total > 0, item.expected == total, abs(Double(received - item.received)) < Double(total) / 200, received < total { return }
        item.received = received
        item.expected = total
        items[key] = item
    }

    /// A finished transfer of the current attempt is moved into place and recorded in one step on the main actor, so it is
    /// never moved after Sign out or a removal (Codex sign-off of 412, M4); one no longer current is left for the system to
    /// delete. Synchronous: the system deletes `location` when the delegate returns.
    package func adopt(_ location: URL, key: String, attempt: String) {
        // Codex round 10 of #374: the manifest could not be read, so no attempt can be told current yet. The checked file is
        // kept under its attempt's own name (the system would delete it); the next read of the manifest decides.
        if manifestUnreadable {
            _ = try? store.adopt(location, name: RecordingDownloadRules.fileName(key: key, attempt: attempt))
            retryManifest()
            retryManifestLater()
            return
        }
        guard current(key, attempt), items[key]?.state == .downloading else { return }
        let name = RecordingDownloadRules.fileName(key: key, attempt: attempt)
        do {
            finished(key, attempt: attempt, name: name, size: try store.adopt(location, name: name))
        } catch {
            stopped(key, attempt: attempt, error: error, resumeData: nil)
        }
    }

    /// The attempt's file is in place under its own name: it becomes the download, unless the attempt is no longer
    /// current (removed, replaced, signed out), when the file goes.
    package func finished(_ key: String, attempt: String, name: String, size: Int64) {
        guard current(key, attempt), var item = items[key] else {
            try? FileManager.default.removeItem(at: store.file(name))
            return
        }
        tasks[key] = nil
        store.clearResumeData(key: key)
        item.state = .done
        item.fileName = name
        item.received = size
        item.expected = size
        item.problem = nil
        item.resumable = false
        item.finished = Date()
        items[key] = item
        commit(key)
        onFinished?(key)
    }

    package func refused(_ key: String, attempt: String, status: Int) {
        guard current(key, attempt) else { return }
        tasks[key] = nil
        fail(key, RecordingDownloadRules.problem(status: status))
    }

    package func stopped(_ key: String, attempt: String, error: Error, resumeData: Data?) {
        guard current(key, attempt), items[key]?.state == .downloading else { return }
        tasks[key] = nil
        if let resumeData {
            store.saveResumeData(resumeData, key: key)
            fail(key, "Paused: the connection to the server was lost. Tap to carry on.", resumable: true)
        } else {
            let fallback = "The download stopped. Try again."
            fail(key, UserMessage.text(for: error, otherwise: fallback) ?? fallback)
        }
    }

    package func eventsFinished(tries: Int = 5) {
        // Each outcome was committed as it came (manifest or defaults); one more manifest save folds any kept in the defaults.
        if uncommitted { writeAgain() } else if outcomesKept { save() }
        if uncommitted && tries > 0 {
            let delay = commitRetryDelay
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                self?.eventsFinished(tries: tries - 1)
            }
            return
        }
        if let handler = backgroundCompletion {
            backgroundCompletion = nil
            handler()
        } else {
            eventsDrained = true
        }
    }
}

/// URLSession calls this on its own serial queue. A finished, refused or stopped transfer and the end of a background
/// delivery are handled on the main actor before the call returns (`DispatchQueue.main.sync`), in the order they came, so
/// iOS is told the events are handled only once each one's file and manifest are saved (Codex review of 412, M3). Progress
/// goes asynchronously. The finished file is moved before returning, as the system deletes it then.
nonisolated final package class RecordingDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private weak var owner: RecordingDownloads?

    @MainActor package init(owner: RecordingDownloads) {
        self.owner = owner
    }

    private func onMain(_ work: @MainActor (RecordingDownloads) -> Void) {
        let owner = owner
        DispatchQueue.main.sync { MainActor.assumeIsolated { if let owner { work(owner) } } }
    }

    package func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let parsed = RecordingDownloadRules.parse(taskDescription: downloadTask.taskDescription) else { return }
        let key = parsed.key, attempt = parsed.attempt
        let owner = owner
        Task { @MainActor in
            owner?.progressed(key, attempt: attempt, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    /// Redirects are refused: the recording comes from the URL asked for or not at all (Codex review of 412, M5).
    package func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    package func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let parsed = RecordingDownloadRules.parse(taskDescription: downloadTask.taskDescription) else { return }
        let key = parsed.key, attempt = parsed.attempt
        let response = downloadTask.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        guard RecordingDownloadRules.acceptsAnswer(status: status, mimeType: response?.mimeType, answered: response?.url,
                                                   requested: downloadTask.originalRequest?.url,
                                                   header: RecordingDownloadStore.header(location)) else {
            onMain { $0.refused(key, attempt: attempt, status: RecordingDownloadRules.accepts(status: status) ? 0 : status) }
            return
        }
        onMain { $0.adopt(location, key: key, attempt: attempt) }
    }

    package func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let parsed = RecordingDownloadRules.parse(taskDescription: task.taskDescription) else { return }
        let key = parsed.key, attempt = parsed.attempt
        let nsError = error as NSError
        // A cancel too (Codex round 9 of #374): one the system made stops the download where it is; one the app made (a
        // removal, a newer attempt, no room) is no longer the current attempt's, or already failed, and is ignored there.
        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        onMain { $0.stopped(key, attempt: attempt, error: error, resumeData: resumeData) }
    }

    package func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        onMain { $0.eventsFinished() }
    }
}
