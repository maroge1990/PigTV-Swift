import XCTest
@testable import PigBase
@testable import RecordingsUI
@testable import SportCore
@testable import RecordingsCore

/// 1.11.0 (iPad parity, SPEC-1.11.0 R1-R5): the iPad Recordings page: no banner, a Continue row of part-watched
/// recordings over Latest and Coming up, laid out in equal columns that end on the same line.
final class RecordingsPadTests: XCTestCase {
    private func recording(_ json: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(json.utf8))
    }

    /// R1: Continue holds only the part-watched recordings, newest first: never one being made, one not started or one
    /// watched.
    func testContinueHoldsOnlyPartWatchedNewestFirst() throws {
        let live = try recording(#"{"id":6,"title":"Live","started_at":6000,"status":"recording"}"#)
        let older = try recording(#"{"id":2,"title":"Older","started_at":2000,"status":"completed","duration_sec":3600,"position_sec":600}"#)
        let newer = try recording(#"{"id":4,"title":"Newer","started_at":4000,"status":"completed","duration_sec":3600,"position_sec":900}"#)
        let fresh = try recording(#"{"id":5,"title":"Fresh","started_at":5000,"status":"completed","duration_sec":3600}"#)
        let watched = try recording(#"{"id":3,"title":"Watched","started_at":3000,"status":"completed","duration_sec":3600,"position_sec":900,"watched":true}"#)
        let shelf = RecordingsHome.shelf([older, live, watched, newer, fresh])
        let continuing = RecordingsPad.continueRow(shelf) { $0.progress() }
        XCTAssertEqual(continuing.map(\.id), [4, 2], "part-watched only, newest first")
        let latest = RecordingsPad.latest(shelf, continuing: continuing)
        XCTAssertEqual(latest.map(\.id), [6, 5, 3], "Latest is the rest, recording now first, then by date")
    }

    /// R5: Unwatched (and Watched) on a Continue recording clears it from Continue and puts it back into Latest in date
    /// order.
    func testUnwatchedAndWatchedLeaveContinueForLatestInDateOrder() throws {
        let a = try recording(#"{"id":3,"title":"A","started_at":3000,"status":"completed","duration_sec":3600,"position_sec":900}"#)
        let b = try recording(#"{"id":2,"title":"B","started_at":2000,"status":"completed","duration_sec":3600}"#)
        let c = try recording(#"{"id":1,"title":"C","started_at":1000,"status":"completed","duration_sec":3600}"#)
        let before = RecordingsHome.shelf([a, b, c])
        XCTAssertEqual(RecordingsPad.continueRow(before) { $0.progress() }.map(\.id), [3])

        // Watched: the toggle as BrowseModel applies it at once.
        let watchedA = RecordingActions.toggled(a, to: RecordingActions.toggleBody(a, progress: a.progress()))
        var shelf = RecordingsHome.shelf([watchedA, b, c])
        var continuing = RecordingsPad.continueRow(shelf) { $0.progress() }
        XCTAssertTrue(continuing.isEmpty, "Watched leaves Continue")
        XCTAssertEqual(RecordingsPad.latest(shelf, continuing: continuing).map(\.id), [3, 2, 1], "back into Latest by date")

        // Unwatched: back at the start, so not part-watched.
        let unwatchedA = RecordingActions.toggled(watchedA, to: RecordingActions.toggleBody(watchedA, progress: watchedA.progress()))
        XCTAssertEqual(unwatchedA.position_sec, 0, "Unwatched clears the position")
        shelf = RecordingsHome.shelf([unwatchedA, b, c])
        continuing = RecordingsPad.continueRow(shelf) { $0.progress() }
        XCTAssertTrue(continuing.isEmpty, "Unwatched does not bring it back to Continue")
        XCTAssertEqual(RecordingsPad.latest(shelf, continuing: continuing).map(\.id), [3, 2, 1])
    }

    /// R3: on a full docket Coming up's rows share Latest's height, so both columns end on the same line.
    func testComingUpRowsEndLevelWithLatest() {
        for (width, height) in [(1376.0, 1032.0), (1180.0, 820.0)] {
            let layout = RecordingsPadLayout.make(width: width, height: height, continuing: 3, latest: 20, comingUp: 12)
            XCTAssertTrue(layout.landscape)
            XCTAssertGreaterThan(layout.latestRows, 0)
            XCTAssertGreaterThan(layout.comingUpShown, 0)
            let comingUp = Double(layout.comingUpShown) * layout.comingUpRowHeight
                + Double(layout.comingUpShown - 1) * RecordingsPadLayout.divider
            XCTAssertEqual(comingUp, layout.latestHeight, accuracy: 0.01, "\(width): Coming up ends on Latest's line")
            XCTAssertGreaterThanOrEqual(layout.comingUpRowHeight, RecordingsPadLayout.comingUpRow, "rows never shrink below 84")
            XCTAssertLessThanOrEqual(layout.latestBottom, height - layout.metrics.margin + 0.01, "\(width): one screen")
        }
        // Fewer schedules than fit: their own height, not stretched.
        let quiet = RecordingsPadLayout.make(width: 1376, height: 1032, continuing: 1, latest: 20, comingUp: 2)
        XCTAssertEqual(quiet.comingUpShown, 2)
        XCTAssertEqual(quiet.comingUpRowHeight, RecordingsPadLayout.comingUpRow)
    }

    /// R2, R3: landscape is three equal columns: a Continue card, a Latest column and Coming up are one width.
    func testLandscapeColumnsAreOneWidth() {
        for (width, height) in [(1376.0, 1032.0), (1180.0, 820.0)] {
            let layout = RecordingsPadLayout.make(width: width, height: height, continuing: 4, latest: 9, comingUp: 5)
            XCTAssertEqual(layout.continueSlots, 3)
            XCTAssertEqual(layout.continueShown, 3)
            XCTAssertEqual(layout.columnWidth * 3 + RecordingsPadLayout.columnGap * 2, layout.metrics.contentWidth, accuracy: 0.01)
            XCTAssertEqual(layout.comingUpColumns, 1)
        }
    }

    /// R3: portrait is two columns: Continue shows the two newest; Coming up is under Latest in two columns.
    func testPortraitIsTwoColumnsWithComingUpUnderLatest() {
        for (width, height) in [(1032.0, 1376.0), (820.0, 1180.0)] {
            let layout = RecordingsPadLayout.make(width: width, height: height, continuing: 4, latest: 12, comingUp: 6)
            XCTAssertFalse(layout.landscape)
            XCTAssertEqual(layout.continueSlots, 2)
            XCTAssertEqual(layout.continueShown, 2)
            XCTAssertEqual(layout.comingUpColumns, 2)
            XCTAssertEqual(layout.columnWidth * 2 + RecordingsPadLayout.columnGap, layout.metrics.contentWidth, accuracy: 0.01)
            XCTAssertEqual(layout.comingUpRowHeight, RecordingsPadLayout.comingUpRow)
            XCTAssertLessThanOrEqual(layout.comingUpBottom, height - layout.metrics.margin + 0.01, "\(width): one screen")
        }
    }

    /// Codex r2: every recording part-watched (Latest empty) still draws "All N recordings ›"; Coming up starts under it.
    func testAllRecordingsLinkKeepsComingUpClearInPortrait() {
        for (width, height) in [(1032.0, 1376.0), (820.0, 1180.0)] {
            let layout = RecordingsPadLayout.make(width: width, height: height, continuing: 3, latest: 0, comingUp: 2, total: 3)
            XCTAssertEqual(layout.latestRows, 0)
            let linkFoot = layout.latestBottom + RecordingsPadLayout.linkGap + RecordingsPadLayout.linkHeight
            XCTAssertGreaterThanOrEqual(layout.comingUpTop - RecordingsPadLayout.heading,
                                        linkFoot + RecordingsPadLayout.sectionGap - 0.01, "\(width): no overlap")
        }
    }

    /// Codex r2: on iPadOS 17 the tab bar is at the foot; the page ends above it (the bottom safe area), not at the margin.
    func testBottomTabBarIsKeptClear() {
        let inset = 70.0
        let land = RecordingsPadLayout.make(width: 1376, height: 1032, continuing: 3, latest: 20, comingUp: 12, bottomInset: inset)
        XCTAssertLessThanOrEqual(land.latestBottom + RecordingsPadLayout.linkGap + RecordingsPadLayout.linkHeight, 1032 - inset)
        XCTAssertEqual(land.comingUpHeight, land.latestHeight, accuracy: 0.01, "still level with Latest")
        let port = RecordingsPadLayout.make(width: 820, height: 1180, continuing: 3, latest: 20, comingUp: 6, bottomInset: inset)
        XCTAssertLessThanOrEqual(port.comingUpBottom + RecordingsPadLayout.linkGap + RecordingsPadLayout.linkHeight, 1180 - inset)
        // A home indicator inset under the margin changes nothing.
        XCTAssertEqual(RecordingsPadLayout.make(width: 1376, height: 1032, continuing: 3, latest: 20, comingUp: 12, bottomInset: 20),
                       RecordingsPadLayout.make(width: 1376, height: 1032, continuing: 3, latest: 20, comingUp: 12))
    }

    /// Codex r2 (high): with no recordings the empty words leave room for Coming up on one screen, so Scheduled stays reachable.
    func testEmptyLibraryLeavesComingUpOnScreen() {
        for (width, height) in [(1032.0, 1376.0), (820.0, 1180.0)] {
            let layout = RecordingsPadLayout.make(width: width, height: height, continuing: 0, latest: 0, comingUp: 4)
            let block = RecordingsPadLayout.sectionGap + RecordingsPadLayout.heading + 2 * RecordingsPadLayout.comingUpRow
                + RecordingsPadLayout.divider + RecordingsPadLayout.linkGap + RecordingsPadLayout.linkHeight
            XCTAssertGreaterThan(layout.emptyHeight, 200)
            XCTAssertLessThanOrEqual(PadMetrics.contentTop + layout.emptyHeight + block, layout.pageBottom + 0.01, "\(width)")
        }
        // Landscape: Coming up sits beside the empty words in column three, so they take the full height.
        let land = RecordingsPadLayout.make(width: 1376, height: 1032, continuing: 0, latest: 0, comingUp: 4)
        XCTAssertEqual(land.emptyHeight, land.pageBottom - PadMetrics.contentTop, accuracy: 0.01)
    }

    /// Also fix: the provider's "LIVE:" prefix is not part of a Scheduled or Coming up title.
    func testProviderLivePrefixIsStripped() {
        XCTAssertEqual(RecordingsPad.title("LIVE: Premier League"), "Premier League")
        XCTAssertEqual(RecordingsPad.title("Live: NRL"), "NRL")
        XCTAssertEqual(RecordingsPad.title("AFL: Round 12 Live"), "AFL: Round 12 Live")
        XCTAssertEqual(RecordingsPad.title("LIVE:"), "LIVE:", "never an empty title")
        XCTAssertEqual(RecordingsPad.title("Series: LIVE: Premier League on Sky"), "Series: Premier League on Sky", "a rule's name")
    }

    /// R6: the recording card's download button is words only, and the same width whatever state it is in.
    func testDownloadTitlesAreWordsOnly() {
        XCTAssertEqual(RecordingsPad.downloadTitle(nil), "Download")
        XCTAssertEqual(RecordingsPad.downloadTitle(.done), "Downloaded")
        XCTAssertEqual(RecordingsPad.downloadTitle(.failed), "Download again")
    }
}
