import XCTest
@testable import PigTV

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
}
