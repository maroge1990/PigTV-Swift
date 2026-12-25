import XCTest
@testable import PigBase
@testable import PigKit
@testable import PigState

/// #49 groundwork (Apple 105): the app-level presenter shows one thing at a time and closes what is open first; the
/// Undo toast's action commits when its time runs out or the app goes to the background, never after Undo.
@MainActor
final class AppPresenterTests: XCTestCase {
    private func recording(_ id: Int) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(#"{"id":\#(id),"title":"Show \#(id)","status":"completed"}"#.utf8))
    }

    func testPresentingWhileSomethingIsOpenClosesItFirst() throws {
        let presenter = AppPresenter()
        presenter.present(.recording(try recording(1)))
        XCTAssertEqual(presenter.presented?.id, "recording:1")
        presenter.present(.recording(try recording(2)))
        XCTAssertNil(presenter.presented, "the open page closes first")
        XCTAssertEqual(presenter.queued?.id, "recording:2")
        presenter.present(.recording(try recording(3)))
        XCTAssertNil(presenter.presented, "still one at a time while the first is closing")
        presenter.didDismiss()
        XCTAssertEqual(presenter.presented?.id, "recording:3", "the latest request, once the first has gone")
        XCTAssertNil(presenter.queued)
    }

    func testDismissThenRunsTheActionOnlyOnceThePageHasGone() throws {
        let presenter = AppPresenter()
        var ran = 0
        presenter.dismiss { ran += 1 }
        XCTAssertEqual(ran, 1, "nothing open: at once")
        presenter.present(.recording(try recording(1)))
        presenter.dismiss { ran += 1 }
        XCTAssertNil(presenter.presented)
        XCTAssertEqual(ran, 1, "not while the page is still closing")
        presenter.didDismiss()
        XCTAssertEqual(ran, 2)
    }

    func testTheViewerClosingThePageIsAClose() throws {
        let presenter = AppPresenter()
        presenter.present(.recording(try recording(1)))
        presenter.hostSet(nil)
        XCTAssertTrue(presenter.closing)
        presenter.present(.recording(try recording(2)))
        XCTAssertNil(presenter.presented, "not over a page that is still going")
        presenter.didDismiss()
        XCTAssertEqual(presenter.presented?.id, "recording:2")
    }

    /// #618: a notice shows only with nothing open and no Undo on screen, one at a time, the same words once.
    func testANoticeWaitsForWhatIsOnScreen() throws {
        let presenter = AppPresenter()
        presenter.present(.recording(try recording(1)))
        presenter.tell("A")
        XCTAssertNil(presenter.notice, "a page is up")
        XCTAssertEqual(presenter.presented?.id, "recording:1", "and stays up")
        presenter.hostSet(nil)
        XCTAssertNil(presenter.notice, "still closing")
        presenter.didDismiss()
        XCTAssertEqual(presenter.notice?.text, "A")
        presenter.offerUndo("Deleted.") {}
        XCTAssertNil(presenter.notice, "the Undo first")
        presenter.undoPending()
        presenter.tell("A")
        presenter.tell("B")
        let first = try XCTUnwrap(presenter.notice)
        XCTAssertEqual(first.text, "A")
        presenter.noticeSeen(first.id)
        XCTAssertEqual(presenter.notice?.text, "B")
        presenter.noticeSeen(first.id)
        XCTAssertEqual(presenter.notice?.text, "B", "an old one's end takes nothing else")
        for text in ["C", "D", "E"] { presenter.tell(text) }
        XCTAssertEqual(presenter.notice?.text, "C", "three wait at most, the newest kept")
        presenter.endSession()
        XCTAssertNil(presenter.notice)
        presenter.refusing = true
        presenter.tell("F")
        presenter.refusing = false
        XCTAssertNil(presenter.notice, "nothing from a session that is ending")
    }

    /// PigTV#623: the answer to a press never comes back later: covered (the press after it opened a page), it goes in its
    /// time; a failure told does wait.
    func testAnAnswerToAPressDoesNotOutliveIt() async throws {
        let presenter = AppPresenter()
        presenter.answer("Try again.", within: .milliseconds(200))
        XCTAssertEqual(presenter.notice?.text, "Try again.")
        presenter.tell("Not booked.")
        presenter.present(.recording(try recording(1)))
        try await Task.sleep(for: .milliseconds(1500))
        presenter.hostSet(nil)
        presenter.didDismiss()
        XCTAssertEqual(presenter.notice?.text, "Not booked.")
    }

    /// A clock the test moves on by hand.
    private final class Clock: @unchecked Sendable {
        var waiting: [CheckedContinuation<Void, Never>] = []
        func sleep(_: Duration) async { await withCheckedContinuation { waiting.append($0) } }
        /// Waits (up to 5 s) for the run-out timer to be waiting, then fires it. A slow runner may not have started the
        /// timer after a fixed number of yields, and firing before then did nothing (CI 21 Dec, 0 of 1 committed).
        func fire() async {
            for _ in 0..<500 where waiting.isEmpty { try? await Task.sleep(nanoseconds: 10_000_000) }
            let all = waiting; waiting = []; all.forEach { $0.resume() }
        }
    }

    private func presenterWithClock() -> (AppPresenter, Clock) {
        let presenter = AppPresenter()
        let clock = Clock()
        presenter.sleep = { _ in await clock.sleep(.zero) }
        return (presenter, clock)
    }

    private func settle(_ clock: Clock? = nil) async {
        for _ in 0..<20 { await Task.yield() }
    }

    func testTheActionCommitsWhenTheTimeRunsOut() async {
        let (presenter, clock) = presenterWithClock()
        var committed = 0
        presenter.offerUndo("Recording deleted") { committed += 1 }
        await settle()
        XCTAssertEqual(presenter.pendingUndo?.message, "Recording deleted")
        XCTAssertEqual(committed, 0, "not before the 10 s")
        await clock.fire()
        await settle()
        XCTAssertEqual(committed, 1)
        XCTAssertNil(presenter.pendingUndo)
    }

    func testUndoCancelsTheAction() async {
        let (presenter, clock) = presenterWithClock()
        var committed = 0
        presenter.offerUndo("Recording deleted") { committed += 1 }
        await settle()
        presenter.undoPending()
        await clock.fire()
        await settle()
        XCTAssertEqual(committed, 0)
        XCTAssertNil(presenter.pendingUndo)
    }

    func testGoingToTheBackgroundCommitsOnceAndANewOfferCommitsTheOldOne() async {
        let (presenter, clock) = presenterWithClock()
        var committed: [String] = []
        presenter.offerUndo("A") { committed.append("A") }
        presenter.offerUndo("B") { committed.append("B") }
        XCTAssertEqual(committed, ["A"], "a new offer commits the one before it")
        presenter.commitPendingUndo() // the app goes to the background
        XCTAssertEqual(committed, ["A", "B"])
        await clock.fire()
        await settle()
        XCTAssertEqual(committed, ["A", "B"], "the timer never commits a second time")
    }

    /// Apple 122: Undo runs the action's `undone` (it shows again what the action hid); a commit never does.
    func testUndoRunsUndoneAndACommitDoesNot() async {
        let (presenter, _) = presenterWithClock()
        var log: [String] = []
        presenter.offerUndo("A", undone: { log.append("undone A") }) { log.append("commit A") }
        presenter.undoPending()
        presenter.offerUndo("B", undone: { log.append("undone B") }) { log.append("commit B") }
        presenter.commitPendingUndo()
        XCTAssertEqual(log, ["undone A", "commit B"])
    }

    /// 1.12.0 (Codex V1, medium): two Records hold the same Undo, the second pressed after its 10 s ran out. The end is
    /// kept until the last one lets go, which commits it once. Before, the second press reset the run-out flag, and the
    /// Undo then stayed open for good when both let go.
    func testAReservedUndoCommitsOnceWhenItsLastRecordLetsGo() async throws {
        let (presenter, clock) = presenterWithClock()
        var committed = 0
        presenter.offerUndo("Recording cancelled", key: "schedule:7") { committed += 1 }
        let first = try XCTUnwrap(presenter.reserveUndo(key: "schedule:7"))
        await settle()
        await clock.fire()
        await settle()
        XCTAssertNotNil(presenter.pendingUndo, "held: the 10 s end waits")
        let second = try XCTUnwrap(presenter.reserveUndo(key: "schedule:7"), "a second Record holds it too")
        XCTAssertNil(presenter.reserveUndo(key: "schedule:8"), "only the Undo open")
        presenter.releaseUndo(first)
        XCTAssertEqual(committed, 0, "the second Record still holds it")
        XCTAssertNotNil(presenter.pendingUndo)
        presenter.releaseUndo(second)
        XCTAssertEqual(committed, 1, "the last to let go commits it")
        XCTAssertNil(presenter.pendingUndo)
        presenter.releaseUndo(second)
        XCTAssertEqual(committed, 1, "once")
    }

    /// 1.12.0 (Codex V1, medium): a hold on an Undo that has gone never touches a newer Undo of the same item.
    func testAnOlderHoldNeverReleasesANewerUndo() async throws {
        let (presenter, clock) = presenterWithClock()
        var committed: [String] = []
        presenter.offerUndo("A", key: "schedule:7") { committed.append("A") }
        let old = try XCTUnwrap(presenter.reserveUndo(key: "schedule:7"))
        presenter.undoPending()
        presenter.offerUndo("B", key: "schedule:7") { committed.append("B") }
        let new = try XCTUnwrap(presenter.reserveUndo(key: "schedule:7"))
        await settle()
        await clock.fire()
        await settle()
        presenter.releaseUndo(old)
        XCTAssertEqual(committed, [], "the older hold does not let go of the newer Undo")
        XCTAssertEqual(presenter.pendingUndo?.message, "B")
        presenter.releaseUndo(new)
        XCTAssertEqual(committed, ["B"])
    }

    /// 1.12.0 (Codex R2 #8): an outside play (the close-covers notification: a Top Shelf channel, a reminder) during a
    /// programme → channel card swap. The programme card is closing and the channel card waits in `queued`. The outside
    /// play drops the waiting card, so nothing opens over the play at the native dismissal. Before, only the hosts'
    /// bindings went back, and `didDismiss` then opened the queued channel card.
    func testAnOutsidePlayDuringACardSwapOpensNothingAtTheDismissal() {
        let channel = GuideChannel(rawID: "abc", sourceId: 1, name: "ABC TV", logo: nil, category: nil, programmes: [])
        let programme = GuideProgramme(title: "Hard Quiz", description: nil, startTime: 1_000_000, endTime: 2_800_000)
        let presenter = AppPresenter()
        presenter.present(.programmeCard(channel, programme, origin: "guide"))
        presenter.present(.channelCard(channel, origin: "guide"))
        XCTAssertEqual(presenter.queued?.id, "channelCard:\(channel.id)", "the swap: the channel card waits")
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        XCTAssertNil(presenter.queued, "the outside play drops the card waiting for the swap")
        presenter.didDismiss()
        XCTAssertNil(presenter.presented, "nothing opens over the outside play")
        XCTAssertFalse(presenter.closing)
    }

    /// 1.12.0 (Codex R2 #8): a play waiting for a page to close (`dismiss(then:)`) never runs after an outside play has
    /// taken over, and what was open closes.
    func testAnOutsidePlayDropsAPlayWaitingForThePageToClose() throws {
        let presenter = AppPresenter()
        presenter.present(.recording(try recording(1)))
        var played = 0
        presenter.dismiss { played += 1 }
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        presenter.didDismiss()
        XCTAssertEqual(played, 0, "the deferred play is dropped")
        presenter.present(.recording(try recording(2)))
        XCTAssertNil(presenter.queued)
        XCTAssertEqual(presenter.presented?.id, "recording:2", "the presenter works as before afterwards")
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        XCTAssertNil(presenter.presented, "an outside play closes what is open")
        XCTAssertTrue(presenter.closing)
    }

    /// #398 item 1: the Guide took focus back as soon as the open card went, while it was still closing and before a
    /// swap's queued card opened. It now waits for the presenter to be idle.
    func testThePresenterIsIdleOnlyOnceTheCloseHasFinishedAndNothingIsQueued() throws {
        let presenter = AppPresenter()
        XCTAssertTrue(presenter.idle)
        presenter.present(.recording(try recording(1)))
        XCTAssertFalse(presenter.idle)
        presenter.present(.recording(try recording(2)))
        XCTAssertNil(presenter.presented)
        XCTAssertFalse(presenter.idle, "closing, with a card queued")
        presenter.didDismiss()
        XCTAssertFalse(presenter.idle, "the queued card is open")
        presenter.hostSet(nil)
        XCTAssertFalse(presenter.idle, "still closing")
        presenter.didDismiss()
        XCTAssertTrue(presenter.idle)
        let guide = try SourceFiles.text("GuideView.swift")
        XCTAssertTrue(guide.contains(".onChange(of: app.presenter.idle)"))
        XCTAssertFalse(guide.contains(".onChange(of: app.presenter.presented == nil)"))
    }

    private func recordCard(_ title: String, channel id: String) -> RecordRequest {
        let programme = GuideProgramme(title: title, description: nil, startTime: 1_000_000, endTime: 2_800_000)
        let channel = GuideChannel(rawID: id, sourceId: 1, name: id, logo: nil, category: nil, programmes: [])
        return RecordRequest(title: title, airings: [.init(channel: channel, programme: programme)])
    }

    /// #452 (Codex R2, high): a Record card's save that answers after the card has gone (closed with the list under it)
    /// and another Record card has opened closes nothing: the card's close is scoped to its own presentation
    /// (`isShowing`, `RecordPage.closeAfterSave`). Its own save, with the card still up, closes it as before. Fails on
    /// 749: RecordPage called the presenter's unscoped `dismiss()`, which closed the newer card (and there was no
    /// `generation` to tell them apart: the same game's card has the same id).
    func testALateSaveNeverClosesANewerRecordCard() throws {
        let presenter = AppPresenter()
        let older = recordCard("Swans v Cats", channel: "fox")
        presenter.present(.record(older))
        let saving = presenter.generation // the card as it first drew; its save is sent
        XCTAssertTrue(presenter.isShowing(saving))
        // The card goes while the save runs, and another Record card opens (here the same game's: the same id).
        presenter.hostSet(nil)
        presenter.didDismiss()
        XCTAssertFalse(presenter.isShowing(saving), "closed: nothing of it is on screen")
        presenter.present(.record(older))
        XCTAssertEqual(presenter.presented?.id, AppPresentation.record(older).id)
        // The old save answers: its close is refused, so the newer card stays.
        if presenter.isShowing(saving) { presenter.dismiss() }
        XCTAssertEqual(presenter.presented?.id, AppPresentation.record(older).id, "the newer card stays up")
        XCTAssertFalse(presenter.closing)
        // The newer card's own save closes it.
        let newer = presenter.generation
        XCTAssertTrue(presenter.isShowing(newer))
        if presenter.isShowing(newer) { presenter.dismiss() }
        XCTAssertNil(presenter.presented)
        XCTAssertTrue(presenter.closing)
        // A swap moves it on too: the card replaced is no longer the one showing.
        presenter.didDismiss()
        presenter.present(.record(recordCard("Lions v Hawks", channel: "seven")))
        let swapped = presenter.generation
        presenter.present(.record(older))
        presenter.didDismiss()
        XCTAssertFalse(presenter.isShowing(swapped))
        // Every save's close in RecordPage goes through the scoped one.
        let page = try SourceFiles.text("RecordPage.swift")
        XCTAssertTrue(page.contains("guard presenter.isShowing(shownAs) else { return }"))
        XCTAssertFalse(page.contains("if await model.record(request, airing: airing, before: draft.before, after: draft.after) {\n            close()"))
        XCTAssertFalse(page.contains("{ close() } else { error"))
    }

    func testAPlayerCoversTheScreenAndAPageDoesNot() throws {
        XCTAssertTrue(AppPresentation.playRecording(try recording(1)).coversScreen)
        XCTAssertFalse(AppPresentation.recording(try recording(1)).coversScreen)
    }

    #if os(tvOS)
    /// The split by area: a full list's cover (All live games, Coming up) draws the app's pop-ups through this. Unset, Record
    /// over a list would open nothing and say nothing.
    func testTheAppSetsThePopUpsAListsCoverDraws() {
        AppPopUpPages.page = nil
        _ = PigTVApp()
        XCTAssertNotNil(AppPopUpPages.page)
    }
    #endif
}
