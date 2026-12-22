import XCTest
@testable import PigBase
@testable import SearchCore
@testable import SearchUI
@testable import SportCore

// 1.11.0 R8: the iPad Search tab. The field at y 100 under the tab line, the pills 12 below it, the list 12 below them
// ending above the keyboard (or the page's margin without one); how many rows fit there; what a row opens on the iPad
// (its centred programme or channel card, nothing for a recording, a team or a game, whose action is their only control) and its one action (the
// Apple TV's).
final class SearchPadLayoutTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var nowMs: Double { now.timeIntervalSince1970 * 1000 }
    private let hour = 3_600_000.0

    private func channel(_ id: String, _ name: String) -> GuideChannel {
        GuideChannel(rawID: id, sourceId: 1, name: name, logo: nil, category: nil, programmes: [], number: nil)
    }

    // MARK: Layout

    func testThe13InchLandscapeWithoutAKeyboard() {
        let layout = SearchPadLayout.make(width: 1376, height: 1032, keyboard: 0)
        XCTAssertEqual(layout.metrics.margin, 24)
        XCTAssertEqual(SearchPadLayout.fieldTop, 100, "R1: content starts at y 100")
        XCTAssertEqual(SearchPadLayout.fieldHeight, 44, "A6: a touch target")
        XCTAssertEqual(SearchPadLayout.pillHeight, 36, "A6: a visible pill")
        XCTAssertEqual(layout.pillsTop, 100 + 44 + 12)
        XCTAssertEqual(layout.listTop, 100 + 44 + 12 + 36 + 12)
        XCTAssertEqual(layout.listBottom, 1032 - 24, "no keyboard: the margin under the list")
        // (1008 - 204 + 8) / (56 + 8) = 12.7
        XCTAssertEqual(layout.rowsShown, 12)
    }

    func testThe11InchPortraitEndsAboveTheKeyboard() {
        let layout = SearchPadLayout.make(width: 820, height: 1180, keyboard: 398)
        XCTAssertEqual(layout.metrics.margin, 20)
        XCTAssertEqual(layout.listBottom, 1180 - 398 - 8, "the list ends 8 above the keyboard")
        XCTAssertLessThanOrEqual(layout.listTop + Double(layout.rowsShown) * SearchPadLayout.row
                                     + Double(max(0, layout.rowsShown - 1)) * PadMetrics.gap,
                                 1180 - 398, "every whole row shown is above the keyboard")
        // (774 - 204 + 8) / 64 = 9.03
        XCTAssertEqual(layout.rowsShown, 9)
    }

    func testAKeyboardTallerThanTheRoomShowsNoRows() {
        let layout = SearchPadLayout.make(width: 1376, height: 1032, keyboard: 900)
        XCTAssertEqual(layout.listHeight, 0)
        XCTAssertEqual(layout.rowsShown, 0)
    }

    /// Codex r2: on iPadOS 17 the tab bar is at the foot (a 50 pt bottom safe area): the list ends a margin above it.
    func testTheListEndsAboveTheBottomSafeArea() {
        let layout = SearchPadLayout.make(width: 1376, height: 1032, keyboard: 0, bottomInset: 50)
        XCTAssertEqual(layout.listBottom, 1032 - 50 - 24)
        // A keyboard taller than the inset covers the tab bar: 8 above the keyboard, as before.
        XCTAssertEqual(SearchPadLayout.make(width: 820, height: 1180, keyboard: 398, bottomInset: 50).listBottom, 1180 - 398 - 8)
        // A hardware keyboard's short bar under the inset: the inset's line wins.
        XCTAssertEqual(SearchPadLayout.make(width: 1376, height: 1032, keyboard: 30, bottomInset: 50).listBottom, 1032 - 50 - 24)
    }

    func testAShortKeyboardBarStillKeepsTheMargin() {
        // A hardware keyboard: only the shortcut bar (55 pt) is on screen.
        XCTAssertEqual(SearchPadLayout.make(width: 1376, height: 1032, keyboard: 55).listBottom, 1032 - 55 - 8)
        XCTAssertEqual(SearchPadLayout.make(width: 1376, height: 1032, keyboard: 10).listBottom, 1032 - 24)
    }

    // MARK: The keyboard's overlap, in the window (Codex r1: a Stage Manager window)

    func testAFullScreenWindowLosesTheKeyboardsHeight() {
        let window = CGRect(x: 0, y: 0, width: 820, height: 1180)
        XCTAssertEqual(SearchPadLayout.keyboardOverlap(window: window, keyboard: CGRect(x: 0, y: 782, width: 820, height: 398)), 398)
    }

    func testAWindowEndingAboveTheKeyboardLosesNothing() {
        // Stage Manager: a window 24 below the screen's top, 700 tall (foot at 724), over a keyboard from y 782.
        let window = CGRect(x: 100, y: 24, width: 700, height: 700)
        XCTAssertEqual(SearchPadLayout.keyboardOverlap(window: window, keyboard: CGRect(x: 0, y: 782, width: 1180, height: 398)), 0)
    }

    func testAWindowPartlyOverTheKeyboardLosesOnlyThatPart() {
        // A window from y 200, 900 tall (foot at 1100): the keyboard from y 782 covers its last 318.
        let window = CGRect(x: 60, y: 200, width: 900, height: 900)
        XCTAssertEqual(SearchPadLayout.keyboardOverlap(window: window, keyboard: CGRect(x: 0, y: 782, width: 1180, height: 398)), 318)
        XCTAssertEqual(SearchPadLayout.make(width: 900, height: 900, keyboard: 318).listBottom, 900 - 318 - 8)
    }

    func testAKeyboardOffTheScreenCoversNothing() {
        let window = CGRect(x: 0, y: 0, width: 820, height: 1180)
        XCTAssertEqual(SearchPadLayout.keyboardOverlap(window: window, keyboard: CGRect(x: 0, y: 1180, width: 820, height: 398)), 0)
        XCTAssertEqual(SearchPadLayout.keyboardOverlap(window: window, keyboard: .zero), 0)
    }

    func testRowsAndTheActionAreTouchTargets() {
        XCTAssertGreaterThanOrEqual(SearchPadLayout.row, PadMetrics.minTarget)
        XCTAssertGreaterThanOrEqual(SearchPadLayout.recentRow, PadMetrics.minTarget)
        XCTAssertGreaterThanOrEqual(SearchPadLayout.actionHeight, PadMetrics.minTarget)
    }

    // MARK: What a row opens

    func testWhatEachKindOpens() throws {
        let programme = GuideSearchHit(channel: channel("9", "Nine"),
                                       programme: GuideProgramme(title: "News", description: nil, startTime: nowMs,
                                                                 endTime: nowMs + hour))
        let recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"id":4,"title":"Final","status":"completed"}"#.utf8))
        let game = try JSONDecoder().decode(SportEvent.self, from: Data(
            #"{"id":"g","title":"A v B","league":"EPL","start":\#(Int(nowMs + hour)),"end":\#(Int(nowMs + 2 * hour)),"channels":[]}"#.utf8))
        XCTAssertEqual(SearchPadList.open(.programme(programme)), .programmeCard)
        XCTAssertEqual(SearchPadList.open(.channel(channel("7", "Seven"))), .channelCard)
        XCTAssertNil(SearchPadList.open(.recording(recording)), "a recording plays from its Watch only (Codex r2)")
        XCTAssertNil(SearchPadList.open(.team(LibrarySearchTeam(id: "a", name: "Arsenal", league: "EPL"))),
                     "a team only has its Follow")
        XCTAssertNil(SearchPadList.open(.game(game)), "a game only has its Watch or Record")
    }

    private func recording(_ json: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(json.utf8))
    }

    /// Codex r1: a recording still being made (the server's search includes it) cannot use the finished player (409): one
    /// that can be watched from its start plays through the in-progress player; one that cannot has no action and opens
    /// nothing. A finished one plays as before.
    func testARecordingBeingMadePlaysFromItsStartOrNotAtAll() throws {
        let finished = try recording(#"{"id":4,"title":"Final","status":"completed"}"#)
        let watchable = try recording(#"{"id":5,"title":"Final","status":"recording","watch_live":true}"#)
        let notYet = try recording(#"{"id":6,"title":"Final","status":"recording"}"#)
        let notSegmented = try recording(#"{"id":7,"title":"Final","status":"recording","watch_live":false}"#)

        XCTAssertEqual(SearchPadList.play(finished), .play)
        XCTAssertEqual(SearchPadList.play(watchable), .playFromStart)
        XCTAssertNil(SearchPadList.play(notYet))
        XCTAssertNil(SearchPadList.play(notSegmented))
        // Codex r2: the trailing Watch is the only playback control; the title is not a button (one VoiceOver stop).
        for item in [finished, watchable, notYet, notSegmented] { XCTAssertNil(SearchPadList.open(.recording(item))) }

        // Exactly one action per row: Watch where it plays, none where it cannot yet.
        XCTAssertEqual(SearchPadList.action(for: .recording(finished), now: now), .play)
        XCTAssertEqual(SearchPadList.action(for: .recording(watchable), now: now), .play)
        XCTAssertNil(SearchPadList.action(for: .recording(notYet), now: now))
        XCTAssertNil(SearchPadList.action(for: .recording(notSegmented), now: now))
        // Every other kind keeps the TV's action.
        XCTAssertEqual(SearchPadList.action(for: .channel(channel("7", "Seven")), now: now), .watch)
        XCTAssertEqual(SearchPadList.action(for: .team(LibrarySearchTeam(id: "a", name: "Arsenal", league: "EPL")), now: now,
                                            followed: true), .following)
    }

    /// The iPad draws the Apple TV's one action per row (no second button).
    func testTheActionIsTheTVs() {
        let hit = GuideSearchHit(channel: channel("9", "Nine"),
                                 programme: GuideProgramme(title: "Later", description: nil, startTime: nowMs + hour,
                                                           endTime: nowMs + 2 * hour))
        XCTAssertEqual(SearchTabList.action(for: .programme(hit), now: now), .record)
        XCTAssertEqual(SearchTabList.action(for: .channel(channel("7", "Seven")), now: now), .watch)
        // Every action word fits the one button width.
        XCTAssertGreaterThanOrEqual(SearchPadLayout.actionWidth, 100)
    }

    /// R8: the iPad's row actions are Follow / Following, Record and Watch (a recording's Play reads Watch).
    func testPadActionWordsAreWatchRecordFollow() {
        XCTAssertEqual(SearchTabAction.play.padWord, "Watch")
        XCTAssertEqual(SearchTabAction.watch.padWord, "Watch")
        XCTAssertEqual(SearchTabAction.record.padWord, "Record")
        XCTAssertEqual(SearchTabAction.follow.padWord, "Follow")
        XCTAssertEqual(SearchTabAction.following.padWord, "Following")
    }
}
