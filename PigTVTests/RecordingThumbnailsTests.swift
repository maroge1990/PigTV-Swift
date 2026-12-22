import XCTest
@testable import PigBase
@testable import PlayerCore

// #378: the recording scrub previews' manifest (`GET recordings/{id}/thumbnails`) and where each still sits in its
// sprite sheets.
final class RecordingThumbnailsTests: XCTestCase {
    private let readyBody = #"{"status":"ready","intervalSec":10,"width":320,"height":180,"columns":10,"rows":10,"count":250,"sheets":["/api/recordings/7/thumbnails/0.jpg","/api/recordings/7/thumbnails/1.jpg","/api/recordings/7/thumbnails/2.jpg"]}"#

    private func manifest(_ body: String) throws -> RecordingThumbnails {
        try JSONDecoder().decode(RecordingThumbnails.self, from: Data(body.utf8))
    }

    private func manifest(count: Int, interval: Double = 10, sheets: Int = 3) -> RecordingThumbnails {
        RecordingThumbnails(status: "ready", intervalSec: interval, width: 320, height: 180, columns: 10, rows: 10,
                            count: count, sheets: (0..<sheets).map { "/api/recordings/7/thumbnails/\($0).jpg" })
    }

    func testTheReadyBodyDecodes() throws {
        let thumbnails = try manifest(readyBody)
        XCTAssertEqual(thumbnails.status, "ready")
        XCTAssertEqual(thumbnails.intervalSec, 10)
        XCTAssertEqual(thumbnails.width, 320)
        XCTAssertEqual(thumbnails.height, 180)
        XCTAssertEqual(thumbnails.columns, 10)
        XCTAssertEqual(thumbnails.rows, 10)
        XCTAssertEqual(thumbnails.count, 250)
        XCTAssertEqual(thumbnails.sheets.count, 3)
        XCTAssertTrue(thumbnails.isUsable)
        XCTAssertEqual(thumbnails, manifest(count: 250))
    }

    func testAManifestMissingSheetsOrAnIntervalIsNotUsed() throws {
        XCTAssertFalse(manifest(count: 250, sheets: 2).isUsable, "a still with no sheet")
        XCTAssertFalse(manifest(count: 250, interval: 0).isUsable)
        XCTAssertFalse(manifest(count: 0).isUsable)
        XCTAssertThrowsError(try manifest(#"{"status":"preparing","retryAfterSec":5}"#), "a 202 body is not a manifest")
    }

    func testTheFirstStill() throws {
        let cell = try XCTUnwrap(manifest(count: 250).cell(at: 0))
        XCTAssertEqual(cell, RecordingThumbnails.Cell(sheet: 0, column: 0, row: 0, index: 0))
    }

    func testAStillMidwayIsOnItsSheetRowAndColumn() throws {
        // 1,234 s at 10 s: still 123, the second sheet's cell 23 (row 2, column 3).
        let cell = try XCTUnwrap(manifest(count: 250).cell(at: 1234))
        XCTAssertEqual(cell, RecordingThumbnails.Cell(sheet: 1, column: 3, row: 2, index: 123))
    }

    func testTheLastStillAndPastTheEndClamp() throws {
        let thumbnails = manifest(count: 250)
        let last = RecordingThumbnails.Cell(sheet: 2, column: 9, row: 4, index: 249)
        XCTAssertEqual(thumbnails.cell(at: 2490), last)
        XCTAssertEqual(thumbnails.cell(at: 2499.9), last)
        XCTAssertEqual(thumbnails.cell(at: 99_999), last, "past the end is the last still")
        XCTAssertEqual(thumbnails.cell(at: 1e300), last, "a huge time never traps")
        XCTAssertEqual(thumbnails.cell(at: -30)?.index, 0, "before the start is the first still")
    }

    func testTheIntervalRoundsDown() {
        let thumbnails = manifest(count: 250, interval: 2.5)
        XCTAssertEqual(thumbnails.cell(at: 2.49)?.index, 0)
        XCTAssertEqual(thumbnails.cell(at: 2.5)?.index, 1)
        XCTAssertEqual(thumbnails.cell(at: 9.99)?.index, 3)
        XCTAssertEqual(thumbnails.cell(at: 250)?.index, 100)
        XCTAssertEqual(thumbnails.cell(at: 250)?.sheet, 1)
    }

    func testNoStillsOrNoTimeMeanNoCell() {
        XCTAssertNil(manifest(count: 0).cell(at: 10))
        XCTAssertNil(manifest(count: 250).cell(at: .nan))
        XCTAssertNil(manifest(count: 250).cell(at: .infinity))
        XCTAssertNil(manifest(count: 250, interval: 0).cell(at: 10))
    }

    func testSheetPathBounds() {
        let thumbnails = manifest(count: 250)
        XCTAssertEqual(thumbnails.sheetPath(0), "/api/recordings/7/thumbnails/0.jpg")
        XCTAssertEqual(thumbnails.sheetPath(2), "/api/recordings/7/thumbnails/2.jpg")
        XCTAssertNil(thumbnails.sheetPath(3))
        XCTAssertNil(thumbnails.sheetPath(-1))
    }

    func testTheCropIsTheTilesPixels() throws {
        let thumbnails = manifest(count: 250)
        let cell = try XCTUnwrap(thumbnails.cell(at: 1234))
        XCTAssertEqual(thumbnails.cropRect(for: cell), CGRect(x: 960, y: 360, width: 320, height: 180))
    }

    // MARK: Malformed manifests (Codex, #378): every field is checked before any arithmetic, so nothing traps.

    private func grid(interval: Double = 10, width: Int = 320, height: Int = 180, columns: Int = 10, rows: Int = 10,
                      count: Int = 250, sheets: Int? = nil) -> RecordingThumbnails {
        // Sheets for a sane grid; a test of a hostile one passes `sheets` or gets one (the helper must not trap either).
        let product = columns.multipliedReportingOverflow(by: rows)
        let perSheet = product.overflow || product.partialValue < 1 ? 1 : product.partialValue
        let sheetCount = sheets ?? ((1...1_000_000).contains(count) ? (count + perSheet - 1) / perSheet : 1)
        return RecordingThumbnails(status: "ready", intervalSec: interval, width: width, height: height, columns: columns,
                                   rows: rows, count: count,
                                   sheets: (0..<max(0, sheetCount)).map { "/api/recordings/7/thumbnails/g/\($0).jpg" })
    }

    private func assertUnusableAndSafe(_ thumbnails: RecordingThumbnails, _ message: String,
                                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(thumbnails.isUsable, message, file: file, line: line)
        XCTAssertNil(thumbnails.cell(at: 1234), message, file: file, line: line)
        XCTAssertNil(thumbnails.cell(at: 0), message, file: file, line: line)
        XCTAssertNil(thumbnails.sheetPixelSize, message, file: file, line: line)
        // A made-up cell on a hostile manifest: Double arithmetic, never a trap.
        _ = thumbnails.cropRect(for: RecordingThumbnails.Cell(sheet: 0, column: .max, row: .max, index: 0))
    }

    func testHugeGridValuesNeverTrap() {
        // Before: `columns * rows` and `count + perSheet - 1` overflowed (a trap) on these.
        assertUnusableAndSafe(grid(columns: .max, rows: .max), "huge grid")
        assertUnusableAndSafe(grid(columns: .max, rows: 2), "huge columns")
        assertUnusableAndSafe(grid(width: .max, height: .max), "huge tiles")
        var thumbnails = grid(count: .max, sheets: 1)
        XCTAssertFalse(thumbnails.isUsable, "a huge count")
        XCTAssertNil(thumbnails.cell(at: 1e12))
        thumbnails = grid(columns: 3, rows: Int.max / 2, count: Int.max, sheets: 1)
        XCTAssertFalse(thumbnails.isUsable)
        XCTAssertEqual(thumbnails.perSheet, 0)
        XCTAssertEqual(thumbnails.sheetsNeeded, 0)
    }

    func testNegativeAndZeroValuesAreNotUsed() {
        assertUnusableAndSafe(grid(columns: -10), "negative columns")
        assertUnusableAndSafe(grid(rows: 0), "no rows")
        assertUnusableAndSafe(grid(width: -320), "negative width")
        assertUnusableAndSafe(grid(height: 0), "no height")
        XCTAssertFalse(grid(columns: -10, rows: -10).isUsable, "two negatives make a positive grid, still refused")
        XCTAssertFalse(grid(count: -5, sheets: 1).isUsable)
        XCTAssertNil(grid(count: -5, sheets: 1).cell(at: 10))
        XCTAssertFalse(grid(interval: -10).isUsable)
        XCTAssertNil(grid(interval: -10).cell(at: 10))
    }

    func testANonNumberIntervalIsNotUsed() {
        for interval in [Double.nan, .infinity, -.infinity, 0, 0.5, 3601, .greatestFiniteMagnitude] {
            XCTAssertFalse(grid(interval: interval).isUsable, "interval \(interval)")
            XCTAssertNil(grid(interval: interval).cell(at: 100), "interval \(interval)")
        }
        XCTAssertTrue(grid(interval: 1).isUsable)
        XCTAssertTrue(grid(interval: 3600).isUsable)
    }

    func testTheRangesEdges() {
        XCTAssertTrue(grid(width: 16, height: 16).isUsable)
        XCTAssertFalse(grid(width: 15).isUsable)
        XCTAssertFalse(grid(width: 1921).isUsable)
        XCTAssertTrue(grid(width: 16, height: 16, columns: 20, rows: 20, count: 400).isUsable)
        XCTAssertFalse(grid(columns: 21).isUsable)
        XCTAssertTrue(grid(count: 100_000).isUsable)
        XCTAssertFalse(grid(count: 100_001).isUsable)
    }

    func testASheetLargerThanTheLimitIsRefused() {
        // 20 x 1920 by 20 x 1080: 38,400 x 21,600 pixels, about 3.3 GB decoded.
        let giant = grid(width: 1920, height: 1080, columns: 20, rows: 20, count: 400)
        XCTAssertFalse(giant.isUsable)
        XCTAssertNil(giant.sheetPixelSize)
        // The server's 10 x 10 of 320 x 180 is 3200 x 1800.
        let size = grid().sheetPixelSize
        XCTAssertEqual(size?.width, 3200)
        XCTAssertEqual(size?.height, 1800)
    }

    func testTheSheetsMustMatchTheStills() {
        XCTAssertFalse(grid(count: 250, sheets: 2).isUsable, "a still with no sheet")
        XCTAssertFalse(grid(count: 250, sheets: 4).isUsable, "a sheet with no stills")
        XCTAssertFalse(grid(count: 250, sheets: 100_000).isUsable, "a flood of sheet paths")
        XCTAssertTrue(grid(count: 250, sheets: 3).isUsable)
        XCTAssertTrue(grid(count: 300, sheets: 3).isUsable, "exactly full sheets")
    }

    func testAMalformedBodyDecodesButIsNotUsed() throws {
        let body = #"{"status":"ready","intervalSec":10,"width":320,"height":180,"columns":9223372036854775807,"rows":9223372036854775807,"count":9223372036854775807,"sheets":["/a.jpg"]}"#
        let thumbnails = try manifest(body)
        XCTAssertFalse(thumbnails.isUsable)
        XCTAssertNil(thumbnails.cell(at: 50))
    }

    func testASheetIsAcceptedOnlyAtTheGridsPixelSize() {
        let thumbnails = grid()
        XCTAssertTrue(thumbnails.acceptsSheet(pixelWidth: 3200, pixelHeight: 1800))
        XCTAssertFalse(thumbnails.acceptsSheet(pixelWidth: 3200, pixelHeight: 1801))
        XCTAssertFalse(thumbnails.acceptsSheet(pixelWidth: 32000, pixelHeight: 18000), "a giant picture")
        XCTAssertFalse(thumbnails.acceptsSheet(pixelWidth: 0, pixelHeight: 0))
        XCTAssertFalse(grid(columns: -1).acceptsSheet(pixelWidth: 3200, pixelHeight: 1800), "an unusable grid")
    }

    func testDecodedBytesAreTheCacheCost() {
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: 3200, height: 1800), 23_040_000)
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: 320, height: 180), 230_400)
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: 0, height: 180), 0)
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: -5, height: 180), 0)
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: .max, height: 2), .max, "never a trap")
        XCTAssertEqual(RecordingThumbnails.decodedBytes(width: 1 << 31, height: 1 << 31), .max, "never a trap")
    }

    func testOnlyAJPEGIsASheet() {
        XCTAssertTrue(RecordingThumbnails.isJPEG(mimeType: "image/jpeg"))
        XCTAssertTrue(RecordingThumbnails.isJPEG(mimeType: "IMAGE/JPEG"))
        XCTAssertFalse(RecordingThumbnails.isJPEG(mimeType: "text/html"))
        XCTAssertFalse(RecordingThumbnails.isJPEG(mimeType: "image/png"))
        XCTAssertFalse(RecordingThumbnails.isJPEG(mimeType: nil))
    }

    func testThePreparingDelayIsBounded() {
        XCTAssertEqual(RecordingThumbnails.preparingDelay(5), 5)
        XCTAssertEqual(RecordingThumbnails.preparingDelay(0.2), 1)
        XCTAssertEqual(RecordingThumbnails.preparingDelay(600), 30)
        XCTAssertEqual(RecordingThumbnails.preparingDelay(.nan), 5)
        XCTAssertEqual(RecordingThumbnails.preparingDelay(-3), 5)
        XCTAssertEqual(RecordingThumbnails.preparingDelay(.infinity), 5)
    }

    // MARK: The manifest answer: 503 (a capture running, the share not answering) waits like 202, honouring Retry-After.

    private func answer(_ status: Int, _ body: String = "", retryAfter: String? = nil) -> RecordingThumbnailsAnswer {
        RecordingThumbnails.answer(status: status, body: Data(body.utf8), retryAfterHeader: retryAfter)
    }

    func testABusy503WaitsForItsRetryAfter() {
        XCTAssertEqual(answer(503, #"{"status":"busy"}"#, retryAfter: "10"), .preparing(retryAfter: 10))
        XCTAssertEqual(answer(503, #"{"status":"busy"}"#, retryAfter: "20"), .preparing(retryAfter: 20))
        XCTAssertEqual(answer(503, "", retryAfter: "600"), .preparing(retryAfter: 30), "kept to 30 s")
        XCTAssertEqual(answer(503, "", retryAfter: "0"), .preparing(retryAfter: 5), "a nonsense hint is the default")
        XCTAssertEqual(answer(503, ""), .preparing(retryAfter: 10), "no hint: 10 s")
        XCTAssertEqual(answer(503, "", retryAfter: "Wed, 21 Oct 2026 07:28:00 GMT"), .preparing(retryAfter: 10))
    }

    func testA202WaitsForItsBodyThenItsHeader() {
        XCTAssertEqual(answer(202, #"{"status":"preparing","retryAfterSec":7}"#, retryAfter: "20"), .preparing(retryAfter: 7))
        XCTAssertEqual(answer(202, #"{"status":"preparing"}"#, retryAfter: "12"), .preparing(retryAfter: 12))
        XCTAssertEqual(answer(202, ""), .preparing(retryAfter: 5))
    }

    func testA200IsReadyOnlyWhenUsable() {
        XCTAssertEqual(answer(200, readyBody), .ready(manifest(count: 250)))
        XCTAssertEqual(answer(200, #"{"status":"ready","intervalSec":10,"width":320,"height":180,"columns":-1,"rows":10,"count":250,"sheets":[]}"#),
                       .unavailable)
        XCTAssertEqual(answer(200, "not json"), .unavailable)
    }

    func testOtherAnswersAreUnavailable() {
        for status in [404, 409, 500, 204, 0] {
            XCTAssertEqual(answer(status, #"{"status":"failed"}"#, retryAfter: "10"), .unavailable, "\(status)")
        }
    }

    // MARK: A stale generation (Codex, #378): a 404 sheet refetches the manifest, at most twice.

    func testAStaleSheetRefetchesTheManifestTwiceThenGivesUp() {
        XCTAssertEqual(ThumbnailSheetFailure.after(status: 404, refetches: 0), .refetchManifest)
        XCTAssertEqual(ThumbnailSheetFailure.after(status: 404, refetches: 1), .refetchManifest)
        XCTAssertEqual(ThumbnailSheetFailure.after(status: 404, refetches: 2), .giveUp)
        XCTAssertEqual(ThumbnailSheetFailure.after(status: 404, refetches: 99), .giveUp)
    }

    func testOtherSheetFailuresSkipThatSheetOnly() {
        for status in [nil, 0, 401, 403, 500, 503] as [Int?] {
            XCTAssertEqual(ThumbnailSheetFailure.after(status: status, refetches: 0), .skipSheet, "\(String(describing: status))")
        }
    }
}
