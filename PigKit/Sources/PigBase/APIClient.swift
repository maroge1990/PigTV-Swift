import Foundation
import CryptoKit

nonisolated package struct ServerAddress: Equatable, Sendable {
    package let url: URL

    package init(_ text: String) throws {
        guard var parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true else {
            throw PigTVError.invalidServerURL
        }
        parts.scheme = scheme
        parts.host = host.lowercased()
        if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
        parts.path = "/"
        guard let url = parts.url else { throw PigTVError.invalidServerURL }
        self.url = url
    }

    package func contains(_ candidate: URL) -> Bool {
        candidate.scheme?.lowercased() == url.scheme &&
        candidate.host?.lowercased() == url.host &&
        (candidate.port ?? (candidate.scheme == "https" ? 443 : 80)) == (url.port ?? (url.scheme == "https" ? 443 : 80)) &&
        candidate.user == nil && candidate.password == nil
    }
}

// API requests never follow redirects: credentials must stay on the chosen server.
// Swift 6: URLSession calls delegates on its own queue, so the delegates are
// nonisolated (the app's default isolation is the main actor).
private nonisolated final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// Artwork alone may follow redirects. Re-evaluate origin at every hop.
private nonisolated final class ArtworkRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let address: ServerAddress
    let token: String?
    init(address: ServerAddress, token: String?) { self.address = address; self.token = token }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, ["http", "https"].contains(url.scheme ?? ""),
              url.user == nil, url.password == nil else { completionHandler(nil); return }
        var next = request
        next.setValue(address.contains(url) ? token.map { "Bearer \($0)" } : nil, forHTTPHeaderField: "Authorization")
        completionHandler(next)
    }
}

/// #19 (Apple 84): what this app is, sent as `X-PigTV-Client` on every API request, so the server's Status page and
/// Settings → Devices can say which device and build is playing: `PigTV/<build> (<OS> <version>; <model>)`, e.g.
/// `PigTV/84 (tvOS 26.1; AppleTV14,1)` (server docs/CLIENT-CONTRACT.md § 2).
nonisolated package enum ClientIdentity {
    package static let headerField = "X-PigTV-Client"

    package static func header(build: String, osName: String, osVersion: OperatingSystemVersion, model: String) -> String {
        let version = osVersion.patchVersion > 0
            ? "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
            : "\(osVersion.majorVersion).\(osVersion.minorVersion)"
        return "PigTV/\(build) (\(osName) \(version); \(model))"
    }

    package static let current: String = {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let model = modelIdentifier()
        #if os(tvOS)
        let osName = "tvOS"
        #else
        let osName = model.hasPrefix("iPad") ? "iPadOS" : "iOS"
        #endif
        return header(build: build, osName: osName, osVersion: ProcessInfo.processInfo.operatingSystemVersion, model: model)
    }()

    /// The hardware model ("AppleTV14,1", "iPad13,4"); a simulator reports the device it simulates.
    package static func modelIdentifier() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty { return simulated }
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.isEmpty ? "unknown" : machine
    }
}

final package class APIClient {
    package let address: ServerAddress
    package let info: ServerInfo?
    /// A1: the signed-in account's id (`auth/me`), which scopes this device's saved
    /// recording positions; nil before sign-in.
    package let accountID: Int?
    private let token: String?
    private let session: URLSession
    // Keyed by the canonical artwork key (server-qualified, token removed).
    private let artworkCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 16 * 1024 * 1024
        cache.countLimit = 200
        return cache
    }()
    /// Largest artwork response accepted, enforced while it streams in.
    package var artworkMaxBytes = 4 * 1024 * 1024
    private let artworkStore: ArtworkDiskStore
    /// #54: told when a request made with this client's token is answered 401 (the signed-in session's client only).
    package var unauthorisedHandler: (@MainActor (APIClient) -> Void)?
    /// 1.4.2 (TestFlight 1.4.1 item 14): told when a schedule or recording rule was made, changed or cancelled through
    /// this client (`changesRecordings`), from any page: the Sport front then reloads at once (its banner marks).
    package var recordingsChangedHandler: (@MainActor () -> Void)?

    /// A request that makes, changes or cancels a schedule or a recording rule (C-M): any method but GET on
    /// `recordings/schedule…` (schedule, scheduled/:id, its move and choose) or `recordings/rules…`. Pure.
    nonisolated package static func changesRecordings(method: String, path: String) -> Bool {
        method.uppercased() != "GET" && (path.hasPrefix("recordings/schedule") || path.hasPrefix("recordings/rules"))
    }
    /// #54: a client with the same address and token and nothing else (no handler, the default session): what a 401's
    /// confirming `auth/me` is asked with, as the launch restore asks it.
    package func confirmingClient() -> APIClient { APIClient(address: address, token: token) }
    private let artworkProtocols: [AnyClass]?
    // One task per logo: several cells asking for it share one fetch. #360 (G4): cancelled, down to its URLSession task,
    // once every caller that may cancel (`cancellable`) has been and no other caller waits.
    private let artworkFetches = SharedFetches<Data?>()
    private lazy var artworkSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        if let artworkProtocols { configuration.protocolClasses = artworkProtocols }
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 0)
        return URLSession(configuration: configuration, delegate: ArtworkRedirects(address: address, token: token), delegateQueue: nil)
    }()

    package init(address: ServerAddress, token: String? = nil, session: URLSession? = nil, info: ServerInfo? = nil,
         accountID: Int? = nil, artworkStore: ArtworkDiskStore = .shared) {
        self.accountID = accountID
        self.artworkStore = artworkStore
        // A test's injected session carries its URLProtocol stubs; artwork
        // goes through the same stubs.
        self.artworkProtocols = session?.configuration.protocolClasses
        self.address = address
        self.info = info
        self.token = token
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 35
            configuration.timeoutIntervalForResource = 60
            self.session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        }
    }

    deinit { session.invalidateAndCancel() }

    /// A1: this device's saved-position key for a recording on this server and account.
    package func localResumeKey(_ recordingID: Int) -> String? {
        Recording.localResumeKey(recordingID, address: address, accountID: accountID)
    }

    package func requestURL(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard !path.contains("?"), !path.contains("#"), !path.contains(".."), !path.hasPrefix("/") else {
            throw PigTVError.invalidServerURL
        }
        var parts = URLComponents(url: address.url.appendingPathComponent("api").appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query }
        // Express treats a raw '+' as a space when parsing query parameters.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw PigTVError.invalidServerURL }
        return url
    }

    package func request<T: Decodable>(_ path: String, method: String = "GET",
                               query: [URLQueryItem] = [], body: (any Encodable)? = nil,
                               timeout: TimeInterval? = nil) async throws -> T {
        let data = try await response(path, method: method, query: query, body: body, timeout: timeout).data
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PigTVError.decoding }
    }

    /// Build 31: like `request`, but the JSON is decoded off the main actor
    /// (recordings lists can be long; they were decoded on the main thread
    /// on every Recordings/Guide/Home appearance).
    package func decodedOffMain<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await send(path, method: "GET", query: query)
        return try await Task.detached(priority: .userInitiated) {
            do { return try JSONDecoder().decode(T.self, from: data) }
            catch { throw PigTVError.decoding }
        }.value
    }

    private func send(_ path: String, method: String, query: [URLQueryItem] = [],
                      body: (any Encodable)? = nil) async throws -> Data {
        try await response(path, method: method, query: query, body: body).data
    }

    package struct Response {
        package let status: Int
        package let data: Data
        package let retryAfter: Double?
    }

    package func response(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
                  body: (any Encodable)? = nil, timeout: TimeInterval? = nil) async throws -> Response {
        var request = URLRequest(url: try requestURL(path, query: query))
        if let timeout { request.timeoutInterval = max(0.1, timeout) }
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(ClientIdentity.current, forHTTPHeaderField: ClientIdentity.headerField)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PigTVError.http(0) }
        switch response.statusCode {
        case 200..<300:
            if Self.changesRecordings(method: method, path: path), let changed = recordingsChangedHandler { await changed() }
            return Response(status: response.statusCode, data: data,
                            retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
        case 401:
            // #54: a request made with this client's token was refused: its owner (AppModel) confirms it. Never logged.
            if token != nil, let handler = unauthorisedHandler { await handler(self) }
            throw PigTVError.unauthorised
        case 403: throw PigTVError.forbidden
        // C-L: "not watchable" says whether it has finished; recordingWatch reads it.
        case 409 where path.hasPrefix("recordings/") && path.hasSuffix("/watch"):
            return Response(status: 409, data: data, retryAfter: nil)
        default:
            // Parse only known, actionable server errors. Never display raw
            // upstream errors, which may contain subscription URLs/passwords.
            let serverError = try? JSONDecoder().decode(ServerErrorResponse.self, from: data)
            if response.statusCode == 409, let conflict = serverError?.conflict {
                if conflict.type == "viewer-in-progress" {
                    throw PigTVError.viewerConflict(message: conflict.message ?? "Another device is watching. Watching here will stop its stream.")
                }
                if let recording = conflict.recording { throw PigTVError.recordingConflict(recording) }
            }
            // C-M (#347, server 0876+): a schedule refused because its airing is being cancelled, or its slot is another
            // game's schedule.
            if method == "POST", path == "recordings/schedule", response.statusCode == 409,
               let code = serverError?.code, ["cancelling", "slotTaken"].contains(code) {
                throw PigTVError.scheduleRefused(code: code, scheduleId: serverError?.scheduleId)
            }
            // #479 (C-M since 1154): a schedule or series rule that names its channel by identity is refused, with nothing
            // made, when that channel has left the list, and answers 503 while its playlist is being read again.
            if method == "POST", path == "recordings/schedule", response.statusCode == 409, serverError?.code == "channel_gone" {
                throw PigTVError.serverMessage(PageWords.channelGoneText, status: 409)
            }
            if method == "POST", path == "recordings/rules", response.statusCode == 400,
               serverError?.error == "that channel is not in the playlist" {
                throw PigTVError.serverMessage(PageWords.channelGoneText, status: 400)
            }
            if method == "POST", ["recordings/schedule", "recordings/rules"].contains(path), response.statusCode == 503,
               serverError?.error != nil {
                throw PigTVError.serverMessage(PageWords.listUpdatingText, status: 503)
            }
            // C-M since 0444: a padding change the server refuses (400 a bad value, 409 not now) says why, in its words.
            // #329: so is a move ("Record on B instead") it refuses.
            if method == "PUT" || (method == "POST" && path.hasSuffix("/move")), path.hasPrefix("recordings/scheduled/"),
               [400, 409].contains(response.statusCode),
               let text = serverError?.error?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                throw PigTVError.serverMessage(String(text.prefix(300)), status: response.statusCode)
            }
            // 1.18.0 (C-M "Cancel only", Codex R1 high): a cancel of one that has failed or been missed meanwhile is
            // refused (nothing deleted), in the server's words. So is one that has started or moved since it was seen, when
            // the cancel asked for that (`CancelCondition`).
            if method == "POST", path.hasPrefix("recordings/scheduled/"), path.hasSuffix("/cancel"), response.statusCode == 409,
               ["ended", "started", "moved"].contains(serverError?.code),
               let text = serverError?.error?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                throw PigTVError.serverMessage(String(text.prefix(300)), status: 409)
            }
            // 1.18.0 (C-M `recordingChooseChecked`): a clash that changed since the question; nothing was chosen.
            if method == "POST", path.hasPrefix("recordings/scheduled/"), path.hasSuffix("/choose/checked"), response.statusCode == 409,
               serverError?.code == "clashChanged",
               let text = serverError?.error?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                throw PigTVError.serverMessage(String(text.prefix(300)), status: 409)
            }
            if response.statusCode == 429 {
                let seconds = serverError?.retryAfterSec ?? response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 60
                throw PigTVError.rateLimited(retryAfterSec: max(1, seconds))
            }
            if response.statusCode == 500, path.hasPrefix("recordings/"), path.hasSuffix("/playback") {
                throw PigTVError.recordingPreparationFailed(reason: serverError?.reason)
            }
            // C-B: a failed resolve may carry a sentence written to be shown.
            // Only an allow-listed prefix is displayed; all else stays generic.
            // #147: with its status, so a reconnect still retries a provider timeout or a 5xx.
            if path == "playback/resolve", let shown = Self.displayableResolveError(serverError?.error) {
                throw PigTVError.serverMessage(shown, status: response.statusCode)
            }
            // C-M (Apple 124): deleting a recording or cancelling a schedule that is already gone answers 500 with the
            // server's "… not found": that is a 404 to the client (the removal is done).
            if method == "DELETE", path.hasPrefix("recordings/"),
               ["Recording not found", "Scheduled recording not found", "Rule not found"].contains(serverError?.error ?? "") {
                throw PigTVError.http(404)
            }
            if serverError?.error == "Transcode failed to produce a playlist in time" {
                throw PigTVError.serverMessage("The server could not prepare the stream before its startup deadline. No video was received. Try again after checking the server's playback log.", status: response.statusCode)
            }
            throw PigTVError.http(response.statusCode)
        }
    }

    // Contract C-B: the resolve `error` texts the client may show verbatim.
    package static let displayableResolveErrorPrefixes = [
        "The provider refused this channel",
        "The provider did not respond",
        "This channel is not available"
    ]

    /// The text to show for a failed resolve's `error`, or nil to keep the
    /// generic mapping. The server promises these never contain a URL; one
    /// that does (defence in depth) is still treated as unknown. "HTTP 403"
    /// style status text is part of the approved wording and is kept.
    package static func displayableResolveError(_ error: String?) -> String? {
        guard let text = error?.trimmingCharacters(in: .whitespacesAndNewlines),
              displayableResolveErrorPrefixes.contains(where: { text.hasPrefix($0) }),
              !text.contains("://") else { return nil }
        return String(text.prefix(300))
    }

    // Asks with `async=1` and polls the server's 202. A terminal error must stop: the next request
    // after a preparation failure starts a fresh remux on the server.
    @MainActor
    package func recordingPlayback(id: Int, timeout: TimeInterval = 600,
                           now: () -> Date = Date.init,
                           sleep: (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
                           preparing: () -> Void = {}) async throws -> RecordingPlayback {
        let deadline = now().addingTimeInterval(timeout)
        let query = [URLQueryItem(name: "async", value: "1")]
        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSince(now())
            guard remaining > 0 else { throw PigTVError.message("Preparing the recording took too long. Try again when the server is ready.") }
            let result = try await response("recordings/\(id)/playback", query: query, timeout: min(35, remaining))
            try Task.checkCancellation()
            guard now() < deadline else { throw PigTVError.message("Preparing the recording took too long. Try again when the server is ready.") }
            if result.status == 200 {
                guard let playback = try? JSONDecoder().decode(RecordingPlayback.self, from: result.data) else { throw PigTVError.decoding }
                return playback
            }
            guard result.status == 202,
                  let pending = try? JSONDecoder().decode(RecordingPreparing.self, from: result.data),
                  pending.status == "preparing" else { throw PigTVError.decoding }
            preparing()
            let rawDelay = pending.retryAfterSec ?? result.retryAfter ?? 3
            let delay = rawDelay.isFinite && rawDelay > 0 ? max(1, rawDelay) : 3
            try await sleep(min(delay, max(0, deadline.timeIntervalSince(now()))))
        }
    }

    /// C-L: watch an in-progress (segmented) recording from its start. Polls
    /// the server's 202 while the first piece is made, like `recordingPlayback`;
    /// a 409 that says it has finished is `.finished` (play it the usual way).
    package func recordingWatch(id: Int, timeout: TimeInterval = 60,
                        now: () -> Date = Date.init,
                        sleep: (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) async throws -> RecordingWatchAnswer {
        let deadline = now().addingTimeInterval(timeout)
        let tooLong = PigTVError.message("The recording could not be opened from the start. Try again in a moment.")
        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSince(now())
            guard remaining > 0 else { throw tooLong }
            let result = try await response("recordings/\(id)/watch", timeout: min(35, remaining))
            try Task.checkCancellation()
            switch result.status {
            case 200:
                guard let watch = try? JSONDecoder().decode(RecordingWatch.self, from: result.data) else { throw PigTVError.decoding }
                return .watch(watch)
            case 409:
                struct NotWatchable: Decodable { let finished: Bool? }
                if (try? JSONDecoder().decode(NotWatchable.self, from: result.data))?.finished == true { return .finished }
                throw PigTVError.message("This recording can only be played once it has finished.")
            case 202:
                let pending = try? JSONDecoder().decode(RecordingPreparing.self, from: result.data)
                let rawDelay = pending?.retryAfterSec ?? result.retryAfter ?? 2
                let delay = rawDelay.isFinite && rawDelay > 0 ? max(1, rawDelay) : 2
                guard now() < deadline else { throw tooLong }
                try await sleep(min(delay, max(0, deadline.timeIntervalSince(now()))))
            default:
                throw PigTVError.http(result.status)
            }
        }
    }

    /// #378: the server makes scrub previews for finished recordings (`/api/info` flag `recordingThumbnails`; missing is off).
    package var recordingThumbnailsEnabled: Bool { info?.features.recordingThumbnails == true }

    /// #378: a finished recording's preview manifest. 200 is `.ready` (only a usable manifest); 202 (being made) and 503
    /// (a capture running, the share or worker not answering) are `.preparing`, honouring `retryAfterSec` or
    /// `Retry-After`; 404, 409, 500, any other refusal and a server without the flag are `.unavailable`. A failed
    /// connection, a cancel, a refused sign-in (401, 403) or a rate limit (429) throws. Its own request (not
    /// `response(_:)`, which drops a 503's headers): the token as a Bearer header, this client's no-redirect session.
    package func recordingThumbnails(id: Int) async throws -> RecordingThumbnailsAnswer {
        guard recordingThumbnailsEnabled else { return .unavailable }
        var request = URLRequest(url: try requestURL("recordings/\(id)/thumbnails"))
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(ClientIdentity.current, forHTTPHeaderField: ClientIdentity.headerField)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        // Codex round 2: off the main actor, read as it streams and abandoned past `maxManifestBytes`; only a 200, 202 or
        // 503 body is read at all.
        let session = session, limit = RecordingThumbnails.maxManifestBytes
        let load = Task.detached(priority: .utility) { [request] () throws -> (status: Int, body: Data, retryAfter: String?) in
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { bytes.task.cancel(); return (0, Data(), nil) }
            let status = http.statusCode, retryAfter = http.value(forHTTPHeaderField: "Retry-After")
            guard [200, 202, 503].contains(status) else { bytes.task.cancel(); return (status, Data(), retryAfter) }
            if http.expectedContentLength > Int64(limit) { bytes.task.cancel(); return (-1, Data(), nil) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { bytes.task.cancel(); return (-1, Data(), nil) }
            }
            return (status, data, retryAfter)
        }
        let (status, data, retryAfter) = try await withTaskCancellationHandler { try await load.value } onCancel: { load.cancel() }
        switch status {
        case 401:
            // #54: as `response(_:)` does: the token's owner (AppModel) confirms the refusal. Never logged.
            if token != nil, let handler = unauthorisedHandler { await handler(self) }
            throw PigTVError.unauthorised
        case 403:
            throw PigTVError.forbidden
        case 429:
            throw PigTVError.rateLimited(retryAfterSec: max(1, retryAfter.flatMap { Int($0) } ?? 60))
        case -1:
            return .unavailable // larger than any manifest
        default:
            // Decoded off the main actor (Codex round 2).
            return await Task.detached(priority: .utility) {
                RecordingThumbnails.answer(status: status, body: data, retryAfterHeader: retryAfter)
            }.value
        }
    }

    /// #378: one preview sprite sheet (JPEG), from a manifest's `sheets`: on this server only, under `/api/recordings/`,
    /// the token as a Bearer header (never in the URL), redirects refused (this client's session). Throws `.http(status)`
    /// for a refusal (404: a superseded generation) and `.decoding` for a body that is not a JPEG or is too large.
    package func recordingThumbnailSheet(path: String) async throws -> Data {
        guard let url = URL(string: path, relativeTo: address.url)?.absoluteURL,
              address.contains(url), url.fragment == nil, url.query == nil, url.path.hasPrefix("/api/recordings/"),
              url.path.hasSuffix(".jpg"), !url.path.contains("..") else {
            throw PigTVError.message("The server returned a preview address outside its recordings.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("image/jpeg", forHTTPHeaderField: "Accept")
        request.setValue(ClientIdentity.current, forHTTPHeaderField: ClientIdentity.headerField)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        // Off the main actor, read as it streams: refused at a non-200, a type other than image/jpeg, or once it passes
        // `maxSheetBytes` (a sheet is a few hundred kilobytes). The load is cancelled with the caller.
        let session = session, limit = RecordingThumbnails.maxSheetBytes
        let load = Task.detached(priority: .utility) { [request] in
            try await RecordingThumbnailSheetDownload.load(request, session: session, limit: limit)
        }
        let outcome = try await withTaskCancellationHandler { try await load.value } onCancel: { load.cancel() }
        switch outcome {
        case .data(let data): return data
        case .status(let status): throw PigTVError.http(status) // a 404 is a superseded generation (the store refetches)
        case .refused: throw PigTVError.decoding
        }
    }

    /// R11: asks the server to start the stream for `body`'s channel ahead of
    /// a play (the same body resolve sends). Nil for 204 (setting off, nothing
    /// free, already watching it, any server-side failure: do nothing). The
    /// request may wait several seconds; callers run it in a cancellable task.
    package func warm(_ body: ResolveBody, timeout: TimeInterval = 25) async throws -> WarmResult? {
        let result = try await response("playback/warm", method: "POST", body: body, timeout: timeout)
        guard result.status == 200 else { return nil }
        return try? JSONDecoder().decode(WarmResult.self, from: result.data)
    }

    package func reportPlaybackEvent(_ event: PlaybackEvent) async {
        var event = event
        if let path = event.path { event.path = (try? playbackURL(path))?.path }
        _ = try? await response("playback/client-event", method: "POST", body: event, timeout: 3)
    }

    // Keep credentials on the configured origin, including for relative logos.
    package func artworkRequest(_ logo: String) -> URLRequest? {
        guard !logo.isEmpty,
              let url = URL(string: logo, relativeTo: address.url)?.absoluteURL,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        var request = URLRequest(url: url)
        if address.contains(url), let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    /// The canonical cache key for a logo on this server.
    package func artworkKey(_ logo: String) -> String? { ArtworkKey.key(logo: logo, address: address) }

    // Logos persist on disk between launches (bounded: see ArtworkDiskStore),
    // so the guide does not re-download every channel's artwork each cold
    // start (only decoding is repeated).
    /// `cancellable` (#360 G4, the channel logos): cancelling the caller stops the fetch when no other caller waits.
    /// Other callers (the Top Shelf, Sport banners) leave it running to the end, as before.
    package func artworkData(_ logo: String, cancellable: Bool = false) async throws -> Data? {
        guard let request = artworkRequest(logo), let url = request.url else { return nil }
        let key = ArtworkKey.canonical(url)
        if let cached = artworkCache.object(forKey: key as NSString) { return cached as Data }
        let session = artworkSession, store = artworkStore, limit = artworkMaxBytes
        let joined = artworkFetches.join(key, cancellable: cancellable) {
            Task<Data?, any Error> {
                // Off the main actor; the detached load is cancelled with this task (it does not inherit it).
                let load = Task.detached(priority: .utility) {
                    try await Self.loadArtwork(request, key: key, session: session, store: store, limit: limit)
                }
                let data = try await withTaskCancellationHandler { try await load.value } onCancel: { load.cancel() }
                if let data { artworkCache.setObject(data as NSData, forKey: key as NSString, cost: data.count) }
                return data
            }
        }
        return try await artworkFetches.wait(for: joined.entry, key: key, cancellable: cancellable)
    }

    /// Disk first, else the network. Runs off the main actor: the body is
    /// read incrementally and abandoned as soon as it passes `limit` (the
    /// declared Content-Length is checked first), and the disk write happens
    /// here, not on the caller.
    private nonisolated static func loadArtwork(_ request: URLRequest, key: String, session: URLSession,
                                               store: ArtworkDiskStore, limit: Int) async throws -> Data? {
        #if DEBUG
        artworkReadObserver?(onMainThread()) // #360 (G4): tests check these reads never run on the main thread
        #endif
        if let data = store.read(key: key) { return data }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            bytes.task.cancel()
            return nil
        }
        if http.expectedContentLength > Int64(limit) { bytes.task.cancel(); return nil }
        var data = Data()
        if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { bytes.task.cancel(); return nil }
        }
        store.write(data, key: key)
        return data
    }

    #if DEBUG
    /// Tests: told, before each logo's disk and network read, whether it runs on the main thread.
    nonisolated(unsafe) package static var artworkReadObserver: (@Sendable (_ onMainThread: Bool) -> Void)?
    private nonisolated static func onMainThread() -> Bool { Thread.isMainThread }
    #endif

    /// A guide page and its body's size in bytes as received (after any transfer decoding): the speed figures'
    /// `firstPageBytes` (#360/#361, GuidePerf).
    package func sizedGuidePage(query: [URLQueryItem]) async throws -> (page: GuidePage, bytes: Int) {
        let data = try await send("library/guide", method: "GET", query: query)
        let page = try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(GuidePage.self, from: data)
        }.value
        return (page, data.count)
    }
    // A1.1: `library/guide/version`. Changes when channel data, visibility,
    // order, logos or EPG change — never merely because time passed.
    private struct GuideVersionResponse: Decodable { let version: String }
    package func guideVersion() async throws -> String {
        let result: GuideVersionResponse = try await request("library/guide/version")
        return result.version
    }

    /// C-W (#37): tells the server a live play is paused or resumed. True once the server has it; false on a failure
    /// (the caller tries again); true too for a stream the server no longer has (404: nothing left to tell).
    package func setLivePause(_ sessionID: String, paused: Bool) async -> Bool {
        guard validSessionID(sessionID) else { return true }
        struct Body: Encodable { let paused: Bool }
        struct Answer: Decodable { let pausedUntil: Double? }
        do {
            let _: Answer = try await request("playback/\(sessionID)/pause", method: "POST", body: Body(paused: paused))
            return true
        } catch PigTVError.http(404) {
            return true
        } catch {
            return false
        }
    }

    package func release(_ sessionID: String) async throws {
        guard validSessionID(sessionID) else {
            throw PigTVError.message("The server returned an invalid playback session identifier.")
        }
        _ = try await send("playback/\(sessionID)", method: "DELETE")
    }

    // A displaced HLS player otherwise sees the same 404 as an ordinary
    // expiry. This check is deliberately best-effort: route errors and a
    // slow server must retain the existing one-time C2 recovery.
    package func sessionWasTakenOver(_ sessionID: String) async -> Bool {
        guard validSessionID(sessionID) else { return false }
        do {
            let result = try await response("playback/\(sessionID)/terminal-status", timeout: 3)
            let terminal = try JSONDecoder().decode(PlaybackTerminalStatus.self, from: result.data)
            return terminal.status == "taken-over"
        } catch {
            return false
        }
    }

    private func validSessionID(_ sessionID: String) -> Bool {
        !sessionID.isEmpty && sessionID.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    /// iPad offline downloads: the request for a recording's file (the `recordings/{id}/playback` answer's URL), on this
    /// server only, under `/api/recordings/`, with the token as a Bearer header (never in the URL: a background download's
    /// URL can be logged by the system). Its account scopes where the file is kept (`RecordingDownloads`).
    package func recordingDownloadRequest(_ relative: String) throws -> URLRequest {
        guard let url = URL(string: relative, relativeTo: address.url)?.absoluteURL,
              address.contains(url), url.fragment == nil, url.query == nil, url.path.hasPrefix("/api/recordings/"),
              !url.path.contains("..") else {
            throw PigTVError.message("The server returned a download address outside its recordings.")
        }
        var request = URLRequest(url: url)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// #374 (Codex rounds 5 to 7): the server answers this download address itself, a redirect refused (a background
    /// transfer would follow one without asking), and says how big the file is. A HEAD request, so no body is ever read
    /// (a proxy that drops Range cannot send the whole recording into memory): its size from `Content-Length` (0 when it
    /// does not say), or nil when it was not a 200 from this very URL.
    package func answersDirectly(_ download: URLRequest) async -> Int64? {
        var probe = download
        probe.httpMethod = "HEAD"
        probe.timeoutInterval = 15
        guard let (_, response) = try? await session.data(for: probe), let http = response as? HTTPURLResponse,
              http.statusCode == 200, http.url == download.url else { return nil }
        return max(0, http.expectedContentLength)
    }

    /// #374: which saved credential this client signs in with (a hash, never the token): the offline downloads are shown
    /// only while the saved sign-in is still the one their owner was recorded with (Codex sign-off of 412, H2).
    package var credentialFingerprint: String? { token.map(Self.fingerprint(token:)) }
    nonisolated package static func fingerprint(token: String) -> String {
        SHA256.hash(data: Data("pigtv-credential|\(token)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    package func playbackURL(_ relative: String) throws -> URL {
        guard let url = URL(string: relative, relativeTo: address.url)?.absoluteURL,
              address.contains(url), url.fragment == nil,
              ["/api/proxy/stream"].contains(url.path) || url.path.hasPrefix("/api/transcode/")
                || url.path.hasPrefix("/api/recordings/"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw PigTVError.message("The server returned a playback URL outside its media endpoints.")
        }
        if let token {
            parts.queryItems = (parts.queryItems ?? []).filter { $0.name != "token" } + [URLQueryItem(name: "token", value: token)]
        }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let result = parts.url else { throw PigTVError.invalidServerURL }
        return result
    }

    /// #329 (1.6.2 item 29): "Record on B instead": the schedule `id` (not started) moves to `target`, keeping its id,
    /// game and padding. Answers the moved row; a refusal (400, 409) throws the server's words (`serverMessage`).
    package func moveSchedule(id: Int, to target: ScheduleMoveBody) async throws -> ScheduledRecording {
        try await request("recordings/scheduled/\(id)/move", method: "POST", body: target)
    }
}

/// #360 (G4): one fetch per key shared by everyone asking for it, cancelled (the task, and so the URLSession task under
/// it) once every caller that may cancel has been cancelled and none that may not is waiting. A finished or cancelled
/// fetch is forgotten, so the next caller starts a new one. Lock-protected, so cancellation (on any thread) takes effect
/// at once.
nonisolated final package class SharedFetches<Value: Sendable>: @unchecked Sendable {
    final package class Entry: @unchecked Sendable {
        fileprivate let task: Task<Value, any Error>
        // Guarded by the owner's lock.
        fileprivate var waiters = 0
        fileprivate var pinned = false
        fileprivate init(task: Task<Value, any Error>) { self.task = task }
    }
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    /// Told (on any thread) when a fetch is cancelled.
    private let onCancel: (@Sendable () -> Void)?

    package init(onCancel: (@Sendable () -> Void)? = nil) { self.onCancel = onCancel }

    /// The fetch running for `key`, else a new one from `start` (`started`); then `wait` for it.
    package func join(_ key: String, cancellable: Bool, start: () -> Task<Value, any Error>) -> (entry: Entry, started: Bool) {
        lock.lock()
        defer { lock.unlock() }
        var started = false
        let entry: Entry
        if let running = entries[key] {
            entry = running
        } else {
            entry = Entry(task: start())
            entries[key] = entry
            started = true
        }
        if cancellable { entry.waiters += 1 } else { entry.pinned = true }
        return (entry, started)
    }

    /// The fetch's result. Cancelling a cancellable caller leaves it; the last one out (with no other caller waiting)
    /// cancels the fetch.
    package func wait(for entry: Entry, key: String, cancellable: Bool) async throws -> Value {
        // Returning means the fetch has finished (or was cancelled): the next caller starts a new one.
        defer { forget(key, entry) }
        return try await withTaskCancellationHandler {
            try await entry.task.value
        } onCancel: {
            if cancellable { self.leave(key, entry) }
        }
    }

    private func forget(_ key: String, _ entry: Entry) {
        lock.withLock { if entries[key] === entry { entries[key] = nil } }
    }

    private func leave(_ key: String, _ entry: Entry) {
        let cancel: Bool = lock.withLock {
            entry.waiters -= 1
            guard entry.waiters <= 0, !entry.pinned, entries[key] === entry else { return false }
            entries[key] = nil
            return true
        }
        guard cancel else { return }
        entry.task.cancel()
        onCancel?()
    }
}
