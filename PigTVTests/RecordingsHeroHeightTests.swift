import SwiftUI
import XCTest
@testable import PigBase
@testable import RecordingsUI
@testable import SportCore

#if os(tvOS)
/// 1.6.2 (item 31, Mark 19:45Z): on Apple TV the Recordings hero is one exact height whatever is in it: the banner (with
/// its bar), a pill with nothing recorded ("No shows recorded") and the tab's empty state. The banner had a 284 pt minimum
/// its content outgrew while the empty heroes stayed at 284, so the page jumped between the Sport and Shows pills.
@MainActor
final class RecordingsHeroHeightTests: XCTestCase {
    private func height(_ view: some View) -> CGFloat {
        UIHostingController(rootView: AnyView(view)).sizeThatFits(in: CGSize(width: 1_700, height: 3_000)).height
    }

    private func banner(_ json: String) throws -> RecordingsTVBanner {
        let item = try JSONDecoder().decode(Recording.self, from: Data(json.utf8))
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture")
        return RecordingsTVBanner(item: item, progress: item.progress(), teams: nil, client: client,
                                  canWatchFromStart: item.status == "recording",
                                  watch: {}, watchFromStart: {}, watchFromLive: {}, toggleWatched: {}, details: {}, delete: {})
    }

    func testEveryHeroStateIsTheBannersHeight() throws {
        let hero = RecordingsTVMetrics.bannerHeight
        let states: [(String, AnyView)] = [
            ("partly watched", AnyView(try banner(#"{"id":7,"title":"Arsenal v Real Madrid","channel_name":"Premier Sports 1","status":"completed","duration_sec":6800,"position_sec":2400}"#))),
            ("not watched", AnyView(try banner(#"{"id":7,"title":"Arsenal v Real Madrid","status":"completed","duration_sec":6800}"#))),
            ("watched", AnyView(try banner(#"{"id":7,"title":"Arsenal v Real Madrid","status":"completed","duration_sec":6800,"watched":true}"#))),
            ("recording now", AnyView(try banner(#"{"id":7,"title":"Arsenal v Real Madrid","status":"recording","started_at":1}"#))),
            ("a pill with nothing", AnyView(RecordingsTVFilterEmpty(title: "No shows recorded", text: "Shows you record appear here."))),
            ("the tab's empty state", AnyView(RecordingsEmpty(openGuide: {}, inHero: true).recordingsHeroHeight())),
        ]
        for (name, view) in states {
            XCTAssertEqual(height(view), hero, accuracy: 0.5, "\(name): the hero is \(hero) pt, never its content's height")
        }
    }

    /// The height is the full banner's, from its parts: each part as laid out fits its share, so nothing is cut off.
    func testTheHeightHoldsTheFullBanner() {
        let parts = RecordingsTVMetrics.bannerParts
        XCTAssertEqual(RecordingsTVMetrics.bannerHeight, parts.total)
        XCTAssertEqual(parts.bar, 6)
        let line = { (text: String, font: Font) in self.height(Text(text).font(font).lineLimit(1).fixedSize()) }
        XCTAssertLessThanOrEqual(line("Continue · Sun 6 Dec", .system(size: PigType.secondary, weight: .semibold)), parts.kicker + 0.5)
        XCTAssertLessThanOrEqual(line("Arsenal v Real Madrid", .system(size: PigType.hero, weight: .heavy)), parts.title + 0.5)
        XCTAssertLessThanOrEqual(line("Premier Sports 1 · 1 h 12 min left", .system(size: PigType.body)), parts.meta + 0.5)
        let button = height(Button {} label: { PigOneWidthLabel("Unwatched") }.pigSecondaryButton().fixedSize())
        XCTAssertLessThanOrEqual(button, parts.buttons + 0.5, "the button row")
        // The tab's empty state's words and its Open the TV Guide fit in the hero's place.
        let empty = height(RecordingsEmpty(openGuide: {}, inHero: true).fixedSize(horizontal: false, vertical: true))
        XCTAssertLessThanOrEqual(empty, RecordingsTVMetrics.bannerHeight + 0.5, "the tab's empty state is cut off")
    }
}
#endif
