import XCTest
@testable import GuideCore
@testable import GuideUI
@testable import PigBase
@testable import PigState
@testable import SportCore

// D-44 (Apple 106): the TV Guide's chips and focus strip.
final class GuideChromeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000) // 08:00 UTC
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    private func programme(_ title: String, _ start: TimeInterval, _ end: TimeInterval, description: String? = nil) -> GuideProgramme {
        GuideProgramme(title: title, description: description, startTime: (now.timeIntervalSince1970 + start) * 1000,
                       endTime: (now.timeIntervalSince1970 + end) * 1000)
    }

    private let sports = PigBase.Category(rawID: "sports", sourceId: 1, name: "Sports", channelCount: 2, sport: true)
    private let news = PigBase.Category(rawID: "news", sourceId: 1, name: "News", channelCount: 1)

    func testAnIPhoneTurnedSidewaysShowsTheGrid() {
        XCTAssertTrue(GuideLayout.usesOnNowList(compactWidth: true, compactHeight: false), "iPhone upright: On now list")
        XCTAssertFalse(GuideLayout.usesOnNowList(compactWidth: true, compactHeight: true),
                       "a standard iPhone sideways is compact in both directions and still gets the grid")
        XCTAssertFalse(GuideLayout.usesOnNowList(compactWidth: false, compactHeight: true), "Plus/Max sideways: grid")
        XCTAssertFalse(GuideLayout.usesOnNowList(compactWidth: false, compactHeight: false), "iPad: grid")
    }

    func testChipsAreAllFavouritesSportThenTheCategories() {
        XCTAssertEqual(GuideChips.make(categories: [sports, news]).map(\.title), ["All", "Favourites", "Sport", "News"],
                       "a lone sport category is the Sport chip, not listed twice")
        let espn = PigBase.Category(rawID: "espn", sourceId: 1, name: "ESPN", channelCount: 1, sport: true)
        #if os(tvOS)
        XCTAssertEqual(GuideChips.make(categories: [sports, news, espn]).map(\.title), ["All", "Favourites", "Sport", "News"],
                       "1.2.0 (Apple TV): every sport category is the Sport row, never listed again")
        #else
        XCTAssertEqual(GuideChips.make(categories: [sports, news, espn]).map(\.title),
                       ["All", "Favourites", "Sport", "Sports", "News", "ESPN"], "iPhone and iPad: as before 1.2.0")
        #endif
        XCTAssertEqual(GuideChips.make(categories: [news]).map(\.title), ["All", "Favourites", "News"],
                       "no Sport chip without a sport category")
    }

    func testTheSportChipShowsEverySportCategory() {
        let espn = PigBase.Category(rawID: "espn", sourceId: 1, name: "ESPN", channelCount: 1, sport: true)
        let guide = [GuideChannel(rawID: "a", sourceId: 1, name: "Fox", logo: nil, category: "sports", programmes: []),
                     GuideChannel(rawID: "b", sourceId: 1, name: "ABC", logo: nil, category: "news", programmes: []),
                     GuideChannel(rawID: "c", sourceId: 1, name: "ESPN 2", logo: nil, category: "ESPN", programmes: [])]
        let categories = GuideChips.categories(for: GuideChips.sport, in: [sports, news, espn])
        XCTAssertEqual(GuideRowFilter.rows(from: guide, categories: categories, search: "", onlyFavourites: false,
                                           favourites: ChannelSet()).map(\.rawID), ["a", "c"])
        XCTAssertNil(GuideChips.categories(for: "all", in: [sports, news]))
        XCTAssertTrue(GuideChips.isSelected(GuideChip(id: GuideChips.sport, title: "Sport"), filter: sports.id, in: [sports, news]),
                      "a stored filter on the lone sport category selects the Sport chip")
        #if os(tvOS)
        XCTAssertTrue(GuideChips.isSelected(GuideChip(id: GuideChips.sport, title: "Sport"), filter: espn.id,
                                            in: [sports, news, espn]), "1.2.0: any sport category selects the Sport row")
        XCTAssertEqual(GuideChips.categories(for: espn.id, in: [sports, news, espn])?.map(\.id), [sports.id, espn.id],
                       "1.2.0: a stored filter on one sport category shows every sport channel")
        #else
        XCTAssertFalse(GuideChips.isSelected(GuideChip(id: GuideChips.sport, title: "Sport"), filter: espn.id,
                                             in: [sports, news, espn]), "iPhone and iPad: ESPN keeps its own chip")
        XCTAssertEqual(GuideChips.categories(for: espn.id, in: [sports, news, espn])?.map(\.id), [espn.id])
        #endif
    }

    func testTheStripReadsTheFocusedProgramme() {
        let live = programme("Australia v India · 1st Test, Day 1", -600, 3000, description: "Live from Perth Stadium.")
        let text = GuideStripText.make(channel: "Fox Cricket", number: 501, programme: live, status: "recording",
                                       now: now, calendar: utc)
        XCTAssertEqual(text.title, "Australia v India · 1st Test, Day 1")
        XCTAssertEqual(text.times, live.timeRange)
        XCTAssertEqual(text.detail, "Fox Cricket 501 · Recording · Live from Perth Stadium.")
        XCTAssertTrue(text.recording, "the mark goes with the word")
        XCTAssertEqual(text.mark, .recording, "D-85: recording now is the rose filled mark")
        let later = programme("Four Corners", 3600, 7200)
        let plain = GuideStripText.make(channel: "ABC TV", number: nil, programme: later, status: nil,
                                        now: now, calendar: utc)
        XCTAssertEqual(plain.detail, "ABC TV")
        XCTAssertFalse(plain.recording)
        XCTAssertNil(plain.mark)
        let tomorrow = programme("Rage", 20 * 3600, 21 * 3600)
        let set = GuideStripText.make(channel: "ABC TV", number: nil, programme: tomorrow, status: "scheduled",
                                      now: now, calendar: utc)
        XCTAssertTrue(set.times?.hasPrefix("Tomorrow ") == true)
        XCTAssertEqual(set.mark, .willRecord, "D-85: set to record is the rose ring")
        XCTAssertEqual(GuideStripText.make(channel: nil, number: nil, programme: nil, status: nil,
                                           now: now).detail, "")
        let tile = GuideStripText.make(channel: "ABC TV", number: 2, programme: nil, current: live, status: nil,
                                       now: now)
        XCTAssertEqual(tile.title, "ABC TV")
        XCTAssertEqual(tile.detail, "On now · Australia v India · 1st Test, Day 1")
    }

    /// Codex round 1, M4: the strip and the TV panel read the airing's own schedule status (PigScheduleMark, as the
    /// grid's cells), not the channel's recording flag and the clock.
    func testTheStripReadsTheAiringsOwnScheduleStatus() {
        let live = programme("Australia v India · 1st Test, Day 1", -600, 3000)
        // Waiting: its slot has begun, capture has not: no mark, the words.
        let waiting = GuideStripText.make(channel: "Fox Cricket", number: nil, programme: live, status: "waiting", now: now, calendar: utc)
        XCTAssertNil(waiting.mark)
        XCTAssertFalse(waiting.recording)
        XCTAssertEqual(waiting.detail, "Fox Cricket · Waiting to record")
        // Another airing captures on the same channel: this one is only set to record.
        let next = programme("Stumps", 3000, 4800)
        let other = GuideStripText.make(channel: "Fox Cricket", number: nil, programme: next, status: "scheduled", now: now, calendar: utc)
        XCTAssertEqual(other.mark, .willRecord, "another airing recording on the channel does not fill this one's mark")
        XCTAssertEqual(other.detail, "Fox Cricket · Set to record")
        // Capture runs on past the guide's end: still recording, not Ended or Recorded.
        let over = programme("Rain delay", -7200, -600)
        let running = GuideStripText.make(channel: "Fox Cricket", number: nil, programme: over, status: "recording", now: now, calendar: utc)
        XCTAssertEqual(running.mark, .recording)
        XCTAssertEqual(running.detail, "Fox Cricket · Recording")
        // No schedule for this airing: nothing, though the clock says on now.
        let none = GuideStripText.make(channel: "Fox Cricket", number: nil, programme: live, status: nil, now: now, calendar: utc)
        XCTAssertNil(none.mark)
        XCTAssertEqual(none.detail, "Fox Cricket · On now")
    }
}
