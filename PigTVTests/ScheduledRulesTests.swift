import XCTest
@testable import PigBase
@testable import RecordingsCore
@testable import SportCore

/// 1.18.0 (Mocks 20-22): Recordings › Scheduled and Recurring's pure rules (`ScheduledRules`): the bookings by date, what
/// scheduled each one, the state a row keeps visible, the booking pop-up's one action and its Undo words, Recurring's
/// groups, coverage and next recording, the pop-up's Stop words, the empty words and focus after a removal.
final class ScheduledRulesTests: XCTestCase {
    private let hour = 3_600_000.0
    private let day = 86_400_000.0
    /// Noon on Saturday 12 Dec 2026, UTC.
    private let base = 1_797_076_800_000.0

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_AU")
        return calendar
    }

    private var now: Date { Date(timeIntervalSince1970: base / 1000) }

    private func booking(_ id: Int, _ title: String, at: Double, status: String = "scheduled", rule: Int? = nil,
                         conflicts: [Int]? = nil, beatenBy: [Int]? = nil, error: String? = nil, gameId: String? = nil) -> ScheduledRecording {
        var json: [String: Any] = ["id": id, "title": title, "channel_name": "Fox Sports 503", "program_start": at,
                                   "program_end": at + 2 * hour, "status": status]
        if let rule { json["rule_id"] = rule }
        if let gameId { json["gameId"] = gameId }
        if let beatenBy { json["beatenBy"] = beatenBy }
        if let conflicts { json["conflictsWith"] = conflicts }
        if let error { json["error"] = error }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(ScheduledRecording.self, from: data)
    }

    private func rule(_ id: Int, _ kind: String, _ match: String, sport: String? = nil, channel: String? = nil,
                      newOnly: Bool? = nil, enabled: Bool? = true, dormant: Bool? = nil) -> RecordingRule {
        var json: [String: Any] = ["id": id, "kind": kind, "match": match]
        if let sport { json["sport"] = sport }
        if let channel { json["channelName"] = channel }
        if let newOnly { json["newOnly"] = newOnly }
        if let enabled { json["enabled"] = enabled }
        if let dormant { json["dormant"] = dormant }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(RecordingRule.self, from: data)
    }

    private var rules: [RecordingRule] {
        [rule(1, "team", "Arsenal", sport: "Football"), rule(2, "series", "Gruen", channel: "ABC TV", newOnly: true),
         rule(3, "game", "Crystal Palace v Arsenal"), rule(4, "series", "Q+A", channel: "ABC TV"), rule(5, "sport", "AFL")]
    }

    // MARK: Days

    func testBookingsGoUnderTheirDayInStartOrder() {
        let items = [booking(3, "Late", at: base + 2 * day + 9 * hour), booking(1, "Later today", at: base + 6 * hour),
                     booking(2, "Tomorrow night", at: base + day + 8 * hour), booking(4, "Soon", at: base + hour),
                     booking(5, "Same day, after", at: base + 2 * day + 10 * hour)]
        let days = ScheduledRules.days(items, now: now, calendar: utc)
        XCTAssertEqual(days.map(\.title), ["Today", "Tomorrow", "Monday 14 December"])
        XCTAssertEqual(days.map { $0.items.map(\.id) }, [[4, 1], [2], [3, 5]])
        XCTAssertEqual(days.map(\.id), ["2026-12-12", "2026-12-13", "2026-12-14"])
    }

    func testABookingUnderWaySinceYesterdayIsToday() {
        let items = [booking(1, "Overnight", at: base - 14 * hour, status: "recording"), booking(2, "Tonight", at: base + 8 * hour)]
        let days = ScheduledRules.days(items, now: now, calendar: utc)
        XCTAssertEqual(days.map(\.title), ["Today"])
        XCTAssertEqual(days[0].items.map(\.id), [1, 2])
    }

    func testSameStartKeepsIdOrder() {
        let days = ScheduledRules.days([booking(9, "B", at: base + hour), booking(3, "A", at: base + hour)], now: now, calendar: utc)
        XCTAssertEqual(days[0].items.map(\.id), [3, 9])
    }

    func testDayTitleIsWeekdayDayMonthInFull() {
        let saturday6March = Date(timeIntervalSince1970: 1_804_334_400) // Sat 6 Mar 2027, noon UTC
        XCTAssertEqual(ScheduledRules.dayTitle(saturday6March, now: now, calendar: utc), "Saturday 6 March")
        XCTAssertEqual(ScheduledRules.dayTitle(now, now: now, calendar: utc), "Today")
        XCTAssertEqual(ScheduledRules.dayTitle(now.addingTimeInterval(86_400), now: now, calendar: utc), "Tomorrow")
    }

    func testStartTimeHasNoDay() {
        XCTAssertEqual(ScheduledRules.startTime(Date(timeIntervalSince1970: (base + 3 * hour) / 1000), calendar: utc), "3:00 pm")
    }

    // MARK: Scheduled by

    func testScheduledByNamesTheRule() {
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "Gruen", at: base, rule: 2), rules: rules), "Series · New episodes")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "Q+A", at: base, rule: 4), rules: rules), "Series · Every episode")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "Arsenal v Liverpool", at: base, rule: 1), rules: rules), "Team · Arsenal")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "AFL: Cats v Swans", at: base, rule: 5), rules: rules), "Sport · AFL")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "The Movie", at: base), rules: rules), "One-off")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "Crystal Palace v Arsenal", at: base, rule: 3), rules: rules), "One-off",
                       "one game's rule is a one-off")
        XCTAssertEqual(ScheduledRules.scheduledBy(booking(1, "Something", at: base, rule: 99), rules: rules), "From a rule")
    }

    // MARK: State line

    func testStatusLineKeepsTodaysStates() {
        let winner = booking(1, "Evening Match", at: base, conflicts: [2])
        let loser = booking(2, "Late Movie", at: base, conflicts: [1], beatenBy: [1])
        let all = [winner, loser]
        XCTAssertEqual(ScheduledRules.statusLine(loser, all: all), "Clashes with \u{201C}Evening Match\u{201D}, which was scheduled first.")
        XCTAssertEqual(ScheduledRules.statusLine(winner, all: all), "Clashes with Late Movie (Fox Sports 503): this one records; Late Movie waits.")
        XCTAssertTrue(ScheduledRules.clashes(winner) && ScheduledRules.clashes(loser))
        XCTAssertEqual(ScheduledRules.statusLine(booking(3, "Now", at: base, status: "recording"), all: all), "Recording now")
        XCTAssertEqual(ScheduledRules.statusLine(booking(4, "Wait", at: base, status: "waiting"), all: all), "Waiting — someone is watching")
        XCTAssertEqual(ScheduledRules.statusLine(booking(5, "Game", at: base, status: ScheduledRecording.waitingForChannelStatus), all: all),
                       "Waiting for a channel")
        XCTAssertNil(ScheduledRules.statusLine(booking(6, "Plain", at: base), all: all))
        XCTAssertFalse(ScheduledRules.clashes(booking(6, "Plain", at: base)))
    }

    // MARK: Booking options

    func testOneActionPerBooking() {
        XCTAssertEqual(ScheduledRules.actions(booking(1, "Arsenal v Liverpool", at: base, rule: 1), rules: rules), [.skip])
        XCTAssertEqual(ScheduledRules.actions(booking(1, "Gruen", at: base, rule: 2), rules: rules), [.skip])
        XCTAssertEqual(ScheduledRules.actions(booking(1, "The Movie", at: base), rules: rules), [.cancel])
        XCTAssertEqual(ScheduledRules.actions(booking(1, "Crystal Palace v Arsenal", at: base, rule: 3), rules: rules), [.cancel])
        let waiting = booking(-3, "Crystal Palace v Arsenal", at: base, status: ScheduledRecording.waitingForChannelStatus, rule: 3)
        XCTAssertEqual(ScheduledRules.actions(waiting, rules: rules), [.cancel])
        XCTAssertEqual(ScheduledRules.actions(booking(1, "Now", at: base, status: "recording", rule: 1), rules: rules), [.stop])
        XCTAssertEqual(ScheduledRules.actions(booking(1, "Going", at: base, status: "cancelling"), rules: rules), [])
    }

    func testAClashItLosesKeepsTheChoice() {
        let loser = booking(2, "Late Movie", at: base, rule: 2, conflicts: [1], beatenBy: [1])
        XCTAssertEqual(ScheduledRules.actions(loser, rules: rules), [.skip, .chooseInstead])
        let started = booking(2, "Late Movie", at: base, status: "recording", beatenBy: [1])
        XCTAssertEqual(ScheduledRules.actions(started, rules: rules), [.stop], "no choice once it records")
    }

    func testActionTitlesAndUndoWords() {
        let game = booking(1, "Arsenal v Liverpool", at: base, rule: 1)
        XCTAssertEqual(ScheduledRules.actionTitle(.skip, game, rules: rules), "Skip this game")
        XCTAssertEqual(ScheduledRules.actionTitle(.skip, booking(1, "AFL", at: base, rule: 5), rules: rules), "Skip this game")
        XCTAssertEqual(ScheduledRules.actionTitle(.skip, booking(1, "Gruen", at: base, rule: 2), rules: rules), "Skip this episode")
        XCTAssertEqual(ScheduledRules.actionTitle(.skip, booking(1, "X", at: base, rule: 99), rules: rules), "Skip this recording")
        XCTAssertEqual(ScheduledRules.actionTitle(.cancel, game, rules: rules), "Cancel recording")
        XCTAssertEqual(ScheduledRules.actionTitle(.stop, game, rules: rules), "Stop recording")
        XCTAssertEqual(ScheduledRules.actionTitle(.chooseInstead, game, rules: rules), "Record this one instead")
        XCTAssertEqual(ScheduledRules.undoWords(.skip, game), "Arsenal v Liverpool skipped")
        XCTAssertEqual(ScheduledRules.undoWords(.cancel, booking(1, "The Movie", at: base)), "The Movie cancelled")
        XCTAssertEqual(ScheduledRules.undoWords(.stop, booking(1, "The Movie", at: base)), "", "Stop has no Undo: it asks first")
    }

    func testARuleUnknownIsStillARuleBooking() {
        XCTAssertTrue(ScheduledRules.isRuleBooking(booking(1, "X", at: base, rule: 99), rules: rules))
        XCTAssertFalse(ScheduledRules.isRuleBooking(booking(1, "X", at: base), rules: rules))
        XCTAssertFalse(ScheduledRules.isRuleBooking(booking(1, "X", at: base, rule: 3), rules: rules))
    }

    // MARK: Recurring

    func testRecurringGroupsTeamsThenSeriesByName() {
        let all = rules + [rule(6, "team", "Collingwood", sport: "Australian Football"), rule(7, "series", "Off show", enabled: false),
                           rule(8, "team", "Dormant FC", sport: "Football", dormant: true), rule(9, "series", "abc kids")]
        let groups = ScheduledRules.recurring(all, hidden: [ScheduledRules.key(rule: 4)])
        XCTAssertEqual(groups.map(\.group), [.teams, .series])
        XCTAssertEqual(groups.map(\.group.title), ["Sports teams", "TV series"])
        XCTAssertEqual(groups[0].rules.map(\.id), [5, 1, 6], "AFL, Arsenal, Collingwood: no game rule, no dormant rule")
        XCTAssertEqual(groups[1].rules.map(\.id), [9, 2], "no rule that is off, none waiting on its Undo")
        XCTAssertEqual(ScheduledRules.recurringCount(all, hidden: [ScheduledRules.key(rule: 4)]), 5)
    }

    func testRecurringLeavesOutAnEmptyGroup() {
        XCTAssertEqual(ScheduledRules.recurring([rule(2, "series", "Gruen")]).map(\.group), [.series])
        XCTAssertTrue(ScheduledRules.recurring([rule(3, "game", "One game")]).isEmpty)
        XCTAssertEqual(ScheduledRules.recurringCount([]), 0)
    }

    func testCoverageNeverAllCompetitions() {
        XCTAssertEqual(ScheduledRules.coverage(rule(1, "team", "Arsenal", sport: "Football")), "Your Football competitions")
        XCTAssertEqual(ScheduledRules.coverage(rule(1, "team", "Arsenal")), "Your competitions")
        XCTAssertEqual(ScheduledRules.coverage(rule(2, "series", "Gruen", newOnly: true)), "New episodes")
        XCTAssertEqual(ScheduledRules.coverage(rule(4, "series", "Q+A")), "Every episode")
        XCTAssertEqual(ScheduledRules.coverage(rule(5, "sport", "AFL")), "Every game")
        XCTAssertEqual(ScheduledRules.ruleDetail(rule(1, "team", "Arsenal", sport: "Football")), "Football")
        XCTAssertEqual(ScheduledRules.ruleDetail(rule(2, "series", "Gruen", channel: "ABC TV")), "ABC TV")
        XCTAssertNil(ScheduledRules.ruleDetail(rule(5, "sport", "AFL")))
    }

    func testNextRecordingIsTheSoonestStillToCome() {
        let arsenal = rule(1, "team", "Arsenal", sport: "Football")
        let schedules = [booking(10, "Later", at: base + 2 * day, rule: 1), booking(11, "Sooner", at: base + day, rule: 1),
                         booking(12, "Other rule", at: base + hour, rule: 2), booking(13, "Missed", at: base - day, status: "missed", rule: 1),
                         booking(14, "Hidden", at: base + hour, rule: 1)]
        XCTAssertEqual(ScheduledRules.next(arsenal, schedules: schedules, hidden: [ScheduledRules.key(schedule: 14)])?.id, 11)
        XCTAssertNil(ScheduledRules.next(rule(4, "series", "Q+A"), schedules: schedules))
    }

    func testNextWords() {
        let arsenal = rule(1, "team", "Arsenal")
        let gruen = rule(2, "series", "Gruen")
        XCTAssertEqual(ScheduledRules.nextWords(arsenal, next: nil, now: now, calendar: utc), "No upcoming games")
        XCTAssertEqual(ScheduledRules.nextWords(gruen, next: nil, now: now, calendar: utc), "No new episodes")
        XCTAssertEqual(ScheduledRules.nextWords(arsenal, next: booking(1, "A", at: base + 3 * hour, rule: 1), now: now, calendar: utc),
                       "Today 3:00 pm")
        XCTAssertEqual(ScheduledRules.nextWords(arsenal, next: booking(1, "A", at: base + day + 7.5 * hour, rule: 1), now: now, calendar: utc),
                       "Tomorrow 7:30 pm")
        XCTAssertEqual(ScheduledRules.nextWords(arsenal, next: booking(1, "A", at: base + 2 * day + 3 * hour, rule: 1), now: now, calendar: utc),
                       "Mon 14 Dec 3:00 pm")
        XCTAssertEqual(ScheduledRules.nextWords(arsenal, next: booking(1, "A", at: base, status: "recording", rule: 1), now: now, calendar: utc),
                       "Recording now")
    }

    /// A rule as server 3.15.0 sends a team rule, with its `nextGame` (any JSON value, or none).
    private func teamRule(_ id: Int, _ match: String, nextGame: Any?) -> RecordingRule {
        var json: [String: Any] = ["id": id, "kind": "team", "match": match, "sport": "NFL", "enabled": true]
        if let nextGame { json["nextGame"] = nextGame }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(RecordingRule.self, from: data)
    }

    /// #450 (1.20.1): the Arsenal/Cardinals case: a team rule with no booking of its own (its next game was booked by a
    /// one-game rule made from Record) shows the team's next game from the server: its day and time with the rose ring
    /// when any schedule records it, without the ring while nothing has booked it; with no game known (or an older
    /// server) "No upcoming games" as before, and a booking of the rule's own still leads. Fails on 1.20.0: the column
    /// looked only at the rule's own bookings, so it said "No upcoming games" with the game booked inside 12 hours
    /// (`nextGame`, `nextMark` and `hasNext` did not exist).
    func testATeamRuleShowsItsTeamsNextGameRingedWhenBooked() {
        let start = base + 3 * hour
        let booked = teamRule(9, "Arizona Cardinals", nextGame: ["gameId": "401772", "start": start, "booked": true])
        XCTAssertEqual(booked.nextGame, RecordingRule.NextGame(gameId: "401772", start: start, booked: true))
        XCTAssertEqual(ScheduledRules.nextWords(booked, next: nil, now: now, calendar: utc), "Today 3:00 pm")
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: nil), .willRecord, "booked by another schedule: the rose ring")
        XCTAssertTrue(ScheduledRules.hasNext(booked, next: nil))

        let unbooked = teamRule(9, "Arizona Cardinals", nextGame: ["gameId": "401772", "start": base + day + 7.5 * hour, "booked": false])
        XCTAssertEqual(ScheduledRules.nextWords(unbooked, next: nil, now: now, calendar: utc), "Tomorrow 7:30 pm")
        XCTAssertNil(ScheduledRules.nextMark(unbooked, next: nil), "not booked yet: no ring (a visual cue, not words)")
        XCTAssertTrue(ScheduledRules.hasNext(unbooked, next: nil))

        for none in [teamRule(9, "Arizona Cardinals", nextGame: nil), teamRule(9, "Arizona Cardinals", nextGame: NSNull())] {
            XCTAssertNil(none.nextGame, "an older server, or no game known")
            XCTAssertEqual(ScheduledRules.nextWords(none, next: nil, now: now, calendar: utc), "No upcoming games")
            XCTAssertNil(ScheduledRules.nextMark(none, next: nil))
            XCTAssertFalse(ScheduledRules.hasNext(none, next: nil))
        }

        // The rule's own booking leads, as before (its words; the dot only while it records).
        let own = booking(1, "Cardinals v Rams", at: base + 2 * day + 3 * hour, rule: 9)
        XCTAssertEqual(ScheduledRules.nextWords(booked, next: own, now: now, calendar: utc), "Mon 14 Dec 3:00 pm")
        XCTAssertNil(ScheduledRules.nextMark(booked, next: own))
        let recording = booking(1, "Cardinals v Rams", at: base, status: "recording", rule: 9)
        XCTAssertEqual(ScheduledRules.nextWords(unbooked, next: recording, now: now, calendar: utc), "Recording now")
        XCTAssertEqual(ScheduledRules.nextMark(unbooked, next: recording), .recording)

        // Only a team rule's; a malformed nextGame never fails the rules list (it shows nothing).
        let series = RecordingRule(id: 2, kind: "series", match: "Gruen", nextGame: .init(gameId: "x", start: start, booked: true))
        XCTAssertEqual(ScheduledRules.nextWords(series, next: nil, now: now, calendar: utc), "No new episodes")
        XCTAssertNil(ScheduledRules.nextMark(series, next: nil))
        let malformed = teamRule(9, "Arizona Cardinals", nextGame: "soon")
        XCTAssertNil(ScheduledRules.nextGame(malformed), "no start: not shown")
        XCTAssertEqual(ScheduledRules.nextWords(malformed, next: nil, now: now, calendar: utc), "No upcoming games")
    }

    /// #450 (Codex R1, medium): the ring comes from the scheduled list this app holds once one has been read, not from
    /// the rules' `booked` (as old as the rules, which a cancel does not reload). With the rules still saying booked:
    /// the game's booking cancelling, cancelled (gone from the list), or hidden by its cancel's Undo or a stopped rule:
    /// no ring; an active booking of that game (another rule's, or a viewer's): the ring, even with the rules saying
    /// unbooked. With no list read yet, the server's `booked`. Fails on 746: the ring was `nextGame.booked` alone
    /// (`nextGameBooked` and `nextMark`'s schedules did not exist).
    func testTheNextRingFollowsTheSchedulesHeldHere() {
        let start = base + 3 * hour
        let game = "espn:football/nfl:401772"
        let booked = teamRule(9, "Arizona Cardinals", nextGame: ["gameId": game, "start": start, "booked": true])
        let unbooked = teamRule(9, "Arizona Cardinals", nextGame: ["gameId": game, "start": start, "booked": false])
        let active = booking(4, "Cardinals v Rams", at: start, rule: 30, gameId: game)

        // No list read yet: the server's word.
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: nil, schedules: nil), .willRecord)
        XCTAssertNil(ScheduledRules.nextMark(unbooked, next: nil, schedules: nil))

        // An active booking of that game: ringed, whatever the rules say; a viewer's (no rule) too.
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: nil, schedules: [active]), .willRecord)
        XCTAssertEqual(ScheduledRules.nextMark(unbooked, next: nil, schedules: [active]), .willRecord)
        XCTAssertEqual(ScheduledRules.nextMark(unbooked, next: nil, schedules: [booking(5, "Cardinals v Rams", at: start, gameId: game)]),
                       .willRecord)
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: nil,
                                               schedules: [booking(4, "Cardinals v Rams", at: start, status: "waiting", gameId: game)]),
                       .willRecord)

        // Cancelled (gone from the list read after the cancel), or another game's booking only: no ring.
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil, schedules: []), "cancelled: no ring though the rules say booked")
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil, schedules: [booking(6, "Bears v Lions", at: start, gameId: "espn:football/nfl:9")]))
        // Being cancelled, or ended (not active): no ring.
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil,
                                             schedules: [booking(4, "Cardinals v Rams", at: start, status: "cancelling", gameId: game)]))
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil,
                                             schedules: [booking(4, "Cardinals v Rams", at: start, status: "cancelled", gameId: game)]))
        // Its cancel's Undo open (a pending removal), or its rule being stopped: no ring; the Undo taken: the ring again.
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil, schedules: [active], hidden: [ScheduledRules.key(schedule: 4)]),
                     "a pending removal: no ring")
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil, schedules: [active], hidden: [ScheduledRules.key(rule: 30)]))
        XCTAssertNil(ScheduledRules.nextMark(booked, next: nil, schedules: [active], hidden: [ScheduledRules.key(stoppedRule: 30)]))
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: nil, schedules: [active], hidden: []), .willRecord)

        // No game id from the server: nothing to match, so no ring once a list is read.
        let noId = teamRule(9, "Arizona Cardinals", nextGame: ["start": start, "booked": true])
        XCTAssertNil(ScheduledRules.nextMark(noId, next: nil, schedules: [active]))
        // The rule's own booking still leads (the dot only while it records).
        let own = booking(1, "Cardinals v Rams", at: base, status: "recording", rule: 9, gameId: game)
        XCTAssertEqual(ScheduledRules.nextMark(booked, next: own, schedules: []), .recording)
    }

    func testStopWordsMatchSettingsSport() {
        XCTAssertEqual(ScheduledRules.stopTitle(rule(1, "team", "Arsenal")), "Stop recording Arsenal games")
        XCTAssertEqual(ScheduledRules.stopTitle(rule(2, "series", "Gruen")), "Stop recording this series")
        XCTAssertEqual(ScheduledRules.stoppedWords(rule(1, "team", "Arsenal")), "Stopped recording Arsenal games")
        XCTAssertEqual(ScheduledRules.stoppedWords(rule(2, "series", "Gruen")), "Stopped recording Gruen")
    }

    // MARK: Empty words, keys, focus

    func testEmptyWordsOnly() {
        XCTAssertEqual(ScheduledRules.nothingScheduled, "Nothing scheduled")
        XCTAssertEqual(ScheduledRules.noRecurring, "No recurring recordings")
    }

    func testKeysAreTheUndoKeys() {
        XCTAssertEqual(ScheduledRules.key(schedule: 7), RecordingsHome.key(booking(7, "X", at: base)))
        XCTAssertEqual(ScheduledRules.key(rule: 7), RecordingsHome.key(rule(7, "team", "X")))
    }

    func testFocusMovesToTheNextRowThenThePrevious() {
        let order = ["s:1", "s:2", "s:3"]
        XCTAssertEqual(ScheduledRules.focusAfterRemoval(order: order, removed: ["s:2"], focused: "s:2"), "s:3")
        XCTAssertEqual(ScheduledRules.focusAfterRemoval(order: order, removed: ["s:3"], focused: "s:3"), "s:2")
        XCTAssertEqual(ScheduledRules.focusAfterRemoval(order: order, removed: ["s:3"], focused: "s:1"), "s:1")
        XCTAssertNil(ScheduledRules.focusAfterRemoval(order: ["s:1"], removed: ["s:1"], focused: "s:1"))
    }

    func testAStoppedRuleTakesItsBookingsStillToStart() {
        let items = [booking(1, "Arsenal v Spurs", at: base + hour, rule: 1), booking(2, "Arsenal v Chelsea", at: base - hour, status: "recording", rule: 1),
                     booking(3, "Gruen", at: base + hour, rule: 2), booking(4, "The Movie", at: base + hour),
                     booking(5, "Arsenal v Villa", at: base + day, status: "waiting", rule: 1)]
        XCTAssertEqual(ScheduledRules.withoutStoppedRules(items, hidden: [ScheduledRules.key(rule: 1)]).map(\.id), [2, 3, 4],
                       "the one recording now stays; one-offs and other rules' bookings stay")
        XCTAssertEqual(ScheduledRules.withoutStoppedRules(items, hidden: []).map(\.id), [1, 2, 3, 4, 5])
    }

    /// Codex R1 (medium): once the rule's removal is confirmed its own key settles with the rules; its bookings stay
    /// hidden by their own key until the schedules are read again, so a stale list never brings them back.
    func testAConfirmedStopKeepsItsBookingsHiddenUntilTheSchedulesAreReadAgain() {
        let items = [booking(1, "Arsenal v Spurs", at: base + hour, rule: 1), booking(2, "Arsenal v Chelsea", at: base - hour, status: "recording", rule: 1),
                     booking(3, "Gruen", at: base + hour, rule: 2)]
        XCTAssertEqual(ScheduledRules.key(stoppedRule: 1), "rule-bookings:1")
        XCTAssertFalse(ScheduledRules.key(stoppedRule: 1).hasPrefix("rule:"), "never settled with the rules")
        XCTAssertEqual(ScheduledRules.withoutStoppedRules(items, hidden: [ScheduledRules.key(stoppedRule: 1)]).map(\.id), [2, 3])
    }

    /// Mark (SPEC Q4, 18 Dec): Stop on a recording in progress asks first (then stops at once, no Undo); Skip and Cancel
    /// act at once with Undo.
    func testStopOnARecordingInProgressAsksFirst() {
        let now = booking(1, "The Movie", at: base - hour, status: "recording")
        XCTAssertEqual(ScheduledRules.actions(now, rules: []), [.stop])
        XCTAssertTrue(ScheduledRules.asksFirst(.stop))
        XCTAssertFalse(ScheduledRules.asksFirst(.skip))
        XCTAssertFalse(ScheduledRules.asksFirst(.cancel))
        XCTAssertFalse(ScheduledRules.asksFirst(.chooseInstead))
        XCTAssertEqual(ScheduledRules.stopQuestion(now), "Stop recording The Movie?")
        XCTAssertEqual(ScheduledRules.stopMessage, "What it has recorded so far is kept.")
        XCTAssertEqual([ScheduledRules.stopConfirm, ScheduledRules.stopKeep], ["Stop recording", "Keep recording"])
    }

    /// Audit B2 (Mark, 21 Dec, "Ask first everywhere"): each other screen that can stop or delete a recording in progress
    /// asks with the shared questions (StopQuestions.swift). Reads the sources, so it skips where they are absent.
    func testEveryScreenThatStopsOrDeletesARecordingInProgressAsksFirst() throws {
        for file in ["RecordPage.swift", "SportScheduleViews.swift"] {
            let text = try SourceFiles.text(file)
            XCTAssertTrue(text.contains(".stopRecordingQuestion($stopping)") || text.contains(".stopRecordingQuestion($stopping,"), file)
            XCTAssertTrue(text.contains("status == \"recording\" { stopping = "), "\(file): Stop acts without asking")
        }
        for file in ["RecordingView.swift", "SportHomePage.swift"] {
            let text = try SourceFiles.text(file)
            XCTAssertTrue(text.contains(".stopAndDeleteQuestion("), file)
        }
        let sport = try SourceFiles.text("SportFrontBanners.swift")
        XCTAssertTrue(sport.contains("case .delete where recording.status == \"recording\" && !confirmedLive: asksFirst?(recording)"),
                      "Sport's Catch up deletes a recording in progress without asking")
    }

    /// Codex validation (medium): what the pop-up's press does, as the view runs it.
    func testWhatAPressOnTheBookingPopUpDoes() {
        let live = booking(1, "Evening News", at: base - hour, status: "recording")
        let later = booking(2, "The Movie", at: base + hour)
        XCTAssertEqual(ScheduledRules.outcome(.stop, live, confirming: false), .ask, "Stop asks first")
        XCTAssertEqual(ScheduledRules.outcome(.stop, live, confirming: true), .stopNow, "answered: stops now, no Undo")
        XCTAssertEqual(ScheduledRules.outcome(.cancel, later, confirming: false), .withUndo("The Movie cancelled"))
        XCTAssertEqual(ScheduledRules.outcome(.skip, later, confirming: false), .withUndo("The Movie skipped"))
        XCTAssertEqual(ScheduledRules.outcome(.chooseInstead, later, confirming: false), .chooseInstead)
    }

    /// Codex round 1 (24 Dec 2026): a booking keeps its id when the guide moves it, and a pop-up opened before acted on it
    /// while still showing the old time (or an old warning). It is shown again first.
    func testAPopUpWhoseBookingHasChangedIsNotAsShown() {
        let winner = booking(1, "Match", at: base, conflicts: [2])
        let loser = booking(2, "Late Movie", at: base, conflicts: [1], beatenBy: [1])
        let all = [winner, loser], loss = loser.chooseLossText(in: all)
        XCTAssertNotNil(loss)
        XCTAssertTrue(ScheduledRules.isAsShown(loser, loss: loss, now: loser, in: all))
        let moved = booking(2, "Late Movie", at: base + 900_000, conflicts: [1], beatenBy: [1])
        XCTAssertFalse(ScheduledRules.isAsShown(loser, loss: loss, now: moved, in: [winner, moved]), "its time")
        let started = booking(1, "Match", at: base, status: "recording", conflicts: [2])
        XCTAssertFalse(ScheduledRules.isAsShown(loser, loss: loss, now: loser, in: [started, loser]), "its winner records now")
        XCTAssertTrue(ScheduledRules.isAsShown(winner, loss: nil, now: winner, in: all))
    }
}

/// maroge1990/PigTV#681: Change recording in a booking's pop-up.
final class ScheduledChangeRecordingTests: XCTestCase {
    private func booking(status: String = "scheduled", identified: Bool = true) throws -> ScheduledRecording {
        var json: [String: Any] = ["id": 1, "title": "Gruen", "channel_name": "ABC TV", "program_start": 1.0,
                                   "program_end": 2.0, "status": status]
        if identified { json["source_id"] = 1; json["channel_item_id"] = "77" }
        return try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Offered after the booking's one action, also while it records; not without a schedule to change.
    func testWhichBookingsOfferChangeRecording() throws {
        XCTAssertEqual(ScheduledRules.actions(try booking(), rules: []), [.cancel, .change])
        XCTAssertEqual(ScheduledRules.actions(try booking(status: "recording"), rules: []), [.stop, .change])
        XCTAssertEqual(ScheduledRules.actions(try booking(identified: false), rules: []), [.cancel])
        XCTAssertEqual(ScheduledRules.actions(try booking(status: "cancelling"), rules: []), [])
        let one = try booking()
        XCTAssertEqual(ScheduledRules.actionTitle(.change, one, rules: []), "Change recording")
        XCTAssertEqual(ScheduledRules.outcome(.change, one, confirming: false), .change)
        XCTAssertFalse(ScheduledRules.asksFirst(.change))
    }
}
