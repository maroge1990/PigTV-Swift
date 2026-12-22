#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// #378: a finished recording's scrub previews (`GET recordings/{id}/thumbnails`, flag `recordingThumbnails`). The
/// server cuts a still every `intervalSec` seconds and packs them row-major into JPEG sprite sheets of `columns` x `rows`
/// tiles, each `width` x `height`: still k (0-based, over the whole recording) is on sheet k / (columns x rows), at
/// cell k % (columns x rows), and shows the time k x intervalSec.
///
/// Every field comes from the server, so nothing is multiplied or added until it is known to lie in a small range: no
/// decoded value (negative, huge, NaN, infinite) can trap or ask for a giant picture.
nonisolated package struct RecordingThumbnails: Decodable, Equatable, Sendable {
    package let status: String
    package let intervalSec: Double
    package let width: Int
    package let height: Int
    package let columns: Int
    package let rows: Int
    package let count: Int
    /// Server paths of the sheets, in order (`/api/recordings/<id>/thumbnails/<gen>/<n>.jpg`).
    package let sheets: [String]

    /// The ranges a usable manifest keeps to (the server sends 10 x 10 tiles of 320 x 180, every 10 s or more, at most
    /// about 600 stills).
    package static let gridRange = 1...20
    package static let tileSideRange = 16...1920
    package static let intervalRange: ClosedRange<Double> = 1...3600
    package static let countRange = 1...100_000
    /// A decoded sheet is at most this many pixels (4096 x 4096, 64 MB): the server's are 3200 x 1800.
    package static let maxSheetPixels = 4096 * 4096
    /// A sheet's JPEG is at most this many bytes, enforced while it downloads (the server's are a few hundred KB).
    package static let maxSheetBytes = 8 * 1024 * 1024
    /// Codex round 2: the most a manifest body may be (1000 sheet paths of about 70 bytes, with room to spare).
    package static let maxManifestBytes = 256 * 1024

    /// Where one still sits: its sheet, its column and row in that sheet, and its index over the whole recording.
    nonisolated package struct Cell: Equatable, Sendable {
        package let sheet: Int
        package let column: Int
        package let row: Int
        package let index: Int
    }

    /// The grid and tile size are in range (checked before any multiplication).
    private var gridInRange: Bool {
        Self.gridRange.contains(columns) && Self.gridRange.contains(rows)
            && Self.tileSideRange.contains(width) && Self.tileSideRange.contains(height)
    }

    /// Tiles on one sheet (0 when the manifest's grid is out of range).
    package var perSheet: Int { gridInRange ? columns * rows : 0 }

    /// A sheet's pixel size (columns x width by rows x height), or nil when the grid is out of range or the sheet would
    /// be larger than `maxSheetPixels`.
    package var sheetPixelSize: (width: Int, height: Int)? {
        guard gridInRange else { return nil }
        let sheetWidth = columns * width, sheetHeight = rows * height // at most 38,400 each: the product fits an Int
        guard sheetWidth * sheetHeight <= Self.maxSheetPixels else { return nil }
        return (sheetWidth, sheetHeight)
    }

    /// The sheets `count` stills fill (0 when the grid or count is out of range).
    package var sheetsNeeded: Int {
        let perSheet = perSheet
        guard perSheet > 0, Self.countRange.contains(count) else { return 0 }
        return (count + perSheet - 1) / perSheet
    }

    /// A manifest worth using: ready, every field in range, sheets of a sane size, and exactly one sheet path for each
    /// sheet the stills fill.
    package var isUsable: Bool {
        status == "ready" && Self.intervalRange.contains(intervalSec) && Self.countRange.contains(count)
            && sheetPixelSize != nil && sheets.count == sheetsNeeded
    }

    /// The still for `seconds` into the recording: the last one cut at or before it, clamped to the first and last.
    /// Nil when the time is not a number or the manifest cannot be used.
    package func cell(at seconds: Double) -> Cell? {
        guard isUsable, seconds.isFinite else { return nil }
        let raw = (seconds / intervalSec).rounded(.down)
        // Clamped as a Double first: a huge time must never trap converting to Int.
        let index = raw <= 0 ? 0 : (raw >= Double(count - 1) ? count - 1 : Int(raw))
        let perSheet = perSheet
        let sheet = index / perSheet
        let cell = index % perSheet
        return Cell(sheet: sheet, column: cell % columns, row: cell / columns, index: index)
    }

    /// The server path of sheet `n`, or nil when there is no such sheet.
    package func sheetPath(_ n: Int) -> String? {
        sheets.indices.contains(n) ? sheets[n] : nil
    }

    /// The tile's pixel rectangle in its sheet (in Double arithmetic: any cell, even a made-up one, never traps).
    package func cropRect(for cell: Cell) -> CGRect {
        CGRect(x: Double(cell.column) * Double(width), y: Double(cell.row) * Double(height),
               width: Double(width), height: Double(height))
    }

    /// A downloaded sheet is used only when its pixel size is exactly the grid's (checked before it is decoded; the
    /// server's ffmpeg `tile` filter always writes the whole grid, padding the last sheet).
    package func acceptsSheet(pixelWidth: Int, pixelHeight: Int) -> Bool {
        guard let size = sheetPixelSize else { return false }
        return pixelWidth == size.width && pixelHeight == size.height
    }

    /// Bytes a decoded RGBA picture of this size holds (its NSCache cost); 0 for a nonsense size, never a trap.
    package static func decodedBytes(width: Int, height: Int) -> Int {
        guard width > 0, height > 0 else { return 0 }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow else { return Int.max }
        let (bytes, overflow4) = pixels.multipliedReportingOverflow(by: 4)
        return overflow4 ? Int.max : bytes
    }

    /// A sheet response is used only when it says it is a JPEG.
    package static func isJPEG(mimeType: String?) -> Bool {
        mimeType?.lowercased() == "image/jpeg"
    }

    /// What a manifest answer means (`APIClient.recordingThumbnails(id:)` throws for 401, 403 and 429 first): 200 with
    /// a usable manifest is `.ready`; 202 (being made) and 503 (a capture running, the share or worker not answering) are
    /// `.preparing` after the body's `retryAfterSec`, else the `Retry-After` seconds, else 5 s (202) or 10 s (503), kept
    /// to 1...30 s; anything else is `.unavailable`.
    package static func answer(status: Int, body: Data, retryAfterHeader: String?) -> RecordingThumbnailsAnswer {
        switch status {
        case 200:
            guard let manifest = try? JSONDecoder().decode(RecordingThumbnails.self, from: body),
                  manifest.isUsable else { return .unavailable }
            return .ready(manifest)
        case 202, 503:
            let hint = (try? JSONDecoder().decode(RetryHint.self, from: body))?.retryAfterSec
            let header = retryAfterHeader.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            let raw = hint ?? header ?? (status == 202 ? 5 : 10)
            return .preparing(retryAfter: preparingDelay(raw))
        default:
            return .unavailable
        }
    }

    /// A 202 or 503 body's hint (`{status: "preparing", retryAfterSec: 5}`, `{status: "busy"}`).
    private nonisolated struct RetryHint: Decodable { let retryAfterSec: Double? }

    /// How long to wait before asking again for a manifest being made: the server's hint kept to 1...30 s, else 5 s.
    package static func preparingDelay(_ retryAfter: Double) -> Double {
        retryAfter.isFinite && retryAfter > 0 ? min(30, max(1, retryAfter)) : 5
    }

    package init(
        status: String,
        intervalSec: Double,
        width: Int,
        height: Int,
        columns: Int,
        rows: Int,
        count: Int,
        sheets: [String]
    ) {
        self.status = status
        self.intervalSec = intervalSec
        self.width = width
        self.height = height
        self.columns = columns
        self.rows = rows
        self.count = count
        self.sheets = sheets
    }
}

/// #378: what the player's thumbnail store does when a sheet fails. A 404 means the manifest names a superseded
/// generation (the server made the sheets again, under new URLs): drop it and ask for a fresh one, at most
/// `maxRefetches` times per player, then show no previews. Any other failure skips that sheet only.
nonisolated package enum ThumbnailSheetFailure: Equatable, Sendable {
    case skipSheet
    case refetchManifest
    case giveUp

    package static let maxRefetches = 2

    package static func after(status: Int?, refetches: Int) -> ThumbnailSheetFailure {
        guard status == 404 else { return .skipSheet }
        return refetches < maxRefetches ? .refetchManifest : .giveUp
    }
}

/// What `APIClient.recordingThumbnails(id:)` found.
nonisolated package enum RecordingThumbnailsAnswer: Equatable, Sendable {
    case ready(RecordingThumbnails)
    /// Being made (or the share is not answering): ask again after this many seconds.
    case preparing(retryAfter: Double)
    /// None for this recording (flag off, not finished, failed, unknown): the player shows the time only.
    case unavailable
}

#if canImport(Darwin)
/// #378: downloads one preview sheet off the main actor, refusing it as soon as it is plainly not one: not a 200, not
/// `image/jpeg`, a declared length past the limit, or a body that grows past it (abandoned mid-stream, never buffered
/// whole). The request and its URL are never logged.
nonisolated package enum RecordingThumbnailSheetDownload {
    nonisolated package enum Outcome: Sendable, Equatable {
        case data(Data)
        /// The server answered this status (a 404 is a superseded generation).
        case status(Int)
        /// Not a JPEG, empty, or too large.
        case refused
    }

    package static func load(_ request: URLRequest, session: URLSession, limit: Int) async throws -> Outcome {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { bytes.task.cancel(); return .status(0) }
        guard http.statusCode == 200 else { bytes.task.cancel(); return .status(http.statusCode) }
        guard RecordingThumbnails.isJPEG(mimeType: http.mimeType),
              http.expectedContentLength <= Int64(limit) else { bytes.task.cancel(); return .refused }
        var data = Data()
        if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { bytes.task.cancel(); return .refused }
        }
        return data.isEmpty ? .refused : .data(data)
    }
}
#endif
