import SwiftUI
import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigKit
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

/// The iPhone's Recordings: the iPad's in one column (iPhone design spec, section 2).
final class RecordingsPhoneTests: XCTestCase {
    private func tile(_ id: Int, started: Double, status: String = "completed") throws -> RecordedRules.Tile {
        let row: [String: Any] = ["id": id, "title": "R\(id)", "status": status, "started_at": started]
        let item = try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: row))
        return .init(id: "r:\(id)", kind: .single, parts: [item])
    }

    private func missed(_ id: Int, start: Double, status: String = "missed") throws -> AttentionItem {
        let row: [String: Any] = ["id": id, "title": "S\(id)", "channel_name": "ABC TV", "program_start": start,
                                  "program_end": start + 1000, "status": status]
        return .schedule(try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: row)))
    }

    func testAMissedRecordingTakesItsPlaceByDateBelowOneStillRecording() throws {
        let library = [try tile(1, started: 500, status: "recording"), try tile(2, started: 400), try tile(3, started: 200)]
        let problems = [try missed(8, start: 100), try missed(9, start: 900), try missed(7, start: 300, status: "failed")]
        XCTAssertEqual(RecordedPhoneEntry.entries(library, attention: problems, filtered: false).map(\.id),
                       ["l:r:1", "a:schedule-9", "l:r:2", "a:schedule-7", "l:r:3", "a:schedule-8"])
        XCTAssertEqual(RecordedPhoneEntry.entries(library, attention: problems, filtered: true).map(\.id), ["l:r:1", "l:r:2", "l:r:3"],
                       "a filter lists recordings only")
        XCTAssertEqual(RecordedPhoneEntry.entries([], attention: problems, filtered: false).count, 3)
        XCTAssertEqual(problems.map(\.word), ["Missed", "Missed", "Failed"])
    }

    /// Codex (medium): only another order keeps the amber cards, each in its place in that order.
    func testTheSortAloneKeepsTheMissedOnesInItsOrder() throws {
        let tiles = [try tile(3, started: 200), try tile(2, started: 400), try tile(1, started: 500)]
        let problems = [try missed(8, start: 100), try missed(9, start: 900), try missed(7, start: 300, status: "failed")]
        XCTAssertEqual(RecordedPhoneEntry.entries(RecordedRules.sorted(tiles, by: .oldest), attention: problems, sort: .oldest, filtered: false).map(\.id),
                       ["a:schedule-8", "l:r:3", "a:schedule-7", "l:r:2", "l:r:1", "a:schedule-9"])
        XCTAssertEqual(RecordedPhoneEntry.entries(RecordedRules.sorted(tiles, by: .title), attention: problems, sort: .title, filtered: false).map(\.id),
                       ["l:r:1", "l:r:2", "l:r:3", "a:schedule-7", "a:schedule-8", "a:schedule-9"], "R before S")
    }

    /// Codex (high): a menu opened on a finished recording that has started again since asks before it deletes.
    func testDeleteAsksAboutTheRecordingAsItIsNow() throws {
        let shown = try tile(1, started: 100), live = try tile(1, started: 100, status: "recording")
        let now = RecordedRules.current(shown, in: live.parts)
        XCTAssertTrue(now.isRecording)
        XCTAssertEqual(now.id, shown.id)
        XCTAssertTrue(RecordedRules.deleteAsks(now, shown: shown, confirming: false))
        XCTAssertTrue(RecordedRules.deleteAsks(now, shown: shown, confirming: true), "what was answered was not about a recording in progress")
        XCTAssertFalse(RecordedRules.deleteAsks(live, shown: live, confirming: true), "answered")
        XCTAssertFalse(RecordedRules.deleteAsks(shown, shown: shown, confirming: false), "a finished one goes at once, with Undo")
        let one = RecordedRules.Tile(id: "e:1", kind: .event, parts: live.parts + (try tile(2, started: 90)).parts)
        let both = RecordedRules.Tile(id: "e:1", kind: .event, parts: live.parts + (try tile(2, started: 90, status: "recording")).parts)
        XCTAssertTrue(RecordedRules.deleteAsks(both, shown: one, confirming: true), "a second part records now: asked again")
        XCTAssertFalse(RecordedRules.deleteAsks(one, shown: both, confirming: true), "one of them has finished")
        XCTAssertEqual(RecordedRules.current(shown, in: []).parts.map(\.id), [1], "gone from the list: as it was")
    }

    func testOneFullWidthCardAcrossAndTheOthersUnchanged() {
        var layout = RecordedLayout(width: 390, height: 700)
        layout.phone = true
        #if os(iOS)
        XCTAssertEqual(layout.margin, 16)
        XCTAssertEqual(layout.cardWidth, 358)
        #endif
        XCTAssertEqual(layout.columns, 1)
        XCTAssertEqual(layout.cardHeight, 124)
        XCTAssertEqual(layout.rowGap, 8)
        let wide = RecordedLayout(width: 1366, height: 900)
        XCTAssertEqual(wide.columns, 3)
        XCTAssertEqual(wide.rowGap, RecordedLayout.gap)
        XCTAssertEqual(wide.sectionGap, PigSpacing.section)
    }
}

#if os(iOS)
/// The page as an iPhone draws it. Holds and pulls stay in PigTVUITests.
@MainActor
final class RecordingsPhoneHostedTests: XCTestCase {
    private var wasPad = false
    private var screen: HostedScreen?
    private let phone = CGSize(width: 390, height: 844)

    override func setUp() async throws {
        wasPad = PadIdiom.isPad
        PadIdiom.isPad = false
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
        PadIdiom.isPad = wasPad
    }

    private func open(_ section: RecordedRules.Section = .recorded, partWatched: Int = 0, state: String? = nil,
                      problems: Bool = false) async throws -> (HostedScreen, BrowseModel) {
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        GuideFixtures.addSchedules(to: browse)
        let now = Date().timeIntervalSince1970 * 1000
        let more: [[String: Any]] = (0..<partWatched).map { index in
            ["id": 700 + index, "title": "Film \(index)", "status": "completed", "started_at": now - Double(index + 1) * 60_000,
             "duration_sec": 6000, "position_sec": 1500, "watched": false, "channel_name": "SBS"]
        }
        browse.recordings += try JSONDecoder().decode([Recording].self, from: JSONSerialization.data(withJSONObject: more))
        if let state { browse.setRecordingsFixtureState(state) }
        if problems {
            let row: [String: Any] = ["id": 801, "title": "The Headland", "channel_name": "ABC TV", "program_start": now - 1000,
                                      "program_end": now, "status": "missed"]
            browse.schedules.append(try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: row)))
        }
        browse.recordingsNavigation.section = section
        let shown = try HostedScreen(RecordingsView(model: browse, presenter: app.presenter)
            .overlay(alignment: .bottom) { UndoToast(presenter: app.presenter) }
            .pigPopUpHost(PigPopUpHost()), size: phone)
        screen = shown
        try await shown.find("recordings.section.recorded", "the Recordings page")
        return (shown, browse)
    }

    private func press(_ screen: HostedScreen, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let element = try await screen.find(identifier, file: file, line: line)
        XCTAssertTrue(element.press(), "\(identifier) does nothing", file: file, line: line)
    }

    private func cards(_ screen: HostedScreen, _ prefix: String) -> [HostedScreen.Element] {
        screen.elements.filter { $0.identifier.hasPrefix("recorded.card.\(prefix):") && $0.isButton }
    }

    func testTheSwitchThenContinueWatchingThenTheLibraryInOneColumn() async throws {
        let (screen, _) = try await open(partWatched: 3)
        let parts = try await [screen.find("recordings.section.recorded"), screen.find("recordings.section.scheduled"),
                               screen.find("recordings.section.recurring")].map(\.frame)
        XCTAssertEqual(parts[0].width, parts[2].width, accuracy: 1, "three equal parts")
        XCTAssertEqual(parts[2].maxX, 374, accuracy: 1)
        let continuing = try await screen.find("recorded.continue").frame, library = try await screen.find("recorded.library").frame
        XCTAssertLessThan(parts[0].maxY, continuing.minY)
        XCTAssertLessThan(continuing.maxY, library.minY)
        XCTAssertEqual(cards(screen, "c").count, 2, "the two newest")
        for card in cards(screen, "c") + cards(screen, "l") {
            XCTAssertEqual(card.frame.minX, 16, accuracy: 1, card.identifier)
            XCTAssertEqual(card.frame.width, 358, accuracy: 1, card.identifier)
            XCTAssertEqual(card.frame.height, 124, accuracy: 1, card.identifier)
        }
        for gone in ["recordings.stack", "recordings.comingUp.card", "recorded.counts"] { XCTAssertFalse(screen.exists(gone), gone) }
        try await press(screen, "recorded.continue.all")
        try await screen.until("See all shows the rest in place") { self.cards(screen, "c").count > 2 }
    }

    func testAPartlyWatchedCardAsksFromTheBottom() async throws {
        let (screen, _) = try await open(partWatched: 1)
        try await press(screen, "recorded.card.c:r:700")
        let resume = try await screen.find("recorded.choice.resume")
        let sheet = try await screen.find("pop.sheet")
        XCTAssertEqual(sheet.frame.width, 390, accuracy: 1)
        XCTAssertEqual(resume.frame.width, 358, accuracy: 1)
        XCTAssertGreaterThanOrEqual(resume.frame.height, 50)
        XCTAssertTrue(screen.exists("recorded.choice.startAgain"))
    }

    func testTheFilterComesUpFromTheBottomAndItsChoiceApplies() async throws {
        let (screen, browse) = try await open()
        try await press(screen, "recorded.filter")
        try await screen.find("recorded.filter.panel")
        XCTAssertTrue(screen.exists("pop.sheet"))
        try await press(screen, "recorded.filter.row.watch")
        try await press(screen, "recorded.filter.option.Unwatched")
        try await screen.find("recorded.filter.row.watch", "back on the rows")
        XCTAssertTrue(browse.recordingsNavigation.recordedFilter.isActive)
    }

    /// Codex (medium): nothing left on the server, a download still on this iPhone: its page stays in reach.
    func testDownloadsStayInReachWithNothingOnTheServer() async throws {
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        browse.recordings = []
        var opened = 0
        let shown = try HostedScreen(RecordedPage(model: browse, presenter: app.presenter, shelf: [], hasContent: false,
                                                  openDetails: { _ in }, play: { _ in }, showsDownloads: true,
                                                  openDownloads: { opened += 1 }, phone: true) { Text("Nothing recorded") }
            .pigPopUpHost(PigPopUpHost()), size: phone)
        screen = shown
        try await press(shown, "recordings.downloads")
        try await shown.until("Downloads opens") { opened == 1 }
    }

    func testAMissedRecordingIsAnAmberCardWhoseDeleteCanBeUndone() async throws {
        let (screen, _) = try await open(problems: true)
        let card = try await screen.find("recorded.card.a:schedule-801")
        XCTAssertTrue(card.label.contains("Missed"), card.label)
        XCTAssertEqual(card.frame.width, 358, accuracy: 1)
        XCTAssertTrue(card.press())
        try await press(screen, "recorded.attention.delete")
        try await screen.find("undo.toast")
        try await screen.until("it goes at once") { !screen.exists("recorded.card.a:schedule-801") }
        try await press(screen, "undo.toast.undo")
        try await screen.find("recorded.card.a:schedule-801", "Undo brings it back")
    }

    func testScheduledAndRecurringFitTheScreen() async throws {
        for (section, prefix) in [(RecordedRules.Section.scheduled, "scheduled.row."), (.recurring, "recurring.row.")] {
            let (screen, _) = try await open(section)
            try await screen.until("\(section.rawValue)'s rows") { !screen.identifiers(startingWith: prefix).isEmpty }
            for row in screen.elements where row.identifier.hasPrefix(prefix) && row.isButton {
                XCTAssertGreaterThanOrEqual(row.frame.minX, 15, row.identifier)
                XCTAssertLessThanOrEqual(row.frame.maxX, 375, row.identifier)
            }
            screen.close()
        }
        screen = nil
    }

    func testNothingRecordedIsWordsAndOneButton() async throws {
        let (screen, _) = try await open(state: "no-recordings")
        try await screen.find("recordings.empty.action")
        XCTAssertFalse(screen.exists("recorded.filter"))
    }
}
#endif
