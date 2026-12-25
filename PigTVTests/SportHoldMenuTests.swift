import XCTest
@testable import PigBase
@testable import PigState
@testable import SportCore
@testable import SportUI

/// 1.12.1 (FIXES.md items E and F, Mark 17 Dec 2026): a game card's hold menu on the Apple TV and iPad is exactly two
/// rows, no header: Record (Change recording once set) opening the Record pop-up, and Choose quality when more than one
/// feed airs the game now; its pick is kept for the game and Select plays it (`SportFeeds.pick`). Before, the TV showed an
/// unselectable "Record" header, Record this game and More options… (both Record) and no way to pick a feed before playing.
@MainActor
final class SportHoldMenuTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func feed(_ id: String, _ name: String, _ quality: SportQuality?, start: Double = -3600, end: Double = 3600) -> SportEventChannel {
        SportEventChannel(sourceId: 1, rawID: id, name: name, quality: quality,
                          startTime: (now.timeIntervalSince1970 + start) * 1000, endTime: (now.timeIntervalSince1970 + end) * 1000)
    }

    private func event(_ channels: [SportEventChannel]) -> SportEvent {
        SportEvent(id: "e1", title: "Bulls v Lakers", league: "NBA", startTime: (now.timeIntervalSince1970 - 3600) * 1000,
                   endTime: (now.timeIntervalSince1970 + 3600) * 1000, channels: channels)
    }

    func testAGameOnTwoFeedsOffersRecordAndChooseQuality() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        let rows = SportHoldMenu.qualityRows(feeds, event: event(feeds))
        XCTAssertEqual(rows.map(\.title), ["4K", "HD 1080"], "quality first")
        XCTAssertEqual(rows.map(\.channel), ["Kayo 4K", "ESPN HD"], "the channel's name under it")
        let items: [ProgrammeMenuItem] = [.recordThis(game: true), .moreOptions]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: rows), [.record, .chooseQuality])
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: rows).map(\.title), ["Record", "Choose quality"])
    }

    func testASingleFeedOffersRecordOnly() {
        let feeds = [feed("a", "Kayo 4K", .uhd)]
        let rows = SportHoldMenu.qualityRows(feeds, event: event(feeds))
        XCTAssertEqual(SportHoldMenu.rows(recordItems: [.recordThis(game: true), .moreOptions], qualityRows: rows), [.record])
    }

    func testAScheduledGameSaysChangeRecordingOnce() {
        let items: [ProgrammeMenuItem] = [.changeRecording(status: "Recording scheduled"), .moreOptions]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: items, qualityRows: []), [.changeRecording])
        XCTAssertEqual(SportHoldMenu.Row.changeRecording.title, "Change recording")
    }

    func testNothingToRecordLeavesOnlyTheQualityChoice() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        XCTAssertEqual(SportHoldMenu.rows(recordItems: [], qualityRows: SportHoldMenu.qualityRows(feeds, event: event(feeds))),
                       [.chooseQuality], "ended or being cancelled: no Record row")
    }

    /// Codex 1.12.1 R2: a pick whose feed has gone off air by the time the play starts keeps nothing (the play then does
    /// not start, never on another feed); one still airing is kept for the game and its card id.
    func testAPickIsKeptOnlyWhileItsFeedStillAirs() {
        let ending = feed("a", "Kayo 4K", .uhd, start: -3600, end: 10)
        let feeds = [ending, feed("b", "ESPN HD", .fhd)]
        var chosen: [String: String] = [:]
        XCTAssertFalse(SportHoldMenu.keep(ending, event: event(feeds), gameID: "card1", now: now.addingTimeInterval(20), in: &chosen))
        XCTAssertTrue(chosen.isEmpty, "nothing kept for a feed off air")
        XCTAssertTrue(SportHoldMenu.keep(ending, event: event(feeds), gameID: "card1", now: now, in: &chosen))
        XCTAssertEqual(chosen["e1"], ending.id)
        XCTAssertEqual(chosen["card1"], ending.id)
        // 1.16.0: tf/648 and tf/651 failed here, the Cloud skip read as an empty file
        guard let source = SourceFiles.textIfAvailable("SportHoldMenu.swift") else { return }
        XCTAssertTrue(source.contains("guard SportHoldMenu.keep(feed, event: event, gameID: gameID, now: max(Date(), clock), in: &app.chosenFeeds) else { return }"),
                      "checked again inside the play kept for after the card")
        XCTAssertTrue(source.contains(".focused($focus, equals: feedID)"), "focus follows the feed, not the row position")
        XCTAssertTrue(source.contains("id: \\.feed.id) { item in"), "rows keyed by their feed")
        XCTAssertTrue(source.contains("app.playSportEvent(event, channel: feed, origin: SportFrontView.origin, withinAiring: true)"),
                      "the play names the chosen feed, never another")
    }

    func testOnlyFeedsAiringNowAreListed() {
        let later = feed("c", "Fox 4K", .uhd, start: 1800, end: 7200)
        let feeds = [feed("a", "Kayo HD", .fhd), later]
        XCTAssertEqual(SportHoldMenu.feedsOnAir(event(feeds), now: now).map(\.rawID), ["a"])
    }

    func testThePickIsKeptForTheGameAndSelectPlaysIt() {
        let feeds = [feed("a", "Kayo 4K", .uhd), feed("b", "ESPN HD", .fhd)]
        let shown = event(feeds)
        XCTAssertEqual(SportHoldMenu.current(feeds, event: shown, kept: nil, now: now), 0, "the ✓ starts on the best")
        var kept: [String: String] = [:]
        PlayerQualityList.keep(feeds[1].id, forEvents: SportHoldMenu.keptIDs(event: shown, gameID: "g1"), in: &kept)
        XCTAssertEqual(kept, ["e1": feeds[1].id, "g1": feeds[1].id])
        XCTAssertEqual(SportFeeds.pick(shown, kept: kept[shown.id], now: now)?.feed.id, feeds[1].id, "Select plays the pick")
        XCTAssertEqual(SportHoldMenu.current(feeds, event: shown, kept: kept[shown.id], now: now), 1, "the ✓ follows it")
        XCTAssertEqual(SportHoldMenu.keptIDs(event: shown, gameID: nil), ["e1"])
    }

    /// The card's menu draws these rows on every device with no "Record" section header.
    func testTheCardMenuUsesTheTwoRows() throws {
        let card = try SourceFiles.text("SportGameCard.swift")
        let start = try XCTUnwrap(card.range(of: "struct SportCardMenu: View {")).upperBound
        let end = try XCTUnwrap(card.range(of: "private struct SportListingMenu")).lowerBound
        let menu = String(card[start..<end])
        let first = try XCTUnwrap(menu.range(of: "        if let shown {"))
        let listing = try XCTUnwrap(menu.range(of: "} else if let game, hold.record {"))
        let twoRows = String(menu[first.upperBound..<listing.lowerBound])
        XCTAssertTrue(twoRows.contains("SportHoldMenu.rows(recordItems: items, qualityRows: quality)"))
        XCTAssertTrue(twoRows.contains("flow.record(shown, game: game, team: team, card: card)"), "Record opens the pop-up")
        XCTAssertTrue(twoRows.contains("presenter?.open(watching, .quality"), "Choose quality opens the list")
        XCTAssertFalse(twoRows.contains("Section("), "no header row")
        XCTAssertFalse(twoRows.contains(".channels"), "no channel pop-up")
    }

    // MARK: A hold inside a full list (#429)

    /// #429 (1.19.0): holding a game in All live games or Upcoming closed the list: a hold whose menu had no rows ended as
    /// the row's press (which closes the list to act). A press held for the long-press time never runs the row's action;
    /// a quick press does, and so does one the style never saw (VoiceOver, a keyboard). Fails before 1.19.0: no
    /// `SportListPress`.
    func testAHoldNeverAlsoPressesTheRow() {
        func press(held: TimeInterval?, endedAgo: TimeInterval = 0) -> SportListPress {
            var press = SportListPress()
            guard let held else { return press }
            press.note(pressed: true, at: now.addingTimeInterval(-held - endedAgo))
            press.note(pressed: false, at: now.addingTimeInterval(-endedAgo))
            return press
        }
        XCTAssertTrue(press(held: 0.15).fires(now: now), "a press")
        XCTAssertFalse(press(held: 0.8).fires(now: now), "a hold: the menu's, never the press too")
        XCTAssertFalse(press(held: SportListPress.holdTime + 0.01).fires(now: now), "just past the long-press time: a hold")
        XCTAssertTrue(press(held: nil).fires(now: now), "no press seen (VoiceOver, a keyboard): it runs")
        XCTAssertTrue(press(held: 0.8, endedAgo: 5).fires(now: now), "an earlier hold the menu took says nothing about this one")
        var waiting = SportListPress()
        waiting.note(pressed: true, at: now.addingTimeInterval(-0.7))
        XCTAssertFalse(waiting.fires(now: now), "the release not noted yet: held this long by now")
        var spent = press(held: 0.8)
        XCTAssertFalse(spent.take(now: now))
        XCTAssertEqual(spent, SportListPress(), "the press is spent")
        XCTAssertTrue(spent.take(now: now), "the next activation runs")
    }

    /// #429: a hold-menu action that opens another pop-up (Record, Choose quality) closes the list first (never two
    /// pop-ups), and the list comes back, on the held row, once that pop-up has gone; a play that took over (Choose
    /// quality's pick) or a list opened meanwhile (a Top Shelf link) keeps it closed. Fails before 1.19.0: the list
    /// never came back (no `SportListReturn`).
    func testTheListComesBackOnTheHeldRowOnceTheActionsPopUpHasGone() {
        let back = SportListReturn(list: "comingUp", row: "g7")
        XCTAssertEqual(back.step(covered: true, played: false, listUp: false), .wait, "the Record pop-up is up")
        XCTAssertEqual(back.step(covered: false, played: false, listUp: false), .reopen, "Back (or Record set): the list again")
        XCTAssertEqual(back.step(covered: false, played: true, listUp: false), .drop, "a play took over")
        XCTAssertEqual(back.step(covered: true, played: true, listUp: false), .drop, "a pick waiting to play")
        XCTAssertEqual(back.step(covered: false, played: false, listUp: true), .drop, "another list opened meanwhile")
        XCTAssertEqual(back.row, "g7", "focus goes back to the held row")
    }

    /// #429: both full lists wire it: their rows note the press (a hold never presses). #452 (1.20.1): a hold-menu
    /// action opens its pop-up over the list, which stays (no gate closing it, no return afterwards).
    func testBothFullListsWireTheHoldRules() throws {
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains(".buttonStyle(SportGameTileStyle(press: $rowPress))"), "Upcoming's rows note the press")
        XCTAssertTrue(upcoming.contains("if rowPress.take(now: Date()) { press(row) }"), "a hold never presses an Upcoming row")
        XCTAssertTrue(upcoming.contains("menuThen(place, action)"), "Upcoming's menu goes through the home")
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(home.contains(".buttonStyle(SportGameTileStyle(press: $tilePress))"), "All live games' tiles note the press")
        XCTAssertTrue(home.contains("guard tilePress.take(now: Date()) else { return }"), "a hold never presses a tile")
        XCTAssertTrue(home.contains(".environment(\\.sportMenuGate, nil)"), "#452: All live games' menu acts over the list")
        XCTAssertFalse(home.contains("awaitReturn"), "#452: no closing and reopening of the list")
    }

    /// #452 (1.20.1): a press opens over a full list only when it opens the Record pop-up (before the game airs, or
    /// Record when it's listed); Watch and a finished game's recording play, and the player replaces everything, so
    /// those close the list first. Fails on 1.20.0: no `opensPopUp` (every press closed the list).
    func testOnlyRecordOpensOverAFullList() throws {
        XCTAssertTrue(SportGamePress.opensPopUp(.record))
        XCTAssertTrue(SportGamePress.opensPopUp(.recordWhenListed))
        XCTAssertFalse(SportGamePress.opensPopUp(.watch))
        XCTAssertFalse(SportGamePress.opensPopUp(.playRecording(7)))
        XCTAssertFalse(SportGamePress.opensPopUp(.playRecordingFromStart(7)))
        XCTAssertFalse(SportGamePress.opensPopUp(.none))
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains("if SportGamePress.opensPopUp(game, app: app) {"), "Upcoming's rows use it")
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(home.contains(".pigPopUp(item: $list, afterClose: afterListClosed, staysUnder: true)"),
                      "the lists stay under what opens from them")
        XCTAssertTrue(home.contains("overList(listCard(shown.list).pigPopUpPresentation(width: nil))"),
                      "on the Apple TV the list's cover presents them over itself")
    }

    private func recordCard(_ title: String, channel id: String) -> RecordRequest {
        let programme = GuideProgramme(title: title, description: nil, startTime: (now.timeIntervalSince1970 + 3600) * 1000,
                                       endTime: (now.timeIntervalSince1970 + 7200) * 1000)
        let channel = GuideChannel(rawID: id, sourceId: 1, name: id, logo: nil, category: nil, programmes: [])
        return RecordRequest(title: title, airings: [.init(channel: channel, programme: programme)])
    }

    /// #452 (Codex R1, high): a session's Record whose failing answer is held back until the viewer has closed Coming up
    /// and opened another game's Record card. The late failure goes through its opening's gate, which refuses: the newer
    /// card stays up, nothing is queued behind it, and the old game's error never shows. Fails on 746: no gate (the
    /// failure called `app.record` directly, which closed the newer card and queued the old game's error).
    func testALateRecordFailureNeverReplacesANewerRecordCard() async throws {
        let presenter = AppPresenter()
        let owner = 1
        var list: SportHomeListRequest? = SportHomeListRequest(list: .comingUp, generation: owner)
        let older = recordCard("Swans v Cats", channel: "fox-old")
        let newer = recordCard("Lions v Hawks", channel: "fox-new")
        // The Record is sent; its failing answer is held until the viewer has moved on.
        let (answers, reply) = AsyncStream<Bool>.makeStream()
        let answer = Task { @MainActor () -> Bool in
            for await made in answers { return made }
            return true
        }
        // Meanwhile: Coming up closed, and another game's Record card opened.
        list = nil
        presenter.present(.record(newer))
        reply.yield(false)
        reply.finish()
        let made = await answer.value
        XCTAssertFalse(made, "the Record failed")
        if SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: presenter, sportPageUp: false) {
            var failed = older
            failed.error = "The recording could not be scheduled."
            presenter.present(.record(failed))
        }
        XCTAssertEqual(presenter.presented?.id, AppPresentation.record(newer).id, "the newer Record card stays")
        XCTAssertNil(presenter.queued, "no error waits behind it")
        XCTAssertFalse(presenter.idle)
        // Coming up opened again (a newer opening) with the newer card still up: still refused.
        list = SportHomeListRequest(list: .comingUp, generation: owner + 1)
        XCTAssertFalse(SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: presenter, sportPageUp: false))
        // The same opening still up, with something over it (a pop-up, or Choose quality): refused; with nothing: shown.
        list = SportHomeListRequest(list: .comingUp, generation: owner)
        XCTAssertFalse(SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: presenter, sportPageUp: false))
        XCTAssertFalse(SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: AppPresenter(), sportPageUp: true))
        XCTAssertTrue(SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: AppPresenter(), sportPageUp: false))
        XCTAssertFalse(SportUpcomingLateFailure.shows(opening: owner, current: SportHomeListRequest(list: .live, generation: owner),
                                                      presenter: AppPresenter(), sportPageUp: false))
        // The card's failure goes through the gate, never straight to `app.record`.
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains("let shown = failureThen? { app.record(event, game: game, error: error) } ?? false"))
        XCTAssertTrue(upcoming.contains("if !shown { await SportRecordFlow.tellLate(event.title, error,"), "#618: else it is told")
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(home.contains("guard SportUpcomingLateFailure.shows(opening: owner, current: list, presenter: app.presenter,"))
    }

    /// #452 (Codex R2, medium): a hold menu's quick Record (and the iPhone's team rule) whose failing answer is held back
    /// until the viewer has opened another game's Record card. The late failure goes through `lateFailureShows`, which
    /// refuses: the newer card stays, nothing queues behind it, the old game's error never shows. With nothing opened or
    /// closed since the press, in the same session, it shows as before; a retired or switched session never. Fails on
    /// 750: the failure checked only the session (the team rule not even that) and called `app.record` directly, which
    /// closed the newer card and queued the old game's error.
    func testALateHoldMenuFailureNeverReplacesANewerRecordCard() async throws {
        let presenter = AppPresenter()
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        let older = recordCard("Swans v Cats", channel: "fox-old")
        let newer = recordCard("Lions v Hawks", channel: "fox-new")
        // The quick Record is pressed (nothing up); its failing answer is held until the viewer has moved on.
        let pressed = presenter.generation
        let (answers, reply) = AsyncStream<Bool>.makeStream()
        let answer = Task { @MainActor () -> Bool in
            for await made in answers { return made }
            return true
        }
        // Meanwhile another game's Record card opened.
        presenter.present(.record(newer))
        reply.yield(false)
        reply.finish()
        let made = await answer.value
        XCTAssertFalse(made, "the Record failed")
        if SportRecordFlow.lateFailureShows(pressed: pressed, presenter: presenter, browse: browse, current: browse) {
            var failed = older
            failed.error = "The recording could not be scheduled."
            presenter.present(.record(failed))
        }
        XCTAssertEqual(presenter.presented?.id, AppPresentation.record(newer).id, "the newer Record card stays")
        XCTAssertNil(presenter.queued, "no error waits behind it")
        // That card closed again before the answer: still refused (the screen changed since the press).
        presenter.hostSet(nil)
        presenter.didDismiss()
        XCTAssertTrue(presenter.idle)
        XCTAssertFalse(SportRecordFlow.lateFailureShows(pressed: pressed, presenter: presenter, browse: browse, current: browse))
        // Nothing opened or closed since the press, the same session: the page with its error, as before.
        let quiet = AppPresenter()
        XCTAssertTrue(SportRecordFlow.lateFailureShows(pressed: quiet.generation, presenter: quiet, browse: browse, current: browse))
        // Another session now: never.
        let other = BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "u"))
        XCTAssertFalse(SportRecordFlow.lateFailureShows(pressed: quiet.generation, presenter: quiet, browse: browse, current: other))
        XCTAssertFalse(SportRecordFlow.lateFailureShows(pressed: quiet.generation, presenter: quiet, browse: browse, current: nil))
        browse.retirePrivateCaches()
        XCTAssertFalse(SportRecordFlow.lateFailureShows(pressed: quiet.generation, presenter: quiet, browse: browse, current: browse))
        // Both failure paths go through the gate, the press's generation taken before the await.
        let flow = try SourceFiles.text("SportGameCard.swift")
        XCTAssertTrue(flow.contains("let pressed = app.presenter.generation"))
        let gated = "guard SportRecordFlow.lateFailureShows(pressed: pressed, presenter: app.presenter, browse: browse, current: app.browse,"
        XCTAssertEqual(flow.components(separatedBy: gated).count - 1, 2, "the quick Record and the team rule")
    }

    /// #452 (Codex fix check): the iPhone's channel picker (Watch another channel) opens through the screen's sport
    /// presenter, not the app presenter. A quick Record's failure held back while the picker opened (still up when it
    /// answers), or opened and closed again, is dropped; with the picker untouched since the press it shows as before.
    /// Fails on 753: the gate compared only the app presenter's generation, so both late failures opened a stale Record
    /// sheet (SportPresenter had no `generation`, the gate no `pages`).
    func testALateHoldMenuFailureNeverOpensAroundTheChannelPicker() async throws {
        let app = AppModel()
        let pages = SportPresenter(app: app)
        let browse = BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        let picked = SportEvent(id: "e2", title: "Lions v Hawks", league: "AFL", startTime: 1, endTime: 2, channels: [])
        let show: @MainActor (Int) -> Bool = { SportRecordFlow.lateFailureShows(pressed: app.presenter.generation, presenter: app.presenter, browse: browse,
                                                      current: browse, pages: pages, pagesPressed: $0) }
        // The quick Record is pressed; its failing answer is held while the viewer opens the picker.
        let pressed = pages.generation
        let (answers, reply) = AsyncStream<Bool>.makeStream()
        let answer = Task { @MainActor () -> Bool in
            for await made in answers { return made }
            return true
        }
        pages.open(picked, .channels)
        reply.yield(false)
        reply.finish()
        let made = await answer.value
        XCTAssertFalse(made)
        XCTAssertFalse(show(pressed), "the picker is up: nothing opens behind it")
        XCTAssertTrue(app.presenter.idle, "the app presenter never moved: its generation alone let it through")
        // The picker closed again before the answer: still dropped.
        pages.presented = nil
        XCTAssertFalse(show(pressed), "opened and closed since the press: dropped")
        // Untouched since the press: shown as before; no sport presenter on the screen: as before.
        XCTAssertTrue(show(pages.generation))
        XCTAssertTrue(SportRecordFlow.lateFailureShows(pressed: app.presenter.generation, presenter: app.presenter,
                                                       browse: browse, current: browse))
        let flow = try SourceFiles.text("SportGameCard.swift")
        XCTAssertTrue(flow.contains("let pagesPressed = pages?.generation"))
        XCTAssertEqual(flow.components(separatedBy: "pages: pages, pagesPressed: pagesPressed) else {\n                        await SportRecordFlow.tellLate(").count - 1, 2,
                       "#618: both are told instead of dropped")
    }

    /// #618: a hold menu's Record that failed after another game's Record card opened: the card stays, and once it has gone
    /// the failure is told, naming its game. Fails before: the failure was dropped, so the game looked booked.
    func testALateFailureIsToldOnceTheNewerCardHasGone() async throws {
        let app = AppModel()
        app.configureClientForTesting(APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        let browse = try XCTUnwrap(app.browse)
        let newer = recordCard("Lions v Hawks", channel: "fox-new")
        app.presenter.present(.record(newer))
        await SportRecordFlow.tellLate("Swans v Cats", "The recording could not be scheduled.", app: app, browse: browse, pages: nil)
        XCTAssertEqual(app.presenter.presented?.id, AppPresentation.record(newer).id, "the newer card stays")
        XCTAssertNil(app.presenter.queued)
        XCTAssertNil(app.presenter.notice, "nothing over it")
        app.presenter.hostSet(nil)
        app.presenter.didDismiss()
        XCTAssertEqual(app.presenter.notice?.text, "Swans v Cats: The recording could not be scheduled.")
    }

    /// #618: the screen's own sport page (Choose quality) is waited for too, and an ended session says nothing.
    func testALateFailureWaitsForTheSportPageAndNeverOutlivesItsSession() async throws {
        let app = AppModel()
        app.configureClientForTesting(APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
        let browse = try XCTUnwrap(app.browse)
        let pages = SportPresenter(app: app)
        pages.open(SportEvent(id: "e2", title: "Lions v Hawks", league: "AFL", startTime: 1, endTime: 2, channels: []), .channels)
        let telling = Task { await SportRecordFlow.tellLate("Swans v Cats", "No.", app: app, browse: browse, pages: pages, every: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(app.presenter.notice, "the picker is up")
        pages.presented = nil
        await telling.value
        XCTAssertEqual(app.presenter.notice?.text, "Swans v Cats: No.")
        app.presenter.endSession()
        XCTAssertNil(app.presenter.notice, "gone with its session")
        browse.retirePrivateCaches()
        await SportRecordFlow.tellLate("Swans v Cats", "No.", app: app, browse: browse, pages: nil)
        XCTAssertNil(app.presenter.notice, "an ended session says nothing")
    }

    /// Fails before the 1.19.0 Codex R1 fix (medium): the held row reached only the Apple TV's focus code, so on the iPad
    /// neither All live games nor Upcoming came back on it (both reopened at the top, the held row below the fold). Both
    /// iPad lists now get the target and scroll it into view; a row the list no longer shows scrolls nowhere. (The
    /// scroll itself needs a simulator check: hold a row below the fold, open Record, go Back.)
    func testBothIPadListsScrollBackToTheHeldRow() throws {
        let ids = (1...20).map { "g\($0)" }
        XCTAssertEqual(SportListReturn.scrollTarget("g17", in: ids), "g17", "the held row, below the fold")
        XCTAssertNil(SportListReturn.scrollTarget("g99", in: ids), "gone from the list: the top")
        XCTAssertNil(SportListReturn.scrollTarget(nil, in: ids), "no return: the top")
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertTrue(home.contains("arriveAt: arrival) { game in"), "All live games on the iPad gets the target")
        XCTAssertTrue(home.contains("SportListReturn.scrollTarget(arriveAt, in: games.map(\\.id))"), "and scrolls to it")
        let upcoming = try SourceFiles.text("SportScheduleViews.swift")
        XCTAssertTrue(upcoming.contains("return SportListReturn.scrollTarget(row?.id, in: rows.map(\\.id))"), "Upcoming finds its row")
        XCTAssertTrue(upcoming.contains(".onAppear { scrollToArrival(rows, proxy: proxy) }"), "and the iPad scrolls to it")
    }

    /// Fails before the 1.19.0 Codex R2 fix (medium): the front page's refresh reconciled All live games only while it was
    /// open, so when the chosen sport's last game ended while Record or Choose quality was up, the return reopened the
    /// list with that stale filter (the TV drew a zero-row list with neither card nor filter; the iPad an empty one while
    /// other sports were live). The return now reconciles against the latest data before it reopens.
    func testAllLiveGamesReopensAgainstTheLatestFrontData() throws {
        let live = ["Football": ["f1", "f2"], "Cricket": ["c1"]]
        let rows: ([String: [String]]) -> (String?) -> [String] = { games in
            { sport in sport.map { games[$0] ?? [] } ?? games.keys.sorted().flatMap { games[$0] ?? [] } }
        }
        let back = SportListReturn(list: "live", row: "f2")
        XCTAssertEqual(back.reopen(sport: "Football", available: ["Cricket", "Football"], rows: rows(live)),
                       .open(sport: "Football", row: "f2"), "nothing changed: the filter and the held row")
        let footballOver = ["Cricket": ["c1"]]
        XCTAssertEqual(back.reopen(sport: "Football", available: ["Cricket"], rows: rows(footballOver)),
                       .open(sport: nil, row: "c1"), "its sport has ended: All sports, on the first row")
        XCTAssertEqual(back.reopen(sport: "Football", available: [], rows: rows([:])), .skip, "no live games: stays closed")
        XCTAssertEqual(back.reopen(sport: nil, available: [], rows: rows([:])), .skip)
        let heldOver = ["Football": ["f1"], "Cricket": ["c1"]]
        XCTAssertEqual(back.reopen(sport: "Football", available: ["Cricket", "Football"], rows: rows(heldOver)),
                       .open(sport: "Football", row: "f1"), "the held game has ended: the first row of the filter")
        XCTAssertEqual(back.reopen(sport: nil, available: ["Cricket", "Football"], rows: rows(heldOver)),
                       .open(sport: nil, row: "c1"), "All sports: the first row")
        // #452 (1.20.1): Record and Choose quality open over the list, which stays, so the home no longer closes and
        // reopens it (the rule above stays for the record; nothing calls it).
        let home = try SourceFiles.text("SportHomePage.swift")
        XCTAssertFalse(home.contains("back.reopen("), "the home never reopens the list: it stays under its pop-ups")
        XCTAssertTrue(home.contains(".pigPopUp(item: $list, afterClose: afterListClosed, staysUnder: true)"), "the list stays")
    }
}
