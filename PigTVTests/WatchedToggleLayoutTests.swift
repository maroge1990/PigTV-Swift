import SwiftUI
import XCTest
@testable import PigBase
@testable import RecordingsUI
@testable import SportCore

/// 1.6.2 (item 28, Mark 09:33Z): pressing Watched / Unwatched must move nothing. The one-width buttons were sized from the
/// words on show ("Watched" vs "Unwatched"), and the progress bar was drawn only for a partly watched recording, so the
/// buttons resized and the banner changed height on every press. Measured as the pages lay them out (a hosting controller).
@MainActor
final class WatchedToggleLayoutTests: XCTestCase {
    private func size(_ view: some View, width: CGFloat = 1_700) -> CGSize {
        UIHostingController(rootView: AnyView(view)).sizeThatFits(in: CGSize(width: width, height: 3_000))
    }

    private func row(watched: Bool) -> some View {
        PigOneWidthRow(spacing: PigSpacing.m) {
            Button {} label: { PigOneWidthLabel(RecordingActions.watch) }.pigPrimaryButton()
            Button {} label: { PigOneWidthLabel(RecordingActions.watchedTitle(watched: watched)) }.pigSecondaryButton()
            Button {} label: { PigOneWidthLabel("Details") }.pigSecondaryButton()
            Button {} label: { PigOneWidthLabel("Delete", colour: Color.pigDangerText) }.pigSecondaryButton()
        }
        .fixedSize()
    }

    func testTheButtonsKeepTheirWidthWhenWatchedTurnsToUnwatched() {
        XCTAssertEqual(RecordingActions.sameWidthTitles("Watched"), ["Watched", "Unwatched"])
        XCTAssertEqual(RecordingActions.sameWidthTitles("Details"), ["Details"])
        let before = size(row(watched: false)), after = size(row(watched: true))
        XCTAssertEqual(before.width, after.width, accuracy: 0.5, "the row is as wide as it is with Unwatched showing")
        XCTAssertEqual(before.height, after.height, accuracy: 0.5)
        // A lone toggle is as wide either way (the Sport banner's row has its own buttons).
        XCTAssertEqual(size(PigOneWidthLabel("Watched").fixedSize()).width, size(PigOneWidthLabel("Unwatched").fixedSize()).width,
                       accuracy: 0.5)
    }

    func testTheBarIsAlwaysThere() {
        XCTAssertEqual(RecordingProgress(fraction: nil, watched: false).barFraction, 0, "an empty track, not no bar")
        XCTAssertEqual(RecordingProgress(fraction: 0.25, watched: false).barFraction, 0.25)
        XCTAssertEqual(RecordingProgress(fraction: nil, watched: true).barFraction, 1, "full once watched")
    }

    #if os(tvOS)
    private func banner(position: Double, watched: Bool) throws -> some View {
        let json = #"{"id":7,"title":"Arsenal v Real Madrid","channel_name":"Premier Sports 1","status":"completed","duration_sec":6800,"position_sec":\#(position),"watched":\#(watched)}"#
        let item = try JSONDecoder().decode(Recording.self, from: Data(json.utf8))
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture")
        return RecordingsTVBanner(item: item, progress: item.progress(), teams: nil, client: client, canWatchFromStart: false,
                                  watch: {}, watchFromStart: {}, watchFromLive: {}, toggleWatched: {}, details: {}, delete: {})
    }

    func testTheRecordingsBannerKeepsItsSizeWhateverItsProgress() throws {
        let partly = size(try banner(position: 2400, watched: false))
        let watched = size(try banner(position: 2400, watched: true))
        let fresh = size(try banner(position: 0, watched: false))
        XCTAssertEqual(watched.height, partly.height, accuracy: 0.5, "Watched: the bar stays (full)")
        XCTAssertEqual(fresh.height, partly.height, accuracy: 0.5, "Unwatched: the bar stays (empty)")
    }
    #endif
}
