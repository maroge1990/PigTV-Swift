#if os(iOS)
import SwiftUI
import XCTest
@testable import PigBase
@testable import PigState
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore

/// #620: the iPad's recording card for one that can be played (its screen test opens it only for one still being made).
@MainActor
final class RecordingPadCardTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    private struct Card: View {
        let model: BrowseModel
        let id: Int
        let did: (String) -> Void
        var body: some View {
            if let item = model.recordings.first(where: { $0.id == id }) {
                RecordingPadCard(model: model, item: item, progress: model.progress(for: item), teams: nil, league: nil,
                                 watch: { did("watch") }, watchFromStart: { did("start") }, watchFromLive: { did("live") },
                                 delete: { did("delete") }, removeDownload: { _ in did("remove") })
            }
        }
    }

    func testAFinishedRecordingsCardPlaysMarksWatchedAndDeletes() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        let app = AppModel()
        app.injectHomeFixture()
        let browse = try XCTUnwrap(app.browse)
        let item = try XCTUnwrap(browse.recordings.first { $0.playLabel != nil && !browse.progress(for: $0).watched })
        let did = Locked<[String]>([])
        let screen = try HostedScreen(Card(model: browse, id: item.id) { did.value.append($0) })
        self.screen = screen
        let watch = try await screen.find("recording.card.watch", "Watch")
        XCTAssertEqual(watch.label, "Watch \(item.title)")
        XCTAssertTrue(watch.press())
        XCTAssertFalse(screen.exists("recording.card.watchFromLive"), "it has finished")
        let mark = try await screen.find("recording.card.watched", "Watched")
        XCTAssertEqual(mark.label, RecordingActions.watchedLabel(watched: false))
        XCTAssertTrue(mark.press())
        try await screen.until("Watched is shown at once") {
            screen.element("recording.card.watched")?.label == RecordingActions.watchedLabel(watched: true)
        }
        XCTAssertEqual(browse.recordings.first { $0.id == item.id }?.watched, true)
        let delete = try await screen.find("recording.card.delete", "Delete")
        XCTAssertTrue(delete.press())
        XCTAssertEqual(did.value, ["watch", "delete"], "a finished one is deleted without a question")
    }
}
#endif
