#if canImport(UIKit)
import UIKit
import Combine

/// #378: a finished recording's scrub previews for the player. `start()` asks for the manifest (asking again while the
/// server makes it, about two minutes at most) and gives up quietly on anything else: the player then shows the time
/// only. `image(at:)` answers from loaded sheets and otherwise starts loading the one it needs (and the next), two at a
/// time; `revision` changes when a sheet arrives so the view asks again. URLs and the token are never logged.
@MainActor
final class PlayerThumbnailStore: ObservableObject {
    @Published private(set) var manifest: RecordingThumbnails?
    /// Bumped each time a sheet arrives.
    @Published private(set) var revision = 0

    static let maxManifestTries = 24
    static let maxConcurrentLoads = 2

    private let client: APIClient
    private let recordingID: Int
    private var manifestTask: Task<Void, Never>?
    private var stopped = false
    /// Decoded sheets (about 23 MB each at 3200 x 1800): only a few are kept; an evicted one is decoded again from its
    /// JPEG, which is kept longer.
    private let sheets: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 3
        return cache
    }()
    private let sheetData: NSCache<NSNumber, NSData> = {
        let cache = NSCache<NSNumber, NSData>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()
    private let tiles: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 120
        return cache
    }()
    private var loading: [Int: Task<Void, Never>] = [:]
    private var queued: [Int] = []
    /// Sheets that failed once: not asked for again in this player.
    private var failed: Set<Int> = []

    init(client: APIClient, recordingID: Int) {
        self.client = client
        self.recordingID = recordingID
    }

    /// Asks for the manifest (once; again after a give-up, e.g. a retried player).
    func start() {
        guard !stopped, manifest == nil, manifestTask == nil else { return }
        let client = client, id = recordingID
        manifestTask = Task { [weak self] in
            for _ in 0..<Self.maxManifestTries {
                let answer: RecordingThumbnailsAnswer
                do { answer = try await client.recordingThumbnails(id: id) } catch { break }
                guard let self, !Task.isCancelled, !self.stopped else { return }
                switch answer {
                case .ready(let manifest):
                    self.manifest = manifest
                    self.manifestTask = nil
                    return
                case .unavailable:
                    self.manifestTask = nil
                    return
                case .preparing(let retryAfter):
                    let delay = retryAfter.isFinite && retryAfter > 0 ? min(30, max(1, retryAfter)) : 5
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
            }
            self?.manifestTask = nil
        }
    }

    /// Cancels the manifest request and every sheet load; nothing more is loaded.
    func stop() {
        stopped = true
        manifestTask?.cancel()
        manifestTask = nil
        for task in loading.values { task.cancel() }
        loading.removeAll()
        queued.removeAll()
    }

    /// The still for `seconds`, cropped from its sheet, or nil while that sheet loads (its load is started here).
    func image(at seconds: Double) -> UIImage? {
        guard let manifest, let cell = manifest.cell(at: seconds) else { return nil }
        let key = NSNumber(value: cell.index)
        if let tile = tiles.object(forKey: key) { return tile }
        guard let sheet = sheets.object(forKey: NSNumber(value: cell.sheet)) else {
            request(cell.sheet)
            request(cell.sheet + 1) // the next sheet, ready for scrubbing on
            return nil
        }
        request(cell.sheet + 1)
        guard let cropped = sheet.cgImage?.cropping(to: manifest.cropRect(for: cell)) else { return nil }
        let tile = UIImage(cgImage: cropped)
        tiles.setObject(tile, forKey: key)
        return tile
    }

    /// Queues sheet `n` unless it is loaded, loading, queued, failed or not in the manifest.
    private func request(_ n: Int) {
        guard !stopped, let manifest, manifest.sheetPath(n) != nil,
              sheets.object(forKey: NSNumber(value: n)) == nil,
              loading[n] == nil, !queued.contains(n), !failed.contains(n) else { return }
        queued.append(n)
        pump()
    }

    private func pump() {
        while !stopped, loading.count < Self.maxConcurrentLoads, !queued.isEmpty {
            let n = queued.removeFirst()
            guard let path = manifest?.sheetPath(n) else { continue }
            let client = client
            let saved = sheetData.object(forKey: NSNumber(value: n)).map { $0 as Data }
            loading[n] = Task { [weak self] in
                var image: UIImage?
                var data: Data?
                do {
                    let bytes: Data
                    if let saved { bytes = saved } else { bytes = try await client.recordingThumbnailSheet(path: path) }
                    data = bytes
                    // Decoded off the main actor (`preparingForDisplay` decodes the JPEG now, not at first draw).
                    image = await Task.detached(priority: .utility) { () -> UIImage? in
                        guard let image = UIImage(data: bytes) else { return nil }
                        return image.preparingForDisplay() ?? image
                    }.value
                } catch {}
                guard let self, !Task.isCancelled, !self.stopped else { return }
                self.finish(n, image: image, data: data)
            }
        }
    }

    private func finish(_ n: Int, image: UIImage?, data: Data?) {
        loading[n] = nil
        if let image, image.cgImage != nil {
            sheets.setObject(image, forKey: NSNumber(value: n))
            if let data { sheetData.setObject(data as NSData, forKey: NSNumber(value: n), cost: data.count) }
            revision += 1
        } else {
            failed.insert(n)
        }
        pump()
    }
}
#endif
