import Foundation

/// #378: a finished recording's scrub previews (`GET recordings/{id}/thumbnails`, flag `recordingThumbnails`). The
/// server cuts a still every `intervalSec` seconds and packs them row-major into JPEG sprite sheets of `columns` x `rows`
/// tiles, each `width` x `height`: still k (0-based, over the whole recording) is on sheet k / (columns x rows), at
/// cell k % (columns x rows), and shows the time k x intervalSec.
nonisolated struct RecordingThumbnails: Decodable, Equatable, Sendable {
    let status: String
    let intervalSec: Double
    let width: Int
    let height: Int
    let columns: Int
    let rows: Int
    let count: Int
    /// Server paths of the sheets, in order (`/api/recordings/<id>/thumbnails/<n>.jpg`).
    let sheets: [String]

    /// Where one still sits: its sheet, its column and row in that sheet, and its index over the whole recording.
    nonisolated struct Cell: Equatable, Sendable {
        let sheet: Int
        let column: Int
        let row: Int
        let index: Int
    }

    /// Tiles on one sheet (0 when the manifest's grid is unusable).
    var perSheet: Int { columns > 0 && rows > 0 ? columns * rows : 0 }

    /// The still for `seconds` into the recording: the last one cut at or before it, clamped to the first and last.
    /// Nil when there are none, the time is not a number, or the manifest cannot be used.
    func cell(at seconds: Double) -> Cell? {
        guard count > 0, perSheet > 0, seconds.isFinite, intervalSec.isFinite, intervalSec > 0 else { return nil }
        let raw = (seconds / intervalSec).rounded(.down)
        // Clamped as a Double first: a huge time must never trap converting to Int.
        let index = raw <= 0 ? 0 : (raw >= Double(count - 1) ? count - 1 : Int(raw))
        let sheet = index / perSheet
        let cell = index % perSheet
        return Cell(sheet: sheet, column: cell % columns, row: cell / columns, index: index)
    }

    /// The server path of sheet `n`, or nil when there is no such sheet.
    func sheetPath(_ n: Int) -> String? {
        sheets.indices.contains(n) ? sheets[n] : nil
    }

    /// The tile's pixel rectangle in its sheet.
    func cropRect(for cell: Cell) -> CGRect {
        CGRect(x: cell.column * width, y: cell.row * height, width: width, height: height)
    }

    /// A manifest worth using: ready, a positive interval and tile size, and a sheet for every still.
    var isUsable: Bool {
        status == "ready" && intervalSec.isFinite && intervalSec > 0 && width > 0 && height > 0 && perSheet > 0
            && count > 0 && sheets.count >= (count + perSheet - 1) / perSheet
    }
}

/// What `APIClient.recordingThumbnails(id:)` found.
nonisolated enum RecordingThumbnailsAnswer: Equatable, Sendable {
    case ready(RecordingThumbnails)
    /// Being made (or the share is not answering): ask again after this many seconds.
    case preparing(retryAfter: Double)
    /// None for this recording (flag off, not finished, failed, unknown): the player shows the time only.
    case unavailable
}
