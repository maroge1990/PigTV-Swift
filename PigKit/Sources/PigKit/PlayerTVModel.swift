import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// The Apple TV players' redesign (app 1.3.0, maroge1990/PigTV#378; player review SPEC P-D1..P-D7, Mark 12 Dec 2026): the
// rules behind the three players' remote, transport, switcher stack and info card grid, pure so they are tested without a
// player (`PlayerTVModelTests`). The views are `PlayerInfoCard`, `PlayerSwitcher`, `PlayerScrubStrip` and
// `PlayerRemoteInput` (PlayerTVViews.swift, PlayerRemoteInput.swift).

// MARK: Remote map (SPEC §6)

/// What a press of the remote does with nothing on screen.
nonisolated package enum PlayerRemoteMap {
    /// Mark, 12 Dec 2026 04:50Z (decision card): Down from the picture opens the info card, as Apple's swipe down; Up stays
    /// the switcher. `false` makes Down open the switcher again (the 1.2.0 behaviour): this one line.
    package static let downOpensInfo = true

    package enum Action: Equatable, Sendable { case info, switcher, nothing }

    /// Up (`up`) or Down with nothing on screen. `hasSwitcher`: the player has a switcher (live TV and a Sport play; a
    /// recording has none, so Up and Down open its info); `canSwitch`: it has somewhere to go now. K20: with nowhere to go
    /// the press does nothing (no words).
    package static func vertical(up: Bool, hasSwitcher: Bool, canSwitch: Bool) -> Action {
        guard hasSwitcher else { return .info }
        if !up && downOpensInfo { return .info }
        return canSwitch ? .switcher : .nothing
    }
}

// MARK: Transport (SPEC §4, P-D6: Apple's player)

/// Fast forward, rewind and scrubbing, as Apple's player does them: a click of Left/Right skips 10 s; press and hold scans,
/// and each further press in the same direction cycles 2×, 3×, 4× (the other direction turns round at 2×); Play/Pause or
/// Select plays from where the scan is. Paused, a swipe on the touch surface scrubs: the target moves (with its thumbnail),
/// the picture stays until Play/Pause or Select commits it; Back returns to where you were. Live TV uses the same inside
/// its rewind buffer (the upper bound is the live point). Positions are the player item's seconds.
nonisolated package struct PlayerTransport: Equatable, Sendable {
    /// A click of Left/Right.
    package static let step: Double = 10
    /// How long Left/Right is held before it scans.
    package static let holdDelay: TimeInterval = 0.45
    /// The scan speeds, in order; a press in the scan's direction moves to the next (after the last, the first).
    package static let speeds = [2, 3, 4]
    /// How often a scan moves the picture (seconds of real time).
    package static let tick: TimeInterval = 0.25
    /// A swipe across the whole touch surface, in the pan's points (device check: tune on the Siri Remote).
    package static let swipeWidth: Double = 1000
    /// What a whole swipe moves: a tenth of the range, at least a minute.
    package static func swipeSpan(range: Double) -> Double { max(60, range * 0.1) }
    /// Below this speed (points a second) a swipe is the fine control: a quarter of the distance.
    package static let fineVelocity: Double = 300
    package static let fineGain: Double = 0.25

    /// Where the play may go: `lower`…`upper` (a recording: 0 to its end; live: the buffer's start to the live point).
    package struct Bounds: Equatable, Sendable {
        package let lower: Double
        package let upper: Double
        package let current: Double

        package init?(lower: Double, upper: Double, current: Double) {
            guard lower.isFinite, upper.isFinite, current.isFinite, upper > lower else { return nil }
            self.lower = lower; self.upper = upper; self.current = min(max(current, lower), upper)
        }

        /// Live TV: the rewind buffer's start to the live point (`liveTarget`, the held offset from the edge); a play still
        /// building its hold, nearer the edge than that, is never moved back by a forward step (#159). `ceiling`: the upper
        /// bound when the scan or scrub began (Codex round 1: kept through its previews, commit and Back, so a preview that
        /// rewinds the picture never lowers it, and Back still returns to a position nearer the edge than the live point).
        package static func live(start: Double, current: Double, liveTarget: Double, ceiling: Double? = nil) -> Bounds? {
            Bounds(lower: start, upper: max(ceiling ?? current, current, liveTarget), current: current)
        }

        package var range: Double { upper - lower }
        package func clamp(_ time: Double) -> Double { min(max(time, lower), upper) }
        package func fraction(_ time: Double) -> Double { min(1, max(0, (time - lower) / range)) }
    }

    package enum Mode: Equatable, Sendable {
        case idle
        case scanning(forward: Bool, speed: Int)
        /// `origin`: where the play was (Back returns there); `target`: where the knob is.
        case scrubbing(origin: Double, target: Double)
    }

    /// What the player does after a press.
    package enum Effect: Equatable, Sendable {
        case none
        /// Seek to this time (a click, a scan's step); the play keeps its state.
        case seek(Double)
        /// A scan began: pause the picture and step it every `tick`.
        case startScan
        /// The scan ended: play from where it is.
        case endScan
        /// A scan reached an end: forward, the live point or the recording's end (play from there); back, the start.
        case reachedEnd(forward: Bool, at: Double)
        /// The scrub target moved (draw the knob and the thumbnail there).
        case preview(Double)
        /// Play from this time (a scrub committed).
        case commit(Double)
        /// Back to where the scrub began, still paused.
        case cancel(Double)
    }

    private(set) package var mode: Mode = .idle

    package init() {}

    /// 1.4.1 (R2; Mark, 12 Dec 2026 22:33Z): a swipe on the recording card's focused bar scrubs while the recording plays
    /// too (it pauses first, and Back plays on from where it was). `false`: only while paused, as everywhere else (P-D6).
    package static let barSwipesWhilePlaying = true

    /// Whether a swipe scrubs now. `onBar`: the remote is on the recording card's progress bar.
    package static func swipes(paused: Bool, onBar: Bool, whilePlaying: Bool = barSwipesWhilePlaying) -> Bool {
        paused || (onBar && whilePlaying)
    }

    package var scanning: Bool { if case .scanning = mode { return true }; return false }
    package var scrubbing: Bool { if case .scrubbing = mode { return true }; return false }
    /// The knob's time while scrubbing.
    package var target: Double? { if case .scrubbing(_, let target) = mode { return target }; return nil }

    /// "2×" while scanning (the strip's rate badge), else nil.
    package var rateText: String? {
        guard case .scanning(_, let speed) = mode else { return nil }
        return "\(speed)×"
    }

    /// The scan's direction, while scanning.
    package var scanForward: Bool? { if case .scanning(let forward, _) = mode { return forward }; return nil }

    /// A click of Left (`forward` false) or Right.
    mutating package func click(forward: Bool, in bounds: Bounds) -> Effect {
        switch mode {
        case .idle:
            return .seek(bounds.clamp(bounds.current + (forward ? Self.step : -Self.step)))
        case .scanning(let direction, let speed):
            mode = .scanning(forward: forward, speed: direction == forward ? Self.next(after: speed) : Self.speeds[0])
            return .none
        case .scrubbing(let origin, let target):
            let moved = bounds.clamp(target + (forward ? Self.step : -Self.step))
            mode = .scrubbing(origin: origin, target: moved)
            return .preview(moved)
        }
    }

    /// Left or Right held past `holdDelay`: a scan at the first speed (while scanning, as a press).
    mutating package func hold(forward: Bool, in bounds: Bounds) -> Effect {
        switch mode {
        case .idle:
            mode = .scanning(forward: forward, speed: Self.speeds[0])
            return .startScan
        case .scanning:
            return click(forward: forward, in: bounds)
        case .scrubbing:
            return .none
        }
    }

    /// A scan's step, every `tick`.
    mutating package func tick(in bounds: Bounds) -> Effect {
        guard case .scanning(let forward, let speed) = mode else { return .none }
        let moved = bounds.current + (forward ? 1 : -1) * Double(speed) * Self.tick
        if forward, moved >= bounds.upper { mode = .idle; return .reachedEnd(forward: true, at: bounds.upper) }
        if !forward, moved <= bounds.lower { mode = .idle; return .reachedEnd(forward: false, at: bounds.lower) }
        return .seek(moved)
    }

    /// Play/Pause. Nil: an ordinary pause or play (the caller toggles).
    mutating package func playPause() -> Effect? {
        switch mode {
        case .idle: return nil
        case .scanning: mode = .idle; return .endScan
        case .scrubbing(_, let target): mode = .idle; return .commit(target)
        }
    }

    /// Select. Nil: not the transport's (the caller opens the info, skips a break…).
    mutating package func select() -> Effect? { mode == .idle ? nil : playPause() }

    /// Back. Nil: not the transport's (the caller closes what is open, or the player).
    mutating package func back() -> Effect? {
        switch mode {
        case .idle: return nil
        case .scanning: mode = .idle; return .endScan
        case .scrubbing(let origin, _): mode = .idle; return .cancel(origin)
        }
    }

    /// A swipe on the touch surface moved `dx` points since the last call, at `velocity` points a second. `fresh`: the
    /// swipe's first movement; only that starts a scrub, so a finger still moving after Select or Back ended one does not
    /// start another (Codex 1.4.1).
    mutating package func pan(dx: Double, velocity: Double, fresh: Bool = true, in bounds: Bounds) -> Effect {
        guard dx.isFinite, velocity.isFinite, fresh || scrubbing else { return .none }
        let origin: Double, from: Double
        switch mode {
        case .scanning: return .none
        case .idle: origin = bounds.current; from = bounds.current
        case .scrubbing(let o, let t): origin = o; from = t
        }
        let gain = abs(velocity) < Self.fineVelocity ? Self.fineGain : 1
        let moved = bounds.clamp(from + dx / Self.swipeWidth * Self.swipeSpan(range: bounds.range) * gain)
        mode = .scrubbing(origin: origin, target: moved)
        return .preview(moved)
    }

    /// The play changed under the transport (a new item, a channel change, the player closed): forget it.
    mutating package func reset() { mode = .idle }

    package static func next(after speed: Int) -> Int {
        guard let at = speeds.firstIndex(of: speed) else { return speeds[0] }
        return speeds[(at + 1) % speeds.count]
    }
}

/// Codex round 2 (Apple QA1820): a scan steps every quarter second, and a new seek cancels the one in flight, so on a
/// slow source no seek would ever land and the picture would stand still while the knob moved. One loose seek at a time:
/// while it is in flight the latest target waits (earlier ones are dropped) and goes when it lands. An exact seek (a
/// click, a commit, Back) goes at once and the waiting one is dropped. Each seek sent has an id; only the latest sent
/// one's completion counts (a cancelled one completes too).
nonisolated package struct PlayerSeekQueue: Equatable, Sendable {
    package struct Send: Equatable, Sendable {
        package let id: Int
        package let time: Double
        package let exact: Bool
    }

    private var sent = 0
    private(set) package var inFlight: Int?
    private(set) package var waiting: Double?

    package init() {}

    /// A seek asked for: the one to send now, or nil (it waits for the one in flight).
    mutating package func request(_ time: Double, exact: Bool) -> Send? {
        if !exact, inFlight != nil { waiting = time; return nil }
        if exact { waiting = nil }
        sent += 1
        inFlight = sent
        return Send(id: sent, time: time, exact: exact)
    }

    /// Seek `id` completed (landed or cancelled): the waiting one to send now, if `id` was the one in flight.
    mutating package func finished(_ id: Int) -> Send? {
        guard id == inFlight else { return nil }
        inFlight = nil
        guard let next = waiting else { return nil }
        waiting = nil
        return request(next, exact: false)
    }

    /// The item changed: nothing is in flight or waiting any more.
    mutating package func reset() {
        inFlight = nil
        waiting = nil
    }
}

// MARK: Switcher stack (SPEC §3, P-D1..P-D3, P-D7)

/// The short stack bottom-left: the cursor row at a fixed place, one dimmed peek above and one below (Mark 04:50Z: always
/// three rows). Browsing moves the rows past the cursor, nothing tunes until Select.
nonisolated package enum PlayerSwitcherStack {
    /// Mark, 12 Dec 2026 04:50Z: always 3 rows (peek, cursor, peek).
    package static let visibleRows = 3

    /// K4: Up from the picture opens on the row above the one playing (the next channel or game is 2 presses); with
    /// nothing playing in the list, or the first row playing (1.4.1: the list no longer wraps), the first row.
    package static func openingRow(playing: Int?, count: Int) -> Int {
        guard let playing, (0..<max(0, count)).contains(playing) else { return 0 }
        return max(0, playing - 1)
    }

    /// Up (-1) or Down (+1) in the stack. 1.4.1 (R1): a hard stop at both ends, no wrap.
    package static func step(_ cursor: Int, by delta: Int, count: Int) -> Int {
        min(max(0, cursor + delta), max(0, count - 1))
    }

    /// The open list changed under the cursor: the row with the same item, else the nearest row there is. Codex 1.4.1: the
    /// cursor stayed past the end of a list that got shorter, and neither arrow moved.
    package static func follow(_ cursor: Int, from old: [String], to new: [String]) -> Int {
        if old.indices.contains(cursor), let row = new.firstIndex(of: old[cursor]) { return row }
        return step(cursor, by: 0, count: new.count)
    }

    /// 1.6.1 (A5, logged on #373): the row Select acts on in a list read again at the press: the highlighted item by its
    /// id, wherever it is now (nil: it has left the list, so nothing plays); with no id kept, the cursor row.
    package static func chosen(cursor: Int, highlighted: String?, in ids: [String]) -> Int? {
        if let highlighted { return ids.firstIndex(of: highlighted) }
        return ids.indices.contains(cursor) ? cursor : nil
    }
}

/// 1.4.1 (R1, Q5 = A): the conveyor. The ring stays in one place and the rows slide through it, all placed from one
/// number, `position` (the list row at the ring, with its fraction), read from one clock. One press takes
/// `PigMotion.playerDuration` on the stack's own ease-out; with more rows to go each takes `chainRow`, evenly, and the last
/// one eases out. Times are the system's uptime. Pure.
nonisolated package struct PlayerConveyor: Equatable, Sendable {
    /// A row's time when it comes to rest (`PigMotion.playerDuration`; `PlayerTVModelTests` holds them equal).
    package static let restRow: TimeInterval = 0.3
    /// A row's time in a chain of presses or swipes.
    package static let chainRow: TimeInterval = 0.15
    /// The rows still to come at most: a held arrow repeats faster than the rows move, and they must stop soon after it
    /// is let go.
    package static let maxBehind: Double = 5

    /// The row the rows are moving to.
    private(set) package var row: Int
    private(set) package var from: Double
    private(set) package var began: TimeInterval = 0

    /// At rest on `row`.
    package init(at row: Int) {
        self.row = row
        from = Double(row)
    }

    private var distance: Double { abs(Double(row) - from) }
    /// The rows before the last one, at the chain's pace.
    private var chained: Double { max(0, distance - 1) }
    package var duration: TimeInterval { distance == 0 ? 0 : chained * Self.chainRow + Self.restRow }

    package func settled(at now: TimeInterval) -> Bool { now - began >= duration }

    /// The list row at the ring.
    package func position(at now: TimeInterval) -> Double {
        guard !settled(at: now) else { return Double(row) }
        let elapsed = max(0, now - began), chain = chained * Self.chainRow
        let gone = elapsed < chain ? elapsed / Self.chainRow
            : chained + (distance - chained) * Self.easeOut((elapsed - chain) / Self.restRow) // motion: R1 the conveyor's last row
        return from + (Double(row) < from ? -gone : gone)
    }

    /// The row Select takes, in a list of `count`: the one moving to, once it is a row on the screen (in the ring or the
    /// peek coming into it); further off, the one at the ring, never one not shown yet (Codex 1.4.1).
    package func chosen(at now: TimeInterval, count: Int) -> Int {
        let last = max(0, count - 1)
        let shown = min(max(0, position(at: now)), Double(last)), target = min(max(0, row), last)
        return abs(Double(target) - shown) <= 1 ? target : Int(shown.rounded())
    }

    /// Whether a press to `next` is taken now (`maxBehind`).
    package func accepts(_ next: Int, at now: TimeInterval) -> Bool { abs(Double(next) - position(at: now)) <= Self.maxBehind }

    /// Moves on to `next` from wherever the rows are.
    mutating package func move(to next: Int, at now: TimeInterval) {
        from = position(at: now)
        row = next
        began = now
    }

    /// The rows drawn at any time of this move, in a list of `count`: what the ring passes and two more each side. A list
    /// that got shorter ends at its last row.
    package func window(count: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let end = Double(count - 1)
        let first = max(0, Int(min(from, Double(row), end).rounded(.down)) - 2)
        let last = min(count, Int(min(max(from, Double(row)), end).rounded(.up)) + 3)
        return first..<last
    }

    /// SwiftUI's `.easeOut`, the curve (0, 0) (0.58, 1), at `x` of its time.
    package static func easeOut(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        var low = 0.0, high = 1.0
        for _ in 0..<30 {
            let t = (low + high) / 2
            if 1.74 * (1 - t) * t * t + t * t * t < x { low = t } else { high = t }
        }
        let t = (low + high) / 2
        return 3 * (1 - t) * t * t + t * t * t
    }
}

/// How a row is drawn at `place` rows from the ring (0 in it, -1 the peek above, 1 the peek below, anything between while
/// moving): it grows from a peek into the full row as it reaches the ring. Pure.
nonisolated package struct PlayerConveyorSlot: Equatable, Sendable {
    /// Half the window, about the ring's edge (half a row away), in which the peek's words give way to the row's: one is
    /// gone before the other shows, so no text is ever doubled.
    package static let swap: Double = 0.04
    /// How far past a peek's place a row has faded out (under the pills, or at the screen's bottom).
    package static let fade: Double = 0.6

    package let place: Double
    package let game: Bool

    /// 0 a peek … 1 the full row.
    package var growth: Double { max(0, 1 - abs(place)) }
    /// The row's centre from the ring's.
    package var offset: CGFloat { CGFloat(place) * PlayerSwitcherLayout.pitch(game: game) }
    package var width: CGFloat { Self.mix(PlayerSwitcherLayout.peekWidth(game: game), PlayerSwitcherLayout.rowWidth, growth) }
    package var height: CGFloat { Self.mix(PlayerSwitcherLayout.peekHeight, PlayerSwitcherLayout.rowHeight(game: game), growth) }
    package var rowOpacity: Double { min(1, max(0, (0.5 - abs(place)) / Self.swap)) }
    package var peekOpacity: Double { min(1, max(0, (abs(place) - 0.5) / Self.swap)) }
    package var opacity: Double { min(1, max(0, 1 - (abs(place) - 1) / Self.fade)) }

    package static func mix(_ peek: CGFloat, _ row: CGFloat, _ growth: Double) -> CGFloat { peek + (row - peek) * CGFloat(growth) }

    package init(place: Double, game: Bool) {
        self.place = place
        self.game = game
    }
}

/// The stack's geometry in screen points (1920 × 1080), from the agreed board (round2/PFinal.png).
nonisolated package enum PlayerSwitcherLayout {
    /// The stack's left edge.
    package static let left: CGFloat = 48
    /// The section pills: top edge and height (Sport only).
    package static let pillTop: CGFloat = 728
    package static let pillHeight: CGFloat = 48
    /// The cursor row: a game row 116 high (S14), a channel row 84, both 640 wide.
    package static let rowWidth: CGFloat = 640
    package static func rowHeight(game: Bool) -> CGFloat { game ? 116 : 84 }
    /// The peeks: 560 wide, 70 high, on darker glass.
    package static let peekWidth: CGFloat = 560
    package static let peekHeight: CGFloat = 70
    /// L2 (live switcher B, Mark 13 Dec 2026): a game peek is as wide as the open row, so the clock and the competition
    /// badge sit at one x on every row; a channel peek keeps 560.
    package static func peekWidth(game: Bool) -> CGFloat { game ? rowWidth : peekWidth }

    // Game rows (L1, L2): names and scores on the left; at the right edge the competition badge (trailing in its slot, so
    // badges of any width end at one x) with the clock just left of it, the channel under the clock on the open row.
    package static let gameBadgeSlot: CGFloat = 84
    package static let gameClockColumn: CGFloat = 160
    /// The open row's names and scores, and the peeks' (about 70 %, Fable), which are dimmed by opacity, not shrunk.
    package static let gameRowText: CGFloat = 32
    package static let gamePeekText: CGFloat = 23
    package static let gamePeekOpacity: Double = 0.75
    /// The open row's team logos, and the peeks'.
    package static let gameRowLogo: CGFloat = 36
    package static let gamePeekLogo: CGFloat = 28
    /// The possession dot beside the team with the ball (NFL).
    package static let possessionDot: CGFloat = 10
    /// The gap between a peek and the cursor row.
    package static let gap: CGFloat = 12
    /// The cursor row's centre (a game stack sits under its pills; a channel stack has none).
    package static func cursorCentre(game: Bool) -> CGFloat { game ? 934 : 920 }
    /// From one row's centre to the next.
    package static func pitch(game: Bool) -> CGFloat { (rowHeight(game: game) + peekHeight) / 2 + gap }
    /// A row's centre at `place`, relative to the cursor row's centre.
    package static func offset(place: Int, game: Bool) -> CGFloat { CGFloat(place) * pitch(game: game) }
    /// How far below its place the stack starts (and ends) when it rises from the bottom edge (P-D7): its top
    /// (the pills, or the peek above) clears the screen.
    package static func riseDistance(game: Bool) -> CGFloat {
        let top = game ? pillTop : cursorCentre(game: false) - pitch(game: false) - peekHeight / 2
        return 1080 - top + gap
    }
}

/// 1.12.0 (item 5, T11, T12; Q9 C, Mark 15 Dec 2026): what Up opens on the Apple TV. A play from Sport has one list, Live
/// games, with no pills: the game's other feeds are the Quality button's (`PlayerQualityList`), so nothing is reached two
/// ways. L4: the game playing is never a row, so with no other live game Up does nothing (K20). Live TV keeps its one
/// list of channels. (The iPad keeps its Live games and Quality buttons.)
nonisolated package enum PlayerSwitcherSections {
    /// `otherLiveGames`: the Live games rows, the game playing left out (`PlayerGames.switcherGames`).
    package static func tv(otherLiveGames: Int) -> [PlayerListSection] { otherLiveGames > 0 ? [.liveGames] : [] }
}

// MARK: Quality list (1.12.0 item 5; Q7 B, Q9 C, S17)

/// The live sport card's Quality button and the list that rises above it: the game's feeds, quality first ("4K · 50 fps",
/// "HD 1080", "Quality unknown") with the channel's name (no number) under it, ✓ on the feed playing. The words are the
/// app's one feed label (`FeedQualityLabel`, as the Record pop-up's list) and the iPad's circle (`qualityCircle`). Pure.
nonisolated package enum PlayerQualityList {
    package struct Row: Equatable, Sendable {
        package let title: String
        package let detail: String
        /// The feed playing (✓, S11); never the word "Playing" (Fable review 1, B0 panel 8).
        package let checked: Bool

        package init(title: String, detail: String, checked: Bool) {
            self.title = title
            self.detail = detail
            self.checked = checked
        }
    }

    /// The disc's words: the feed playing now ("4K", "HD", "SD"; "–" before anything is known).
    package static func disc(measured: MeasuredQuality?, channelName: String, decodedHeight: CGFloat) -> String {
        PadPlayerCard.qualityCircle(measured: measured, channelName: channelName, decodedHeight: decodedHeight)
    }

    /// A feed's row: its quality, else "Quality unknown"; its channel's name under it. Codex R1 #8: `server`, the
    /// server's label for the feed, as the Record pop-up's list reads it (measured first, then it, then the name).
    package static func row(measured: MeasuredQuality?, server: SportQuality? = nil, channelName: String, playing: Bool) -> Row {
        let words = FeedQualityLabel.lines(measured: measured, server: server, channelName: channelName)
        return Row(title: words.title, detail: words.detail, checked: playing)
    }

    /// Select on a row (Codex R1 #8): the feed already playing (one the automatic step-down reached, chosen now by the
    /// viewer) is kept for its game here; true when another feed must play. 1.12.0 Codex V1: another feed is not kept
    /// here: only once its switch is accepted (`AppModel.switchFeed`, then `keep`), so one refused because its airing of
    /// the game has ended never becomes the feed the next Watch plays.
    package static func choose(_ channelID: String, playing: String, forEvents eventIDs: [String],
                       in kept: inout [String: String]) -> Bool {
        guard channelID != playing else {
            keep(channelID, forEvents: eventIDs, in: &kept)
            return false
        }
        return true
    }

    /// 1.12.0 Codex R2 #5: the player's notice for a feed chosen after its airing of the game has ended (nothing plays).
    package static func notAiring(_ channelName: String) -> String { "The game isn’t on \(channelName) now" }

    /// Q7 B (Mark 15 Dec 2026): a feed chosen here is kept for its game in `AppModel.chosenFeeds` (event id → channel id;
    /// `SportFeeds.pick` plays it next time), under every id the game is known by (the play's event id, the Sport front
    /// game's and its event's).
    package static func keep(_ channelID: String, forEvents eventIDs: [String], in kept: inout [String: String]) {
        for id in eventIDs where !id.isEmpty { kept[id] = channelID }
    }

    /// The feeds offered: the game's channels in their order (best first); a play outside them (a server fallback, #348)
    /// is listed first, so the feed playing always has its ✓ (as the iPad's `qualityFeeds`).
    package static func feeds<Feed>(_ gameChannels: [Feed], playing: Feed, id: (Feed) -> String) -> [Feed] {
        let playingID = id(playing)
        return gameChannels.contains { id($0) == playingID } ? gameChannels : [playing] + gameChannels
    }

    /// 1.18.1 (#399 item 4, Q6 A: a single feed is not a choice): whether the Quality button is a choice (it takes focus
    /// and opens the list): more than one feed (`feeds`). A single feed shows its quality only, as the Record pop-up's
    /// Quality row (`FeedQualityLabel.isChoice`). Apple TV and iPad.
    package static func isChoice<Feed>(_ feeds: [Feed]) -> Bool { feeds.count > 1 }

    /// The row the list opens on: the feed playing, else the first.
    package static func openingRow(_ ids: [String], playing: String) -> Int { ids.firstIndex(of: playing) ?? 0 }

    /// Up (-1) or Down (+1) in the list, stopping at its ends.
    package static func step(_ cursor: Int, by delta: Int, count: Int) -> Int { min(max(0, cursor + delta), max(0, count - 1)) }

    /// The rows drawn: at most `PlayerQualityLayout.maxRows`, the cursor's always among them.
    package static func window(cursor: Int, count: Int, visible: Int = PlayerQualityLayout.maxRows) -> Range<Int> {
        guard count > visible else { return 0..<max(0, count) }
        let first = min(max(0, cursor - visible / 2), count - visible)
        return first..<(first + visible)
    }
}

/// Where the Quality list sits (1920 × 1080): above the card, about the Quality button's centre, kept inside the card's
/// width; rows two lines high (26 over 23), on darker glass than the card's so the 23 pt channel line reads over a pitch.
nonisolated package enum PlayerQualityLayout {
    package static let width: CGFloat = 480
    package static let rowHeight: CGFloat = 92
    package static let gap: CGFloat = 8
    package static let maxRows = 5
    /// The rows' local dimming under their glass (a peek's is 0.35): the darker row fill.
    package static let rowDimming: Double = 0.55
    /// The list's bottom edge: a gap above the card.
    package static let bottom: CGFloat = PlayerInfoGrid.card.minY - 16
    /// The list's left edge for the button at `index` of `count` in the card's row.
    package static func left(button index: Int, of count: Int) -> CGFloat {
        let centre = PlayerInfoGrid.buttonLeft(index, of: count) + PlayerInfoGrid.buttonCell / 2
        return min(max(centre - width / 2, PlayerInfoGrid.left), PlayerInfoGrid.buttonsRight - width)
    }
    package static func height(rows: Int) -> CGFloat {
        rows <= 0 ? 0 : CGFloat(rows) * rowHeight + CGFloat(rows - 1) * gap
    }
}

// MARK: Info card grid (SPEC §2, P-D5)

/// The info card's one grid, in screen points (1920 × 1080), shared by the live sport, live general, recorded sport and
/// recorded general versions.
nonisolated package enum PlayerInfoGrid {
    /// The card.
    package static let card = CGRect(x: 60, y: 730, width: 1800, height: 290)
    /// The left edge of what it holds.
    package static let left: CGFloat = 100
    /// The centre line: team logos, score digits, button circles.
    package static let centreLine: CGFloat = 820
    /// Button labels hang from here: under the focused button's ring.
    package static var labelTop: CGFloat { centreLine + buttonCircle / 2 + buttonLabelGap }
    /// The grey line's centre.
    package static let greyLine: CGFloat = 919
    /// The progress row's centre.
    package static let progressLine: CGFloat = 976

    // Live
    package static let textColumn: ClosedRange<CGFloat> = 432...1128
    package static let buttonsRight: CGFloat = 1820
    package static let buttonCell: CGFloat = 124
    package static let buttonGap: CGFloat = 8
    package static let buttonCircle: CGFloat = 68
    /// The focused button's scale, and how far its ring then ends below the resting circle (the scale and the ring take no
    /// layout room).
    package static let buttonLift: CGFloat = 1.1
    package static let buttonRingOutset: CGFloat = 4 // PigFocus.ringOutset (`PlayerTVModelTests` holds them equal)
    package static var buttonRingReach: CGFloat { (buttonCircle / 2 + buttonRingOutset) * buttonLift - buttonCircle / 2 }
    /// From the circle to its label: 6 clear of the focused ring (1.4.1: the label sat 6 under the circle, so the ring
    /// crossed the words).
    package static var buttonLabelGap: CGFloat { (buttonRingReach + 6).rounded(.up) }
    package static let startTime: CGFloat = 100
    package static let bar: ClosedRange<CGFloat> = 232...1128
    package static let barHeight: CGFloat = 10
    /// 1.4.1 (R2): the recording card's bar while the remote is on it.
    package static let focusedBarHeight: CGFloat = 16
    package static let focusedKnob: CGFloat = 34
    package static let liveSlot: ClosedRange<CGFloat> = 1168...1352
    package static let divider: CGFloat = 1364
    package static let nextSlot: ClosedRange<CGFloat> = 1390...1820

    // Sport (live): logos 88 at the outer edges, the score centred between them.
    package static let logo: CGFloat = 88
    package static let homeLogo: CGFloat = 100
    package static let awayLogo: CGFloat = 1040
    package static let scoreCentre: CGFloat = 614
    package static let scoreWidth: CGFloat = 124
    /// Names stop (home) or start (away) this far from the score.
    package static let nameGap: CGFloat = 28
    package static let clockCentre: CGFloat = 864

    // General: the artwork slot and the text column beside it, exactly as high.
    package static let artwork = CGSize(width: 300, height: 169)
    /// Their top (the agreed mock): 34 below the card's edge, clear of the progress row.
    package static let artworkTop: CGFloat = 764

    // Recordings (item 30, 1.6.2; board PQ8 A, Mark 14 Dec 2026): the progress row is one line across the card's content
    // width, elapsed at the left inset, the bar, remaining at the right inset; no button sits on it (Skip break and Go to
    // live are in the round row, `PlayerButtons.joinedRow`). The row stays right-aligned to x 1820 and the lead ends at
    // least `leadClearance` before its first button, so the lead's text narrows as the row grows.
    package static let recordingBar: ClosedRange<CGFloat> = 232...1688
    package static let recordingElapsed: ClosedRange<CGFloat> = 100...220
    package static let recordingRemaining: ClosedRange<CGFloat> = 1700...1820
    package static let leadClearance: CGFloat = 56
    /// Where a recording's lead (teams and score, or the text column) ends with `count` buttons in the row.
    package static func recordingLeadEnd(buttons count: Int) -> CGFloat { buttonLeft(0, of: count) - leadClearance }
    /// A recording's text column beside the artwork.
    package static func recordingTextColumn(buttons count: Int) -> ClosedRange<CGFloat> {
        textColumn.lowerBound...recordingLeadEnd(buttons: count)
    }

    /// The type a score is drawn in: the hero figures, or a smaller step for one that is too long (a Test match's
    /// "284 & 206 – 390 & 314/6d"), so neither side is ever cut off.
    package enum ScoreType: CaseIterable {
        case hero, display, sectionTitle
        /// `PigType`'s size of the same name on the TV.
        package var points: CGFloat { self == .hero ? 56 : self == .display ? 40 : 32 }
        /// The widest the slot gets; what is left keeps two lines of each name.
        package var maxWidth: CGFloat { self == .hero ? 300 : 440 }
        /// What `score` needs: at 56 heavy rounded a space is 14 and anything else at most 38.
        package func width(_ score: String) -> CGFloat {
            (score.reduce(CGFloat(0)) { $0 + ($1 == " " ? 14 : 38) } * points / 56).rounded(.up)
        }
    }

    /// The type a score is drawn in: the largest that holds it whole.
    package static func scoreType(_ score: String?) -> ScoreType {
        guard let score else { return .hero }
        return ScoreType.allCases.first { $0.width(score) <= $0.maxWidth } ?? .sectionTitle
    }

    /// The live card's score type and slot: the grid's own slot for "v" and short scores, wider (about its centre) for
    /// what a longer one needs; the names beside it give way. (A recording's lead packs its teams and score from the left
    /// instead, item 30.)
    package static func scoreLayout(_ score: String?) -> (type: ScoreType, slot: ClosedRange<CGFloat>) {
        let base = (scoreCentre - scoreWidth / 2)...(scoreCentre + scoreWidth / 2)
        guard let score else { return (.hero, base) }
        let type = scoreType(score)
        let width = min(type.maxWidth, max(base.upperBound - base.lowerBound, type.width(score)))
        let centre = (base.lowerBound + base.upperBound) / 2
        return (type, (centre - width / 2)...(centre + width / 2))
    }

    /// The left edge of button `index` of `count`, right-aligned to `buttonsRight` (cells of 124 with gaps of 8: five
    /// fill x 1168…1820; three sit at 1432, 1564, 1696).
    package static func buttonLeft(_ index: Int, of count: Int) -> CGFloat {
        let width = CGFloat(count) * buttonCell + CGFloat(max(0, count - 1)) * buttonGap
        return buttonsRight - width + CGFloat(index) * (buttonCell + buttonGap)
    }

    /// A point on the card from a screen point (the card's views are placed in its own space).
    package static func local(x: CGFloat) -> CGFloat { x - card.minX }
    package static func local(y: CGFloat) -> CGFloat { y - card.minY }
}

/// The scrub strip (SPEC §4): a glass strip across the bottom, the thumbnail riding above the knob.
nonisolated package enum PlayerScrubLayout {
    package static let strip = CGRect(x: 60, y: 900, width: 1800, height: 120)
    package static let thumbnail = CGSize(width: 320, height: 180)
    /// The track inside the strip, in screen points.
    package static let track: ClosedRange<CGFloat> = 360...1560
    /// The thumbnail's left edge for a knob at `fraction`, kept on the screen.
    package static func thumbnailLeft(fraction: Double) -> CGFloat {
        previewLeft(fraction: fraction, track: track, within: strip)
    }
    /// The same for any bar (1.4.1: the recording card's), kept inside `bounds`.
    package static func previewLeft(fraction: Double, track: ClosedRange<CGFloat>, within bounds: CGRect) -> CGFloat {
        let knob = track.lowerBound + CGFloat(min(1, max(0, fraction))) * (track.upperBound - track.lowerBound)
        return min(max(knob - thumbnail.width / 2, bounds.minX), bounds.maxX - thumbnail.width)
    }
}

// MARK: Recording sport card

/// The recorded sport card's score slot (SPEC §2, Fable review 3): "v" while scores are hidden; the final score with "Full
/// time" only when allowed; never a clock.
nonisolated package enum PlayerRecordingScore {
    package static let hiddenMark = "v"
    package static let fullTime = "Full time"

    /// The score to draw, or nil for "v". `hidden`: the household hides scores (or it is unknown: fail closed);
    /// `final`: the game is over; `scores`: both sides' scores as the server sent them.
    package static func shown(hidden: Bool, final: Bool, scores: [String]?) -> String? {
        guard !hidden, final, let scores, scores.count == 2, scores.allSatisfy({ !$0.isEmpty }) else { return nil }
        return "\(scores[0]) – \(scores[1])"
    }
}
