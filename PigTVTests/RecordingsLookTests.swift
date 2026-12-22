import SwiftUI
import XCTest
@testable import PigBase
@testable import PlayerUI
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// The look review's Recordings fixes (22 Dec 2026, app-review/FIXES-BY-SCREEN.md, "Recordings").
final class RecordingsLookTests: XCTestCase {
    #if os(tvOS)
    /// The page is inside the Apple TV's 80 pt safe area already: a margin of its own put its content at 160.
    func testTheTelevisionPageAddsNoMarginToTheSafeArea() {
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).margin, 0)
        XCTAssertEqual(RecordedLayout(width: 1_760, height: 893).content, 1_760)
    }
    #endif

    /// Nothing watched yet drew a rose dot at the bar's start.
    @MainActor
    func testAnUnwatchedBarDrawsNoFill() throws {
        func rose(_ fraction: Double) throws -> Bool {
            let renderer = ImageRenderer(content: PigProgressBar(fraction: fraction, height: 8).frame(width: 200, height: 8)
                .environment(\.colorScheme, .dark))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -4, y: -4, width: image.width, height: image.height))
            return Int(pixel[0]) - Int(pixel[1]) > 60
        }
        XCTAssertFalse(try rose(0))
        XCTAssertTrue(try rose(0.1))
    }

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        XCTAssertTrue(try SourceFiles.text("ScheduledSection.swift").contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(try SourceFiles.text("RecordPage.swift").contains(#"live?.status == "recording" ? Color.pigDanger : Color.pigText"#))
        XCTAssertFalse(try SourceFiles.text("RecordingDownloadsView.swift").contains("ContentUnavailableView"))
    }

    // MARK: #416: missed and failed in the library

    private func recording(_ id: Int, _ title: String, at start: Double, status: String = "completed") throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: [
            "id": id, "title": title, "status": status, "started_at": start]))
    }

    private func missed(_ id: Int, _ title: String, at start: Double) throws -> ScheduledRecording {
        try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: [
            "id": id, "title": title, "channel_name": "ABC TV", "program_start": start, "program_end": start + 1, "status": "missed"]))
    }

    /// A missed or failed recording sits where the recording would have been, in every sort; one recording now stays first.
    func testAProblemSitsInTheRecordingsPlace() throws {
        let hour: Double = 3_600_000
        let shelf = [try recording(1, "Apples", at: 10 * hour), try recording(2, "Melons", at: 20 * hour),
                     try recording(3, "Zebras", at: 30 * hour, status: "recording")]
        let tiles = shelf.map { RecordedRules.Tile(id: "r:\($0.id)", kind: .single, parts: [$0]) }
        let attention: [AttentionItem] = [.schedule(try missed(7, "The Headland", at: 15 * hour)),
                                          .recording(try recording(8, "Bananas", at: 40 * hour, status: "failed"))]
        func order(_ sort: RecordedRules.Sort) -> [String] {
            LibraryEntry.merged(RecordedRules.sorted(tiles, by: sort), attention: attention, sort: sort).map(\.id)
        }
        XCTAssertEqual(order(.newest), ["r:3", "a:recording-8", "r:2", "a:schedule-7", "r:1"])
        XCTAssertEqual(order(.oldest), ["r:1", "a:schedule-7", "r:2", "r:3", "a:recording-8"])
        XCTAssertEqual(order(.title), ["r:1", "a:recording-8", "r:2", "a:schedule-7", "r:3"])
        XCTAssertEqual(LibraryEntry.merged([], attention: attention, sort: .newest).count, 2, "with nothing recorded they still show")
        XCTAssertEqual(attention.map(\.word), ["Missed", "Failed"])
    }
}
