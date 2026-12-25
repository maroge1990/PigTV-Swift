import PigBase
import PlayerCore
import RecordingsCore
import SportCore
#if canImport(UIKit)
import UIKit
import Observation
import ImageIO

/// #378: a finished recording's scrub previews for the player. `start()` asks for the manifest (asking again while the
/// server makes it, about two minutes at most) and gives up quietly on anything else: the player then shows the time
/// only. `image(at:)` answers from loaded sheets and otherwise starts loading the one it needs (and the next), two at a
/// time; `revision` changes when a sheet arrives so the view asks again. A sheet answered 404 belongs to a superseded
/// generation: the manifest is dropped (nil, so the player moves the paused picture instead) and asked for again, at
/// most `ThumbnailSheetFailure.maxRefetches` times. URLs and the token are never logged.
@MainActor @Observable
final class PlayerThumbnailStore {
    private(set) var manifest: RecordingThumbnails?
    /// Bumped each time a sheet arrives.
    private(set) var revision = 0

    static let maxManifestTries = 24
    static let maxConcurrentLoads = 2

    private let client: APIClient
    private let recordingID: Int
    @ObservationIgnored private var manifestTask: Task<Void, Never>?
    @ObservationIgnored private var stopped = false
    /// Manifests dropped after a stale (404) sheet in this player.
    @ObservationIgnored private var refetches = 0
    /// Stale sheets came back too often: no previews in this player, and `start()` asks no more.
    @ObservationIgnored private var gaveUp = false
    /// Bumped whenever the manifest is dropped: a load or manifest answer from before is ignored.
    @ObservationIgnored private var generation = 0
    /// Decoded sheets (about 23 MB each at 3200 x 1800), charged by their decoded bytes: only a few are kept; an
    /// evicted one is decoded again from its JPEG, which is kept longer.
    private let sheets: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 3
        cache.totalCostLimit = 72 * 1024 * 1024
        return cache
    }()
    private let sheetData: NSCache<NSNumber, NSData> = {
        let cache = NSCache<NSNumber, NSData>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()
    /// Cropped stills, each copied into its own bitmap (a crop would keep its whole sheet alive), charged by bytes.
    private let tiles: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    @ObservationIgnored private var loading: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var queued: [Int] = []
    /// Sheets that failed once (other than a stale 404): not asked for again for this manifest.
    @ObservationIgnored private var failed: Set<Int> = []

    init(client: APIClient, recordingID: Int) {
        self.client = client
        self.recordingID = recordingID
    }

    /// Asks for the manifest (once; again after a give-up, e.g. a retried player, unless stale sheets used up the
    /// refetches).
    func start() {
        guard !stopped, !gaveUp, manifest == nil, manifestTask == nil else { return }
        fetchManifest()
    }

    /// Cancels the manifest request and every sheet load; nothing more is loaded.
    func stop() {
        stopped = true
        manifestTask?.cancel()
        manifestTask = nil
        cancelLoads()
    }

    private func fetchManifest() {
        let client = client, id = recordingID, generation = generation
        manifestTask = Task { [weak self] in
            for _ in 0..<Self.maxManifestTries {
                let answer: RecordingThumbnailsAnswer
                do { answer = try await client.recordingThumbnails(id: id) } catch { break }
                guard let self, !Task.isCancelled, !self.stopped, self.generation == generation else { return }
                switch answer {
                case .ready(let manifest):
                    self.manifest = manifest
                    self.manifestTask = nil
                    return
                case .unavailable:
                    self.manifestTask = nil
                    return
                case .preparing(let retryAfter):
                    let delay = RecordingThumbnails.preparingDelay(retryAfter)
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
            }
            guard let self, self.generation == generation else { return }
            self.manifestTask = nil
        }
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
        guard let sheetImage = sheet.cgImage,
              let cropped = sheetImage.cropping(to: manifest.cropRect(for: cell)),
              cropped.width == manifest.width, cropped.height == manifest.height,
              let copy = Self.ownBitmap(cropped) else { return nil }
        let tile = UIImage(cgImage: copy)
        tiles.setObject(tile, forKey: key,
                        cost: RecordingThumbnails.decodedBytes(width: copy.width, height: copy.height))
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
            guard let manifest, let path = manifest.sheetPath(n) else { continue }
            let client = client, generation = generation
            let saved = sheetData.object(forKey: NSNumber(value: n)).map { $0 as Data }
            loading[n] = Task { [weak self] in
                var image: UIImage?
                var data: Data?
                var status: Int?
                do {
                    let bytes: Data
                    if let saved { bytes = saved } else { bytes = try await client.recordingThumbnailSheet(path: path) }
                    data = bytes
                    // Checked and decoded off the main actor (decoded now, not at first draw).
                    image = await Task.detached(priority: .utility) {
                        Self.decodeSheet(bytes, for: manifest)
                    }.value
                } catch PigTVError.http(let code) {
                    status = code
                } catch {}
                guard let self, !Task.isCancelled, !self.stopped, self.generation == generation else { return }
                self.finish(n, image: image, data: data, status: status)
            }
        }
    }

    private func finish(_ n: Int, image: UIImage?, data: Data?, status: Int?) {
        loading[n] = nil
        if let image, let cgImage = image.cgImage {
            sheets.setObject(image, forKey: NSNumber(value: n),
                             cost: RecordingThumbnails.decodedBytes(width: cgImage.width, height: cgImage.height))
            if let data { sheetData.setObject(data as NSData, forKey: NSNumber(value: n), cost: data.count) }
            revision += 1
            pump()
            return
        }
        switch ThumbnailSheetFailure.after(status: status, refetches: refetches) {
        case .skipSheet:
            failed.insert(n)
            pump()
        case .refetchManifest:
            refetches += 1
            dropManifest()
            fetchManifest()
        case .giveUp:
            gaveUp = true
            dropManifest()
        }
    }

    /// Forgets the manifest and everything loaded from it (nil: the player moves the paused picture meanwhile).
    private func dropManifest() {
        generation += 1
        manifestTask?.cancel()
        manifestTask = nil
        cancelLoads()
        sheets.removeAllObjects()
        sheetData.removeAllObjects()
        tiles.removeAllObjects()
        failed.removeAll()
        manifest = nil
        revision += 1
    }

    private func cancelLoads() {
        for task in loading.values { task.cancel() }
        loading.removeAll()
        queued.removeAll()
    }

    /// A sheet's JPEG decoded, only when it is one picture of exactly the grid's pixel size (read from its header
    /// before decoding, so a lying or giant image is never decoded).
    private nonisolated static func decodeSheet(_ data: Data, for manifest: RecordingThumbnails) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              (CGImageSourceGetType(source) as String?) == "public.jpeg",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let pixelHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              manifest.acceptsSheet(pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return nil }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              manifest.acceptsSheet(pixelWidth: image.width, pixelHeight: image.height) else { return nil }
        return UIImage(cgImage: image)
    }

    /// `image` drawn into a bitmap of its own (a crop otherwise shares, and keeps alive, its whole sheet).
    private static func ownBitmap(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
#endif
