import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PlayerUI
@testable import SearchUI

// 1.11.1 (R1, RESPACE-SPEC; iPad only): the top band. The corner pig is 44 pt at x = margin, centred on the system tab bar
// (measured y 31-75, centre 53; 1.8.0 had assumed y 24-68 and drew the pig 7 pt high); every tab's content starts at y 100;
// the Guide's time header and grid follow it; the splash's pig lands on the iPad's corner pig (item 1).
#if os(iOS)
final class PadTopBandTests: XCTestCase {
    private let large = PadMetrics(width: 1376, height: 1032)
    private let small = PadMetrics(width: 1180, height: 820)

    /// Before: `pigFrame(bar:)` did not exist, `pigSize` was 36 and `tabBarTop` 24 (the pig at y 28, centre 46).
    func testThePigIs44PtAtTheMarginCentredOnTheTabBar() {
        let bar = CGRect(x: 0, y: 31, width: 1376, height: 44)
        XCTAssertEqual(large.pigFrame(bar: bar), CGRect(x: 24, y: 31, width: 44, height: 44))
        XCTAssertEqual(small.pigFrame(bar: CGRect(x: 0, y: 31, width: 1180, height: 44)), CGRect(x: 20, y: 31, width: 44, height: 44))
        XCTAssertEqual(PadMetrics.tabBarTop, 31)
        XCTAssertEqual(PadMetrics.tabBarHeight, 44)
        XCTAssertEqual(PadMetrics.pigSize, 44)
        XCTAssertEqual(PadMetrics.pigTop, 31, "derived: centred on the bar")
        XCTAssertEqual(PadMetrics.tabBarMidY(nil), 53)
    }

    /// The pig follows the bar's measured frame; a frame that cannot be the tab line gives the known place (centre 53).
    func testThePigFollowsTheMeasuredBarAndFallsBackWhenItWasNotFound() {
        XCTAssertEqual(large.pigFrame(bar: CGRect(x: 0, y: 40, width: 1376, height: 44)).minY, 40, "centre 62")
        XCTAssertEqual(large.pigFrame(bar: nil).minY, 31)
        let atTheFoot = CGRect(x: 0, y: 949, width: 1376, height: 83)
        XCTAssertEqual(large.pigFrame(bar: atTheFoot).minY, 31, "a bar at the screen's foot is not the tab line")
        XCTAssertEqual(large.pigFrame(bar: .zero).minY, 31, "an unmeasured bar")
        XCTAssertEqual(large.pigFrame(bar: CGRect(x: 0, y: 31, width: 1376, height: 44)).midY, 53)
    }

    /// Before: the content started at y 80 (5 pt under the bar), and every page that reads contentTop followed it.
    func testEveryTabsContentStartsAtY100() {
        XCTAssertEqual(PadMetrics.contentTop, 100)
        XCTAssertEqual(SportPadHomeLayout.bannerTop, 100, "the Sport home's banner")
        XCTAssertEqual(SportPadPageLayout(width: 1376, height: 1032, landscape: true).backTop, 100, "sport pages")
        XCTAssertEqual(SearchPadLayout.fieldTop, 100, "Search")
        XCTAssertEqual(GuidePadLayout.bandTop, 100, "the Guide's band")
        XCTAssertEqual(PadCardMetrics.maxHeight(screen: 1032), 832, "a card keeps the tab line's room above and below")
        XCTAssertEqual(PadCardMetrics.maxHeight(screen: 100), 0)
    }

    /// Before: timeTop 140 and gridTop 168, fixed numbers that did not follow the content top.
    func testTheGuidesTimeHeaderAndGridFollowTheContentTop() {
        XCTAssertEqual(GuidePadLayout.timeTop, PadMetrics.contentTop + 60)
        XCTAssertEqual(GuidePadLayout.gridTop, PadMetrics.contentTop + 88)
        XCTAssertEqual(GuidePadLayout.timeTop, 160)
        XCTAssertEqual(GuidePadLayout.gridTop, 188)
        XCTAssertEqual(GuidePadLayout.headerHeight, 28, "the header's own height is unchanged")
        let layout = GuidePadLayout.make(width: 1376, height: 1032)
        XCTAssertEqual(layout.gridHeight, 1032 - 160 - 24, accuracy: 0.001)
    }

    /// Item 1: the splash's pig did not reduce to the top corner on the iPad (its tabs have no header mark to land on).
    /// Before: `SplashTimeline.landingKey` did not exist; the target was only the opening tab's header mark.
    func testTheSplashLandsOnTheIPadsCornerPig() {
        let corner = CGRect(x: 24, y: 31, width: 44, height: 44)
        let header = CGRect(x: 40, y: 60, width: 36, height: 36)
        let both = [SplashTimeline.padCornerKey: corner, "Sport": header]
        XCTAssertEqual(SplashTimeline.landingKey(title: "Sport", frames: both, isPad: true), SplashTimeline.padCornerKey)
        XCTAssertEqual(SplashTimeline.landingKey(title: "TV Guide", frames: both, isPad: true), SplashTimeline.padCornerKey,
                       "the same pig whatever tab opens")
        XCTAssertEqual(SplashTimeline.landingKey(title: nil, frames: both, isPad: true), SplashTimeline.padCornerKey)
        XCTAssertEqual(SplashTimeline.landingKey(title: "Sport", frames: ["Sport": header], isPad: true), "Sport",
                       "no corner pig reported: the tab's own mark")
        XCTAssertEqual(SplashTimeline.landingKey(title: "Sport", frames: both, isPad: false), "Sport", "iPhone and Apple TV unchanged")
        XCTAssertNil(SplashTimeline.landingKey(title: "Sport", frames: [:], isPad: true), "nothing to land on: a cross-fade")
        XCTAssertNil(SplashTimeline.landingKey(title: "Sport", frames: [SplashTimeline.padCornerKey: corner], isPad: false))
    }

    /// A tab root laid out inside the safe area (Settings) is padded so its content starts at y 100 in window coordinates.
    /// Before: the padding only knew the Apple TV's 140.
    func testATabRootInsideTheSafeAreaIsPaddedToY100() {
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 0, contentTop: 100), 100)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 24, contentTop: CGFloat(PadMetrics.contentTop)), 76)
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 110.4, contentTop: 100), -10, "a page starting lower reaches up")
        XCTAssertEqual(PigTabRootLayout.topPadding(pageMinY: 60), 80, "the Apple TV's 140 is unchanged")
    }
}
#endif
