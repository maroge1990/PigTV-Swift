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

    /// The Apple TV recording page's banner: a game's first team was in the wash, under the title.
    func testAGamesTeamsStandClearOfTheTitleAndTheWash() {
        typealias Banner = RecordingBannerTeams
        // The badges, the gaps (0.3 of a badge each) and the "v" (under 0.3), centred in the art: the first one's leading edge.
        let firstTeam = Banner.artWidth / 2 - Banner.badge * 2.9 / 2
        XCTAssertGreaterThan(Banner.washFrom, 0, "the art's own edge is under the whole wash")
        XCTAssertLessThan(Banner.artWidth * Banner.washTo, firstTeam)
        XCTAssertGreaterThan(Banner.wordsInset + 36, Banner.artWidth - firstTeam, "the words end first (36: the banner's padding)")
    }

    func testCancelAndSkipAreNotRedAndDownloadsUseTheAppsEmptyPage() throws {
        let scheduled = try SourceFiles.text("ScheduledSection.swift"), record = try SourceFiles.text("RecordPage.swift")
        let downloads = try SourceFiles.text("RecordingDownloadsView.swift")
        XCTAssertTrue(scheduled.contains("action == .stop ? Color.pigDangerText : Color.pigText"))
        XCTAssertTrue(record.contains("onAir ? Color.pigDanger : Color.pigText"))
        XCTAssertFalse(downloads.contains("ContentUnavailableView"))
    }

    /// The clash's question is the app's own pop-up on Apple TV and iPad.
    func testRecordThisOneInsteadAsksInThePagesPopUp() throws {
        let source = try SourceFiles.text("ScheduledSection.swift")
        XCTAssertTrue(source.contains(".pigPopUp(item: $choosing"))
        XCTAssertFalse(source.contains("after.choose { Task { await model.chooseWhenFree"), "a play from outside dropped the answer")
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
