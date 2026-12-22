import XCTest
#if canImport(UIKit)
import UIKit
#endif
@testable import PigBase
@testable import PlayerCore
@testable import PlayerUI
@testable import SportCore

/// maroge1990/PigTV#378 (player review SPEC P-D1..P-D7, app 1.3.0): the Apple TV players' remote map, Apple's transport,
/// the three-row switcher stack and the info card's one grid. Before: Left/Right skipped 15 s and nothing else (no hold, no
/// swipe, no thumbnails), Up and Down both opened a full-height list on the row playing, and each card had its own layout.
final class PlayerTVModelTests: XCTestCase {
    private func bounds(_ current: Double, _ lower: Double = 0, _ upper: Double = 7200) -> PlayerTransport.Bounds {
        PlayerTransport.Bounds(lower: lower, upper: upper, current: current)!
    }

    // MARK: Remote map

    func testDownFromThePictureOpensTheInfoAndUpTheSwitcher() {
        XCTAssertTrue(PlayerRemoteMap.downOpensInfo, "Mark 12 Dec 04:50Z: Down opens the info card")
        XCTAssertEqual(PlayerRemoteMap.vertical(up: false, hasSwitcher: true, canSwitch: true), .info)
        XCTAssertEqual(PlayerRemoteMap.vertical(up: true, hasSwitcher: true, canSwitch: true), .switcher)
    }

    func testWithNowhereToSwitchUpDoesNothingAndSaysNothing() {
        XCTAssertEqual(PlayerRemoteMap.vertical(up: true, hasSwitcher: true, canSwitch: false), .nothing, "K20: no words")
    }

    func testARecordingOpensItsInfoBothWays() {
        XCTAssertEqual(PlayerRemoteMap.vertical(up: true, hasSwitcher: false, canSwitch: false), .info)
        XCTAssertEqual(PlayerRemoteMap.vertical(up: false, hasSwitcher: false, canSwitch: false), .info)
    }

    // MARK: Transport

    func testLiveBoundsEndAtTheLivePointAndNeverPullAPlayBack() {
        // A buffer 0…600 s whose live point (the held offset) is 570.
        let rewound = PlayerTransport.Bounds.live(start: 0, current: 300, liveTarget: 570)!
        XCTAssertEqual(rewound.upper, 570)
        var transport = PlayerTransport()
        XCTAssertEqual(transport.click(forward: true, in: PlayerTransport.Bounds.live(start: 0, current: 565, liveTarget: 570)!),
                       .seek(570), "a click forward stops at the live point")
        // #159: a play still building its hold (nearer the edge than the live point) is not moved back by a forward step.
        let building = PlayerTransport.Bounds.live(start: 0, current: 590, liveTarget: 570)!
        XCTAssertEqual(building.upper, 590)
        XCTAssertEqual(transport.click(forward: true, in: building), .seek(590))
        XCTAssertNil(PlayerTransport.Bounds.live(start: 0, current: 0, liveTarget: 0), "no buffer, no transport")
    }

    func testScanSeeksWaitForTheOneInFlightAndKeepOnlyTheLatest() {
        // Codex round 2: every tick sent a new seek, cancelling the last, so a slow source never showed a frame.
        var queue = PlayerSeekQueue()
        let first = queue.request(10, exact: false)
        XCTAssertEqual(first?.time, 10)
        XCTAssertNil(queue.request(11, exact: false), "waits while one is in flight")
        XCTAssertNil(queue.request(12, exact: false))
        let next = queue.finished(first!.id)
        XCTAssertEqual(next?.time, 12, "only the latest target goes")
        XCTAssertNil(queue.finished(next!.id))
        XCTAssertNil(queue.inFlight)
        // An exact seek goes at once and drops what waits; the cancelled loose seek's completion is ignored.
        let loose = queue.request(20, exact: false)!
        XCTAssertNil(queue.request(21, exact: false))
        let exact = queue.request(30, exact: true)
        XCTAssertEqual(exact?.time, 30)
        XCTAssertNil(queue.finished(loose.id), "the cancelled seek's completion changes nothing")
        XCTAssertEqual(queue.inFlight, exact?.id)
        XCTAssertNil(queue.waiting)
        XCTAssertNil(queue.finished(exact!.id))
        let old = queue.request(35, exact: true)!
        queue.reset()
        let fresh = queue.request(40, exact: true)
        XCTAssertNotNil(fresh, "a new item starts with nothing in flight")
        XCTAssertNil(queue.request(41, exact: false))
        XCTAssertNil(queue.finished(old.id), "the old item's late completion changes nothing")
        XCTAssertEqual(queue.inFlight, fresh?.id)
        XCTAssertEqual(queue.waiting, 41)
    }

    func testAScrubKeepsItsCeilingSoBackReturnsNearTheEdge() {
        // Codex round 1: paused at 590 (nearer the edge than the live point 570), a scrub's preview rewinds the picture
        // to 400; Back must still reach 590, so the bounds keep the ceiling the scrub began with.
        var transport = PlayerTransport()
        let start = PlayerTransport.Bounds.live(start: 0, current: 590, liveTarget: 570)!
        _ = transport.pan(dx: -1000, velocity: 2000, in: start)
        let previewed = PlayerTransport.Bounds.live(start: 0, current: 400, liveTarget: 570, ceiling: start.upper)!
        XCTAssertEqual(previewed.upper, 590)
        XCTAssertEqual(previewed.clamp(590), 590)
        XCTAssertEqual(transport.back(), .cancel(590))
        XCTAssertEqual(PlayerTransport.Bounds.live(start: 0, current: 400, liveTarget: 570)!.upper, 570, "without it, 570")
    }

    func testAClickSkipsTenSecondsInsideTheBounds() {
        var transport = PlayerTransport()
        XCTAssertEqual(transport.click(forward: true, in: bounds(100)), .seek(110))
        XCTAssertEqual(transport.click(forward: false, in: bounds(100)), .seek(90))
        XCTAssertEqual(transport.click(forward: false, in: bounds(4)), .seek(0))
        XCTAssertEqual(transport.click(forward: true, in: bounds(7195)), .seek(7200))
        XCTAssertEqual(transport.mode, .idle)
    }

    func testHoldScansAndPressesCycleTwoThreeFourTimes() {
        var transport = PlayerTransport()
        XCTAssertEqual(transport.hold(forward: true, in: bounds(100)), .startScan)
        XCTAssertEqual(transport.rateText, "2×")
        _ = transport.click(forward: true, in: bounds(100))
        XCTAssertEqual(transport.rateText, "3×")
        _ = transport.click(forward: true, in: bounds(100))
        XCTAssertEqual(transport.rateText, "4×")
        _ = transport.click(forward: true, in: bounds(100))
        XCTAssertEqual(transport.rateText, "2×", "after 4× the cycle starts again")
        _ = transport.click(forward: false, in: bounds(100))
        XCTAssertEqual(transport.mode, .scanning(forward: false, speed: 2), "the other way turns round at 2×")
    }

    func testAScanStepsAtItsSpeedAndStopsAtTheEnds() {
        var transport = PlayerTransport()
        _ = transport.hold(forward: true, in: bounds(100))
        XCTAssertEqual(transport.tick(in: bounds(100)), .seek(100 + 2 * PlayerTransport.tick))
        XCTAssertEqual(transport.tick(in: bounds(7199.9)), .reachedEnd(forward: true, at: 7200), "live: the live point")
        XCTAssertEqual(transport.mode, .idle)
        _ = transport.hold(forward: false, in: bounds(0.2))
        XCTAssertEqual(transport.tick(in: bounds(0.2)), .reachedEnd(forward: false, at: 0))
    }

    func testPlayPauseSelectAndBackEndAScanWhereItIs() {
        for press in 0..<3 {
            var transport = PlayerTransport()
            _ = transport.hold(forward: true, in: bounds(100))
            let effect = press == 0 ? transport.playPause() : press == 1 ? transport.select() : transport.back()
            XCTAssertEqual(effect, .endScan)
            XCTAssertEqual(transport.mode, .idle)
        }
    }

    func testPausedSwipeScrubsAndPlayPauseCommits() {
        var transport = PlayerTransport()
        let span = PlayerTransport.swipeSpan(range: 7200) // 720 s for a whole swipe
        XCTAssertEqual(transport.pan(dx: PlayerTransport.swipeWidth / 2, velocity: 2000, in: bounds(1000)), .preview(1000 + span / 2))
        XCTAssertEqual(transport.target, 1000 + span / 2)
        XCTAssertEqual(transport.playPause(), .commit(1000 + span / 2))
        XCTAssertEqual(transport.mode, .idle)
    }

    /// 1.4.1 (R2; Mark, 12 Dec 22:33Z): a swipe scrubs while paused, and on the recording card's bar while playing too.
    func testWhenASwipeScrubs() {
        XCTAssertTrue(PlayerTransport.barSwipesWhilePlaying)
        XCTAssertTrue(PlayerTransport.swipes(paused: false, onBar: true))
        XCTAssertFalse(PlayerTransport.swipes(paused: false, onBar: false))
        XCTAssertTrue(PlayerTransport.swipes(paused: true, onBar: false))
        XCTAssertTrue(PlayerTransport.swipes(paused: true, onBar: true))
        for on in [true, false] {
            XCTAssertFalse(PlayerTransport.swipes(paused: false, onBar: false, whilePlaying: on), "never over the bare picture")
            XCTAssertEqual(PlayerTransport.swipes(paused: false, onBar: true, whilePlaying: on), on)
        }
    }

    /// Codex 1.4.1: Back (or Select) ended a scrub while the finger still moved, and the same swipe started the next one:
    /// the recording played and paused again at once.
    func testASwipeStillMovingAfterAScrubEndedStartsNoOther() {
        for end in [true, false] {
            var transport = PlayerTransport()
            _ = transport.pan(dx: 300, velocity: 2000, fresh: true, in: bounds(1000))
            _ = transport.pan(dx: 300, velocity: 2000, fresh: false, in: bounds(1000))
            XCTAssertTrue(transport.scrubbing)
            _ = end ? transport.back() : transport.select()
            XCTAssertEqual(transport.pan(dx: 300, velocity: 2000, fresh: false, in: bounds(1000)), .none)
            XCTAssertFalse(transport.scrubbing, "the same swipe")
            _ = transport.pan(dx: 300, velocity: 2000, fresh: true, in: bounds(1000))
            XCTAssertTrue(transport.scrubbing, "a new swipe")
        }
    }

    /// Codex 1.4.1: Select during a held arrow took a row further on than the three shown.
    func testSelectTakesARowOnTheScreen() {
        var conveyor = PlayerConveyor(at: 4)
        var now = 100.0
        for row in 5...9 { conveyor.move(to: row, at: now); now += 0.05 }
        let shown = conveyor.position(at: now)
        XCTAssertLessThan(shown, 7, "the rows are still on their way to 9")
        let chosen = conveyor.chosen(at: now, count: 40)
        XCTAssertLessThanOrEqual(abs(Double(chosen) - shown), 0.5, "the row at the ring")
        XCTAssertEqual(conveyor.chosen(at: now + 5, count: 40), 9, "at rest: the row in the ring")
        // One press, then Select at once: the row coming into the ring.
        var one = PlayerConveyor(at: 4)
        one.move(to: 5, at: 200)
        XCTAssertEqual(one.chosen(at: 200.01, count: 40), 5)
        XCTAssertEqual(PlayerConveyor(at: 9).chosen(at: 300, count: 3), 2, "a shorter list: its last row")
        XCTAssertEqual(PlayerConveyor(at: 0).chosen(at: 300, count: 0), 0)
    }

    /// 1.6.1 (A5, logged on #373): a game above the highlighted one ends during a live refresh; Select plays the
    /// highlighted game, never its new neighbour at the old row, and nothing when the highlighted game itself has gone.
    func testSelectActsOnTheHighlightedGameByItsID() {
        let now = ["a", "c", "d"] // "b" ended; the cursor was on "c", row 2
        XCTAssertEqual(PlayerSwitcherStack.chosen(cursor: 2, highlighted: "c", in: now), 1)
        XCTAssertNil(PlayerSwitcherStack.chosen(cursor: 1, highlighted: "b", in: now), "the highlighted game ended: nothing")
        XCTAssertEqual(PlayerSwitcherStack.chosen(cursor: 1, highlighted: nil, in: now), 1, "no id kept: the cursor row")
        XCTAssertNil(PlayerSwitcherStack.chosen(cursor: 5, highlighted: nil, in: now))
    }

    /// Codex 1.4.1: ten rows became three with the cursor on the tenth, and neither arrow moved again.
    func testTheCursorFollowsItsItemWhenTheListChanges() {
        let ten = (0..<10).map(String.init)
        XCTAssertEqual(PlayerSwitcherStack.follow(9, from: ten, to: ["0", "1", "2"]), 2, "its item went: the nearest row")
        XCTAssertEqual(PlayerSwitcherStack.follow(5, from: ten, to: ["2", "5", "8"]), 1, "its item moved")
        XCTAssertEqual(PlayerSwitcherStack.follow(5, from: ten, to: ten), 5)
        XCTAssertEqual(PlayerSwitcherStack.follow(5, from: ten, to: []), 0)
        let placed = PlayerConveyor(at: PlayerSwitcherStack.follow(9, from: ten, to: ["0", "1", "2"]))
        XCTAssertTrue(placed.accepts(PlayerSwitcherStack.step(placed.row, by: -1, count: 3), at: 100), "Up moves again")
    }

    func testASlowSwipeIsTheFineControl() {
        var transport = PlayerTransport()
        let span = PlayerTransport.swipeSpan(range: 7200)
        let effect = transport.pan(dx: PlayerTransport.swipeWidth, velocity: 100, in: bounds(1000))
        XCTAssertEqual(effect, .preview(1000 + span * PlayerTransport.fineGain))
    }

    func testBackReturnsToWhereTheScrubBegan() {
        var transport = PlayerTransport()
        _ = transport.pan(dx: 300, velocity: 2000, in: bounds(1000))
        _ = transport.pan(dx: 300, velocity: 2000, in: bounds(1000))
        XCTAssertEqual(transport.back(), .cancel(1000))
        XCTAssertNil(transport.back(), "nothing left for Back: the player's own")
    }

    func testAClickWhileScrubbingMovesTheKnobTenSeconds() {
        var transport = PlayerTransport()
        _ = transport.pan(dx: 0, velocity: 2000, in: bounds(1000))
        XCTAssertEqual(transport.click(forward: true, in: bounds(1000)), .preview(1010))
        XCTAssertEqual(transport.select(), .commit(1010))
    }

    func testAScrubStaysInTheBuffer() {
        var transport = PlayerTransport()
        XCTAssertEqual(transport.pan(dx: 100_000, velocity: 9000, in: bounds(200, 100, 430)), .preview(430), "live: up to the live point")
    }

    func testIdleSelectAndPlayPauseAreThePlayersOwn() {
        var transport = PlayerTransport()
        XCTAssertNil(transport.select())
        XCTAssertNil(transport.playPause())
    }

    func testBoundsRefuseNothingToScrub() {
        XCTAssertNil(PlayerTransport.Bounds(lower: 0, upper: 0, current: 0))
        XCTAssertNil(PlayerTransport.Bounds(lower: 0, upper: .nan, current: 0))
    }

    // MARK: Switcher stack

    func testTheStackOpensOneRowAboveTheOnePlaying() {
        XCTAssertEqual(PlayerSwitcherStack.openingRow(playing: 5, count: 10), 4, "K4: the next row is one press away")
        XCTAssertEqual(PlayerSwitcherStack.openingRow(playing: 0, count: 10), 0, "1.4.1: no wrap, so the first row itself")
        XCTAssertEqual(PlayerSwitcherStack.openingRow(playing: 12, count: 10), 0)
        XCTAssertEqual(PlayerSwitcherStack.openingRow(playing: nil, count: 10), 0)
        XCTAssertEqual(PlayerSwitcherStack.openingRow(playing: 0, count: 1), 0)
    }

    /// 1.4.1 (R1): before, Up from the first row went to the last and Down from the last to the first.
    func testUpAndDownStopAtTheEnds() {
        XCTAssertEqual(PlayerSwitcherStack.step(0, by: -1, count: 4), 0)
        XCTAssertEqual(PlayerSwitcherStack.step(3, by: 1, count: 4), 3)
        XCTAssertEqual(PlayerSwitcherStack.step(1, by: 1, count: 4), 2)
        XCTAssertEqual(PlayerSwitcherStack.step(9, by: 0, count: 4), 3, "a list that got shorter: its last row")
        XCTAssertEqual(PlayerSwitcherStack.step(0, by: 1, count: 0), 0)
    }

    // MARK: The conveyor (1.4.1, R1)

    private func places(_ conveyor: PlayerConveyor, at time: TimeInterval, count: Int) -> [Int: Double] {
        let position = conveyor.position(at: time)
        return Dictionary(uniqueKeysWithValues: conveyor.window(count: count).map { ($0, Double($0) - position) })
    }

    /// Mid-move every row is a whole number of pitches from the next and from the one clock's position.
    func testEveryRowFollowsTheOneClock() {
        var conveyor = PlayerConveyor(at: 4)
        conveyor.move(to: 5, at: 100)
        for game in [true, false] {
            let pitch = PlayerSwitcherLayout.pitch(game: game)
            for step in 0...12 {
                let time = 100 + Double(step) * 0.025
                let expected = 4 + PlayerConveyor.easeOut(Double(step) * 0.025 / 0.3)
                XCTAssertEqual(conveyor.position(at: time), expected, accuracy: 1e-6)
                for (index, place) in places(conveyor, at: time, count: 10) {
                    XCTAssertEqual(PlayerConveyorSlot(place: place, game: game).offset, CGFloat(Double(index) - expected) * pitch,
                                   accuracy: 1e-3, "row \(index) at \(time)")
                }
            }
        }
        XCTAssertTrue(conveyor.settled(at: 100.31))
        XCTAssertEqual(conveyor.position(at: 200), 5)
        XCTAssertEqual(PlayerConveyor.restRow, PigMotion.playerDuration, "the stack's own curve and length")
    }

    func testOnePressEasesOutWithoutABounce() {
        XCTAssertEqual(PlayerConveyor.easeOut(0), 0)
        XCTAssertEqual(PlayerConveyor.easeOut(1), 1)
        XCTAssertEqual(PlayerConveyor.easeOut(0.5), 0.6846, accuracy: 1e-3, "CSS and SwiftUI ease-out at half time")
        var last = 0.0, lastStep = Double.infinity
        for step in 1...20 {
            let value = PlayerConveyor.easeOut(Double(step) / 20)
            XCTAssertGreaterThan(value, last)
            XCTAssertLessThanOrEqual(value - last, lastStep + 1e-6, "it only slows down")
            lastStep = value - last
            last = value
        }
    }

    func testAChainRunsEvenlyAndItsLastRowEasesOut() {
        var conveyor = PlayerConveyor(at: 0)
        conveyor.move(to: 4, at: 0)
        XCTAssertEqual(conveyor.position(at: 0.15), 1, accuracy: 1e-6, "0.15 s a row")
        XCTAssertEqual(conveyor.position(at: 0.30), 2, accuracy: 1e-6)
        XCTAssertEqual(conveyor.position(at: 0.45), 3, accuracy: 1e-6)
        XCTAssertEqual(conveyor.position(at: 0.60), 3 + PlayerConveyor.easeOut(0.5), accuracy: 1e-6)
        XCTAssertEqual(conveyor.duration, 0.75, accuracy: 1e-9)
        // Another press on the way goes on from where the rows are, and the other way round turns back.
        conveyor.move(to: 5, at: 0.15)
        XCTAssertEqual(conveyor.position(at: 0.15), 1, accuracy: 1e-6, "no jump")
        conveyor.move(to: 0, at: 0.30)
        XCTAssertEqual(conveyor.position(at: 0.30), 2, accuracy: 1e-6)
        XCTAssertEqual(conveyor.position(at: 0.45), 1, accuracy: 1e-6)
        XCTAssertEqual(conveyor.position(at: 9), 0)
    }

    func testAHeldArrowNeverLeavesTheRowsFarBehind() {
        var conveyor = PlayerConveyor(at: 0)
        var time = 0.0
        for _ in 0..<100 { // 20 repeats a second, faster than the rows move
            time += 0.05
            if conveyor.accepts(conveyor.row + 1, at: time) { conveyor.move(to: conveyor.row + 1, at: time) }
            XCTAssertLessThanOrEqual(Double(conveyor.row) - conveyor.position(at: time), PlayerConveyor.maxBehind)
        }
        XCTAssertLessThanOrEqual(conveyor.duration, 1)
    }

    /// A peek grows into the full row as it reaches the ring, and the two layouts' words never show together.
    func testAPeekGrowsIntoTheRowAndTheTextIsNeverDoubled() {
        for game in [true, false] {
            let rest = PlayerConveyorSlot(place: 0, game: game), peek = PlayerConveyorSlot(place: 1, game: game)
            XCTAssertEqual([rest.width, rest.height], [640, game ? 116 : 84])
            XCTAssertEqual([peek.width, peek.height], [game ? 640 : 560, 70], "L2: a game peek is as wide as the open row")
            XCTAssertEqual([rest.rowOpacity, rest.peekOpacity, rest.opacity], [1, 0, 1])
            XCTAssertEqual([peek.rowOpacity, peek.peekOpacity, peek.opacity], [0, 1, 1])
            for step in -200...200 {
                let slot = PlayerConveyorSlot(place: Double(step) / 100, game: game)
                XCTAssertEqual(slot.rowOpacity * slot.peekOpacity, 0, "doubled at \(slot.place)")
                // Neighbours never touch, anywhere on the way.
                let next = PlayerConveyorSlot(place: slot.place + 1, game: game)
                XCTAssertGreaterThan(next.offset - next.height / 2, slot.offset + slot.height / 2)
            }
            XCTAssertEqual(PlayerConveyorSlot(place: 2, game: game).opacity, 0, "the row after a peek waits unseen")
            XCTAssertEqual(PlayerConveyorSlot(place: -2, game: game).opacity, 0)
        }
    }

    func testTheWindowHoldsTheRowsTheRingPassesAndEndsWithTheList() {
        XCTAssertEqual(PlayerConveyor(at: 4).window(count: 10), 2..<7)
        XCTAssertEqual(PlayerConveyor(at: 0).window(count: 10), 0..<3, "nothing above the first row: its peek stays empty")
        XCTAssertEqual(PlayerConveyor(at: 0).window(count: 1), 0..<1)
        XCTAssertEqual(PlayerConveyor(at: 0).window(count: 0), 0..<0)
        XCTAssertEqual(PlayerConveyor(at: 9).window(count: 3), 0..<3, "a list that got much shorter")
        var conveyor = PlayerConveyor(at: 2)
        conveyor.move(to: 5, at: 0)
        XCTAssertEqual(conveyor.window(count: 20), 0..<8)
    }

    // P-D7: one piece on one clock: every part of the stack is placed from the cursor row's one centre, and it rises from
    // below the screen as a whole.
    func testTheStackIsOnePieceThatClearsTheScreenWhenItRises() {
        for game in [true, false] {
            XCTAssertEqual(PlayerSwitcherLayout.offset(place: 1, game: game), PlayerSwitcherLayout.pitch(game: game))
            XCTAssertEqual(PlayerSwitcherLayout.offset(place: -1, game: game), -PlayerSwitcherLayout.pitch(game: game))
            XCTAssertGreaterThan(PlayerSwitcherLayout.riseDistance(game: game), 1080 - PlayerSwitcherLayout.cursorCentre(game: game))
        }
        XCTAssertEqual(PlayerSwitcherLayout.pitch(game: true), 105)
        XCTAssertEqual(PlayerSwitcherLayout.pitch(game: false), 89)
    }

    // 1.4.3 (item 17, Mark 13 Dec): the stack closed (and opened) on one row step's 0.3 s while it travels several
    // pitches, so it flicked off screen. Its time now matches the distance at a row's speed, capped.
    func testTheStackRisesAndFallsAtAboutARowsSpeed() {
        for game in [true, false] {
            let distance = Double(PlayerSwitcherLayout.riseDistance(game: game))
            let pitch = Double(PlayerSwitcherLayout.pitch(game: game))
            let rowSpeed = distance / pitch * PigMotion.playerDuration
            XCTAssertGreaterThan(rowSpeed, PigMotion.playerDuration, "the trip is longer than one row step")
            let duration = PigMotion.playerRiseDuration(game: game)
            XCTAssertGreaterThanOrEqual(duration, min(rowSpeed, PigMotion.playerRiseCap) - 1e-9, "game \(game)")
            XCTAssertLessThanOrEqual(duration, 0.7, "a long trip still ends promptly")
            XCTAssertGreaterThan(duration, PigMotion.playerDuration, "slower than one row step (the old close)")
        }
        XCTAssertEqual(PigMotion.playerRiseDuration(distance: 105, pitch: 105), PigMotion.playerDuration, accuracy: 1e-9)
        XCTAssertEqual(PigMotion.playerRiseDuration(distance: 157.5, pitch: 105), 0.45, accuracy: 1e-9)
        XCTAssertEqual(PigMotion.playerRiseDuration(distance: 2000, pitch: 105), PigMotion.playerRiseCap, accuracy: 1e-9)
    }

    /// 1.12.0 (item 5, Q9 C): Up opens Live games only, no pills; the game's other feeds are the card's Quality list, so
    /// nothing is reached two ways. Before, the TV's switcher had Live games and This game pills (P-D2).
    func testUpOpensLiveGamesOnlyWithNoThisGame() {
        XCTAssertEqual(PlayerSwitcherSections.tv(otherLiveGames: 9), [.liveGames])
        XCTAssertEqual(PlayerSwitcherSections.tv(otherLiveGames: 0), [], "L4, K20: only the game watched is live: Up does nothing")
    }

    /// Live switcher B (L1, L2, L3). Before: game peeks were 560 wide against the open row's 640, so the clock moved as a
    /// row opened. Now every game row is 640 wide with the badge slot and the clock column at fixed places from its right
    /// edge; the peeks' text is about 70 % of the open row's and dimmed by opacity; the stack stays three rows.
    func testEveryGameRowKeepsItsClockAndBadgeInPlace() {
        let layout = PlayerSwitcherLayout.self
        XCTAssertEqual(layout.peekWidth(game: true), layout.rowWidth)
        XCTAssertEqual(layout.peekWidth(game: false), 560, "channel peeks are as they were")
        for place in stride(from: -1.0, through: 1.0, by: 0.25) {
            XCTAssertEqual(PlayerConveyorSlot(place: place, game: true).width, layout.rowWidth, "no width change at \(place)")
        }
        let ratio = layout.gamePeekText / layout.gameRowText
        XCTAssertGreaterThanOrEqual(ratio, 0.65)
        XCTAssertLessThanOrEqual(ratio, 0.75)
        XCTAssertGreaterThanOrEqual(layout.gamePeekText, PigType.minimum, "never under the TV's smallest text")
        XCTAssertLessThan(layout.gamePeekOpacity, 1)
        // The names keep most of the row: padding, the clock column and the badge slot take the rest.
        let names = layout.rowWidth - 2 * PigSpacing.m - layout.gameClockColumn - layout.gameBadgeSlot - 2 * PigSpacing.s
        XCTAssertGreaterThanOrEqual(names, 320)
        XCTAssertEqual(PlayerSwitcherStack.visibleRows, 3, "L3")
    }

    // MARK: Info card grid

    func testFiveButtonsFillTheirCellsAndThreeSitRightAligned() {
        XCTAssertEqual(PlayerInfoGrid.buttonLeft(0, of: 5), 1168)
        XCTAssertEqual(PlayerInfoGrid.buttonLeft(4, of: 5) + PlayerInfoGrid.buttonCell, 1820)
        XCTAssertEqual((0..<3).map { PlayerInfoGrid.buttonLeft($0, of: 3) }, [1432, 1564, 1696], "Fable review 3")
    }

    func testTheGridKeepsTheAgreedLines() {
        XCTAssertEqual(PlayerInfoGrid.card, CGRect(x: 60, y: 730, width: 1800, height: 290))
        XCTAssertEqual(PlayerInfoGrid.centreLine, 820)
        XCTAssertEqual(PlayerInfoGrid.progressLine, 976)
        XCTAssertEqual((PlayerInfoGrid.homeLogo + PlayerInfoGrid.awayLogo + PlayerInfoGrid.logo) / 2, PlayerInfoGrid.scoreCentre,
                       "the score sits midway between the logos")
        XCTAssertEqual(PlayerInfoGrid.artwork.height, 169, "the text column is exactly as high as the artwork")
        // The 1.3.0 gate's screenshot: centred on y 820 the artwork touched the card's top edge (735 against 730).
        XCTAssertEqual(PlayerInfoGrid.artworkTop, 764)
        XCTAssertGreaterThan(PlayerInfoGrid.progressLine - 28, PlayerInfoGrid.artworkTop + PlayerInfoGrid.artwork.height,
                             "clear of the progress row's buttons")
    }

    /// 1.4.1 (item 6): the focused button's ring ended about 4 pt inside the label, which sat 6 pt under the circle.
    func testAButtonsLabelIsClearOfItsFocusRing() {
        XCTAssertEqual(PlayerInfoGrid.buttonRingOutset, PigFocus.ringOutset)
        let ringBottom = PlayerInfoGrid.centreLine + (PlayerInfoGrid.buttonCircle / 2 + PigFocus.ringOutset) * PlayerInfoGrid.buttonLift
        XCTAssertGreaterThanOrEqual(PlayerInfoGrid.labelTop, ringBottom + 6)
        // Two lines of label still end above the progress row's pills.
        XCTAssertLessThanOrEqual(PlayerInfoGrid.labelTop + 2 * 23 * 1.2, PlayerInfoGrid.progressLine - 28)
    }

    /// 1.4.1 (R2): the recording card's preview follows its own bar and stays over the card.
    func testTheRecordingCardsPreviewFollowsItsBar() {
        let bar = PlayerInfoGrid.recordingBar, card = PlayerInfoGrid.card
        XCTAssertEqual(PlayerScrubLayout.previewLeft(fraction: 0.5, track: bar, within: card), 800)
        XCTAssertEqual(PlayerScrubLayout.previewLeft(fraction: 0, track: bar, within: card), 72)
        XCTAssertEqual(PlayerScrubLayout.previewLeft(fraction: 1, track: bar, within: card), 1528)
        XCTAssertGreaterThanOrEqual(PlayerScrubLayout.previewLeft(fraction: -5, track: 60...100, within: card), card.minX)
    }

    /// Item 30 (board PQ8 A, Mark 14 Dec 2026). Before: the recording card's bar stopped at x 1128 with remaining at 1168,
    /// leaving fixed slots for Skip break (1342-1592) and Go to live (1608-1820) on the progress row, empty without a break.
    /// Now one line, elapsed | bar 232-1688 | remaining, whatever shows; Skip break joins the round row at its left and Go
    /// to live at its right end.
    func testTheRecordingCardsBarSpansTheCardWhateverShows() {
        let grid = PlayerInfoGrid.self
        XCTAssertEqual(grid.recordingBar, 232...1688)
        XCTAssertEqual(grid.recordingElapsed.lowerBound, grid.left, "elapsed at the left inset")
        XCTAssertLessThan(grid.recordingElapsed.upperBound, grid.recordingBar.lowerBound)
        XCTAssertEqual(grid.recordingRemaining.upperBound, grid.buttonsRight, "remaining at the right inset")
        XCTAssertGreaterThan(grid.recordingRemaining.lowerBound, grid.recordingBar.upperBound)
        XCTAssertEqual((grid.recordingBar.lowerBound + grid.recordingBar.upperBound) / 2, grid.card.midX, "centred on the card")
        for inBreak in [false, true] {
            for canGoLive in [false, true] {
                let buttons = PlayerButtons.recording(inBreak: inBreak, hasBreaks: true, canGoLive: canGoLive,
                                                      tracks: true).joinedRow()
                XCTAssertEqual(buttons.bar, [], "nothing beside the bar (break \(inBreak), live \(canGoLive))")
            }
        }
    }

    func testSkipBreakJoinsTheRowsLeftAndGoToLiveItsRightEnd() {
        func buttons(inBreak: Bool, canGoLive: Bool, tracks: Bool = true, hold: Bool = false) -> PlayerButtons {
            PlayerButtons.recording(inBreak: inBreak, hasBreaks: true, canGoLive: canGoLive, tracks: tracks)
                .joinedRow(holdingGoLive: hold)
        }
        func row(inBreak: Bool, canGoLive: Bool, tracks: Bool = true) -> [PlayerButton] {
            buttons(inBreak: inBreak, canGoLive: canGoLive, tracks: tracks).row
        }
        XCTAssertEqual(row(inBreak: false, canGoLive: false), [.playPause, .autoSkip, .tracks])
        XCTAssertEqual(row(inBreak: true, canGoLive: false), [.skipBreak, .playPause, .autoSkip, .tracks])
        XCTAssertEqual(row(inBreak: false, canGoLive: true), [.playPause, .autoSkip, .tracks, .goLive], "still recording")
        XCTAssertEqual(row(inBreak: true, canGoLive: true), [.skipBreak, .playPause, .autoSkip, .tracks, .goLive])
        XCTAssertEqual(row(inBreak: true, canGoLive: false, tracks: false), [.skipBreak, .playPause, .autoSkip])
        // Mark (14 Dec 2026): a file still being made holds Go to live's cell while it is not offered (at the live point).
        XCTAssertEqual(buttons(inBreak: false, canGoLive: false, hold: true).trailingGap, 1)
        XCTAssertEqual(buttons(inBreak: false, canGoLive: true, hold: true).trailingGap, 0, "Go to live fills its own cell")
        XCTAssertEqual(buttons(inBreak: false, canGoLive: false).trailingGap, 0, "a finished file holds nothing")
        XCTAssertEqual(buttons(inBreak: false, canGoLive: false, hold: true).rowCells, 4)
        // Within a play, Skip break and Go to live coming and going never move Pause, Auto-skip or Audio & subtitles: a
        // finished file never has Go to live; a file still being made holds its cell.
        for hold in [false, true] {
            let states = hold ? [(false, false), (true, false), (false, true), (true, true)] : [(false, false), (true, false)]
            let shown = states.map { buttons(inBreak: $0.0, canGoLive: $0.1, hold: hold) }
            for item in [PlayerButton.playPause, .autoSkip, .tracks] {
                let places = Set(shown.map { PlayerInfoGrid.buttonLeft($0.row.firstIndex(of: item)!, of: $0.rowCells) })
                XCTAssertEqual(places.count, 1, "\(item) moved (hold \(hold)): \(places)")
            }
            // The lead is laid out against the cells, so it does not jump either as Go to live comes and goes.
            if hold {
                XCTAssertEqual(Set(shown.filter { !$0.row.contains(.skipBreak) }.map(\.rowCells)), [4])
            }
        }
        // Live TV keeps Start over and Go to live on its own bar.
        let live = PlayerButtons.live(startOver: true, goLive: true, tracks: false, lastChannel: false, syncMarker: false)
        XCTAssertEqual(live.bar, [.startOver, .goLive])
        XCTAssertEqual(live.trailingGap, 0)
    }

    /// Fable (PQ8): the lead (teams and score, or the text column) ends at least 56 before the row, which grows to five
    /// buttons in a break of a recording still being made; the names narrow, never under the buttons.
    func testTheRecordingLeadEndsBeforeTheRow() {
        let grid = PlayerInfoGrid.self
        for count in 1...5 {
            let rowStart = grid.buttonLeft(0, of: count)
            XCTAssertLessThanOrEqual(grid.recordingLeadEnd(buttons: count), rowStart - 56, "\(count) buttons")
            XCTAssertEqual(grid.recordingTextColumn(buttons: count).upperBound, grid.recordingLeadEnd(buttons: count))
            XCTAssertEqual(grid.recordingTextColumn(buttons: count).lowerBound, grid.textColumn.lowerBound)
        }
        XCTAssertEqual(grid.recordingLeadEnd(buttons: 5), 1112)
        XCTAssertEqual(grid.recordingLeadEnd(buttons: 3), 1376, "before: 1392, under the row's first ring")
        // The widest score with five buttons still leaves each name room for a word ("Bangladesh" at 80 %).
        let score = "284 & 206 – 390 & 314/6d"
        let type = grid.scoreType(score)
        let fixed = 2 * grid.logo + 2 * 18 + 2 * grid.nameGap + type.width(score)
        XCTAssertGreaterThanOrEqual((grid.recordingLeadEnd(buttons: 5) - grid.left - fixed) / 2, 140)
    }

    /// The remote on the joined row: Up from the bar lands on Pause (never Go to live), a break starting selects Skip
    /// break in the row, and its end puts the remote back on Pause; Down from the bar hides (no buttons below it).
    func testTheRemoteOnTheRecordingCardsJoinedRow() {
        let plain = PlayerButtons.recording(inBreak: false, hasBreaks: true, canGoLive: true, tracks: true).joinedRow()
        let breakRow = PlayerButtons.recording(inBreak: true, hasBreaks: true, canGoLive: true, tracks: true).joinedRow()
        var cursor = PlayerCursor()
        cursor.open(in: breakRow, onTrack: true)
        XCTAssertTrue(cursor.move(.up, in: breakRow))
        XCTAssertEqual(cursor.current(in: breakRow), .playPause)
        XCTAssertTrue(cursor.move(.left, in: breakRow))
        XCTAssertEqual(cursor.current(in: breakRow), .skipBreak)
        XCTAssertEqual(cursor.current(in: plain), .playPause, "the break over: back on Pause")
        cursor.open(in: plain, onTrack: true)
        XCTAssertTrue(cursor.move(.up, in: plain))
        cursor.select(.skipBreak, in: breakRow)
        XCTAssertEqual(cursor.line, .row)
        XCTAssertEqual(cursor.current(in: breakRow), .skipBreak, "a break starting selects Skip break")
        cursor.open(in: plain, onTrack: true)
        XCTAssertFalse(cursor.move(.down, in: plain), "nothing below the bar: Down hides")
    }

    func testTheThumbnailStaysOnTheScreen() {
        XCTAssertEqual(PlayerScrubLayout.thumbnailLeft(fraction: 0), PlayerScrubLayout.track.lowerBound - 160)
        XCTAssertEqual(PlayerScrubLayout.thumbnailLeft(fraction: 1), PlayerScrubLayout.track.upperBound - 160)
        XCTAssertGreaterThanOrEqual(PlayerScrubLayout.thumbnailLeft(fraction: -3), PlayerScrubLayout.strip.minX)
    }

    // MARK: Recorded sport

    func testARecordedGamesScoreShowsOnlyWhenAllowed() {
        XCTAssertNil(PlayerRecordingScore.shown(hidden: true, final: true, scores: ["2", "1"]), "scores hidden: v")
        XCTAssertNil(PlayerRecordingScore.shown(hidden: false, final: false, scores: ["2", "1"]), "never a game in play")
        XCTAssertNil(PlayerRecordingScore.shown(hidden: false, final: true, scores: nil))
        XCTAssertEqual(PlayerRecordingScore.shown(hidden: false, final: true, scores: ["2", "1"]), "2 – 1")
    }

    /// The 1.3.0 gate's screenshot: "21 – 14" was cut to "21 –…" in a slot sized for "2 – 1"; a Test match lost a side.
    func testTheScoreSlotHoldsTheWholeScore() {
        XCTAssertEqual(PlayerInfoGrid.scoreLayout(nil).slot, 552...676, "v keeps the grid's slot")
        let expected: [(String, PlayerInfoGrid.ScoreType)] = [
            ("2 – 1", .hero), ("21 – 14", .hero), ("112 – 108", .hero), ("399/9 – 397/9", .display),
            ("284 & 206 – 390 & 314/6d", .sectionTitle),
        ]
        for (score, type) in expected {
            let layout = PlayerInfoGrid.scoreLayout(score)
            XCTAssertEqual(layout.type, type, score)
            XCTAssertEqual(PlayerInfoGrid.scoreType(score), type, "a recording's packed lead uses the same type")
            XCTAssertGreaterThanOrEqual((layout.slot.upperBound - layout.slot.lowerBound).rounded(), type.width(score), score)
            XCTAssertEqual((layout.slot.lowerBound + layout.slot.upperBound) / 2, PlayerInfoGrid.scoreCentre,
                           "it grows about the centre")
            // Each name keeps room for a word of it ("Bangladesh") at its smallest.
            XCTAssertGreaterThanOrEqual(PlayerInfoGrid.awayLogo - 18 - (layout.slot.upperBound + PlayerInfoGrid.nameGap), 150, score)
        }
        #if canImport(UIKit)
        for (score, type) in expected {
            let system = UIFont.monospacedDigitSystemFont(ofSize: type.points, weight: .heavy)
            let font = system.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: type.points) } ?? system
            let drawn = (score as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(drawn, type.width(score), "\(score) fits whole")
        }
        #endif
    }
}
