import XCTest
@testable import PigBase
@testable import PlayerCore
@testable import PlayerUI
@testable import SportCore

/// Mark, 22 Dec 2026 ("Copy the iPad: turn Record off"): live TV rewound into an earlier programme names that programme and
/// Record waits, on the Apple TV and iPhone as on the iPad. Before, both named the programme on air, and Record, pressed
/// over the earlier one, recorded the one on air.
final class LiveViewingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func programme(_ title: String, from start: TimeInterval, to end: TimeInterval) -> GuideProgramme {
        GuideProgramme(title: title, description: nil, startTime: (now.timeIntervalSince1970 + start) * 1000,
                       endTime: (now.timeIntervalSince1970 + end) * 1000)
    }

    /// A 10-minute window with the picture `behind` seconds from its end.
    private func window(behind: Double) -> PlayerSeekWindow? { PlayerSeekWindow(start: 0, end: 600, current: 600 - behind) }

    func testRewoundThePictureIsInTheEarlierProgrammeAndRecordWaits() throws {
        let programmes = [programme("News", from: -3600, to: -120), programme("Film", from: -120, to: 5400)]
        func shown(_ behind: Double) -> String? {
            GuideNavigation.programme(in: programmes, at: LiveViewing.date(now: now, window: window(behind: behind)))?.title
        }
        func records(_ behind: Double) -> Bool {
            LiveViewing.isInProgrammeOnAir(programmes, now: now, window: window(behind: behind))
        }
        XCTAssertEqual(shown(30), "Film", "the hold every live play keeps is live")
        XCTAssertTrue(records(30))
        XCTAssertEqual(shown(90), "Film", "rewound inside the programme on air")
        XCTAssertTrue(records(90))
        XCTAssertEqual(shown(300), "News")
        XCTAssertFalse(records(300), "Record would take Film")
        XCTAssertEqual(LiveViewing.date(now: now, window: nil), now, "nothing to rewind")
        XCTAssertTrue(LiveViewing.isInProgrammeOnAir(programmes, now: now, window: nil))
        XCTAssertTrue(LiveViewing.isInProgrammeOnAir([], now: now, window: window(behind: 300)),
                      "no guide: Record stays and says there is nothing to record")
    }

    /// The Apple TV's row keeps Record in its place, but the remote passes over it; it is back at the programme on air.
    func testTheTVRemotePassesOverRecordWhileItWaits() {
        let general = PlayerButtons.live(startOver: false, goLive: true, tracks: false, lastChannel: false, syncMarker: false,
                                         canRecord: false)
        XCTAssertEqual(general.row, [.playPause, .favourite, .record], "Record keeps its place")
        XCTAssertEqual(general.inert, [.record])
        let sport = PlayerButtons.liveSport(startOver: false, goLive: true, tracks: true, lastChannel: false, syncMarker: false,
                                            qualityChoice: false, canRecord: false)
        XCTAssertEqual(sport.inert, [.quality, .record])
        var cursor = PlayerCursor()
        cursor.open(in: sport)
        XCTAssertTrue(cursor.move(.right, in: sport))
        XCTAssertEqual(cursor.current(in: sport), .tracks, "over Record and Quality")
        XCTAssertEqual(PlayerButtons.live(startOver: false, goLive: false, tracks: false, lastChannel: false,
                                          syncMarker: false).inert, [])
    }

    /// Every live player asks the one rule: for the programme it names, for Record's look and again at the press.
    func testEveryLivePlayerAsksTheOneRule() throws {
        for (file, names) in [("CustomPlayer.swift", "playback.viewing(now)"), ("PadPlayerChrome.swift", "playback.viewing(now)")] {
            let text = try SourceFiles.text(file)
            XCTAssertTrue(text.contains(names), "\(file) names the programme on air, not the one on screen")
            XCTAssertTrue(text.contains("playback.canRecord(at: now)"), "\(file): Record's look")
            XCTAssertTrue(text.contains("guard playback.canRecord() else"), "\(file): the press")
        }
        // The iPhone's card is the iPad's player drawn smaller: the same rule and the same Record button.
        let phone = try SourceFiles.text("PlayerPhone.swift")
        XCTAssertTrue(phone.contains("playback.programme(at: viewing(now))"), "names the programme on screen")
        XCTAssertTrue(phone.contains("cardButton($0, games: games, now: now)"), "the shared buttons")
    }
}
