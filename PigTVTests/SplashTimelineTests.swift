import XCTest
import SwiftUI
import QuartzCore
@testable import GuideCore
@testable import PigBase
@testable import SportCore

// maroge1990/PigTV#342 (option C, "Into the header"): the splash plays its whole sequence (about 3.2 s) even when
// start-up is quicker, waits on the settled pig and name when it is slower, then flies the pig onto Home's header mark.
// Before this change the splash went the moment the restore finished (no SplashTimeline, SplashFlight or SplashHandoff:
// these tests fail to compile on Apple 291).
@MainActor
final class SplashTimelineTests: XCTestCase {
    func testTheSequenceIsTheMocksTimings() {
        XCTAssertEqual(SplashTimeline.launchHold, 0.6)
        XCTAssertEqual(SplashTimeline.launchHold + SplashTimeline.nameDelay, 0.95, accuracy: 1e-9, "the name starts 0.35 s after the bloom")
        XCTAssertEqual(SplashTimeline.bloomSwell + SplashTimeline.bloomSettle, 1.5, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.settled, 2.0)
        XCTAssertEqual(SplashTimeline.minimumLength, 3.2, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.flightDelay + SplashTimeline.flight, SplashTimeline.revealDelay + SplashTimeline.reveal,
                       accuracy: 1e-9, "the pig lands as Home settles, so the header's mark takes over with nothing moving")
    }

    func testAQuickStartUpStillGetsTheWholeSplash() {
        // The restore finished at 0.2 s: the hand-off still waits for the settled pig and name.
        XCTAssertEqual(SplashTimeline.handoffStart(restoreFinishedAt: 0.2), 2.0)
        XCTAssertEqual(SplashTimeline.end(restoreFinishedAt: 0.2) ?? 0, 3.2, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.phase(at: 0.3, restoreFinishedAt: 0.2), .launchFrame)
        XCTAssertEqual(SplashTimeline.phase(at: 1.0, restoreFinishedAt: 0.2), .namingIn)
        XCTAssertEqual(SplashTimeline.phase(at: 1.8, restoreFinishedAt: 0.2), .settled)
        XCTAssertEqual(SplashTimeline.phase(at: 2.5, restoreFinishedAt: 0.2), .handingOff)
        XCTAssertEqual(SplashTimeline.phase(at: 3.2, restoreFinishedAt: 0.2), .done)
    }

    /// 1.6.2 (Mark: the splash was jumpy): the launch frame holds while start-up runs, and the whole animation plays from
    /// its end. Before (2a4807b) the bloom and the name played on a timer from 0.6 s and a slow start-up waited on the
    /// settled pig and name (the hand-off at 5 s, Home on its own at 6.2 s, `.settled` at 10 s).
    func testASlowStartUpHoldsTheLaunchFrameThenPlaysTheWholeAnimation() {
        XCTAssertNil(SplashTimeline.handoffStart(restoreFinishedAt: nil))
        XCTAssertEqual(SplashTimeline.phase(at: 10, restoreFinishedAt: nil), .launchFrame, "the still pig while start-up runs")
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 5), 5)
        XCTAssertEqual(SplashTimeline.handoffStart(restoreFinishedAt: 5) ?? 0, 6.4, accuracy: 1e-9, "the bloom and the name first")
        XCTAssertEqual(SplashTimeline.end(restoreFinishedAt: 5) ?? 0, 7.6, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.phase(at: 5.5, restoreFinishedAt: 5), .namingIn)
        XCTAssertEqual(SplashTimeline.phase(at: 6.2, restoreFinishedAt: 5), .settled)
        XCTAssertEqual(SplashTimeline.phase(at: 6.5, restoreFinishedAt: 5), .handingOff)
        XCTAssertEqual(SplashTimeline.phase(at: 7.61, restoreFinishedAt: 5), .done) // 7.6 + float rounding of 1.4 + 1.2
    }

    /// The glide's animation on a tabs' view, if any.
    private func glide(on view: UIView) -> CABasicAnimation? {
        view.layer.animation(forKey: SplashHandoff.glideKey) as? CABasicAnimation
    }

    /// Mark, 19 Nov 2026: Home's 18 pt glide is drawn on the tabs' view, never laid out; so the landing spot is the
    /// header's frame as reported, whatever the rise (before Apple 325 it was the frame less the rise, measured on a page
    /// that the offset had laid out again). 1.6.2 (SPLASH.md suspect 3): the glide was the view's own transform, which
    /// UIKit's layout does see (the tab bar was laid out 32 pt higher inside the low tab view, and again when the reveal
    /// put the transform back: a snap); it is now a Core Animation animation from the rise to 0 with the view's transform
    /// never moved. Fails on 2a4807b: glide() set the transform to 32.4 pt down and reveal() animated it back.
    func testTheGlideIsDrawnOnlyAndTheLandingSpotIgnoresTheRise() {
        let handoff = SplashHandoff(playing: true, contentRise: 32.4)
        handoff.landingTitle = "Sport"
        handoff.report(title: "Sport", frame: CGRect(x: 80, y: 157, width: 58, height: 48))
        XCTAssertEqual(handoff.target, CGRect(x: 80, y: 157, width: 58, height: 48), "the settled frame, not less the rise")
        let tabs = UIView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        handoff.glide(tabs, rise: handoff.contentRise)
        XCTAssertEqual(tabs.transform, .identity, "the view's own transform never moves: UIKit lays the tab bar out in place")
        handoff.reveal(glides: true, after: 1.8)
        XCTAssertEqual(tabs.transform, .identity, "nor at the reveal")
        XCTAssertEqual(tabs.bounds, CGRect(x: 0, y: 0, width: 1920, height: 1080), "its layout is untouched")
        let drawn = try? XCTUnwrap(glide(on: tabs), "the glide is an animation the render server runs")
        XCTAssertEqual(drawn?.keyPath, "transform.translation.y")
        XCTAssertEqual((drawn?.fromValue as? NSNumber)?.doubleValue ?? 0, 32.4, accuracy: 1e-6, "drawn low until it starts")
        XCTAssertEqual((drawn?.toValue as? NSNumber)?.doubleValue, 0)
        XCTAssertEqual(drawn?.fillMode, .backwards)
        XCTAssertEqual(drawn?.duration ?? 0, SplashTimeline.reveal, accuracy: 1e-9)
        XCTAssertEqual(drawn?.beginTime ?? 0, CACurrentMediaTime() + 1.8, accuracy: 0.5, "scheduled ahead, with its delay")
        handoff.land()
        XCTAssertNil(glide(on: tabs), "nothing left once the splash has gone")
        XCTAssertEqual(tabs.transform, .identity)
        let other = UIView()
        handoff.glide(other, rise: 32.4)
        XCTAssertNil(glide(on: other), "nothing glides after the splash")
        let reduced = SplashHandoff(playing: true, contentRise: 32.4)
        let still = UIView()
        reduced.glide(still, rise: 0)
        reduced.reveal(glides: true)
        XCTAssertNil(glide(on: still), "Reduce Motion: no glide, a fade only")
    }

    /// Codex sign-off of 325 (medium): a splash cancelled while it waits (the view went away), a probe that left, or a tab
    /// controller replaced, never leaves a tabs' view to glide (a second view was ignored while the first lived). Every
    /// way out forgets the view and removes its glide. (No resetGlide or glideViewLost: fails to compile on c843b37.)
    /// 1.6.2: the glide is an animation, not the view's transform (above), so this checks the animation.
    func testTheTabsAreNeverLeftDrawnLow() async {
        let handoff = SplashHandoff(playing: true, contentRise: 18)
        let tabs = UIView()
        handoff.glide(tabs, rise: 18)
        let wait = Task { try await handoff.waitForStart(poll: .milliseconds(10)) } // start-up never finishes
        try? await Task.sleep(for: .milliseconds(60))
        wait.cancel()
        _ = await wait.result
        handoff.reveal(glides: true)
        XCTAssertNil(glide(on: tabs), "cancelled while waiting: the view is forgotten, nothing glides it")
        XCTAssertEqual(tabs.transform, .identity)

        let replaced = SplashHandoff(playing: true, contentRise: 18)
        let first = UIView(), second = UIView()
        replaced.glide(first, rise: 18)
        replaced.glide(first, rise: 18)
        replaced.glide(second, rise: 18)
        replaced.reveal(glides: true, after: 1)
        XCTAssertNil(glide(on: first), "the tab controller replaced: the old view does not glide")
        XCTAssertNotNil(glide(on: second), "the new one does")
        replaced.glideViewLost(first)
        XCTAssertNotNil(glide(on: second), "a view no longer gliding changes nothing")
        replaced.glideViewLost(second)
        XCTAssertNil(glide(on: second), "its probe left the window: its glide is removed")
        replaced.resetGlide()
        replaced.land()
        XCTAssertNil(glide(on: second), "idempotent")
        XCTAssertEqual(second.transform, .identity)
    }

    /// Codex sign-off of 325 (medium): the probe took its rise when it was made, so Reduce Motion turned on after the
    /// tabs were found still had them glide at the reveal. Now turning it on forgets the glide, the reveal is told
    /// whether to glide, and nothing glides while it is on. (No reduceMotionChanged or reveal(glides:): fails to compile
    /// on 7459b0f.) 1.6.2: the glide is an animation, not the view's transform, so this checks the animation.
    func testReduceMotionTurnedOnMidSplashPutsTheTabsBackAtOnce() {
        // Before the reveal.
        let before = SplashHandoff(playing: true, contentRise: 18)
        let tabs = UIView()
        before.glide(tabs, rise: 18)
        before.reduceMotionChanged(true)
        before.glide(tabs, rise: 18)
        before.reveal(glides: true)
        XCTAssertNil(tabs.layer.animationKeys(), "nothing glides while Reduce Motion is on, nor at the reveal")
        XCTAssertEqual(tabs.transform, .identity)

        // A glide already scheduled when it is turned on: removed at once.
        let scheduled = SplashHandoff(playing: true, contentRise: 18)
        let low = UIView()
        scheduled.glide(low, rise: 18)
        scheduled.reveal(glides: true, after: 1)
        XCTAssertNotNil(glide(on: low))
        scheduled.reduceMotionChanged(true)
        XCTAssertNil(glide(on: low), "back at once")

        // During the reveal: the motion decision passed in.
        let during = SplashHandoff(playing: true, contentRise: 18)
        let other = UIView()
        during.glide(other, rise: 18)
        during.reveal(glides: false)
        XCTAssertNil(other.layer.animationKeys(), "a reveal under Reduce Motion: no glide")

        // Turned off again: the next splash glides as usual.
        let again = SplashHandoff(playing: true, contentRise: 18)
        again.reduceMotionChanged(true)
        again.reduceMotionChanged(false)
        let third = UIView()
        again.glide(third, rise: 18)
        again.reveal(glides: true)
        XCTAssertEqual((glide(on: third)?.fromValue as? NSNumber)?.doubleValue, 18)
    }

    /// Mark, 19 Nov 2026 (TestFlight 324): the pig lands on a page that is already still. 1.6.2: the launch frame waits
    /// for the opening page's first content (and `pageSettle` for its layout), but never more than 4 s past start-up's
    /// end, and only then does the animation play. Before (2a4807b) the hand-off waited for the page from the settled
    /// pig, with the bloom and the name already played over the page's loading and layout (the 817 ms frozen frame in
    /// the name's fade); `readyWaitCap` and `animationStart` fail to compile there.
    func testTheAnimationWaitsForTheOpeningPagesFirstContentCapped() {
        XCTAssertEqual(SplashTimeline.readyWaitCap, 4)
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.2, pageReadyAt: 0.3) ?? 0, 0.6, accuracy: 1e-9,
                       "in and laid out before the launch frame's 0.6 s: no wait")
        XCTAssertEqual(SplashTimeline.handoffStart(restoreFinishedAt: 0.2, pageReadyAt: 0.3) ?? 0, 2.0, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.2, pageReadyAt: 3.0) ?? 0, 3.0 + SplashTimeline.pageSettle,
                       accuracy: 1e-9, "the page's content came at 3.0 s: it is laid out, then the animation plays")
        XCTAssertEqual(SplashTimeline.handoffStart(restoreFinishedAt: 0.2, pageReadyAt: 3.0) ?? 0, 3.15 + 1.4, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.2, pageReadyAt: nil) ?? 0, 4.2, accuracy: 1e-9,
                       "not in yet: the cap, 4 s past start-up's end")
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.2, pageReadyAt: 9.0) ?? 0, 4.2, accuracy: 1e-9,
                       "too late: played at the cap")
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 5.0, pageReadyAt: nil), 9.0, "the cap counts from start-up's end")
        XCTAssertNil(SplashTimeline.animationStart(restoreFinishedAt: nil, pageReadyAt: 1.0), "start-up first, with no cap")
        XCTAssertEqual(SplashTimeline.phase(at: 4.0, restoreFinishedAt: 0.2, pageReadyAt: nil), .launchFrame, "still waiting on the page")
        XCTAssertEqual(SplashTimeline.phase(at: 4.5, restoreFinishedAt: 0.2, pageReadyAt: nil), .namingIn)
        XCTAssertEqual(SplashTimeline.end(restoreFinishedAt: 0.2, pageReadyAt: 3.0) ?? 0, 3.15 + 1.4 + 1.2, accuracy: 1e-9)
    }

    /// 1.6.2 (Mark: the splash stalled while the app worked under it): the launch frame also waits for the first
    /// freshness pass (the guide refresh and the Top Shelf export, `AppRootCover.keepFresh`), so it never runs under the
    /// animation; capped like the page. Before (2a4807b) nothing waited for it (no `freshAt`: fails to compile there),
    /// and the bloom played from 0.6 s whatever ran under it.
    func testTheAnimationWaitsForTheFirstFreshnessPassCapped() {
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 2.5), 2.5,
                       "the pass finished last: the animation starts then, not before")
        XCTAssertEqual(SplashTimeline.phase(at: 2.0, restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 2.5), .launchFrame)
        XCTAssertEqual(SplashTimeline.handoffStart(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 2.5) ?? 0, 3.9, accuracy: 1e-9,
                       "the hand-off is the settled pig and name, 1.4 s after the animation's start")
        XCTAssertEqual(SplashTimeline.end(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 2.5) ?? 0, 5.1, accuracy: 1e-9)
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: nil), 4.5,
                       "the pass still running: the cap, 4 s past start-up's end")
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 7), 4.5, "too late: the cap")
        XCTAssertEqual(SplashTimeline.animationStart(restoreFinishedAt: 0.5, pageReadyAt: 1.0, freshAt: 0.8) ?? 0, 1.15, accuracy: 1e-9,
                       "in before the page: the page decides")

        let handoff = SplashHandoff(playing: true)
        XCTAssertEqual(handoff.freshAt, 0, "no session to keep fresh (sign-in, Offline): nothing to wait for")
        handoff.awaitsFreshness = true
        XCTAssertNil(handoff.freshAt, "signed in: the first pass has not finished")
        handoff.restoreFinished()
        XCTAssertEqual(handoff.animationStart ?? 0, SplashTimeline.readyWaitCap, accuracy: 0.5, "the cap while the pass runs")
        handoff.freshnessFinished()
        let first = try? XCTUnwrap(handoff.freshAt)
        XCTAssertNotNil(first)
        handoff.freshnessFinished()
        XCTAssertEqual(handoff.freshAt, first, "the first time counts")
        XCTAssertEqual(handoff.animationStart, SplashTimeline.launchHold, "all in quickly: the launch frame's own hold")
    }

    func testTheHandoffKnowsWhenTheOpeningPageIsReady() {
        let handoff = SplashHandoff(playing: true)
        XCTAssertEqual(handoff.pageReadyAt, 0, "no header to land on (sign-in, Offline): nothing to wait for")
        handoff.landingTitle = "Sport"
        XCTAssertNil(handoff.pageReadyAt, "Sport has not said its content is in")
        handoff.pageReady(title: "TV Guide")
        XCTAssertNil(handoff.pageReadyAt, "another page's content does not count")
        handoff.pageReady(title: "Sport")
        let first = try? XCTUnwrap(handoff.pageReadyAt)
        XCTAssertNotNil(first)
        handoff.pageReady(title: "Sport")
        XCTAssertEqual(handoff.pageReadyAt, first, "the first time counts")
        XCTAssertNil(handoff.handoffStart, "start-up still runs")
        handoff.restoreFinished()
        XCTAssertEqual(handoff.handoffStart, 2.0, "both in quickly: the hand-off at the settled pig")
    }

    func testTheProgressIndicatorOnlyWhenStartUpOutlastsTheSequence() {
        XCTAssertFalse(SplashTimeline.showsProgress(at: 2.5, restoreFinished: false), "not while the sequence still plays")
        XCTAssertTrue(SplashTimeline.showsProgress(at: 3.2, restoreFinished: false))
        XCTAssertFalse(SplashTimeline.showsProgress(at: 4, restoreFinished: true))
    }

    /// #354 (Codex sign-off of 325, medium): the flight's landing was worked out once; an iPhone rotated or an iPad window
    /// resized during the hand-off moved the header, and the pig flew to where it had been. The screen changing size now
    /// abandons the flight for a cross-fade (and puts the tabs back, `resetGlide`). (No flightHolds: fails to compile on
    /// the commit before.)
    func testAScreenChangeDuringTheFlightFallsBackToACrossFade() {
        XCTAssertTrue(SplashTimeline.flightHolds(started: CGSize(width: 402, height: 874), now: CGSize(width: 402, height: 874)))
        XCTAssertTrue(SplashTimeline.flightHolds(started: CGSize(width: 402, height: 874), now: CGSize(width: 402.2, height: 874)),
                      "rounding is not a change")
        XCTAssertFalse(SplashTimeline.flightHolds(started: CGSize(width: 402, height: 874), now: CGSize(width: 874, height: 402)),
                       "rotated: cross-fade")
        XCTAssertFalse(SplashTimeline.flightHolds(started: CGSize(width: 1032, height: 1376), now: CGSize(width: 700, height: 1376)),
                       "an iPad window resized: cross-fade")
        let handoff = SplashHandoff(playing: true, contentRise: 18)
        let tabs = UIView()
        handoff.glide(tabs, rise: 18)
        handoff.resetGlide()
        handoff.reveal(glides: false)
        XCTAssertEqual(tabs.transform, .identity, "the fallback puts the tabs back, no glide")
    }

    /// Codex sign-off of #347 (medium): a resize near the landing started the fallback's 0.8 s fade, but the splash still
    /// went (and the header's mark showed) at the fixed 1.2 s, cutting the fade to a frame or two: a visible jump. The
    /// splash now goes once the fallback fade has run. (No landsAt: fails to compile on the commit before.)
    func testAResizeJustBeforeTheLandingLetsTheFallbackFadeFinish() {
        XCTAssertEqual(SplashTimeline.landsAt(fallbackStartedAt: nil), SplashTimeline.handoff, accuracy: 1e-9, "no resize: at 1.2 s")
        XCTAssertEqual(SplashTimeline.landsAt(fallbackStartedAt: 0.1), SplashTimeline.handoff, accuracy: 1e-9,
                       "an early resize's fade ends before the landing")
        XCTAssertEqual(SplashTimeline.landsAt(fallbackStartedAt: 1.15), 1.15 + SplashTimeline.reveal, accuracy: 1e-9,
                       "a resize 50 ms before the landing: the splash goes when its fade has run (1.95 s)")
    }

    /// 1.6.2 (Mark: jumpy, worse on the older Apple TV): the splash's motion was SwiftUI animation, which the main thread
    /// drives frame by frame, so the frame times showed it stalling with any work there (93-165 ms in the bloom and the
    /// flight on the Apple TV simulator). It is now handed to Core Animation at once when the launch frame ends: every
    /// part is on its layer with its own start, and each layer's own value is where it ends, so the render server plays
    /// it to the end whatever the main thread does. (No SplashStageView: fails to compile on 2a4807b.)
    func testTheWholeAnimationIsHandedToCoreAnimationAtOnce() throws {
        let stage = SplashStageView(side: 600)
        stage.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        stage.configure(dark: true, glow: true)
        stage.layoutIfNeeded()
        XCTAssertEqual(stage.pig.center, CGPoint(x: 201, y: 437), "the launch image's pig, centred on the screen")
        XCTAssertEqual(stage.pig.bounds.width, BrandLayout.markSide * 600, accuracy: 1e-6)
        XCTAssertNil(stage.pig.layer.animationKeys(), "the launch frame is still")
        XCTAssertEqual(stage.bloom.opacity, 0, "no bloom on the launch frame")
        let now = CACurrentMediaTime()
        stage.play(.init(motion: true, ending: .flight(offset: CGSize(width: -168, height: -353), scale: 0.135)))
        let flight = try XCTUnwrap(stage.pig.layer.animation(forKey: "pig.flight") as? CABasicAnimation)
        XCTAssertEqual(flight.beginTime, now + SplashTimeline.playToSettled + SplashTimeline.flightDelay, accuracy: 0.2,
                       "the flight is scheduled ahead, from the settled pig")
        XCTAssertEqual(flight.duration, SplashTimeline.flight, accuracy: 1e-9)
        let canvas = try XCTUnwrap(stage.canvas.layer.animation(forKey: "canvas.out") as? CABasicAnimation)
        XCTAssertEqual(canvas.beginTime + canvas.duration, flight.beginTime + flight.duration, accuracy: 1e-6,
                       "the pig lands as the canvas has gone")
        XCTAssertNotNil(stage.bloom.animation(forKey: "bloom.opacity"), "the bloom swells and settles")
        XCTAssertNotNil(stage.name.layer.animation(forKey: "name.in"))
        XCTAssertNotNil(stage.name.layer.animation(forKey: "name.rise"))
        XCTAssertNotNil(stage.name.layer.animation(forKey: "name.out"))
        XCTAssertNotNil(stage.glow.layer.animation(forKey: "glow.out"))
        XCTAssertEqual(stage.pig.layer.transform.m11, 0.135, accuracy: 1e-6, "the pig's own value is where it lands")
        XCTAssertEqual(stage.pig.layer.transform.m41, -168, accuracy: 1e-6)
        XCTAssertEqual(stage.pig.layer.transform.m42, -353, accuracy: 1e-6)
        XCTAssertEqual(stage.canvas.layer.opacity, 0)
        XCTAssertEqual(stage.name.layer.opacity, 0)
        stage.play(.init(motion: true, ending: .crossFade))
        XCTAssertNil(stage.pig.layer.animation(forKey: "pig.out"), "played once")

        // Reduce Motion: no bloom, no rise and no flight; everything fades together.
        let still = SplashStageView(side: 600)
        still.configure(dark: false, glow: true)
        still.play(.init(motion: false, ending: .crossFade))
        XCTAssertNil(still.bloom.animationKeys())
        XCTAssertNil(still.name.layer.animation(forKey: "name.rise"))
        XCTAssertNil(still.pig.layer.animation(forKey: "pig.flight"))
        XCTAssertNotNil(still.pig.layer.animation(forKey: "pig.out"))
        XCTAssertEqual(still.pig.layer.opacity, 0)

        // The splash alone (no hand-off): it stays on the settled pig and name.
        let alone = SplashStageView(side: 600)
        alone.configure(dark: false, glow: true)
        alone.play(.init(motion: true, ending: nil))
        XCTAssertEqual(alone.name.layer.opacity, 1)
        XCTAssertNil(alone.canvas.layer.animationKeys())
    }

    /// 1.6.2 (SPLASH.md suspects 1 and 2): Home under the splash was `.disabled` until the landing, which flipped every
    /// control's look (and the tab bar's) in the landing frame, and on the TV focus reached Home only once the splash had
    /// gone (`resetFocus`), the Sport tab's highlight visibly after the landing. Home is now never disabled for the
    /// splash (touches stop at allowsHitTesting, the TV's focus stays on the splash), and on the TV the tab bar takes
    /// focus `focusLead` before the landing. Fails on 2a4807b: ContentView had `.disabled(!splash.homeInteractive)` (and
    /// there was no focusAt).
    func testHomeIsNeverDisabledUnderTheSplashAndTheTabBarTakesFocusBeforeTheLanding() throws {
        let code = try SourceFiles.text("ContentView.swift").components(separatedBy: "\n").map { line in
            line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
        }
        XCTAssertFalse(code.contains { $0.contains(".disabled(") && $0.contains("splash.") },
                       "Home is not disabled while the splash plays")
        XCTAssertEqual(SplashTimeline.focusAt(landsAt: SplashTimeline.handoff), 0.95, accuracy: 1e-9,
                       "the tab bar takes focus 0.25 s before the 1.2 s landing")
        XCTAssertEqual(SplashTimeline.focusAt(landsAt: SplashTimeline.landsAt(fallbackStartedAt: 1.15)), 1.7, accuracy: 1e-9,
                       "a fallback fade's later landing moves it with it")
        XCTAssertFalse(SplashHandoff(playing: true).focusedTabBar, "the reset after the landing runs unless the bar took focus")
    }

    func testTheFlightNeedsMotionAndAHeaderPig() {
        XCTAssertEqual(SplashTimeline.handoff(reduceMotion: false, hasTarget: true), .flight)
        XCTAssertEqual(SplashTimeline.handoff(reduceMotion: true, hasTarget: true), .crossFade, "Reduce Motion: a plain cross-fade")
        XCTAssertEqual(SplashTimeline.handoff(reduceMotion: false, hasTarget: false), .crossFade, "sign-in or Offline: no header")
    }

    func testThePigLandsOnTheHeaderMarkAtItsSize() {
        // iPhone: the header's 34 x 28 mark at (16, 70); the splash pig is 0.42 x 600 = 252 pt wide, centred on screen.
        let splash = CGRect(x: 0, y: 0, width: 402, height: 874)
        let landing = SplashFlight.landing(mark: CGRect(x: 16, y: 70, width: 34, height: 28), splash: splash, pigInkWidth: 252)
        XCTAssertEqual(landing.scale, 34.0 / 252, accuracy: 1e-9)
        XCTAssertEqual(landing.offset.width, 33 - 201, accuracy: 1e-9)
        XCTAssertEqual(landing.offset.height, 84 - 437, accuracy: 1e-9)
        // A frame taller than the ink's footprint: the ink is as wide as the height allows (PigBrandMark).
        XCTAssertEqual(SplashFlight.landing(mark: CGRect(x: 0, y: 0, width: 100, height: 40), splash: splash, pigInkWidth: 200).scale,
                       40.0 * 1000 / 797 / 200, accuracy: 1e-9)
    }

    func testTheHandoffLandsWhereTheHeaderIsAndHidesItsMarkUntilThen() {
        let handoff = SplashHandoff(playing: true)
        XCTAssertFalse(handoff.landed, "the header's mark is hidden while the splash's pig is the one on screen")
        XCTAssertFalse(handoff.contentShown)
        handoff.report(title: "Sport", frame: CGRect(x: 16, y: 70, width: 34, height: 28))
        handoff.report(title: "TV Guide", frame: CGRect(x: 16, y: 120, width: 34, height: 28))
        XCTAssertNil(handoff.target, "nothing to land on until the opening tab is known")
        handoff.landingTitle = "Sport"
        XCTAssertEqual(handoff.target, CGRect(x: 16, y: 70, width: 34, height: 28), "where the header is, and stays")
        handoff.reveal(glides: true)
        handoff.report(title: "Sport", frame: CGRect(x: 16, y: 80, width: 34, height: 28))
        XCTAssertEqual(handoff.target?.minY, 70, "frames reported while Home fades in are not taken")
        XCTAssertTrue(handoff.contentShown)
        XCTAssertFalse(handoff.homeInteractive, "Home fades in under the splash but takes no input or focus yet (#342 review)")
        XCTAssertNil(handoff.restoreFinishedAt)
        handoff.restoreFinished()
        XCTAssertNotNil(handoff.restoreFinishedAt)
        handoff.land()
        XCTAssertTrue(handoff.landed)
        XCTAssertTrue(handoff.homeInteractive, "the splash gone: Home takes input and focus")

        let none = SplashHandoff(playing: false)
        XCTAssertTrue(none.landed, "no splash (no saved sign-in): the header's mark shows")
        XCTAssertTrue(none.contentShown)
        XCTAssertTrue(none.homeInteractive)
    }

    /// #342, iPhone (TestFlight 324): the pig did not fly onto the Sport header. The splash's bloom (1088 pt across on an
    /// iPhone, 1960 on the Apple TV) made the splash wider than the screen, and ContentView's ZStack took its size, so Home
    /// was laid out 1088 pt wide under the splash: the iPhone's header mark sat at x -327 and the pig flew off to the top
    /// left (the iPad's, 28 pt off, snapped across when the splash went). The splash now takes exactly the screen it is
    /// given. Fails on Apple 324 (1088.6 pt wide).
    func testTheSplashNeverOutgrowsTheScreen() {
        #if os(tvOS)
        let screen = CGSize(width: 1920, height: 1080)
        #else
        let screen = CGSize(width: 402, height: 874)
        #endif
        let size = UIHostingController(rootView: BrandSplashView()).sizeThatFits(in: screen)
        XCTAssertLessThanOrEqual(size.width, screen.width, "the splash is no wider than the screen")
        XCTAssertLessThanOrEqual(size.height, screen.height, "the splash is no taller than the screen")
    }

    func testTheNameSitsWhereTheStackedLockupHasIt() {
        // lockup-stacked-*.svg: pig ink 257.45 wide centred at (236.495, 170.59); the wordmark (363 x 129 at 0.55615) at
        // (135.73, 309.12): centred under the pig.
        XCTAssertEqual(BrandLayout.stackedWordmarkSize.width, 363 * 0.55615 / 257.45, accuracy: 1e-9)
        XCTAssertEqual(BrandLayout.stackedWordmarkCentreFromPig.x, 0, accuracy: 0.002)
        XCTAssertEqual(BrandLayout.stackedWordmarkCentreFromPig.y, (309.12 + 129 * 0.55615 / 2 - 170.59) / 257.45, accuracy: 1e-6)
        XCTAssertGreaterThan(BrandLayout.stackedWordmarkCentreFromPig.y - BrandLayout.stackedWordmarkSize.height / 2,
                             BrandLayout.markInkAspect / 2, "the name is below the pig's ink")
    }
}
