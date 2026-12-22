import SwiftUI
import XCTest
@testable import GuideUI
@testable import PigBase
@testable import SportCore
@testable import SportUI

/// 1.15.0 (SPEC-sport-home.md › Upcoming (Mock 6), Sessions panel (Mock 7), Q1-Q3): the shared game row and the
/// Upcoming list as pure rules. Before 1.15.0 none of these existed (Coming up's "›" opened the All live games grid of
/// the games to come, Search drew games as text rows with Watch and Record words).
final class SportScheduleRulesTests: XCTestCase {
    /// Fri 5 Mar 2027 09:00 Sydney (AEDT, UTC+11) = Thu 4 Mar 22:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_804_197_600)
    static let sydney = TimeZone(identifier: "Australia/Sydney")!
    static let hour: Double = 3_600_000
    static var nowMs: Double { now.timeIntervalSince1970 * 1000 }

    private var context: SportScheduleRules.Context {
        SportScheduleRules.Context(labels: ["EPL": "Premier League", "F1": "Formula 1"], timeZone: Self.sydney, now: Self.now,
                                   sport: { league in
                                       switch league {
                                       case "EPL", "League Cup": "Football"
                                       case "F1": "Motor racing"
                                       default: league
                                       }
                                   })
    }

    // MARK: Fixtures

    private static func channel(_ name: String, start: Double, hours: Double = 2, quality: String? = "FHD",
                                id: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["sourceId": 1, "id": id ?? name, "name": name, "start": start, "end": start + hours * hour]
        if let quality { out["quality"] = quality }
        return out
    }

    private static func game(_ id: String, league: String = "EPL", title: String? = nil, start: Double,
                             sides: [(String, String?)] = [("Arsenal", "/api/logo/ars"), ("Liverpool", "/api/logo/liv")],
                             session: String? = nil, followed: Bool = false, channels: [[String: Any]]? = nil,
                             extra: [String: Any] = [:]) -> SportsGame {
        var json: [String: Any] = [
            "id": id, "league": league, "title": title ?? sides.map(\.0).joined(separator: " v "), "start": start,
            "end": start + 2 * hour, "competitors": sides.enumerated().map { index, side -> [String: Any] in
                var out: [String: Any] = ["id": "\(id)-\(index)", "name": side.0]
                if let logo = side.1 { out["logo"] = logo }
                return out
            },
            "status": "scheduled", "freshness": "fresh", "progress": [String: Any](), "availability": "scheduled",
            "broadcastStatus": "scheduled", "channels": channels ?? [channel("Stan Sport", start: start)],
            "events": [[String: Any]](), "canWatch": false, "followed": followed,
        ]
        if let session { json["session"] = session }
        for (key, value) in extra { json[key] = value }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(SportsGame.self, from: data)
    }

    private static func f1(_ id: String, _ session: String, start: Double, extra: [String: Any] = [:]) -> SportsGame {
        game(id, league: "F1", title: "Australian Grand Prix", start: start, sides: [], session: session,
             channels: [channel("Fox Sports", start: start)],
             extra: ["competitionLogo": "/api/logo/f1",
                     "circuit": ["name": "Albert Park", "city": "Melbourne", "country": "Australia"]].merging(extra) { $1 })
    }

    private static func event(_ id: String, title: String, league: String, start: Double,
                              channels: [[String: Any]]? = nil, kind: String? = nil) -> SportEvent {
        var json: [String: Any] = ["id": id, "title": title, "league": league, "start": start, "end": start + 3 * hour,
                                   "channels": channels ?? [channel("Kayo 1", start: start)]]
        if let kind { json["kind"] = kind }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(SportEvent.self, from: data)
    }

    private func row(_ game: SportsGame, mark: PigRecordingState? = nil) -> SportScheduleRules.Row {
        SportScheduleRules.row([game], context: context, mark: { _ in mark })!
    }

    // MARK: Row building

    func testTwoSidedGameShowsBothBadgesTheTitleAndTheCompetition() {
        let r = row(Self.game("g1", start: Self.nowMs + 8 * Self.hour))
        XCTAssertEqual(r.art, .badges([.init(name: "Arsenal", logo: "/api/logo/ars", monogram: nil),
                                       .init(name: "Liverpool", logo: "/api/logo/liv", monogram: nil)]))
        XCTAssertEqual(r.title, "Arsenal v Liverpool")
        XCTAssertEqual(r.competition, "Premier League")
        XCTAssertEqual(r.sport, "Football")
        XCTAssertEqual(r.teams, ["Arsenal", "Liverpool"])
        // The words follow the device's locale; the day and the hour are Sydney's (8 h after 9 am Sydney is 5 pm).
        XCTAssertTrue(r.day.contains("Fri") && r.day.contains("5") && r.day.contains("Mar"), r.day)
        XCTAssertTrue(r.time.contains("5:00") || r.time.contains("17:00"), "in the account's time zone, not UTC: \(r.time)")
    }

    func testASingleEventShowsTheCompetitionLogoElseWordsOnly() {
        let race = row(Self.f1("r1", "Practice 1", start: Self.nowMs + 3.5 * Self.hour))
        XCTAssertEqual(race.art, .logo("/api/logo/f1"))
        XCTAssertEqual(race.title, "Australian Grand Prix")
        XCTAssertEqual(race.subtitle, "Practice 1")
        let tennis = row(Self.game("t1", league: "Tennis", title: "Sydney Open", start: Self.nowMs + 10 * Self.hour, sides: [],
                                   session: "Evening session", extra: ["stage": "Quarterfinals"]))
        XCTAssertEqual(tennis.art, .none, "tennis without a logo: text only, never a drawn logo")
        XCTAssertEqual(tennis.subtitle, "Quarterfinals · Evening session")
        let source = row(Self.game("u1", league: "UFC", title: "UFC Fight Night", start: Self.nowMs, sides: [],
                                   extra: ["competitionLogo": "https://a.espncdn.com/ufc.png"]))
        XCTAssertEqual(source.art, .none, "a source URL is never drawn (logo-cache paths only)")
    }

    func testAFollowedTeamsGameCarriesTheStar() {
        XCTAssertTrue(row(Self.game("g1", start: Self.nowMs, followed: true)).followed)
        XCTAssertFalse(row(Self.game("g2", start: Self.nowMs)).followed)
    }

    func testTheRingComesFromTheMarkNeverFromAGameAlone() {
        XCTAssertNil(row(Self.game("g1", start: Self.nowMs)).mark, "a game to come with nothing booked: no ring")
        XCTAssertEqual(row(Self.game("g1", start: Self.nowMs), mark: .willRecord).mark, .willRecord)
        XCTAssertEqual(SportScheduleRules.strongest([nil, .willRecord, .recording]), .recording)
        XCTAssertNil(SportScheduleRules.strongest([nil, nil]))
    }

    /// #451 (1.20.1): a booked row's ring pushed its competition left. Everything right of the title is a fixed column, so
    /// the competition's x is the same on two rows exactly when the rows need the same width: measured as laid out (a
    /// hosting controller, the row at its ideal width). Fails before 1.20.1: with no mark the `Group`'s frame vanished,
    /// so an unbooked row was the mark's column and its spacing narrower than a booked one.
    @MainActor
    func testABookedRowKeepsItsCompetitionInPlace() {
        func width(_ row: SportScheduleRules.Row, _ style: SportScheduleRowStyle) -> CGFloat {
            UIHostingController(rootView: SportScheduleRowView(row: row, style: style, client: nil).fixedSize())
                .sizeThatFits(in: CGSize(width: 10_000, height: 1_000)).width
        }
        let game = Self.game("g1", start: Self.nowMs)
        for style in [SportScheduleRowStyle.columns, .stacked] {
            let plain = width(row(game), style)
            XCTAssertGreaterThan(plain, SportScheduleRowMetrics.competitionWidth + SportScheduleRowMetrics.markWidth)
            for mark in PigRecordingState.allCases {
                XCTAssertEqual(width(row(game, mark: mark), style), plain, accuracy: 0.5,
                               "\(style): a row that is \(mark) is as wide as one with nothing booked")
            }
        }
        let empty = UIHostingController(rootView: SportScheduleMarkSlot(mark: nil).fixedSize())
            .sizeThatFits(in: CGSize(width: 1_000, height: 1_000))
        XCTAssertEqual(empty.width, SportScheduleRowMetrics.markWidth, accuracy: 0.5, "the column is there with no mark")
    }

    func testTheRowMarkUsesTheHomesRuleRecordingAndWaiting() {
        let booked = Self.game("g1", start: Self.nowMs, extra: ["recording": ["scheduleId": 4, "status": "scheduled"]])
        XCTAssertEqual(SportHomeRules.mark(booked, waiting: false), .willRecord)
        XCTAssertEqual(SportHomeRules.mark(Self.game("g2", start: Self.nowMs), waiting: true), .willRecord,
                       "a rule waiting for a channel will record")
        XCTAssertNil(SportHomeRules.mark(Self.game("g3", start: Self.nowMs), waiting: false))
    }

    // MARK: Multi-session detection

    func testAnF1WeekendIsOneRowWithItsSessions() {
        let start = Self.nowMs + 3.5 * Self.hour
        let games = [Self.f1("p2", "Practice 2", start: start + 3.5 * Self.hour), Self.f1("p1", "Practice 1", start: start),
                     Self.f1("q", "Qualifying", start: start + 27.5 * Self.hour), Self.game("g1", start: start + Self.hour)]
        let groups = SportScheduleRules.groups(games)
        XCTAssertEqual(groups.map { $0.map(\.id) }, [["p1", "p2", "q"], ["g1"]])
        let r = SportScheduleRules.row(groups[0], context: context) { $0.id == "q" ? .willRecord : nil }!
        XCTAssertTrue(r.multiSession)
        XCTAssertEqual(r.sessions.map(\.name), ["Practice 1", "Practice 2", "Qualifying"])
        XCTAssertEqual(r.mark, .willRecord, "one session set: the row will record")
        XCTAssertEqual(r.id, "p1", "the weekend's row is its first session's")
    }

    func testANextWeekendIsItsOwnRow() {
        let start = Self.nowMs
        let games = [Self.f1("a", "Race", start: start), Self.f1("b", "Practice 1", start: start + 14 * 24 * Self.hour)]
        XCTAssertEqual(SportScheduleRules.groups(games).count, 2)
    }

    func testATestsDaysAreSessionsAndASingleAiringIsNot() {
        let start = Self.nowMs + 2 * Self.hour
        let test = Self.game("c1", league: "Cricket", start: start, sides: [("Australia", nil), ("England", nil)],
                             channels: [Self.channel("Fox Cricket", start: start, hours: 8),
                                        Self.channel("Kayo", start: start, hours: 8),
                                        Self.channel("Fox Cricket", start: start + 24 * Self.hour, hours: 8, id: "fc2")],
                             extra: ["slots": [Self.channel("Fox Cricket", start: start, hours: 8),
                                               Self.channel("Kayo", start: start, hours: 8),
                                               Self.channel("Fox Cricket", start: start + 24 * Self.hour, hours: 8, id: "fc2")]])
        let r = row(test)
        XCTAssertEqual(r.sessions.map(\.name), ["Day 1", "Day 2"])
        XCTAssertEqual(r.sessions.map { $0.channel?.name }, ["Fox Cricket", "Fox Cricket"], "each day's best channel")
        XCTAssertTrue(r.multiSession)
        XCTAssertFalse(row(Self.game("g1", start: start)).multiSession, "one airing: the Record pop-up")
    }

    // Codex 1.15.0 R1 (high): two feeds of one airing that start apart (19:00, 19:15) are one session, so its mark and its
    // press see both (never a second booking, never moving the one on the other feed); the best feed is the one shown.
    func testStaggeredFeedsOfOneAiringAreOneSession() {
        let start = Self.nowMs + 10 * Self.hour
        let game = Self.game("g1", start: start, channels: [Self.channel("Kayo", start: start + 0.25 * Self.hour),
                                                            Self.channel("Fox", start: start)])
        let sessions = row(game).sessions
        XCTAssertEqual(sessions.count, 1, "one session, not two")
        XCTAssertEqual(sessions.first?.channel?.name, "Kayo", "the best (first listed) feed")
        XCTAssertEqual(sessions.first?.starts, [start, start + 0.25 * Self.hour], "both feeds' starts")
        XCTAssertFalse(row(game).multiSession, "a single airing: the Record pop-up")
        let event = Self.event("ci", title: "Fight", league: "UFC", start: start,
                               channels: [Self.channel("Main", start: start), Self.channel("Alt", start: start + 0.25 * Self.hour, id: "alt")])
        XCTAssertEqual(SportScheduleRules.slots(event, context: context).count, 1, "the guide event's feeds too")
    }

    func testBroadcastsOnOneDayArePartsAndEndedAiringsAreLeftOut() {
        let start = Self.nowMs + Self.hour
        let ufc = Self.game("u1", league: "UFC", title: "UFC Fight Night", start: start, sides: [],
                            channels: [Self.channel("Main Event", start: start), Self.channel("Main Event", start: start + 3 * Self.hour, id: "m2"),
                                       Self.channel("Old", start: Self.nowMs - 5 * Self.hour, id: "old")])
        XCTAssertEqual(row(ufc).sessions.map(\.name), ["Part 1", "Part 2"])
    }

    // MARK: Focus room (#422)

    /// #422 (1.19.0): Upcoming's rows filled the scroll view's whole width, so the focused row's lift and ring were cut at
    /// its edges. The list (and the sessions panel) keep the shared focus room round their rows on the Apple TV; touch
    /// draws no ring. Fails before 1.19.0: no `listInset` / `panelInset`.
    func testTheListAndThePanelKeepTheFocusRoomRoundTheirRows() {
        #if os(tvOS)
        let rowWidth = SportScheduleRowMetrics.cardWidth - 2 * PigSpacing.xl
        XCTAssertEqual(SportUpcomingMetrics.listInset, PigFocusLift.tile.focusRoom(forWidth: rowWidth))
        let growth = (PigFocusLift.tile.scale(forWidth: rowWidth - 2 * SportUpcomingMetrics.listInset) - 1)
            * (rowWidth - 2 * SportUpcomingMetrics.listInset) / 2
        XCTAssertGreaterThanOrEqual(SportUpcomingMetrics.listInset, PigFocus.ringOutset + growth, "the ring and the lift fit")
        let panelRow = SportScheduleRowMetrics.cardWidth * 0.5 - 2 * PigSpacing.l
        XCTAssertEqual(SportUpcomingMetrics.panelInset, PigFocusLift.tile.focusRoom(forWidth: panelRow))
        XCTAssertGreaterThan(SportUpcomingMetrics.panelInset, SportUpcomingMetrics.listInset,
                             "the panel's narrower rows lift more, so they need more room")
        #else
        XCTAssertEqual(SportUpcomingMetrics.listInset, 0)
        XCTAssertEqual(SportUpcomingMetrics.panelInset, 0)
        #endif
    }

    // MARK: Scopes, ordering and filters

    func testFollowingIsTheCardsAndAllEventsAddsGuideEventsNoCardCovers() {
        let start = Self.nowMs + 2 * Self.hour
        let cards = [Self.game("g2", start: start + 5 * Self.hour, followed: true), Self.game("g1", start: start, followed: true,
                                                                                               extra: [
            "events": [["id": "ci-1", "start": start, "end": start + 2 * Self.hour]]])]
        let events = [Self.event("ci-1", title: "Arsenal v Liverpool", league: "EPL", start: start),
                      Self.event("ci-2", title: "Netball", league: "Netball", start: start + Self.hour),
                      Self.event("ci-3", title: "Replay", league: "EPL", start: start + Self.hour, kind: "replay"),
                      Self.event("ci-4", title: "Earlier", league: "AFL", start: Self.nowMs - Self.hour)]
        let following = SportScheduleRules.rows(.following, cards: cards, allCards: cards, events: events, context: context,
                                                mark: { _ in nil }, eventMark: { _ in nil })
        XCTAssertEqual(following.map(\.id), ["g1", "g2"], "soonest first")
        let all = SportScheduleRules.rows(.all, cards: cards, allCards: cards, events: events, context: context,
                                          mark: { _ in nil }, eventMark: { _ in nil })
        XCTAssertEqual(all.map(\.id), ["g1", "ci-2", "g2"], "the card's own airing once; no replay; nothing started")
        XCTAssertEqual(all[1].art, .none)
    }

    /// #458: All events adds a guide event only in one of the household's followed competitions (the front page's
    /// leagues). Fails before 1.21.0: every guide sport event no card covered was listed (the unfollowed NBA game).
    func testAllEventsKeepsGuideEventsOnlyInFollowedCompetitions() {
        let start = Self.nowMs + 2 * Self.hour
        let cards = [Self.game("g1", start: start, followed: true)]
        let events = [Self.event("ci-epl", title: "Chelsea v Spurs", league: "EPL", start: start + Self.hour),
                      Self.event("ci-nba", title: "Lakers v Celtics", league: "NBA", start: start + 2 * Self.hour)]
        var followedOnly = context
        followedOnly.followedLeagues = ["EPL"]
        let all = SportScheduleRules.rows(.all, cards: cards, allCards: cards, events: events, context: followedOnly,
                                          mark: { _ in nil }, eventMark: { _ in nil })
        XCTAssertEqual(all.map(\.id), ["g1", "ci-epl"], "the unfollowed competition's event is left out")
        var none = context
        none.followedLeagues = []
        XCTAssertEqual(SportScheduleRules.rows(.all, cards: [], allCards: [], events: events, context: none,
                                               mark: { _ in nil }, eventMark: { _ in nil }).map(\.id), [],
                       "no followed competition: no guide event")
    }

    /// #423 (1.19.0, pack §5.1): Following is the followed teams', drivers' and players' games only; All events drops
    /// that. Fails before 1.19.0: Following returned every Coming-up card (the unfollowed g2 and the F1 weekend with no
    /// followed driver were listed).
    func testFollowingKeepsOnlyFollowedGamesAndWeekendsWithAFollowedSession() {
        let start = Self.nowMs + 2 * Self.hour
        let mine = Self.game("g1", start: start, followed: true)
        let other = Self.game("g2", league: "League Cup", start: start + Self.hour, sides: [("Arsenal", nil), ("Chelsea", nil)])
        // A race weekend whose qualifying has a followed driver: the whole weekend counts.
        let weekend = [Self.f1("p1", "Practice 1", start: start + 24 * Self.hour),
                       Self.f1("q", "Qualifying", start: start + 48 * Self.hour, extra: ["followed": true])]
        let unfollowedWeekend = [Self.f1("p1b", "Practice 1", start: start + 14 * 24 * Self.hour)]
        let cards = [other, mine] + weekend + unfollowedWeekend
        func rows(_ scope: SportScheduleRules.Scope) -> [SportScheduleRules.Row] {
            SportScheduleRules.rows(scope, cards: cards, allCards: cards, events: [], context: context,
                                    mark: { _ in nil }, eventMark: { _ in nil })
        }
        let following = rows(.following)
        XCTAssertEqual(following.map(\.id), ["g1", "p1"], "the followed team's game and the weekend with a followed driver")
        XCTAssertEqual(following.last?.sessions.map(\.name), ["Practice 1", "Qualifying"], "the weekend keeps every session")
        XCTAssertTrue(following.allSatisfy(\.followed), "each carries the star")
        XCTAssertEqual(rows(.all).map(\.id), ["g1", "g2", "p1", "p1b"], "All events: every card to come")
        let none = SportScheduleRules.rows(.following, cards: [other], allCards: [other], events: [], context: context,
                                           mark: { _ in nil }, eventMark: { _ in nil })
        XCTAssertTrue(none.isEmpty, "nothing followed: an empty Following (the words and the All events switch)")
    }

    func testAGuideEventMatchesACardByChannelAndTime() {
        let start = Self.nowMs
        let card = Self.game("g1", start: start)
        let same = Self.event("x", title: "Arsenal v Liverpool", league: "EPL", start: start + 10 * 60_000,
                              channels: [Self.channel("Stan Sport", start: start)])
        XCTAssertEqual(SportScheduleRules.card(for: same, in: [card])?.id, "g1")
        let other = Self.event("y", title: "Other", league: "EPL", start: start + 3 * Self.hour,
                               channels: [Self.channel("Stan Sport", start: start)])
        XCTAssertNil(SportScheduleRules.card(for: other, in: [card]))
    }

    func testFiltersNarrowAndListTheirChoices() {
        let rows = [Self.game("g1", start: Self.nowMs, followed: true),
                    Self.game("g2", league: "League Cup", start: Self.nowMs + 1, sides: [("Arsenal", nil), ("Chelsea", nil)]),
                    Self.f1("r", "Race", start: Self.nowMs + 2)].map { row($0) }
        XCTAssertEqual(SportScheduleRules.sports(rows), ["Football", "Motor racing"])
        var filter = SportScheduleRules.Filter(sport: "Football")
        XCTAssertEqual(SportScheduleRules.leagues(rows, filter), ["Premier League", "League Cup"])
        XCTAssertEqual(SportScheduleRules.teams(rows, filter), ["Arsenal", "Liverpool", "Chelsea"], "followed teams' first")
        filter.team = "Chelsea"
        XCTAssertEqual(SportScheduleRules.filtered(rows, filter).map(\.id), ["g2"])
        filter = SportScheduleRules.Filter(team: "Arsenal")
        XCTAssertEqual(SportScheduleRules.filtered(rows, filter).map(\.id), ["g1", "g2"], "either side")
    }

    func testAChoiceWithNoRowsLeftIsDropped() {
        let rows = [row(Self.game("g1", start: Self.nowMs))]
        let filter = SportScheduleRules.Filter(sport: "Motor racing", league: "Formula 1", team: "Piastri")
        XCTAssertEqual(SportScheduleRules.normalized(filter, rows: rows), SportScheduleRules.Filter())
        let kept = SportScheduleRules.Filter(sport: "Football", league: "Premier League", team: "Arsenal")
        XCTAssertEqual(SportScheduleRules.normalized(kept, rows: rows), kept)
        let crossed = SportScheduleRules.Filter(sport: "Football", league: "League Cup")
        XCTAssertEqual(SportScheduleRules.normalized(crossed, rows: rows).league, nil)
    }

    // MARK: Horizon label

    func testTheHorizonIsTheRealRangeInTheAccountsTimeZone() {
        let locale = Locale(identifier: "en_AU")
        let rows = [row(Self.game("g1", start: Self.nowMs + 7 * 24 * Self.hour))]
        XCTAssertEqual(SportScheduleRules.horizon(rows, now: Self.now, timeZone: Self.sydney, locale: locale), "5 – 12 Mar")
        XCTAssertEqual(SportScheduleRules.horizon([row(Self.game("g1", start: Self.nowMs + Self.hour))], now: Self.now,
                                                  timeZone: Self.sydney, locale: locale), "5 Mar")
        XCTAssertNil(SportScheduleRules.horizon([], now: Self.now, timeZone: Self.sydney), "no rows: no range, never \"14 days\"")
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(SportScheduleRules.horizon(rows, now: Self.now, timeZone: utc, locale: locale), "4 – 11 Mar",
                       "the zone decides the days")
        let late = Date(timeIntervalSince1970: 1_803_600_000) // 26 Feb Sydney
        XCTAssertEqual(SportScheduleRules.range(from: late, to: Self.now, timeZone: Self.sydney, locale: locale, spaced: false),
                       "26 Feb–5 Mar")
    }

    func testTheZoneIsTheAccountsInWords() {
        XCTAssertEqual(SportScheduleRules.zoneWords(SportScheduleRules.timeZone("Australia/Sydney")), "Sydney time")
        XCTAssertEqual(SportScheduleRules.zoneWords(SportScheduleRules.timeZone("America/Los_Angeles")), "Los Angeles time")
        XCTAssertEqual(SportScheduleRules.timeZone("Nowhere/Never"), .current, "unknown: the device's")
        XCTAssertEqual(SportScheduleRules.timeZone(nil), .current)
    }

    // MARK: Focus and the panel

    func testAGoneRowMovesFocusToItsNextNeighbourThenThePrevious() {
        XCTAssertEqual(SportScheduleRules.focusAfterRefresh(focused: "b", old: ["a", "b", "c"], new: ["a", "c"]), "c")
        XCTAssertEqual(SportScheduleRules.focusAfterRefresh(focused: "c", old: ["a", "b", "c"], new: ["a", "b"]), "b")
        XCTAssertNil(SportScheduleRules.focusAfterRefresh(focused: "a", old: ["a", "b"], new: ["a"]), "still there")
        XCTAssertNil(SportScheduleRules.focusAfterRefresh(focused: "a", old: ["a"], new: []), "nothing left")
    }

    func testThePanelHeaderReadsTheCompetitionDatesVenueAndHeading() {
        let start = Self.nowMs + 3.5 * Self.hour
        let group = [Self.f1("p1", "Practice 1", start: start), Self.f1("r", "Race", start: start + 54 * Self.hour)]
        let r = SportScheduleRules.row(group, context: context) { _ in nil }!
        let header = SportScheduleRules.panelHeader(r, timeZone: Self.sydney, locale: Locale(identifier: "en_AU"))
        XCTAssertEqual(header.kicker, "Formula 1 · 5–7 Mar")
        XCTAssertEqual(header.title, "Australian Grand Prix")
        XCTAssertEqual(header.venue, "Albert Park · Melbourne")
        XCTAssertEqual(header.heading, "Race weekend")
        let test = row(Self.game("c", league: "Cricket", start: start, sides: [("Australia", nil), ("England", nil)]))
        XCTAssertEqual(SportScheduleRules.sessionsHeading(test), "Days")
        XCTAssertEqual(SportScheduleRules.sessionsHeading(row(Self.game("u", league: "UFC", title: "UFC", start: start, sides: []))),
                       "Coverage")
    }

    func testASessionsLineIsItsChannelAndQualityElseNoListing() {
        let session = SportScheduleRules.Session(id: "s", name: "Race", start: 0, game: nil,
                                                 channel: SportEventChannel(sourceId: 1, rawID: "f", name: "Fox Sports"))
        XCTAssertEqual(SportScheduleRules.channelLine(session, quality: "FHD"), "Fox Sports · FHD")
        let none = SportScheduleRules.Session(id: "s", name: "Race", start: 0, game: nil, channel: nil)
        XCTAssertEqual(SportScheduleRules.channelLine(none, quality: nil), "No listing yet")
    }

    func testSearchsLineIsTheCompetitionAndTheBestChannel() {
        let start = Self.nowMs
        let card = Self.game("g1", start: start, followed: true)
        let event = Self.event("ci", title: "Arsenal v Liverpool", league: "EPL", start: start,
                               channels: [Self.channel("Stan Sport", start: start)])
        let r = SportScheduleRules.row(event, card: card, context: context, mark: nil)
        XCTAssertEqual(SportScheduleRules.searchLine(r), "Premier League · Stan Sport")
        XCTAssertTrue(r.followed, "the card's star")
        XCTAssertEqual(r.id, "ci", "Search keeps the event's identity")
        let bare = SportScheduleRules.row(event, context: context, mark: .willRecord)
        XCTAssertEqual(bare.art, .none)
        XCTAssertEqual(bare.mark, .willRecord)
    }
}
