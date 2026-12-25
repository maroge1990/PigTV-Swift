import XCTest
@testable import PigBase
@testable import PigState
@testable import PlayerUI
@testable import SportCore

// Build 29: the player pieces shared by tvOS and iOS (the tuning card's and
// info overlay's text, the iOS chrome's visibility, the channel list).
@MainActor
final class PlayerSharedTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func programme(_ title: String, from start: TimeInterval, to end: TimeInterval) -> GuideProgramme {
        GuideProgramme(title: title, description: nil, startTime: (now.timeIntervalSince1970 + start) * 1000,
                       endTime: (now.timeIntervalSince1970 + end) * 1000)
    }

    func testInfoText() {
        let current = programme("AFL Live", from: -1800, to: 1740)
        XCTAssertEqual(PlayerInfoText.progress(current, at: now), 1800.0 / 3540, accuracy: 1e-9)
        XCTAssertEqual(PlayerInfoText.progress(current, at: now.addingTimeInterval(-4000)), 0)
        XCTAssertEqual(PlayerInfoText.progress(current, at: now.addingTimeInterval(9000)), 1)
        XCTAssertEqual(PlayerInfoText.remaining(current, at: now), "29 min left")
        XCTAssertEqual(PlayerInfoText.remaining(programme("Film", from: 0, to: 5400), at: now), "1 h 30 min left")
        XCTAssertEqual(PlayerInfoText.remaining(current, at: now.addingTimeInterval(1739.5)), "1 min left")
        XCTAssertNil(PlayerInfoText.next(nil))
        let next = programme("NRL 360", from: 1740, to: 3600)
        XCTAssertEqual(PlayerInfoText.next(next),
                       "Next: NRL 360 at \(next.start.formatted(date: .omitted, time: .shortened))")
        XCTAssertTrue(PlayerInfoText.timeRange(current).contains(" – "))
    }

    // Search batch: the TV's highlighted channel row lifts to the right; its trailing quality badge must end a focus
    // clearance inside the channel list, not touch or be clipped by its edge.
    func testTheLiftedChannelRowKeepsAFocusClearanceInsideTheList() {
        #if os(tvOS)
        let width = CustomPlayerView.channelListWidth
        let room = PlayerRowPanel.trailingRoom(listWidth: width)
        XCTAssertGreaterThan(room, 0)
        let liftedEdge = (width - room) * PlayerRowPanel.lift
        XCTAssertLessThanOrEqual(liftedEdge, width - PigFocus.clearance)
        #else
        XCTAssertEqual(PlayerRowPanel.trailingRoom(listWidth: 640), 0)
        #endif
    }

    // 16 Oct: a start that takes longer than usual explains itself instead of only spinning.
    func testTuningExplainsALongWait() {
        XCTAssertNil(TuningText.hint(elapsed: 0))
        XCTAssertNil(TuningText.hint(elapsed: TuningText.slowAfter - 0.5))
        let hint = try? XCTUnwrap(TuningText.hint(elapsed: TuningText.slowAfter))
        XCTAssertTrue(hint?.contains("recording") == true)
        XCTAssertFalse(hint?.contains("try again") == true, "#341: the Cancel button already says so")
    }

    func testChromeFollowsTapsAndHidesWhenIdle() {
        // Build 31: PigTV's controls are the only ones; a tap on the picture toggles them.
        var chrome = PadPlayerChromeState()
        chrome.tapPicture()
        XCTAssertFalse(chrome.visible)
        chrome.tapPicture()
        XCTAssertTrue(chrome.visible)
        let idle = now.addingTimeInterval(PlayerChromeTimer.idle)
        XCTAssertTrue(PlayerChromeTimer.shouldHide(visible: true, lastInput: now, now: idle, paused: false, panelOpen: false))
        XCTAssertFalse(PlayerChromeTimer.shouldHide(visible: true, lastInput: now, now: idle.addingTimeInterval(-0.5),
                                                    paused: false, panelOpen: false))
        XCTAssertFalse(PlayerChromeTimer.shouldHide(visible: true, lastInput: now, now: idle, paused: true, panelOpen: false),
                       "the controls stay up while paused")
        XCTAssertFalse(PlayerChromeTimer.shouldHide(visible: true, lastInput: now, now: idle, paused: false, panelOpen: true))
        XCTAssertFalse(PlayerChromeTimer.shouldHide(visible: false, lastInput: now, now: idle, paused: false, panelOpen: false))
    }

    func testSeekWindowMapsPositionsFractionsAndReadouts() throws {
        XCTAssertNil(PlayerSeekWindow(start: 0, end: 4, current: 2), "under 5 s is not scrubbable")
        XCTAssertNil(PlayerSeekWindow(start: 0, end: .infinity, current: 2))
        // A 3-hour seekable window, the picture 30 min behind live.
        let window = try XCTUnwrap(PlayerSeekWindow(start: 100, end: 10_900, current: 9_100))
        XCTAssertEqual(window.fraction, 9_000.0 / 10_800, accuracy: 1e-9)
        XCTAssertEqual(window.time(at: 0.5), 5_500)
        XCTAssertEqual(window.time(at: -1), 100, "clamped to the start")
        XCTAssertEqual(window.time(at: 2), 10_900, "clamped to the live edge")
        XCTAssertEqual(window.behindLive(at: window.fraction), 1_800, accuracy: 1e-6)
        XCTAssertEqual(window.readout(at: window.fraction), "30:00 behind live")
        XCTAssertEqual(window.readout(at: 0), "3 h 00 min behind live")
        XCTAssertTrue(window.isLive(at: 1))
        XCTAssertTrue(window.isLive(at: (10_800 - 15) / 10_800.0), "within the margin reads as live")
        // Build 56: a play held 30 s behind the edge (FR-8) still reads as live; 45 s does not.
        XCTAssertTrue(window.isLive(at: (10_800 - PlayerSeekWindow.liveOffset) / 10_800.0), "the held offset reads as live")
        XCTAssertFalse(window.isLive(at: (10_800 - 45) / 10_800.0))
        XCTAssertEqual(window.readout(at: 1), "Live")
        XCTAssertEqual(window.skipTarget(15), 9_115)
        XCTAssertEqual(window.skipTarget(5_000), 10_900 - PlayerSeekWindow.liveOffset, "skipping forward stops at the held offset")
        XCTAssertEqual(PlayerSeekWindow.liveTarget(start: 100, end: 10_900, live: true), 10_870)
        XCTAssertEqual(PlayerSeekWindow.liveTarget(start: 100, end: 110, live: true), 100, "never before the window's start")
        // Build 57 (Codex review of 56): a playlist that ends keeps its whole range.
        XCTAssertEqual(PlayerSeekWindow.liveTarget(start: 100, end: 10_900, live: false), 10_900)
        let finite = try XCTUnwrap(PlayerSeekWindow(start: 0, end: 60, current: 50, live: false))
        XCTAssertEqual(finite.skipTarget(15), 60, "a forward skip near the end of a finite item goes to the end, never back")
        XCTAssertEqual(window.skipTarget(-20_000), 100)
        // #7 (build 72): a play still building its hold sits nearer the edge than the offset; a forward skip never moves it back.
        let building = try XCTUnwrap(PlayerSeekWindow(start: 0, end: 100, current: 96))
        XCTAssertEqual(building.skipTarget(15), 96, "not jumped back to the held offset")
        XCTAssertEqual(building.skipTarget(-10), 86)
        // #159: a scrub released at the edge while building lands where the play is, not back at the held offset.
        XCTAssertEqual(building.scrubTarget(at: 1), 96)
        XCTAssertEqual(building.scrubTarget(at: 0.5), 50)
        XCTAssertEqual(window.scrubTarget(at: 1), 10_900 - PlayerSeekWindow.liveOffset, "a play holding its offset: as before")
        XCTAssertEqual(LiveCatchUp.rate(behind: 4, live: true), 0.97)
        XCTAssertEqual(LiveCatchUp.rate(behind: .nan, live: true), 0.97, "unknown: still building")
        XCTAssertEqual(LiveCatchUp.rate(behind: 30, live: true), 1)
        XCTAssertEqual(LiveCatchUp.rate(behind: 4, live: false), 1, "a source that ends plays at 1")
        // Finger position on the track.
        XCTAssertEqual(PlayerSeekWindow.fraction(forX: 150, width: 600), 0.25)
        XCTAssertEqual(PlayerSeekWindow.fraction(forX: -30, width: 600), 0)
        XCTAssertEqual(PlayerSeekWindow.fraction(forX: 700, width: 600), 1)
        XCTAssertEqual(PlayerSeekWindow.fraction(forX: 10, width: 0), 0)
    }

    func testPlayerChannelsFollowTheZapListElseTheGuide() throws {
        let app = AppModel()
        XCTAssertTrue(app.playerChannels.isEmpty)
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        browse.guide = [GuideChannel(rawID: "a", sourceId: 1, name: "A", logo: nil, category: nil, programmes: [], number: 1),
                        GuideChannel(rawID: "b", sourceId: 1, name: "B", logo: nil, category: nil, programmes: [], number: 2)]
        app.configureClientForTesting(browse.client, browse: browse)
        XCTAssertEqual(app.playerChannels.map(\.name), ["A", "B"])
        app.zapList = [browse.asChannel(browse.guide[1])]
        XCTAssertEqual(app.playerChannels.map(\.name), ["B"], "the row order the guide showed when playback began")
    }

    /// PigTV #616: one rewound first has less of the window left: 4 minutes back and 2 minutes paused is gone. Scrubbing
    /// back to the window's start and playing on at once is not a pause that lost its place.
    func testARewoundLivePauseCountsHowFarBehindItWas() {
        XCTAssertEqual(LivePause.resume(after: 2 * 60, rewound: 4 * 60), .toLive)
        XCTAssertEqual(LivePause.resume(after: 60, rewound: 4 * 60), .inPlace)
        XCTAssertEqual(LivePause.resume(after: 3, rewound: 5 * 60 + 30), .inPlace)
        XCTAssertEqual(LivePause.resume(after: 40, placed: 0.5, rewound: 5 * 60 + 30), .inPlace, "a slow scan back to the start")
        XCTAssertEqual(LivePause.resume(after: 10 * 60, placed: 2, rewound: 2 * 60), .inPlace, "moved again since a long pause")
        XCTAssertEqual(LivePause.resume(after: 5 * 60, placed: 2 * 60, rewound: 4 * 60), .toLive)
        XCTAssertEqual(LivePause.resume(after: 30 * 60, placed: 2), .again, "the server ended the stream")
        XCTAssertEqual(LivePause.resume(after: 5 * 60, rewound: -20), .inPlace, "nearer live than usual has no more of it")
        XCTAssertEqual(LivePause.resume(after: 30 * 60, rewound: 4 * 60), .again)
    }

    /// #37 (C-W): a paused live play resumes in place within the server's ~6-minute window, at live after it, and on a
    /// new stream after 30 minutes; the warning comes 2 minutes before the end.
    func testLivePauseResumesInPlaceAtLiveOrAgain() {
        XCTAssertEqual(LivePause.resume(after: 60), .inPlace)
        XCTAssertEqual(LivePause.resume(after: 5 * 60), .inPlace)
        XCTAssertEqual(LivePause.resume(after: 6 * 60), .toLive, "the paused point has rolled out of the server's window")
        XCTAssertEqual(LivePause.resume(after: 29 * 60), .toLive)
        XCTAssertEqual(LivePause.resume(after: 30 * 60), .again, "the server ended the stream at 30 minutes")
        XCTAssertNil(LivePause.notice(after: 27 * 60))
        XCTAssertEqual(LivePause.notice(after: 28 * 60), "Paused for 28 minutes: the stream stops in 2 minutes unless you play.")
        XCTAssertEqual(LivePause.notice(after: 30 * 60), "Paused for 30 minutes, so the stream was stopped. Play goes back to live.")
    }
}
