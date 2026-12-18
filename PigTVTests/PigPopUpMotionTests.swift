import Foundation
import XCTest
@testable import PigTV

/// 1.11.1 (items 13-14, POPUP-MOTION-SPEC option B "Fade and grow", S16): every iPad pop-up's motion values and the one
/// pop-up slot, pure (`PigPopUpMotion`, `PigPopUpFlow`). On 1.11.0 neither existed: each pop-up was its own full-screen
/// cover or sheet, which slid up from the bottom over the frosted 40 % backdrop, so this file did not build. Also run on
/// Linux (the harness links these two files and this test).
final class PigPopUpMotionTests: XCTestCase {
    // MARK: The backdrop (S16)

    func testTheBackdropBlursThePageSixPointsUnderAFifteenPercentScrim() {
        XCTAssertEqual(PigPopUpMotion.blurRadius, 6)
        XCTAssertEqual(PigPopUpMotion.dimOpacity, 0.15, accuracy: 0.0001)
        XCTAssertEqual(PigPopUpMotion.blur(.open, reduceTransparency: false), 6)
        XCTAssertEqual(PigPopUpMotion.blur(.before, reduceTransparency: false), 0, "no blur before it opens")
        XCTAssertEqual(PigPopUpMotion.blur(.after, reduceTransparency: false), 0, "the blur goes as it closes")
        XCTAssertEqual(PigPopUpMotion.blur(.open, reduceTransparency: true), 0, "Reduce Transparency: no blur")
        XCTAssertEqual(PigPopUpMotion.dim(reduceTransparency: false), 0.15, accuracy: 0.0001)
        XCTAssertEqual(PigPopUpMotion.dim(reduceTransparency: true), 0.9, accuracy: 0.0001,
                       "Reduce Transparency: the same scrim, reading as solid")
        XCTAssertEqual(PigPopUpMotion.backdrop(.open), 1)
        XCTAssertEqual(PigPopUpMotion.backdrop(.before), 0)
        XCTAssertEqual(PigPopUpMotion.backdrop(.after), 0)
    }

    func testTheBackdropOpensOver200AndClosesOver180MillisecondsEaseOut() {
        XCTAssertEqual(PigPopUpMotion.backdropCurve(into: .open), .decelerate(seconds: 0.2))
        XCTAssertEqual(PigPopUpMotion.backdropCurve(into: .after), .decelerate(seconds: 0.18))
        XCTAssertEqual(PigPopUpMotion.backdropCurve(into: .before), .instant, "the start is drawn, not animated")
    }

    /// #402 (S16 on the iPad): the system's floating tab bar is drawn by UIKit where the page's blur does not reach, so
    /// while a pop-up is up (and the bar is on screen) its picture stands in for it inside the blurred page; never under
    /// Reduce Transparency (nothing blurs, the solid dim covers it), nor with nothing up. Before #402 there was no such
    /// rule (the bar stayed sharp under the scrim), so this file did not build.
    func testTheTabBarStandsInInsideTheBlurredPageWhileAPopUpIsUp() {
        XCTAssertTrue(PigPopUpMotion.tabBarStandsIn(popUpUp: true, reduceTransparency: false, barShown: true),
                      "a pop-up is up: the bar blurs with the page")
        XCTAssertFalse(PigPopUpMotion.tabBarStandsIn(popUpUp: false, reduceTransparency: false, barShown: true),
                       "nothing up: the bar itself")
        XCTAssertFalse(PigPopUpMotion.tabBarStandsIn(popUpUp: true, reduceTransparency: true, barShown: true),
                       "Reduce Transparency: no blur, the solid dim")
        XCTAssertFalse(PigPopUpMotion.tabBarStandsIn(popUpUp: true, reduceTransparency: false, barShown: false),
                       "no bar on screen (the slim Guide): nothing stands in")
        XCTAssertEqual(PigPopUpMotion.blur(.open, reduceTransparency: false), 6, "the picture blurs as the page does")
    }

    /// 1.12.0 (item 1, S16 on the Apple TV): the TV cover draws the page's capture blurred under the scrim; under Reduce
    /// Transparency the solid dim (no blur, capture or not); with no capture the 15 % dim alone, never the old frost.
    func testTheTVBackdropDrawsTheCaptureBlurredElseSolidOrDim() {
        XCTAssertEqual(PigPopUpMotion.backdropLook(hasCapture: true, reduceTransparency: false), .blurredCapture)
        XCTAssertEqual(PigPopUpMotion.backdropLook(hasCapture: true, reduceTransparency: true), .solid)
        XCTAssertEqual(PigPopUpMotion.backdropLook(hasCapture: false, reduceTransparency: true), .solid)
        XCTAssertEqual(PigPopUpMotion.backdropLook(hasCapture: false, reduceTransparency: false), .dim)
        XCTAssertEqual(PigPopUpMotion.captureScale, 1, "one pixel a point under a 6 pt blur")
    }

    /// Codex R1 #5 (medium): a capture with any layer drawn incompletely (`drawHierarchy` returned false) is dropped, so
    /// the plain 15 % dim shows rather than an opaque, half-drawn page. On 744c0dc the image was kept whatever the draw.
    func testAnIncompleteCaptureIsDroppedAndTheBackdropDims() {
        XCTAssertEqual(PigPopUpMotion.keptCapture("page", drawn: [true, true]), "page")
        XCTAssertNil(PigPopUpMotion.keptCapture("page", drawn: [true, false]), "one layer incomplete")
        XCTAssertNil(PigPopUpMotion.keptCapture("page", drawn: []), "nothing drawn")
        let kept = PigPopUpMotion.keptCapture("page", drawn: [false])
        XCTAssertEqual(PigPopUpMotion.backdropLook(hasCapture: kept != nil, reduceTransparency: false), .dim)
    }

    /// 1.12.0 (item 3, fade and grow on the Apple TV): a TV pop-up's cover opens a request at once when nothing is up,
    /// plays the close before it leaves, and a request made meanwhile waits for that close (never stacked).
    func testTheTVCoverOpensClosesFirstAndNeverStacks() {
        let first = AnyHashable("first"), second = AnyHashable("second")
        var flow = PigPopUpMotion.CoverFlow()
        XCTAssertEqual(flow.request(nil), [])
        XCTAssertEqual(flow.request(first), [.present(first)])
        XCTAssertEqual(flow.request(first), [], "the same one again")
        XCTAssertEqual(flow.request(second), [.playClose(first)], "a second closes the first; it opens once the first has gone")
        XCTAssertEqual(flow.request(nil), [], "already closing")
        XCTAssertEqual(flow.request(second), [])
        XCTAssertEqual(flow.closePlayed(first), [.remove(first)], "the site holds the second: its request is not touched")
        XCTAssertEqual(flow.coverGone(first), [.dismissed(first), .present(second)])

        var closing = PigPopUpMotion.CoverFlow()
        _ = closing.request(first)
        XCTAssertEqual(closing.request(nil), [.playClose(first)], "the site let it go: the close plays first")
        XCTAssertEqual(closing.closePlayed(first), [.remove(first)])
        XCTAssertEqual(closing.coverGone(first), [.dismissed(first)])
        XCTAssertEqual(closing.phase, .idle)
        XCTAssertNil(closing.shown)
    }

    /// Codex R1 #4 (medium): the cover counts as gone only once SwiftUI reports it (`onDismiss`). Menu plays the close
    /// first and then sets the site's request back; a request arriving meanwhile waits and opens only once the old cover
    /// is gone (never two covers, never a lost request); a stale report changes nothing. On 744c0dc Menu cleared the
    /// request at once and the end of the close let a new request open before `onDismiss`, and `CoverFlow` did not exist.
    func testMenuClosesThenReleasesAndARequestMeanwhileWaitsForOnDismiss() {
        let first = AnyHashable("first"), second = AnyHashable("second")
        var flow = PigPopUpMotion.CoverFlow()
        XCTAssertEqual(flow.request(first), [.present(first)])
        XCTAssertEqual(flow.menu(), [.playClose(first)], "Menu animates first: the site's request is not cleared yet")
        XCTAssertEqual(flow.requested, first)
        XCTAssertEqual(flow.phase, .closing)
        XCTAssertEqual(flow.menu(), [], "once")
        XCTAssertEqual(flow.closePlayed(first), [.release(first), .remove(first)], "then the matching request is cleared")
        XCTAssertEqual(flow.phase, .dismissing)
        XCTAssertNil(flow.requested)
        XCTAssertEqual(flow.request(nil), [], "the site's binding going back: nothing more")
        XCTAssertEqual(flow.request(second), [], "a new request waits: the old cover has not gone yet")
        XCTAssertEqual(flow.shown, first, "never two covers")
        XCTAssertEqual(flow.coverGone(second), [], "a report for another request is ignored")
        XCTAssertEqual(flow.coverGone(first), [.dismissed(first), .present(second)], "gone, then the waiting one opens")
        XCTAssertEqual(flow.shown, second)
        XCTAssertEqual(flow.phase, .open)
        XCTAssertEqual(flow.coverGone(first), [], "a stale onDismiss for the older request is ignored")
        XCTAssertEqual(flow.shown, second)
    }

    func testARequestDuringMenusCloseIsNeverLostAndALateCloseIsIgnored() {
        let first = AnyHashable("first"), second = AnyHashable("second")
        var flow = PigPopUpMotion.CoverFlow()
        _ = flow.request(first)
        _ = flow.menu()
        XCTAssertEqual(flow.request(second), [], "it waits")
        XCTAssertEqual(flow.closePlayed(second), [], "not the close playing")
        XCTAssertEqual(flow.closePlayed(first), [.remove(first)], "the site holds the second: Menu's release is dropped")
        XCTAssertEqual(flow.closePlayed(first), [], "once")
        XCTAssertEqual(flow.coverGone(first), [.dismissed(first), .present(second)])

        // The site lets go and asks for the same one again while it closes: it opens again once the cover has gone.
        var again = PigPopUpMotion.CoverFlow()
        _ = again.request(first)
        _ = again.menu()
        _ = again.request(nil)
        _ = again.request(first)
        XCTAssertEqual(again.closePlayed(first), [.remove(first)], "the site spoke since Menu: its request is kept")
        XCTAssertEqual(again.coverGone(first), [.dismissed(first), .present(first)])
    }

    func testTheSystemTakingTheCoverDownLetsTheSiteGoAndWaitsForOnDismiss() {
        let first = AnyHashable("first"), second = AnyHashable("second")
        var flow = PigPopUpMotion.CoverFlow()
        _ = flow.request(first)
        XCTAssertEqual(flow.systemClosed(second), [], "not this cover")
        XCTAssertEqual(flow.systemClosed(first), [.release(first), .remove(first)])
        XCTAssertEqual(flow.request(nil), [])
        XCTAssertEqual(flow.request(second), [], "waits for onDismiss")
        XCTAssertEqual(flow.systemClosed(first), [], "once")
        XCTAssertEqual(flow.coverGone(first), [.dismissed(first), .present(second)])
    }

    /// The site's dismissal (run as the old cover goes) may ask for another: the waiting one is never presented and
    /// the site's request now opens instead.
    func testAWaitingRequestOvertakenByTheSitesDismissalGivesWayToTheNewOne() {
        let first = AnyHashable("first"), second = AnyHashable("second"), third = AnyHashable("third")
        var flow = PigPopUpMotion.CoverFlow()
        _ = flow.request(first)
        _ = flow.request(second)
        _ = flow.closePlayed(first)
        XCTAssertEqual(flow.coverGone(first), [.dismissed(first), .present(second)])
        XCTAssertEqual(flow.notPresented(first, now: third), [], "not the one due")
        XCTAssertEqual(flow.notPresented(second, now: third), [.present(third)])
        XCTAssertEqual(flow.shown, third)
        var none = PigPopUpMotion.CoverFlow()
        _ = none.request(first)
        XCTAssertEqual(none.notPresented(first, now: nil), [])
        XCTAssertEqual(none.phase, .idle)
    }

    // MARK: The card

    func testTheCardGrowsFrom94PercentAnd97ForTheWideCard() {
        XCTAssertEqual(PigPopUpMotion.startScale(for: .narrow), 0.94)
        XCTAssertEqual(PigPopUpMotion.startScale(for: .medium), 0.94)
        XCTAssertEqual(PigPopUpMotion.startScale(for: .wide), 0.97, "the 960 pt card grows less")
        XCTAssertEqual(PigPopUpMotion.cardScale(.before, width: .medium, reduceMotion: false), 0.94)
        XCTAssertEqual(PigPopUpMotion.cardScale(.before, width: .wide, reduceMotion: false), 0.97)
        XCTAssertEqual(PigPopUpMotion.cardScale(.open, width: .medium, reduceMotion: false), 1)
        XCTAssertEqual(PigPopUpMotion.cardScale(.after, width: .medium, reduceMotion: false), 0.97, "the close shrinks to 97 %")
        XCTAssertEqual(PigPopUpMotion.cardScale(.after, width: .wide, reduceMotion: false), 0.97)
    }

    func testTheCardIsOpaqueBy150MillisecondsAndFadesOutOver180() {
        XCTAssertEqual(PigPopUpMotion.fadeCurve(into: .open, reduceMotion: false), .decelerate(seconds: 0.15))
        XCTAssertEqual(PigPopUpMotion.fadeCurve(into: .after, reduceMotion: false), .decelerate(seconds: 0.18))
        XCTAssertEqual(PigPopUpMotion.cardOpacity(.before, reduceMotion: false), 0)
        XCTAssertEqual(PigPopUpMotion.cardOpacity(.open, reduceMotion: false), 1)
        XCTAssertEqual(PigPopUpMotion.cardOpacity(.after, reduceMotion: false), 0)
    }

    func testTheGrowIsASpringWithNoVisibleOvershootAndTheCloseAn180MillisecondEaseOut() {
        XCTAssertEqual(PigPopUpMotion.scaleCurve(into: .open, reduceMotion: false), .settle(response: 0.30, damping: 0.86))
        XCTAssertEqual(PigPopUpMotion.scaleCurve(into: .after, reduceMotion: false), .decelerate(seconds: 0.18))
        // The spring's largest scale, sampled every millisecond for 1.5 s: no more than 0.1 % past full size.
        let peak = (0...1500).map { ms in
            0.94 + 0.06 * PigPopUpMotion.springProgress(seconds: Double(ms) / 1000)
        }.max() ?? 0
        XCTAssertLessThan(peak, 1.001, "no visible overshoot (\(peak))")
        XCTAssertGreaterThan(PigPopUpMotion.springProgress(seconds: 0.3), 0.99, "settled by about its response")
        XCTAssertEqual(PigPopUpMotion.springProgress(seconds: 0), 0)
    }

    func testAPopUpLeavesOnceItsCloseHasFinished() {
        XCTAssertEqual(PigPopUpMotion.closeSeconds(reduceMotion: false), 0.18, accuracy: 0.0001)
        XCTAssertEqual(PigPopUpMotion.closeSeconds(reduceMotion: true), 0.18, accuracy: 0.0001, "the backdrop's 180 ms")
        XCTAssertEqual(PigPopUpMotion.openSeconds(reduceMotion: false), 0.3, accuracy: 0.0001)
        XCTAssertEqual(PigPopUpMotion.openSeconds(reduceMotion: true), 0.2, accuracy: 0.0001)
    }

    // MARK: Reduce Motion

    func testReduceMotionIsAFadeOnlyIn200AndOut150WithTheBlurAndDimKept() {
        for stage in [PigPopUpMotion.Stage.before, .open, .after, .held(milliseconds: 100)] {
            for width in [PadCardWidth.narrow, .medium, .wide] {
                XCTAssertEqual(PigPopUpMotion.cardScale(stage, width: width, reduceMotion: true), 1, "no scale: \(stage)")
            }
            XCTAssertEqual(PigPopUpMotion.scaleCurve(into: stage, reduceMotion: true), .instant)
        }
        XCTAssertEqual(PigPopUpMotion.fadeCurve(into: .open, reduceMotion: true), .decelerate(seconds: 0.2))
        XCTAssertEqual(PigPopUpMotion.fadeCurve(into: .after, reduceMotion: true), .decelerate(seconds: 0.15))
        XCTAssertEqual(PigPopUpMotion.blur(.open, reduceTransparency: false), 6, "the blur stays")
    }

    // MARK: A held frame (the UI tests' mid-open screenshot)

    func testTheEaseOutRunsAheadOfTimeAndEndsAtOne() {
        XCTAssertEqual(PigPopUpMotion.decelerate(0), 0)
        XCTAssertEqual(PigPopUpMotion.decelerate(1), 1)
        XCTAssertEqual(PigPopUpMotion.decelerate(2), 1, "clamped")
        var last = 0.0
        for step in 1...20 {
            let fraction = Double(step) / 20
            let value = PigPopUpMotion.decelerate(fraction)
            XCTAssertGreaterThanOrEqual(value, last, "rises")
            if step < 20 { XCTAssertGreaterThan(value, fraction, "ease-out is ahead of linear at \(fraction)") }
            last = value
        }
        XCTAssertEqual(PigPopUpMotion.decelerate(0.5), 0.69, accuracy: 0.05)
    }

    func testAFrameHeld100MillisecondsInIsPartWayOpen() {
        let held = PigPopUpMotion.Stage.held(milliseconds: 100)
        let scale = PigPopUpMotion.cardScale(held, width: .medium, reduceMotion: false)
        XCTAssertGreaterThan(scale, 0.94)
        XCTAssertLessThan(scale, 1)
        let opacity = PigPopUpMotion.cardOpacity(held, reduceMotion: false)
        XCTAssertGreaterThan(opacity, 0.66, "two thirds of its fade, ease-out")
        XCTAssertLessThan(opacity, 1)
        XCTAssertGreaterThan(PigPopUpMotion.backdrop(held), 0.5)
        XCTAssertLessThan(PigPopUpMotion.backdrop(held), 1)
        XCTAssertEqual(PigPopUpMotion.cardOpacity(.held(milliseconds: 1000), reduceMotion: false), 1)
    }

    // MARK: The one slot

    private func token(_ owner: UUID) -> PigPopUpFlow.Token { PigPopUpFlow.Token(id: UUID(), owner: owner) }

    func testOnePopUpAtATimeASecondClosesTheFirstThenOpens() {
        var flow = PigPopUpFlow()
        let first = token(UUID()), second = token(UUID())
        XCTAssertEqual(flow.present(first), [.open(first)])
        XCTAssertTrue(flow.blocksPage)
        XCTAssertEqual(flow.present(second), [.close(first, askOwner: true)], "the first closes and its site is told")
        XCTAssertEqual(flow.shown, first, "never stacked: the second waits")
        XCTAssertFalse(flow.blocksPage, "touches reach the page while it closes")
        XCTAssertEqual(flow.closed(first), [.dismissed(first), .open(second)], "gone, then the second opens")
        XCTAssertEqual(flow.shown, second)
        XCTAssertNil(flow.queued)
    }

    func testATapOutsideDuringTheOpenClosesFromWhereItIs() {
        var flow = PigPopUpFlow()
        let shown = token(UUID())
        _ = flow.present(shown)
        XCTAssertEqual(flow.phase, .opening)
        XCTAssertEqual(flow.closeShown(), [.close(shown, askOwner: true)])
        XCTAssertEqual(flow.phase, .closing)
        XCTAssertEqual(flow.closeShown(), [], "once")
        flow.opened(shown)
        XCTAssertEqual(flow.phase, .closing, "an open that settles late does not undo the close")
        XCTAssertEqual(flow.closed(shown), [.dismissed(shown)])
        XCTAssertNil(flow.shown)
    }

    func testTheSameSiteMovingOnDoesNotSetItsBindingBack() {
        var flow = PigPopUpFlow()
        let owner = UUID()
        let first = token(owner), second = token(owner)
        _ = flow.present(first)
        XCTAssertEqual(flow.present(second), [.close(first, askOwner: false)], "its binding already holds the second")
        XCTAssertEqual(flow.dismiss(owner: owner), [.dropped(second, askOwner: false)], "then back to nothing: the second never shows")
        XCTAssertEqual(flow.closed(first), [.dismissed(first)])
        XCTAssertNil(flow.shown)
    }

    func testTheLatestRequestWinsAndADroppedOneStillRunsItsOnDismiss() {
        var flow = PigPopUpFlow()
        let shown = token(UUID()), waiting = token(UUID()), latest = token(UUID())
        _ = flow.present(shown)
        _ = flow.present(waiting)
        XCTAssertEqual(flow.present(latest), [.dropped(waiting, askOwner: true)],
                       "the close is already under way; the waiting one's site is set back, as it will not show")
        XCTAssertEqual(flow.closed(shown), [.dismissed(shown), .open(latest)])
    }

    /// Codex round 1 (high): A closing, B waiting, C takes B's place. B's site is asked to set its binding back exactly
    /// once and B leaves the flow; a later close of B's site finds nothing, and C opens once A has gone.
    func testAThirdRequestTellsTheSecondsSiteItWillNotShow() {
        var flow = PigPopUpFlow()
        let a = token(UUID()), b = token(UUID()), c = token(UUID())
        _ = flow.present(a)
        XCTAssertEqual(flow.present(b), [.close(a, askOwner: true)])
        XCTAssertEqual(flow.present(c), [.dropped(b, askOwner: true)])
        XCTAssertEqual(flow.queued, c)
        XCTAssertEqual(flow.dismiss(owner: b.owner), [], "B's binding going back afterwards: already gone")
        XCTAssertEqual(flow.closed(a), [.dismissed(a), .open(c)])
        XCTAssertEqual(flow.shown, c)
    }

    func testASiteClosingItsOwnPopUpAndAStaleCloseIsIgnored() {
        var flow = PigPopUpFlow()
        let owner = UUID()
        let shown = token(owner)
        _ = flow.present(shown)
        XCTAssertEqual(flow.dismiss(owner: UUID()), [], "another site's binding")
        XCTAssertEqual(flow.dismiss(owner: owner), [.close(shown, askOwner: false)])
        XCTAssertEqual(flow.dismiss(owner: owner), [], "already closing")
        XCTAssertEqual(flow.closed(token(owner)), [], "a close that is not this one's")
        XCTAssertEqual(flow.closed(shown), [.dismissed(shown)])
        XCTAssertEqual(flow.present(shown), [.open(shown)], "the same site may open again")
    }
}
