import Foundation

/// #58, #308, #369 (option B, Mark, 23 Nov 2026): one rule for the buttons of every player (live TV, a recording still
/// being made, a finished recording) on every device. Buttons that move you in time sit on the progress bar: Start over at
/// its start, Skip break and Go to live at its end (the Apple TV recording card joins them to the row, `joinedRow`). Everything else sits in one row in a fixed order, a button that does
/// not apply left out and the rest closing up. Pure (tests `PlayerButtonsTests`).
nonisolated package enum PlayerButton: String, Equatable, Hashable, Sendable {
    // On the bar.
    case startOver, skipBreak, goLive
    // In the row, in this order.
    case playPause, autoSkip, tracks, favourite, record, quality, lastChannel, syncMarker

    /// The row's order (the bar's is Start over, then Skip break, then Go to live).
    package static let rowOrder: [PlayerButton] = [.playPause, .autoSkip, .tracks, .favourite, .record, .quality, .lastChannel, .syncMarker]
    package static let barOrder: [PlayerButton] = [.startOver, .skipBreak, .goLive]
    /// 1.12.0 (item 5, T5; Q9 C, Mark 15 Dec 2026): the Apple TV live sport card's row: Pause · Record · Quality · Audio &
    /// subtitles · Last channel (Labs' sync marker after them). No Favourite: a game is not a channel to keep.
    package static let liveSportOrder: [PlayerButton] = [.playPause, .record, .quality, .tracks, .lastChannel, .syncMarker]

    package var onBar: Bool { Self.barOrder.contains(self) }
}

/// The buttons one player shows now: the row and the bar, each left to right.
nonisolated package struct PlayerButtons: Equatable, Sendable {
    package let row: [PlayerButton]
    package let bar: [PlayerButton]
    /// Empty cells kept after the row's last button (item 30: Go to live's place, held while it is not offered).
    package var trailingGap = 0
    /// 1.18.1 (#399 item 4, Q6 A): buttons drawn in their place that take no focus (the remote passes over them, Select
    /// never runs them): the live sport card's Quality with a single feed, which shows that feed's quality only.
    package var inert: Set<PlayerButton> = []

    package init(_ shown: Set<PlayerButton>) {
        row = PlayerButton.rowOrder.filter(shown.contains)
        bar = PlayerButton.barOrder.filter(shown.contains)
    }

    package init(row: [PlayerButton], bar: [PlayerButton], trailingGap: Int = 0, inert: Set<PlayerButton> = []) {
        self.row = row
        self.bar = bar
        self.trailingGap = trailingGap
        self.inert = inert
    }

    /// The cells the right-aligned row is laid out in: its buttons and the held gap.
    package var rowCells: Int { row.count + trailingGap }

    /// Item 30 (1.6.2; board PQ8 A, Mark 14 Dec 2026): the Apple TV recording card keeps nothing beside its bar. Skip break
    /// joins the round row at its left and Go to live its right end; Start over (live TV) stays on the bar. The row is
    /// right-aligned, and `holdingGoLive` (a file still being made, Mark 14 Dec) keeps Go to live's cell while it is not
    /// offered, so Pause, Auto-skip and Audio & subtitles never move during a play.
    package func joinedRow(holdingGoLive: Bool = false) -> PlayerButtons {
        let goLive = bar.filter { $0 == .goLive }
        return PlayerButtons(row: bar.filter { $0 == .skipBreak } + row + goLive,
                             bar: bar.filter { $0 != .skipBreak && $0 != .goLive },
                             trailingGap: holdingGoLive && goLive.isEmpty ? 1 : 0)
    }

    /// Live TV. `startOver`: a recording of the programme now on the channel can be watched from its start (#308);
    /// `goLive`: behind the live point or paused; `tracks`: more than one sound track or any subtitles (Apple TV only);
    /// `lastChannel`: a remembered channel other than this one; `syncMarker`: Labs › Sync marker (Apple TV: last in the row).
    /// `pause`: Pause is a row button (the Apple TV); on iPad and iPhone it is the big centre button instead.
    package static func live(startOver: Bool, goLive: Bool, tracks: Bool, lastChannel: Bool, syncMarker: Bool,
                     pause: Bool = true) -> PlayerButtons {
        var shown: Set<PlayerButton> = [.favourite, .record]
        if pause { shown.insert(.playPause) }
        if startOver { shown.insert(.startOver) }
        if goLive { shown.insert(.goLive) }
        if tracks { shown.insert(.tracks) }
        if lastChannel { shown.insert(.lastChannel) }
        if syncMarker { shown.insert(.syncMarker) }
        return PlayerButtons(shown)
    }

    /// 1.12.0 (item 5, T5; Q9 C): a live play from Sport on the Apple TV. Pause, Record and Quality always (Quality opens
    /// the game's feeds, the only way to them: Up is Live games only); Audio & subtitles, Last channel and the sync marker
    /// as for `live`; never Favourite. The bar is `live`'s (Start over, Go to live). 1.18.1 (#399 item 4, Q6 A):
    /// `qualityChoice` false (a single feed, `PlayerQualityList.isChoice`): Quality stays in its place showing the feed's
    /// quality, but is inert: no focus, no list.
    package static func liveSport(startOver: Bool, goLive: Bool, tracks: Bool, lastChannel: Bool, syncMarker: Bool,
                          qualityChoice: Bool = true) -> PlayerButtons {
        var shown: Set<PlayerButton> = [.playPause, .record, .quality]
        if startOver { shown.insert(.startOver) }
        if goLive { shown.insert(.goLive) }
        if tracks { shown.insert(.tracks) }
        if lastChannel { shown.insert(.lastChannel) }
        if syncMarker { shown.insert(.syncMarker) }
        return PlayerButtons(row: PlayerButton.liveSportOrder.filter(shown.contains),
                             bar: PlayerButton.barOrder.filter(shown.contains),
                             inert: qualityChoice ? [] : [.quality])
    }

    /// A recording (still being made, or finished). `inBreak`: the playhead is in a break found in it; `hasBreaks`: any
    /// were found (Auto-skip breaks, no dead control otherwise); `canGoLive`: still being made and well short of its live
    /// point (#335, `RecordingGoLive`). `pause` as for `live`. `tracks` (K18, #378: the Apple TV): the file has more than one
    /// sound track or any subtitles.
    package static func recording(inBreak: Bool, hasBreaks: Bool, canGoLive: Bool, pause: Bool = true,
                          tracks: Bool = false) -> PlayerButtons {
        var shown: Set<PlayerButton> = []
        if pause { shown.insert(.playPause) }
        if tracks { shown.insert(.tracks) }
        if hasBreaks { shown.insert(.autoSkip) }
        if inBreak { shown.insert(.skipBreak) }
        if canGoLive { shown.insert(.goLive) }
        return PlayerButtons(shown)
    }

    package func buttons(in line: PlayerCursor.Line) -> [PlayerButton] {
        switch line {
        case .row: row
        case .track: []
        case .bar: bar
        }
    }
}

/// The Apple TV remote's place in the player's two lines of buttons (the players are one full-screen Button that reads
/// every press itself, not SwiftUI focus). It names the button it is on, so a button appearing or going elsewhere in the
/// line never moves it; when its own row button goes it moves to the nearest one left in the row, and when its own bar
/// button goes it returns to the row button it came from. Pure (tests `PlayerButtonsTests`).
nonisolated package struct PlayerCursor: Equatable, Sendable {
    /// `track` (1.4.1, R2): a recording's progress bar itself, between the row above it and the bar's buttons, which are
    /// Down from it. Left/Right there are the transport's, not the cursor's.
    package enum Line: String, Equatable, Sendable { case row, track, bar }
    package enum Move: Equatable, Sendable { case left, right, up, down }

    private(set) package var line: Line = .row
    /// The position in the line (kept in range by `settle`).
    private(set) package var index = 0
    /// The button it is on, when it is on one.
    private(set) package var button: PlayerButton?
    /// The row position it left for the bar, to return to.
    private var rowIndex = 0
    private var rowButton: PlayerButton?
    /// The card's progress bar takes the remote (a recording's, 1.4.1).
    private var hasTrack = false

    package init() {}

    /// The chrome opens: on the row, its first button (#335: never Go to live); with `onTrack` (a recording, 1.4.1) on the
    /// progress bar.
    mutating package func open(in buttons: PlayerButtons, onTrack: Bool = false) {
        hasTrack = onTrack
        line = onTrack ? .track : .row
        index = 0
        button = onTrack ? nil : buttons.row.first
        rowIndex = 0
        rowButton = nil
    }

    /// A press of the remote's arrows while the chrome shows. False: the chrome hides (Up from the row; Down from the bar,
    /// or from the row when the bar has nothing).
    mutating package func move(_ move: Move, in buttons: PlayerButtons) -> Bool {
        settle(in: buttons)
        let items = buttons.buttons(in: line)
        switch (move, line) {
        case (.left, .track), (.right, .track):
            break
        case (.up, .track):
            // Item 30: the bar runs under the whole row, so Up lands on Pause, the button that never moves (Skip break,
            // at the row's left in a break, is one Left away; Select on the bar skips the break already); else the first.
            guard !buttons.row.isEmpty else { return false }
            line = .row
            index = buttons.row.firstIndex(of: .playPause) ?? 0
            button = buttons.row[index]
        case (.down, .row) where hasTrack:
            toTrack()
        case (.up, .bar) where hasTrack:
            toTrack()
        case (.left, _):
            // #399 item 4: an inert button (a single feed's Quality) is passed over; at the end it stays.
            guard !items.isEmpty else { return true }
            if let at = Self.next(from: index, by: -1, in: items, skipping: buttons.inert) { index = at }
            button = items[index]
        case (.right, _):
            guard !items.isEmpty else { return true }
            if let at = Self.next(from: index, by: 1, in: items, skipping: buttons.inert) { index = at }
            button = items[index]
        case (.up, .row), (.down, .bar):
            return false
        case (.down, .row), (.down, .track):
            guard let target = Self.landing(buttons.bar) else { return false }
            rowIndex = index
            rowButton = button
            line = .bar
            index = target
            button = buttons.bar[target]
        case (.up, .bar):
            backToRow(buttons)
        }
        return true
    }

    /// Puts it on `target` (a break starting while the chrome shows: Skip break), when that is shown, in whichever line
    /// holds it (item 30: the TV recording card's Skip break is in the row).
    mutating package func select(_ target: PlayerButton, in buttons: PlayerButtons) {
        let targetLine: Line = buttons.row.contains(target) ? .row : .bar
        guard let at = buttons.buttons(in: targetLine).firstIndex(of: target) else { return }
        if targetLine == .bar, line == .row { rowIndex = index; rowButton = button }
        line = targetLine
        index = at
        button = target
    }

    /// The buttons changed: stay on the same button wherever it now is; a row button that has gone moves it to the nearest
    /// one left in the row. Codex review of 406: a bar button that goes (Skip break pressed or its break over, Go to live reached) returns the
    /// selection to the row button it came from, never onto another bar button: Go to live is selected only by a press.
    mutating package func settle(in buttons: PlayerButtons) {
        if line == .track { return }
        let items = buttons.buttons(in: line)
        if let button, let at = items.firstIndex(of: button), !buttons.inert.contains(button) { index = at; return }
        if line == .bar { if hasTrack { toTrack() } else { backToRow(buttons) }; return }
        guard !items.isEmpty else { index = 0; button = nil; return }
        if let button, let at = items.firstIndex(of: button) { index = at }
        index = min(max(0, index), items.count - 1)
        // #399 item 4: never on an inert button (Quality became a single feed while the remote was on it): the nearest
        // one that takes focus, to the left first.
        if buttons.inert.contains(items[index]) {
            index = Self.next(from: index, by: -1, in: items, skipping: buttons.inert)
                ?? Self.next(from: index, by: 1, in: items, skipping: buttons.inert) ?? index
        }
        button = items[index]
    }

    /// #399 item 4: the next position from `index` in the direction of `step` whose button is not inert; nil when none.
    package static func next(from index: Int, by step: Int, in items: [PlayerButton], skipping inert: Set<PlayerButton>) -> Int? {
        var at = index + step
        while items.indices.contains(at) {
            if !inert.contains(items[at]) { return at }
            at += step
        }
        return nil
    }

    /// Where it is on these buttons, without moving it (what the screen draws between presses).
    package func settled(in buttons: PlayerButtons) -> PlayerCursor {
        var copy = self
        copy.settle(in: buttons)
        return copy
    }

    /// The button Select runs, if any.
    package func current(in buttons: PlayerButtons) -> PlayerButton? {
        let at = settled(in: buttons)
        let items = buttons.buttons(in: at.line)
        // #399 item 4: Select never runs an inert button.
        return items.indices.contains(at.index) && !buttons.inert.contains(items[at.index]) ? items[at.index] : nil
    }

    /// Down from the row lands on the bar's right end (Skip break before Go to live), else Start over.
    package static func landing(_ bar: [PlayerButton]) -> Int? {
        if let skip = bar.firstIndex(of: .skipBreak) { return skip }
        if let live = bar.firstIndex(of: .goLive) { return live }
        return bar.isEmpty ? nil : 0
    }

    private mutating func toTrack() {
        line = .track
        index = 0
        button = nil
    }

    private mutating func backToRow(_ buttons: PlayerButtons) {
        line = .row
        let items = buttons.row
        if let rowButton, let at = items.firstIndex(of: rowButton) { index = at }
        else { index = items.isEmpty ? 0 : min(rowIndex, items.count - 1) }
        button = items.indices.contains(index) ? items[index] : nil
    }
}

extension PlayerCursor {
    /// The players' DEBUG accessibility value: "action=<position in the line>; line=row|bar; button=<name>".
    package static func describe(_ cursor: PlayerCursor, _ buttons: PlayerButtons) -> String {
        let at = cursor.settled(in: buttons)
        return "action=\(at.index); line=\(at.line.rawValue); button=\(at.current(in: buttons)?.rawValue ?? "none")"
    }
}

/// The words and symbols the players give their buttons (one place for the Apple TV and the touch players).
nonisolated package enum PlayerButtonText {
    package static let startOver = "Start over"
    package static let skipBreak = "Skip break"
    /// #378 (SPEC §2): the Apple TV card's Auto-skip button; its state is in the icon (`autoSkipIcon`).
    package static let autoSkipShort = "Auto-skip"

    /// "Auto-skip breaks: Off"; `short` (iPhone): "Auto-skip: Off".
    package static func autoSkip(on: Bool, short: Bool = false) -> String {
        "\(short ? "Auto-skip" : "Auto-skip breaks"): \(on ? "On" : "Off")"
    }

    package static func autoSkipIcon(on: Bool) -> String { on ? "circle.inset.filled" : "circle" }

    package static func icon(_ button: PlayerButton) -> String {
        switch button {
        case .startOver: return "backward.end.fill"
        case .skipBreak: return "forward.end.fill"
        case .goLive: return "dot.radiowaves.left.and.right"
        case .playPause: return "pause.fill"
        case .autoSkip: return autoSkipIcon(on: false)
        case .tracks: return "captions.bubble"
        case .favourite: return "heart"
        case .record: return "record.circle"
        case .quality: return "sparkles.tv" // the TV card draws the feed's quality in its disc instead
        case .lastChannel: return "arrow.uturn.backward"
        case .syncMarker: return "waveform.badge.exclamationmark"
        }
    }

    package static func label(_ button: PlayerButton) -> String {
        switch button {
        case .startOver: return startOver
        case .skipBreak: return skipBreak
        case .goLive: return "Go to live"
        case .playPause: return "Pause"
        case .autoSkip: return autoSkip(on: false)
        case .tracks: return "Audio & subtitles"
        case .favourite: return "Favourite"
        case .record: return "Record"
        case .quality: return "Quality"
        case .lastChannel: return "Last channel"
        case .syncMarker: return SyncMarker.label
        }
    }

    /// 1.12.0 (item 5; Fable review 1, B0 panel 7): the lines a round button's name takes under its 124 pt disc. A name
    /// too wide for one line breaks at one fixed place ("Audio &" / "subtitles", "Last" / "channel"), never wherever the
    /// cell happens to end, so every card draws it the same; the rest take one line.
    package static let cardBreaks: [String: [String]] = [
        "Audio & subtitles": ["Audio &", "subtitles"],
        "Last channel": ["Last", "channel"],
        "Sound out of step": ["Sound out", "of step"],
    ]

    package static func cardLines(_ label: String) -> [String] { cardBreaks[label] ?? [label] }
}

extension BrowseModel {
    /// #308: Start over on live TV: the recording being made of the programme on this channel at `now`, when it can be
    /// watched from its start (the Guide's Watch from start, `recordingInProgress`); nil otherwise.
    package func startOverRecording(channel: Channel, at now: Date) -> Recording? {
        guard let row = guideRow(id: channel.id, identityKey: channel.identityKey),
              let programme = GuideNavigation.programme(in: row.programmes, at: now) else { return nil }
        return recordingInProgress(channel: row, programme: programme)
    }
}

/// #308 fixture (PIGTV_UI_TEST_START_OVER, `PlayerButtonsTests`): the programme on `channel` at `now` is being recorded
/// and can be watched from its start: its schedule (status "recording", naming the channel by its item) and the recording.
@MainActor package enum PlayerButtonsFixture {
    @discardableResult
    package static func recordNow(_ channel: Channel, in browse: BrowseModel, at now: Date = Date(), watchLive: Bool = true) -> Recording? {
        guard let row = browse.guideRow(id: channel.id, identityKey: channel.identityKey),
              let programme = GuideNavigation.programme(in: row.programmes, at: now) else { return nil }
        let id = 731
        let title = programme.title.replacingOccurrences(of: "\"", with: "'")
        let schedule = #"{"id":\#(id + 1),"title":"\#(title)","channel_name":"\#(row.name)","program_start":\#(Int64(programme.startTime)),"program_end":\#(Int64(programme.endTime)),"status":"recording","recording_id":\#(id),"source_id":\#(row.sourceId),"channel_item_id":"\#(row.rawID)"}"#
        let recording = #"{"id":\#(id),"title":"\#(title)","channel_name":"\#(row.name)","started_at":\#(programme.startTime),"status":"recording","watch_live":\#(watchLive)}"#
        guard let scheduled = try? JSONDecoder().decode(ScheduledRecording.self, from: Data(schedule.utf8)),
              let made = try? JSONDecoder().decode(Recording.self, from: Data(recording.utf8)) else { return nil }
        browse.schedules += [scheduled]
        browse.recordings += [made]
        return made
    }
}

/// Codex review of 406: Start over's eligibility while the live player is open. The app's minute refresh rests under the
/// player (#278), so a recording that starts after tune-in would never show Start over. The live player asks again
/// through the recordings path every page uses (`loadRecordingsIfStale`, deduplicated, `/recordings` and the scheduled
/// list): when the info opens, and at a programme boundary, never more often than `minimumGap`; no timer of its own.
/// One per play (`PlaybackModel.startOverRefresh`). Pure (tests `PlayerButtonsTests`).
nonisolated package struct StartOverRefresh: Equatable, Sendable {
    package static let minimumGap: TimeInterval = 60
    private var lastAsked: Date?
    /// #308: `lastAsked` before the latest ask, for `declined()`.
    private var askedBefore: Date?
    /// The programme on air when last looked at (its start, ms); nil before the first look.
    private var programmeStart: Double?
    private var looked = false
    /// Codex sign-off of 407/408: when a programme boundary was seen whose recordings have not been read yet. It stays
    /// until a recordings load that began at or after it (in flight or done) is known (`loadBegan`).
    private(set) package var boundaryAt: Date?

    package init() {}

    /// What to ask for: `stale`, the usual minute-old check (the info opened); `since(date)`, a load that began at or after
    /// the boundary.
    package enum Ask: Equatable, Sendable { case stale, since(Date) }

    /// What to ask for now, or nil. `infoOpened`: the info (Apple TV) or the controls (touch) just opened;
    /// `programmeStart`: the programme on air now; `loadBegan`: when the shared recordings load last began. The first
    /// look only notes the programme (the opening info asks). A boundary is kept until a load that began after it is
    /// known, and asked for (at most once a minute) until then.
    mutating package func due(now: Date, programmeStart: Double?, infoOpened: Bool, loadBegan: Date? = nil) -> Ask? {
        // A load since the kept boundary settles it; then a new boundary (a later programme) is kept in its turn.
        if let boundary = boundaryAt, let loadBegan, loadBegan >= boundary { boundaryAt = nil }
        if looked && programmeStart != self.programmeStart && boundaryAt == nil { boundaryAt = now }
        self.programmeStart = programmeStart
        looked = true
        guard boundaryAt != nil || infoOpened else { return nil }
        if let lastAsked, now.timeIntervalSince(lastAsked) < Self.minimumGap { return nil }
        askedBefore = lastAsked
        lastAsked = now
        return boundaryAt.map { .since($0) } ?? .stale
    }

    /// #308 (Codex sign-off of 410+411): the latest ask started no load (an older one was in flight): it does not use up
    /// the minute, so the boundary is asked for again at the next look once that load is over, not a minute later.
    mutating package func declined() { lastAsked = askedBefore }
}

extension PlaybackModel {
    /// Codex review of 406: asks for the recordings and schedules again when Start over's eligibility may have changed
    /// (`StartOverRefresh`). Returns the load, for tests.
    @discardableResult
    package func refreshStartOverIfDue(browse: BrowseModel?, at now: Date = Date(), infoOpened: Bool) -> Task<Void, Never>? {
        guard let browse, !browse.isFixture, !ended,
              let ask = startOverRefresh.due(now: now, programmeStart: programme(at: now)?.startTime, infoOpened: infoOpened,
                                             loadBegan: browse.recordingsLoadBegan) else { return nil }
        switch ask {
        // #308 (Codex check of 414): an ask that would read nothing (a load in flight or under a minute old) does not use
        // up the minute either, so a boundary just after it is read at once.
        // Codex check of 416: the load is started here, not in a later task, so the ask is charged only when it read.
        case .stale:
            let load = browse.startRecordingsLoadIfStale(maxAge: StartOverRefresh.minimumGap)
            if load == nil { startOverRefresh.declined() }
            return load
        // Codex check of 410: the ordinary shared load, or nothing yet (an older one in flight); no task of its own.
        // #308: nothing started: the minute is not used up (the player's clock asks again within a second).
        case .since(let boundary):
            let load = browse.loadRecordings(beganSince: boundary)
            if load == nil { startOverRefresh.declined() }
            return load
        }
    }
}
