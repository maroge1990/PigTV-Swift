import XCTest
@testable import PigBase
@testable import RecordingsCore
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// 1.17.0 (Mocks 12-18): Recordings › Recorded's pure rules (`RecordedRules`): the strip, Continue watching, the library's
/// tiles (a game's parts and a programme's episodes grouped, one part a single tile), the counts line, the filter, press
/// by context, the play choice and hold menu rows, Select several and focus after a removal.
final class RecordedRulesTests: XCTestCase {
    private let hour = 3_600_000.0
    private let day = 86_400_000.0
    /// Noon on 10 Dec 2026, UTC.
    private let base = 1_797_076_800_000.0

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func rec(_ id: Int, _ title: String, at: Double, channel: String? = "Fox Sports 503", status: String = "completed",
                     duration: Double = 5400, position: Double? = nil, watched: Bool? = nil, game: String? = nil,
                     live: Bool? = nil) -> Recording {
        var json: [String: Any] = ["id": id, "title": title, "started_at": at, "status": status, "duration_sec": duration]
        if let channel { json["channel_name"] = channel }
        if let position { json["position_sec"] = position }
        if let watched { json["watched"] = watched }
        if let game { json["gameId"] = game }
        if let live { json["watch_live"] = live }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(Recording.self, from: data)
    }

    private func progress(_ item: Recording) -> RecordingProgress { item.progress() }

    private func sportFacts(_ sport: [Int: RecordedRules.Facts]) -> (Recording) -> RecordedRules.Facts {
        { sport[$0.id] ?? .none }
    }

    // MARK: Words

    func testDurationAndProgressWords() {
        XCTAssertEqual(RecordedRules.duration(5400), "1 h 30 min")
        XCTAssertEqual(RecordedRules.duration(3600), "1 h")
        XCTAssertEqual(RecordedRules.duration(2280), "38 min")
        XCTAssertEqual(RecordedRules.duration(10), "1 min")
        XCTAssertEqual(RecordedRules.progressWords(position: 2280, duration: 5400), "38 min of 1 h 30 min")
    }

    func testSectionTitlesCarryTheirCounts() {
        XCTAssertEqual(RecordedRules.sectionTitle(.recorded, scheduled: 3, recurring: 2), "Recorded")
        XCTAssertEqual(RecordedRules.sectionTitle(.scheduled, scheduled: 3, recurring: 2), "Scheduled 3")
        XCTAssertEqual(RecordedRules.sectionTitle(.recurring, scheduled: 3, recurring: 2), "Recurring 2")
    }

    // MARK: Continue watching

    func testContinueWatchingIsPartlyWatchedNewestFirst() {
        let items = [rec(1, "Old", at: base - 3 * day, position: 600),
                     rec(2, "New", at: base - day, position: 900),
                     rec(3, "Fresh", at: base),
                     rec(4, "Done", at: base, position: 5300, watched: true),
                     rec(5, "Now", at: base, status: "recording", position: 600)]
        XCTAssertEqual(RecordedRules.continueWatching(items, progress: progress).map(\.id), [2, 1])
    }

    // MARK: Grouping

    func testOneGamesRecordingsAreOneEventTile() {
        let items = [rec(1, "Cricket: Australia v England", at: base, game: "espn:cricket:1"),
                     rec(2, "Cricket: Australia v England", at: base + day, game: "espn:cricket:1"),
                     rec(3, "AFL: Collingwood v Carlton", at: base, game: "espn:afl:9")]
        let tiles = RecordedRules.tiles(items, facts: { _ in RecordedRules.Facts(isSport: true) }, calendar: utc)
        XCTAssertEqual(tiles.count, 2)
        let event = tiles.first { $0.kind == .event }
        XCTAssertEqual(event?.ids, [1, 2], "a game's parts are one tile, oldest first")
        XCTAssertEqual(tiles.first { $0.kind == .single }?.ids, [3], "one recording of a game is a single tile")
    }

    func testSportWithTheSameTitleOnConsecutiveDaysIsOneEventAndAGapSplitsIt() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let items = [rec(1, "Cricket: 2nd Test Day 1", at: base),
                     rec(2, "Cricket: 2nd Test Day 2", at: base + day),
                     rec(3, "Cricket: 2nd Test Day 3", at: base + 2 * day),
                     rec(4, "Cricket: 2nd Test Day 1", at: base + 10 * day)]
        let tiles = RecordedRules.tiles(items, facts: facts, calendar: utc)
        XCTAssertEqual(tiles.filter { $0.kind == .event }.map(\.ids), [[1, 2, 3]])
        XCTAssertEqual(tiles.filter { $0.kind == .single }.map(\.ids), [[4]], "ten days on is another event (here one part)")
        let event = tiles.first { $0.kind == .event }!
        XCTAssertEqual(RecordedRules.title(event), "Cricket: 2nd Test")
        XCTAssertEqual(RecordedRules.partNames(event, calendar: utc), ["Day 1", "Day 2", "Day 3"])
    }

    func testAGrandPrixWeekendsSessionsAreOneEventNamedBySession() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let items = [rec(1, "F1: Singapore Grand Prix · Practice 1", at: base),
                     rec(2, "F1: Singapore Grand Prix - Qualifying", at: base + day),
                     rec(3, "F1: Singapore Grand Prix: Race", at: base + 2 * day)]
        let tiles = RecordedRules.tiles(items, facts: facts, calendar: utc)
        XCTAssertEqual(tiles.count, 1)
        XCTAssertEqual(tiles[0].kind, .event)
        XCTAssertEqual(RecordedRules.title(tiles[0]), "F1: Singapore Grand Prix")
        XCTAssertEqual(RecordedRules.partNames(tiles[0], calendar: utc), ["Practice 1", "Qualifying", "Race"])
        XCTAssertEqual(RecordedRules.partsWords(tiles[0]), "3 parts")
    }

    func testAProgrammesEpisodesOnOneChannelAreASeries() {
        let items = [rec(1, "The Chase", at: base, channel: "Seven"),
                     rec(2, "The Chase", at: base + day, channel: "Seven"),
                     rec(3, "The Chase", at: base + 2 * day, channel: "Nine"),
                     rec(4, "Gardening Australia", at: base, channel: "ABC")]
        let tiles = RecordedRules.tiles(items, facts: { _ in .none }, calendar: utc)
        let series = tiles.filter { $0.kind == .series }
        XCTAssertEqual(series.map(\.ids), [[1, 2]], "same title and channel; another channel is another tile")
        XCTAssertEqual(RecordedRules.partNames(series[0]), ["Episode 1", "Episode 2"])
        XCTAssertEqual(RecordedRules.partsWords(series[0]), "2 episodes")
        XCTAssertEqual(tiles.filter { $0.kind == .single }.count, 2, "one episode is a single tile, never a panel")
    }

    func testPartsOnOneDayAreToldApartByChannelElsePartN() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let two = [rec(1, "Arsenal v Spurs", at: base, channel: "Optus 1", game: "g"),
                   rec(2, "Arsenal v Spurs", at: base + hour, channel: "Optus 2", game: "g")]
        let tile = RecordedRules.tiles(two, facts: facts, calendar: utc)[0]
        XCTAssertEqual(RecordedRules.partNames(tile, calendar: utc), ["Optus 1", "Optus 2"])
        let same = [rec(1, "Arsenal v Spurs", at: base, channel: "Optus 1", game: "g"),
                    rec(2, "Arsenal v Spurs", at: base + hour, channel: "Optus 1", game: "g")]
        XCTAssertEqual(RecordedRules.partNames(RecordedRules.tiles(same, facts: facts, calendar: utc)[0], calendar: utc),
                       ["Part 1", "Part 2"])
    }

    func testTheLibraryIsRecordingNowFirstThenNewest() {
        let items = [rec(1, "A", at: base - day), rec(2, "B", at: base), rec(3, "C", at: base - 2 * day, status: "recording")]
        XCTAssertEqual(RecordedRules.tiles(items, facts: { _ in .none }, calendar: utc).map(\.ids), [[3], [2], [1]])
    }

    // MARK: Watch state

    func testATilesWatchState() {
        let event = RecordedRules.Tile(id: "e", kind: .event, parts: [rec(1, "X", at: base, watched: true),
                                                                     rec(2, "X", at: base + day)])
        XCTAssertEqual(RecordedRules.state(event, progress: progress), .inProgress, "some watched, some not")
        let fresh = RecordedRules.Tile(id: "f", kind: .event, parts: [rec(1, "X", at: base), rec(2, "X", at: base + day)])
        XCTAssertEqual(RecordedRules.state(fresh, progress: progress), .unwatched)
        let done = RecordedRules.Tile(id: "d", kind: .event, parts: [rec(1, "X", at: base, watched: true),
                                                                    rec(2, "X", at: base + day, watched: true)])
        XCTAssertEqual(RecordedRules.state(done, progress: progress), .watched)
        XCTAssertEqual(RecordedRules.watchedWords(event, progress: progress), "1 of 2 watched")
        let now = RecordedRules.Tile(id: "n", kind: .single, parts: [rec(3, "Y", at: base, status: "recording")])
        XCTAssertEqual(RecordedRules.state(now, progress: progress), .recording)
    }

    // MARK: Counts line and filter

    func testCountsLine() {
        let tiles = [RecordedRules.Tile(id: "a", kind: .event, parts: [rec(1, "X", at: base), rec(2, "X", at: base)]),
                     RecordedRules.Tile(id: "b", kind: .single, parts: [rec(3, "Y", at: base)])]
        XCTAssertEqual(RecordedRules.countsLine(tiles, filter: .none), "Newest first · 2 titles · 3 recordings")
        XCTAssertEqual(RecordedRules.countsLine([tiles[1]], filter: .none), "Newest first · 1 title · 1 recording")
        var filter = RecordedRules.Filter()
        filter.watch = .unwatched
        XCTAssertEqual(RecordedRules.countsLine(tiles, filter: filter), "Newest first · 2 matches")
        XCTAssertEqual(RecordedRules.countsLine([tiles[0]], filter: filter), "Newest first · 1 match")
        XCTAssertEqual(RecordedRules.matchesLine(7), "Library · 7 matches")
    }

    func testTheFilterKeepsWhatItSaysAndShowsOnlyRelevantRows() {
        let arsenal = RecordedRules.Facts(isSport: true, sport: "Football", league: "Premier League", teams: ["Arsenal", "Spurs"])
        let afl = RecordedRules.Facts(isSport: true, sport: "Australian football", league: "AFL", teams: ["Collingwood", "Carlton"])
        let facts = sportFacts([1: arsenal, 2: afl])
        let items = [rec(1, "Arsenal v Spurs", at: base), rec(2, "Collingwood v Carlton", at: base - day, position: 600),
                     rec(3, "The Chase", at: base - 2 * day, channel: "Seven", watched: true)]
        let tiles = RecordedRules.tiles(items, facts: facts, calendar: utc)

        var filter = RecordedRules.Filter()
        XCTAssertEqual(RecordedRules.rows(tiles: tiles, filter, facts: facts, progress: progress),
                       [.content, .watch, .sport, .league, .team, .sort])
        filter.content = .shows
        XCTAssertEqual(RecordedRules.filtered(tiles, filter, facts: facts, progress: progress).flatMap(\.ids), [3])
        XCTAssertEqual(RecordedRules.rows(tiles: tiles, filter, facts: facts, progress: progress), [.content, .watch, .sort],
                       "no Sport, League or Team with Shows")
        filter = RecordedRules.Filter()
        filter.team = "Arsenal"
        XCTAssertEqual(RecordedRules.filtered(tiles, filter, facts: facts, progress: progress).flatMap(\.ids), [1])
        XCTAssertEqual(RecordedRules.pillTitle(filter), "Arsenal")
        filter = RecordedRules.Filter()
        filter.watch = .inProgress
        XCTAssertEqual(RecordedRules.filtered(tiles, filter, facts: facts, progress: progress).flatMap(\.ids), [2])
        filter.watch = .watched
        XCTAssertEqual(RecordedRules.filtered(tiles, filter, facts: facts, progress: progress).flatMap(\.ids), [3])
        // With no sport facts at all, the sport rows do not show.
        XCTAssertEqual(RecordedRules.rows(tiles: tiles, .none, facts: { _ in .none }, progress: progress), [.content, .watch, .sort])
    }

    func testAChoiceGoneFromTheLibraryIsDroppedAndRowsCycle() {
        let facts = sportFacts([1: RecordedRules.Facts(isSport: true, sport: "Football", league: "Premier League", teams: ["Arsenal"])])
        let tiles = RecordedRules.tiles([rec(1, "Arsenal v Spurs", at: base)], facts: facts, calendar: utc)
        var filter = RecordedRules.Filter()
        filter.team = "Liverpool"
        XCTAssertNil(RecordedRules.normalized(filter, tiles: tiles, facts: facts, progress: progress).team)
        var next = RecordedRules.next(.sport, .none, tiles: tiles, facts: facts, progress: progress)
        XCTAssertEqual(next.sport, "Football")
        next = RecordedRules.next(.sport, next, tiles: tiles, facts: facts, progress: progress)
        XCTAssertNil(next.sport, "after the last choice, back to All sports")
        next = RecordedRules.next(.content, .none, tiles: tiles, facts: facts, progress: progress)
        XCTAssertEqual(next.content, .sport)
        XCTAssertEqual(RecordedRules.pillTitle(next), "Sport")
        XCTAssertEqual(RecordedRules.pillTitle(.none), "All")
        var sorted = RecordedRules.Filter()
        sorted.sort = .oldest
        XCTAssertFalse(sorted.isActive, "the sort alone leaves the pill at All")
    }

    /// Codex R1 (high): two games the server links, with the same title on consecutive days, stay two tiles.
    func testRecordingsOfDifferentGamesAreNeverGroupedByTitle() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let items = [rec(1, "Cricket: Australia v England", at: base, game: "espn:cricket:1"),
                     rec(2, "Cricket: Australia v England", at: base + day, game: "espn:cricket:2")]
        let tiles = RecordedRules.tiles(items, facts: facts, calendar: utc)
        XCTAssertEqual(tiles.map(\.kind), [.single, .single])
        XCTAssertEqual(Set(tiles.map(\.ids)), [[1], [2]], "a Delete of either takes only its own recording")
    }

    /// Codex R1 (high): a recording in progress is never chosen in Select several, and its Delete asks first.
    func testARecordingInProgressAsksBeforeDeleteAndIsNotSelectable() {
        let live = RecordedRules.Tile(id: "r:1", kind: .single, parts: [rec(1, "Live game", at: base, status: "recording")])
        let done = RecordedRules.Tile(id: "r:2", kind: .single, parts: [rec(2, "Done", at: base)])
        let group = RecordedRules.Tile(id: "e", kind: .event, parts: [rec(3, "Test", at: base), rec(4, "Test", at: base + day, status: "recording")])
        XCTAssertTrue(RecordedRules.deleteAsks(live))
        XCTAssertTrue(RecordedRules.deleteAsks(group))
        XCTAssertFalse(RecordedRules.deleteAsks(done))
        XCTAssertEqual(RecordedRules.stopAndDeleteTitle(live), "Stop and delete Live game?")
        XCTAssertEqual(RecordedRules.stopAndDeleteMessage(group), "The recording in progress stops, and all 2 parts and their files are deleted.")
        var selection = RecordedRules.Selection()
        selection.toggle(live)
        selection.toggle(group)
        XCTAssertTrue(selection.isEmpty, "nothing still recording is chosen")
        selection.toggle(done)
        XCTAssertEqual(selection.count, 1)
    }

    /// Codex R2 (high): a group made from titles alone asks before its Delete and lists each part; one game's parts
    /// (one game id) do not ask.
    func testAGroupMadeFromTitlesAsksAndListsItsParts() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let byTitle = RecordedRules.tiles([rec(1, "Cricket: Australia v England", at: base),
                                           rec(2, "Cricket: Australia v England", at: base + day)], facts: facts, calendar: utc)
        let byGame = RecordedRules.tiles([rec(3, "AFL: Collingwood v Carlton", at: base, game: "espn:afl:9"),
                                          rec(4, "AFL: Collingwood v Carlton", at: base + hour, channel: "Seven", game: "espn:afl:9")],
                                         facts: facts, calendar: utc)
        XCTAssertEqual(byTitle.count, 1)
        XCTAssertTrue(RecordedRules.deleteAsks(byTitle[0]))
        XCTAssertFalse(RecordedRules.deleteAsks(byGame[0]), "one game's parts are one thing")
        XCTAssertEqual(RecordedRules.confirmTitle(byTitle[0]), "Delete these 2 parts?")
        XCTAssertEqual(RecordedRules.confirmButton(byTitle[0]), "Delete 2")
        XCTAssertEqual(RecordedRules.partLine(name: "Day 2", channel: "Fox Cricket", day: "Fri 4 Dec"), "Day 2 · Fox Cricket · Fri 4 Dec")
        let series = RecordedRules.Tile(id: "s:x", kind: .series, parts: [rec(5, "The Chase", at: base), rec(6, "The Chase", at: base + day)])
        XCTAssertTrue(RecordedRules.deleteAsks(series))
    }

    /// Codex fix check (high): Delete N that takes a group made from titles reviews its recordings first.
    func testDeleteNOfAGroupMadeFromTitlesReviewsFirst() {
        let facts: (Recording) -> RecordedRules.Facts = { _ in RecordedRules.Facts(isSport: true) }
        let byTitle = RecordedRules.tiles([rec(1, "Cricket: Australia v England", at: base),
                                           rec(2, "Cricket: Australia v England", at: base + day)], facts: facts, calendar: utc)
        let single = RecordedRules.Tile(id: "r:9", kind: .single, parts: [rec(9, "News", at: base)])
        var selection = RecordedRules.Selection()
        selection.toggle(single)
        XCTAssertFalse(selection.needsReview(in: byTitle + [single]))
        selection.toggle(byTitle[0])
        XCTAssertTrue(selection.needsReview(in: byTitle + [single]))
        XCTAssertEqual(RecordedRules.reviewTitle(3), "Delete these 3 recordings?")
        // Codex fix check 2 (high): a refresh that hid one while the question was open asks again.
        XCTAssertTrue(RecordedRules.reviewHolds(reviewed: [1, 2, 9], now: [9, 1, 2]))
        selection.keep([single])
        XCTAssertFalse(RecordedRules.reviewHolds(reviewed: [1, 2, 9], now: selection.deletable(in: [single])))
    }

    /// Codex R2 (high): Delete N takes only what is chosen and still on screen, never a recording still recording.
    func testDeleteNTakesOnlyWhatIsOnScreen() {
        let a = RecordedRules.Tile(id: "r:1", kind: .single, parts: [rec(1, "A", at: base)])
        let b = RecordedRules.Tile(id: "r:2", kind: .single, parts: [rec(2, "B", at: base)])
        var selection = RecordedRules.Selection()
        selection.toggle(a)
        selection.toggle(b)
        XCTAssertEqual(selection.deletable(in: [a]), [1], "B left the filtered view: not deleted unseen")
        selection.keep([a])
        XCTAssertEqual(selection.count, 1)
    }

    /// Codex R1 (high): Select several from a Continue watching card takes that episode's whole library tile.
    func testAContinueCardsSelectionIsItsLibraryTile() {
        let items = [rec(1, "The Chase", at: base, channel: "Seven", position: 600),
                     rec(2, "The Chase", at: base - day, channel: "Seven")]
        let tiles = RecordedRules.tiles(items, facts: { _ in .none }, calendar: utc)
        let tile = RecordedRules.tile(containing: 1, in: tiles)
        XCTAssertEqual(tile?.kind, .series)
        XCTAssertEqual(Set(tile?.ids ?? []), [1, 2])
    }

    /// Codex R1 (medium): a delete of several that partly fails says which, whatever order the answers came in.
    func testABatchThatPartlyFailsSaysWhich() {
        XCTAssertNil(RecordedRules.batchFailureWords(total: 3, failed: [], unconfirmed: []))
        XCTAssertEqual(RecordedRules.batchFailureWords(total: 3, failed: ["Day 2"], unconfirmed: []),
                       "1 of 3 recordings not deleted: Day 2. They are back in the library.")
        XCTAssertEqual(RecordedRules.batchFailureWords(total: 2, failed: [], unconfirmed: ["Day 1"]), "1 of 2 not confirmed yet: Day 1.")
        XCTAssertEqual(RecordedRules.batchFailureWords(total: 2, failed: [], unconfirmed: [], restarted: ["Day 2"]),
                       "1 of 2 kept, recording again: Day 2.")
    }

    func testChoosingAnOptionInTheFilterPanel() {
        let arsenal = RecordedRules.Facts(isSport: true, sport: "Football", league: "Premier League", teams: ["Arsenal", "Spurs"])
        let afl = RecordedRules.Facts(isSport: true, sport: "Australian football", league: "AFL", teams: ["Collingwood", "Carlton"])
        let facts = sportFacts([1: arsenal, 2: afl])
        let tiles = RecordedRules.tiles([rec(1, "Arsenal v Spurs", at: base), rec(2, "Collingwood v Carlton", at: base - day)],
                                        facts: facts, calendar: utc)
        XCTAssertEqual(RecordedRules.options(.sport, tiles: tiles, .none, facts: facts, progress: progress),
                       [nil, "Australian football", "Football"])
        XCTAssertEqual(RecordedRules.options(.watch, tiles: tiles, .none, facts: facts, progress: progress),
                       ["All", "Unwatched", "In progress", "Watched"])
        XCTAssertEqual(RecordedRules.optionTitle(.team, nil), "All teams")
        var filter = RecordedRules.choosing(.team, "Arsenal", .none, tiles: tiles, facts: facts, progress: progress)
        XCTAssertEqual(filter.team, "Arsenal")
        XCTAssertTrue(RecordedRules.isChosen(.team, "Arsenal", filter))
        filter = RecordedRules.choosing(.sport, "Australian football", filter, tiles: tiles, facts: facts, progress: progress)
        XCTAssertEqual(filter.sport, "Australian football")
        XCTAssertNil(filter.team, "a new sport clears the team")
        filter = RecordedRules.choosing(.watch, "Unwatched", filter, tiles: tiles, facts: facts, progress: progress)
        XCTAssertEqual(filter.watch, .unwatched)
        XCTAssertTrue(RecordedRules.isChosen(.watch, "Unwatched", filter))
        filter = RecordedRules.choosing(.content, "Shows", filter, tiles: tiles, facts: facts, progress: progress)
        XCTAssertNil(filter.sport, "Shows drops the sport")
        XCTAssertEqual(RecordedRules.filterPill(.none), "All · Filter")
        XCTAssertEqual(RecordedRules.filterPill(filter), "Shows · Unwatched · Filter")
    }

    func testTheEmptyLibraryDropsTheHintLineOnTheTVAndIPad() {
        XCTAssertEqual(RecordedRules.emptyText(phone: false), "")
        XCTAssertEqual(RecordedRules.emptyText(phone: true), PageWords.noRecordingsText)
        XCTAssertEqual(RecordedRules.removeDownload, "Remove download")
    }

    func testSortOrders() {
        let tiles = RecordedRules.tiles([rec(1, "Zebra", at: base - day), rec(2, "apple", at: base), rec(3, "Mango", at: base - 2 * day)],
                                        facts: { _ in .none }, calendar: utc)
        XCTAssertEqual(RecordedRules.sorted(tiles, by: .newest).flatMap(\.ids), [2, 1, 3])
        XCTAssertEqual(RecordedRules.sorted(tiles, by: .oldest).flatMap(\.ids), [3, 1, 2])
        XCTAssertEqual(RecordedRules.sorted(tiles, by: .title).flatMap(\.ids), [2, 3, 1])
    }

    // MARK: Press, play choice, hold menu

    func testPressPlaysByContext() {
        XCTAssertEqual(RecordedRules.press(rec(1, "A", at: base), progress: .none), .watch)
        XCTAssertEqual(RecordedRules.press(rec(2, "A", at: base, status: "recording", live: true), progress: .none), .live)
        XCTAssertEqual(RecordedRules.press(rec(3, "A", at: base, status: "recording"), progress: .none), .details)
        let group = RecordedRules.Tile(id: "e", kind: .event, parts: [rec(1, "A", at: base), rec(2, "A", at: base + day)])
        XCTAssertEqual(RecordedRules.press(group, progress: progress), .panel)
        XCTAssertEqual(RecordedRules.choices(live: false), [.resume, .startAgain])
        XCTAssertEqual(RecordedRules.choices(live: true), [.watchFromStart, .watchFromLive])
        XCTAssertEqual(RecordedRules.choiceMeta(competition: "Premier League", channel: "Optus", day: "Today", part: (1, 5)),
                       "Premier League · 2 of 5")
        XCTAssertEqual(RecordedRules.choiceMeta(competition: nil, channel: "ABC", day: "Yesterday", part: nil), "ABC · Yesterday")
    }

    func testHoldMenuRows() {
        let single = RecordedRules.Tile(id: "r", kind: .single, parts: [rec(1, "A", at: base)])
        XCTAssertEqual(RecordedRules.holdRows(single, progress: progress), [.startAgain, .watched, .delete, .selectSeveral])
        let watched = RecordedRules.Tile(id: "w", kind: .single, parts: [rec(1, "A", at: base, watched: true)])
        XCTAssertEqual(RecordedRules.holdRows(watched, progress: progress), [.startAgain, .unwatched, .delete, .selectSeveral])
        let making = RecordedRules.Tile(id: "m", kind: .single, parts: [rec(1, "A", at: base, status: "recording")])
        XCTAssertEqual(RecordedRules.holdRows(making, progress: progress), [.delete, .selectSeveral])
        let group = RecordedRules.Tile(id: "e", kind: .event, parts: [rec(1, "A", at: base), rec(2, "A", at: base + day)])
        XCTAssertEqual(RecordedRules.holdRows(group, progress: progress), [.watched, .delete, .selectSeveral])
        XCTAssertEqual(RecordedRules.deletedWords(3), "3 recordings deleted")
        XCTAssertEqual(RecordedRules.deletedWords(1), "1 recording deleted")
    }

    // MARK: Select several, focus

    func testSelectionTakesAGroupWhole() {
        let group = RecordedRules.Tile(id: "e", kind: .event, parts: [rec(1, "A", at: base), rec(2, "A", at: base + day)])
        let single = RecordedRules.Tile(id: "r", kind: .single, parts: [rec(3, "B", at: base)])
        var selection = RecordedRules.Selection()
        selection.toggle(group)
        selection.toggle(single)
        XCTAssertEqual(selection.count, 3)
        XCTAssertTrue(selection.contains(group))
        selection.toggle(group)
        XCTAssertEqual(selection.count, 1)
        XCTAssertFalse(selection.contains(group))
        selection.keep([group])
        XCTAssertTrue(selection.isEmpty, "a recording gone from the library is not kept")
        XCTAssertEqual(RecordedRules.selectedHeading(3), "3 selected")
        XCTAssertEqual(RecordedRules.deleteTitle(3), "Delete 3")
    }

    func testFocusAfterARemovalGoesToTheNextElseThePrevious() {
        let order = ["a", "b", "c", "d"]
        XCTAssertEqual(RecordedRules.focusAfterRemoval(order: order, removed: ["b"], focused: "b"), "c")
        XCTAssertEqual(RecordedRules.focusAfterRemoval(order: order, removed: ["d"], focused: "d"), "c")
        XCTAssertEqual(RecordedRules.focusAfterRemoval(order: order, removed: ["b", "c", "d"], focused: "c"), "a")
        XCTAssertEqual(RecordedRules.focusAfterRemoval(order: order, removed: ["a"], focused: "c"), "c")
        XCTAssertNil(RecordedRules.focusAfterRemoval(order: ["a"], removed: ["a"], focused: "a"))
    }

    func testTheReleaseOfAHoldDoesNotPress() {
        var gate = RecordedRules.HoldGate()
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(gate.pressed(at: now), "a plain press acts")
        gate.held(at: now)
        XCTAssertFalse(gate.pressed(at: now.addingTimeInterval(0.4)), "the hold's own release is swallowed")
        XCTAssertTrue(gate.pressed(at: now.addingTimeInterval(0.5)), "and only that one")
        gate.held(at: now)
        XCTAssertTrue(gate.pressed(at: now.addingTimeInterval(5)), "a release never delivered does not swallow a later press")
    }

    // MARK: #460 (Board H, H1): the Sport hub's card

    /// A sport recording as the server sends it since 3.15.0: its game link, league, sport and the two sides' colours.
    private func hubRec(_ id: Int, position: Double? = nil, watched: Bool? = nil, status: String = "completed") -> Recording {
        var json: [String: Any] = ["id": id, "title": "Liverpool v Chelsea", "started_at": base, "status": status,
                                   "duration_sec": 5400.0, "channel_name": "Optus Sport", "gameId": "soccer/eng.1:\(id)",
                                   "league": "EPL", "sport": "Soccer",
                                   "teams": [["name": "Liverpool", "color": "c8102e"], ["name": "Chelsea", "color": "034694"]]]
        if let position { json["position_sec"] = position }
        if let watched { json["watched"] = watched }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(Recording.self, from: data)
    }

    private func hub(_ tile: RecordedRules.Tile, sport: Bool = true) -> RecordedRules.HubCard {
        RecordedRules.hubCard(tile, state: RecordedRules.state(tile, progress: progress), isSport: sport, followed: false,
                              front: nil, labels: [:], progress: progress)
    }

    /// #460: with no front page (its game long gone, or Sport never opened) a recording is still the hub's card: its own
    /// league names the competition and picks the line art, its own team colours tint it. Fails before #460: the page drew
    /// `RecordedCard` from the loaded game alone (`RecordingsTV.game`'s league: no game, no league, no tint, no art), and
    /// there was no `RecordedRules.hubCard` or `ownLeague`.
    func testARecordingIsTheHubsCardFromItsOwnLeagueAndColours() {
        let item = hubRec(1)
        let card = hub(RecordedRules.Tile(id: "r:1", kind: .single, parts: [item]))
        XCTAssertTrue(card.isSport)
        XCTAssertEqual(card.league, "EPL", "the recording's own league, no front game")
        XCTAssertNotNil(card.left)
        XCTAssertEqual(card.left, SportHomeRules.catchUpCard(item, front: nil, labels: [:]).competition, "as the hub words it")
        XCTAssertEqual(card.sides.map(\.name), ["Liverpool", "Chelsea"])
        let tint = SportCardTint.fill(sides: [SportCardTint.Side(color: "c8102e", alternateColor: nil),
                                              SportCardTint.Side(color: "034694", alternateColor: nil)], league: "EPL")
        XCTAssertNotEqual(tint, .league)
        XCTAssertEqual(card.fill, tint, "the sides' team tints from the recording's colours")
        XCTAssertEqual(card.art, SportHomeRules.lineArt(league: "EPL", sport: "Soccer", compact: false))
        XCTAssertEqual(card.corner, .length("1 h 30 min"), "the hub's corner: the length")
        XCTAssertEqual(card.progress, 0, "unwatched: an empty track")
        let own = RecordedRules.ownLeague(item)
        XCTAssertEqual(own.league, "EPL")
        XCTAssertEqual(own.sport, "Soccer")
        XCTAssertNil(RecordedRules.ownLeague(rec(2, "News", at: base)).league, "an older server sends none")
    }

    /// #460 (H1): a watched card keeps its full colour with a full bar; a partly watched one its share; a group its
    /// parts' share and its parts in the corner; one recording now the red "Recording" with the rose dot; a programme
    /// the hub's plain fallback. Fails before #460: a watched card was drawn at 60 % opacity with no bar, and there was no
    /// `hubCard` or `barFraction`.
    func testAWatchedCardIsNotDimmedAndItsBarIsFull() throws {
        let watched = hubRec(3, position: 5300, watched: true)
        let watchedTile = RecordedRules.Tile(id: "r:3", kind: .single, parts: [watched])
        XCTAssertEqual(RecordedRules.state(watchedTile, progress: progress), .watched)
        XCTAssertEqual(hub(watchedTile).progress, 1, "watched: a full bar")
        XCTAssertEqual(hub(watchedTile).fill, hub(RecordedRules.Tile(id: "r:1", kind: .single, parts: [hubRec(1)])).fill,
                       "the same full colour as an unwatched card")
        let partly = RecordedRules.Tile(id: "r:4", kind: .single, parts: [hubRec(4, position: 2700)])
        XCTAssertEqual(hub(partly).progress, 0.5, accuracy: 0.001)
        let group = RecordedRules.Tile(id: "s:x", kind: .series, parts: [rec(5, "Gardening", at: base - day, watched: true),
                                                                       rec(6, "Gardening", at: base)])
        XCTAssertEqual(hub(group, sport: false).progress, 0.5, accuracy: 0.001, "one of two episodes watched")
        XCTAssertEqual(hub(group, sport: false).corner, .length("2 episodes"))
        let now = RecordedRules.Tile(id: "r:7", kind: .single, parts: [hubRec(7, status: "recording")])
        XCTAssertEqual(hub(now).corner, .live(status: RecordedRules.recordingWord, mark: nil), "one dot, the red one")
        let show = hub(RecordedRules.Tile(id: "r:8", kind: .single, parts: [rec(8, "The Headlines", at: base, channel: "ABC")]),
                       sport: false)
        XCTAssertFalse(show.isSport)
        XCTAssertNil(show.left)
        XCTAssertEqual(show.title, "The Headlines")
        XCTAssertEqual(show.subtitle, "ABC")
        XCTAssertEqual(show.fill, .league)
        XCTAssertNil(show.art)
        let page = try SourceFiles.text("RecordedPage.swift")
        XCTAssertFalse(page.contains("state == .watched && selected == nil ? 0.6"), "no dimmed watched card")
        XCTAssertTrue(page.contains("SportHomeCard("), "the hub's card")
    }

    /// #460 (H1): the Library is three of the Sport hub's cards across (its width, height, family and gap for the same
    /// room), more rows peeking below; Continue watching is three whole cards and 30 % of a fourth at the right edge, at
    /// the hub's card height. Fails before #460: four columns of a card 0.56 of its width high, Continue watching half its
    /// width high, the Apple TV's gap 40.
    func testTheLibraryIsThreeHubCardsAcrossAndContinueWatchingPeeksAFourth() {
        #if os(tvOS)
        let layout = RecordedLayout(width: 1760, height: 893)
        #else
        let layout = RecordedLayout(width: 1376, height: 932)
        #endif
        XCTAssertEqual(layout.columns, 3)
        let hub = SportHomeLayout.make(width: Double(layout.content), height: Double(layout.height),
                                       portrait: layout.portrait, device: layout.device)
        XCTAssertEqual(Double(layout.cardWidth), hub.cardWidth)
        XCTAssertEqual(Double(layout.cardHeight), hub.cardHeight)
        XCTAssertEqual(layout.metrics.fixed, SportLiveGridRules.home(layout.device), "the hub's card family")
        XCTAssertEqual(Double(RecordedLayout.gap), SportHomeLayout.gap)
        XCTAssertLessThanOrEqual(3 * layout.cardWidth + 2 * RecordedLayout.gap, layout.content)
        // Continue watching: three whole cards and gaps, then the fourth's first 30 % (whole points: within 4).
        let peek = layout.content - 3 * (layout.continueWidth + RecordedLayout.gap)
        XCTAssertGreaterThan(peek, 0)
        XCTAssertLessThan(peek, layout.continueWidth)
        XCTAssertEqual(peek, RecordedLayout.continuePeek * layout.continueWidth, accuracy: 4)
        XCTAssertEqual(layout.continueHeight, layout.cardHeight)
        XCTAssertEqual(layout.continueMetrics.fixed, layout.metrics.fixed)
        #if os(tvOS)
        XCTAssertEqual(layout.device, .tv)
        XCTAssertEqual(layout.cardWidth, 570, "(1760 - 2 x 24) / 3, as the hub's")
        XCTAssertEqual(layout.continueWidth, 511, "(1760 - 3 x 24) / 3.3")
        #else
        XCTAssertEqual(layout.device, .pad13)
        XCTAssertEqual(layout.cardWidth, 432, "the 13-inch hub's card")
        XCTAssertEqual(layout.continueWidth, 387, "(1328 - 3 x 16) / 3.3")
        XCTAssertEqual(RecordedLayout(width: 1032, height: 1276).device, .pad13, "13-inch portrait, by its window")
        XCTAssertTrue(RecordedLayout(width: 1032, height: 1276).portrait)
        XCTAssertEqual(RecordedLayout(width: 1210, height: 734).device, .pad11)
        #endif
    }

    /// #460 (Codex R1, medium): an old EPL recording whose league is no longer followed (the front page has no entry for
    /// it) stays under its stored sport, beside a followed league's recording of the same sport. Fails before: the page
    /// took `SportFrontLayout.sport`, the league itself ("EPL") for a league the front page does not list, so Sport ›
    /// Football left the old recording out (and there was no `RecordedRules.sport`).
    func testAnOldRecordingOfAnUnfollowedLeagueKeepsItsStoredSport() throws {
        let json: [String: Any] = ["sports": [["league": "A-League", "sport": "Football", "line": "quiet"]]]
        let front = try JSONDecoder().decode(SportFront.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(RecordedRules.sport(league: "EPL", own: "Football", front: front), "Football", "its stored sport")
        XCTAssertEqual(RecordedRules.sport(league: "A-League", own: nil, front: front), "Football", "the front page's")
        XCTAssertEqual(RecordedRules.sport(league: "NRL", own: nil, front: front), "NRL", "nothing stored: the league, as before")
        XCTAssertEqual(RecordedRules.sport(league: "EPL", own: "Football", front: nil), "Football")
        XCTAssertNil(RecordedRules.sport(league: nil, own: nil, front: nil))
        let old = rec(1, "Arsenal v Spurs", at: base - day), followed = rec(2, "Sydney FC v Victory", at: base)
        let facts: [Int: RecordedRules.Facts] = [
            1: .init(isSport: true, sport: RecordedRules.sport(league: "EPL", own: "Football", front: front), league: "EPL"),
            2: .init(isSport: true, sport: RecordedRules.sport(league: "A-League", own: nil, front: front), league: "A-League")]
        let tiles = RecordedRules.tiles([old, followed], facts: sportFacts(facts), calendar: utc)
        var filter = RecordedRules.Filter()
        filter.sport = "Football"
        XCTAssertEqual(Set(RecordedRules.filtered(tiles, filter, facts: sportFacts(facts), progress: progress).flatMap(\.ids)),
                       [1, 2], "Sport › Football keeps both")
        let page = try SourceFiles.text("RecordedPage.swift")
        XCTAssertTrue(page.contains("RecordedRules.sport(league: league, own: own.sport, front: front)"), "the page uses the rule")
    }

    /// #460 (Codex R1, medium): in a narrow iPad window (Split View, Slide Over) the cards fall back as the hub's do:
    /// fewer across, each at least its family's `minimumWidth` (a usable team name), Continue watching too; full screen
    /// keeps three. Fails before: three columns always (a 400-point window gave 109-point cards and a 17-point name), and
    /// `RecordedLayout` had no `fillsScreen` or `continueWhole`.
    func testANarrowIPadWindowPutsFewerCardsAcrossSoNamesStayReadable() {
        #if os(iOS)
        XCTAssertEqual(RecordedLayout(width: 1376, height: 932).columns, 3, "full screen: three across")
        let cases: [(CGFloat, Int)] = [(400, 1), (688, 2)]
        for (width, across) in cases {
            let layout = RecordedLayout(width: width, height: 932, fillsScreen: false)
            let least = CGFloat(SportLiveGridRules.home(layout.device).minimumWidth)
            XCTAssertEqual(layout.columns, across, "\(width) wide")
            XCTAssertGreaterThanOrEqual(layout.cardWidth, least, "\(width): a library card keeps a usable name")
            XCTAssertLessThanOrEqual(CGFloat(layout.columns) * layout.cardWidth + CGFloat(layout.columns - 1) * RecordedLayout.gap,
                                     layout.content)
            XCTAssertGreaterThanOrEqual(layout.continueWidth, least, "\(width): a Continue watching card too")
            let peek = layout.content - CGFloat(layout.continueWhole) * (layout.continueWidth + RecordedLayout.gap)
            XCTAssertGreaterThan(peek, 0, "\(width): the next card still peeks")
        }
        XCTAssertEqual(RecordedLayout(width: 400, height: 932, fillsScreen: false).continueWhole, 1)
        // #460 (Codex fix check, medium): below one minimum card and its peek the card keeps the minimum and the peek
        // shrinks (320: content 280, card 237, not 203); narrower than one minimum card, one card the content's width.
        // Fails before: Continue watching kept the 30 % peek and gave a 203-point card.
        let narrow = RecordedLayout(width: 320, height: 932, fillsScreen: false)
        let least = CGFloat(SportLiveGridRules.home(narrow.device).minimumWidth)
        XCTAssertEqual(narrow.content, 280)
        XCTAssertEqual(narrow.continueWidth, least, "the family's minimum, not 203")
        XCTAssertGreaterThanOrEqual(narrow.cardWidth, least)
        XCTAssertLessThanOrEqual(narrow.continueWidth, narrow.content)
        let tiny = RecordedLayout(width: 260, height: 932, fillsScreen: false)
        XCTAssertLessThan(tiny.content, least)
        XCTAssertEqual(tiny.continueWidth, tiny.content, "one card as wide as the content")
        XCTAssertEqual(tiny.cardWidth, tiny.content, "the library's one column too")
        XCTAssertEqual(tiny.columns, 1)
        #else
        XCTAssertEqual(RecordedLayout(width: 1760, height: 893).columns, 3, "the Apple TV is always full screen")
        XCTAssertEqual(RecordedLayout(width: 1760, height: 893).continueWhole, 3)
        #endif
    }
}
