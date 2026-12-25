import XCTest
@testable import PigBase

/// Build 2, D11 (M1 option C): a tab switch pushes whole pages in the direction of the tab order, 0.5 s,
/// cubic-bezier(.3,.7,.2,1); a switch in flight is retargeted from where its page is, never stacked.
final class TabPushTests: XCTestCase {
    func testTheTimingIsTheBoards() {
        XCTAssertEqual(TabPush.duration, 0.5)
        XCTAssertEqual(TabPush.control1, CGPoint(x: 0.3, y: 0.7))
        XCTAssertEqual(TabPush.control2, CGPoint(x: 0.2, y: 1))
    }

    /// A tab to the right comes in from the right; to the left, from the left; the same tab or an unknown one: no slide.
    func testTheDirectionFollowsTheTabOrder() {
        XCTAssertEqual(TabPush.direction(from: 0, to: 1), 1)
        XCTAssertEqual(TabPush.direction(from: 0, to: 3), 1)
        XCTAssertEqual(TabPush.direction(from: 2, to: 1), -1)
        XCTAssertEqual(TabPush.direction(from: 1, to: 1), 0)
        XCTAssertEqual(TabPush.direction(from: nil, to: 1), 0)
        XCTAssertEqual(TabPush.direction(from: 1, to: nil), 0)
        XCTAssertTrue(TabPush.slides(direction: 1, reduceMotion: false, focusInBar: true))
        XCTAssertFalse(TabPush.slides(direction: -1, reduceMotion: true, focusInBar: true), "Reduce Motion: no slide")
        XCTAssertFalse(TabPush.slides(direction: 0, reduceMotion: false, focusInBar: true))
        XCTAssertFalse(TabPush.slides(direction: 1, reduceMotion: false, focusInBar: false),
                       "PigTV#671: a switch made in code from inside a page is the system's, so the focus goes to the new tab")
    }

    /// At rest: the outgoing page slides a whole width off one side, the incoming comes a whole width in from the other.
    func testAPushFromRestMovesWholePages() {
        let right = TabPush.offsets(direction: 1, width: 1920)
        XCTAssertEqual(right, TabPush.Offsets(outgoingStart: 0, outgoingEnd: -1920, incomingStart: 1920, incomingEnd: 0))
        let left = TabPush.offsets(direction: -1, width: 1920)
        XCTAssertEqual(left, TabPush.Offsets(outgoingStart: 0, outgoingEnd: 1920, incomingStart: -1920, incomingEnd: 0))
    }

    /// The retarget rule: a new switch mid-push starts from where the page in flight is now, with the incoming page right
    /// beside it (no gap, no jump), the two moving the same distance so they stay together.
    func testASwitchMidPushRetargetsFromTheCurrentPosition() {
        // Sport → Guide is 300 pt from home (coming in from the right); Guide → Recordings now.
        let onward = TabPush.offsets(direction: 1, width: 1920, outgoingX: 300)
        XCTAssertEqual(onward.outgoingStart, 300, "from where it is, not from 0")
        XCTAssertEqual(onward.incomingStart, 2220, "beside it")
        XCTAssertEqual(onward.outgoingEnd, -1920)
        XCTAssertEqual(onward.incomingEnd, 0)
        XCTAssertEqual(onward.outgoingEnd - onward.outgoingStart, onward.incomingEnd - onward.incomingStart, "one strip")
        // Back again (Guide → Sport) while the Guide is still 300 pt in: it goes back off the right.
        let back = TabPush.offsets(direction: -1, width: 1920, outgoingX: 300)
        XCTAssertEqual(back.outgoingEnd, 1920)
        XCTAssertEqual(back.incomingStart, -1620, "Sport comes back from beside the Guide")
        XCTAssertEqual(back.outgoingEnd - back.outgoingStart, back.incomingEnd - back.incomingStart, "one strip")
    }

    /// Never more than the outgoing and incoming page; one once a push ends.
    func testAtMostTwoPagesShow() {
        XCTAssertEqual(TabPush.pagesOnScreen(pushRunning: true), 2)
        XCTAssertEqual(TabPush.pagesOnScreen(pushRunning: false), 1)
    }
}
