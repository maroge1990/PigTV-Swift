import GuideCore
import PigBase
import PigState
import PlayerCore
import SportCore
#if os(tvOS)
import SwiftUI
import AVFoundation

// A4.3: recordings play in a player built from the live player's parts (PlayerLayerView, BlankButtonStyle), replacing
// AVPlayerViewController, so the TV has one player. The model (lifecycle, resume, break markers, tracks, previews) is
// RecordingPlayerModel. App 1.3.0 (maroge1990/PigTV#378, SPEC §2, §4): the info card on glass (sport and general
// versions), Apple's transport with the thumbnails over the knob, and the floating pills on clear glass (K13).
//
// Remote map (SPEC §6)
//   Nothing on screen: Select → Back to (8 s after Go to live), else Skip break while in a break, else info
//                      Up/Down → info · click Left/Right → ±10 s · hold → scan 2×, presses cycle 3×, 4× ·
//                      Play/Pause → pause (the strip shows) or play · Back → close
//   Paused:            swipe the touch surface → scrub (the thumbnail rides over the knob); Play/Pause or Select plays
//                      from there; Back returns to where it was
//   Scanning:          Play/Pause, Select or Back → play from where the scan is
//   Info shown:        two lines (`PlayerButtons`, `PlayerCursor`): the card's round row ([Skip break] Pause, Auto-skip,
//                      Audio & subtitles when the file has a choice [Go to live]; item 30: Skip break joins at the left
//                      only in a break, Go to live at the right end in red) and the progress bar under it, the whole
//                      card wide. 1.4.1 (R2): it opens on the bar, where Left/Right, hold, swipe, Play/Pause and Back are
//                      the transport's, as with nothing on screen, and Select is Play/Pause, or Skip break in a break.
//                      Up → the row (on Pause) · Down from the row → the bar. On the row: Left/Right → choose · Select →
//                      run it. Up from the row, Down from the bar, Back → hide
//                      #335: Go to live, red, while a recording still being made plays more than 30 s short of its live point
// Overlays hide themselves after a few idle seconds (not while paused).

private enum RecordingChrome: Equatable { case hidden, scrub, info, tracks }

struct RecordingPlayerView: View {
    let model: RecordingPlayerModel
    let close: () -> Void
    @State private var chrome: RecordingChrome = .info
    /// Where the remote is in the row and on the progress row (#58).
    @State private var cursor = PlayerCursor()
    @State private var lastInput = Date()
    /// #378: Apple's transport (clicks, scans, scrubbing).
    @State private var transport = PlayerTransport()
    /// Where a scan is (it runs ahead of the seeks it asks for).
    @State private var scanAt: Double?
    /// A swipe on the card's bar paused the play to scrub it: Back plays on.
    @State private var pausedToScrub = false
    /// When the paused picture last followed a scrub (no previews yet: the picture is the preview).
    @State private var previewedAt = Date.distantPast
    @State private var trackCursor = 0
    @FocusState private var focused: Bool
    @Environment(\.pigRecordingSport) private var sport

    /// #58 option B: Pause, Auto-skip and Audio & subtitles in the row; item 30: Skip break joins it at the left and Go to
    /// live (#335: red, never the first selection) at its right end; the progress row holds the bar alone.
    private var buttons: PlayerButtons {
        PlayerButtons.recording(inBreak: model.inBreak != nil, hasBreaks: !model.breaks.isEmpty, canGoLive: model.canGoLive,
                                tracks: model.hasTrackChoice).joinedRow(holdingGoLive: model.holdsGoLive)
    }
    private var allTracks: [PlaybackModel.MediaTrack] { model.audioTracks + model.subtitleTracks }

    var body: some View {
        // Drawn only inside the once-a-second timeline: read here too, so a change is drawn at once.
        let _ = (model.autoSkip, model.goLiveUndo, model.audioTracks, model.subtitleTracks)
        Button(action: select) {
            ZStack {
                PlayerLayerView(player: model.player, criteria: model.displayCriteria).ignoresSafeArea()
                PlayerRemoteInput(enabled: focused && transportOwnsArrows, panEnabled: swipes && !transport.scanning && transportOwnsArrows,
                                  click: click, hold: hold, pan: pan)
                    .frame(width: 0, height: 0)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    PlayerChromeLayer {
                        // #335: for 8 s after Go to live the way back takes the pill's place (and Select).
                        if chrome == .hidden, let undo = model.goLiveUndo {
                            PlayerFloatingPill(label: RecordingGoLive.backLabel(undo),
                                               identifier: "recording.goLiveUndo")
                        } else if chrome == .hidden, model.inBreak != nil {
                            PlayerFloatingPill(label: PlayerButtonText.skipBreak,
                                               identifier: "recording.skipBreak")
                        }
                        if chrome == .info { infoCard(timeline: model.timeline()) }
                        if chrome == .scrub { scrubStrip(timeline: model.timeline()) }
                        if chrome == .tracks {
                            PlayerTracksCard(audio: model.audioTracks, subtitles: model.subtitleTracks,
                                             highlighted: allTracks.indices.contains(trackCursor) ? allTracks[trackCursor].id : nil)
                        }
                    }
                    .onChange(of: context.date) { _, now in
                        settle() // Go to live comes and goes with the playhead (no publish of its own)
                        autoHide(now)
                    }
                }
                .pigAnimation(value: chrome)
            }
        }
        .buttonStyle(BlankButtonStyle())
        #if DEBUG
        .accessibilityIdentifier("review.recordingPlayer")
        .accessibilityValue("\(chrome); \(PlayerCursor.describe(cursor, buttons)); paused=\(model.paused); autoSkip=\(model.autoSkip); at=\(Int(model.timeline()?.elapsed ?? 0)); break=\(model.inBreak?.id ?? -1); track=\(trackCursor)")
        #endif
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
        .focused($focused)
        .onAppear { focused = true; cursor.open(in: buttons, onTrack: true) }
        // #378: a scan steps the picture every `PlayerTransport.tick` until it ends.
        .task(id: transport.scanning) {
            while transport.scanning, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(PlayerTransport.tick))
                guard transport.scanning, let bounds = model.transportBounds(current: scanAt) else { continue }
                apply(transport.tick(in: bounds))
            }
        }
        .onMoveCommand(perform: move)
        .onPlayPauseCommand(perform: togglePause)
        .onExitCommand(perform: back)
        .onChange(of: model.inBreak?.id) { _, id in
            // Entering a break with the info shown: Skip break, at the row's left, is selected. On the bar the remote
            // stays there: Left/Right are seeking, and Select skips the break already.
            if id != nil, chrome == .info, !onBar { cursor.select(.skipBreak, in: buttons) } else { settle() }
        }
    }

    // MARK: Remote

    private func touch() { lastInput = Date() }

    /// The remote is on the open card's progress bar (R2).
    private var onBar: Bool { chrome == .info && cursor.line == .track }

    /// The info opens on the progress bar (R2); already open, it stays where it is.
    private func showInfo() {
        if chrome != .info { cursor.open(in: buttons, onTrack: true) }
        chrome = .info
    }

    private func settle() {
        let settled = cursor.settled(in: buttons)
        if settled != cursor { cursor = settled }
    }

    private func move(_ direction: MoveCommandDirection) {
        touch()
        // The transport owns the remote while it scans or scrubs (Play/Pause, Select and Back end it).
        if transport.scanning || transport.scrubbing { return }
        switch (chrome, direction) {
        case (.hidden, .up), (.hidden, .down), (.scrub, .up), (.scrub, .down):
            // A recording has no switcher: Up and Down open its info.
            if PlayerRemoteMap.vertical(up: direction == .up, hasSwitcher: false, canSwitch: false) == .info { showInfo() }
        case (.hidden, _), (.scrub, _):
            break // Left/Right: a click or a hold, read by `PlayerRemoteInput`
        case (.info, _):
            guard let move = PlayerCursor.Move(direction) else { return }
            if !cursor.move(move, in: buttons) { chrome = .hidden }
        case (.tracks, .up):
            if !allTracks.isEmpty { trackCursor = (trackCursor - 1 + allTracks.count) % allTracks.count }
        case (.tracks, .down):
            if !allTracks.isEmpty { trackCursor = (trackCursor + 1) % allTracks.count }
        case (.tracks, _):
            break
        }
    }

    private func select() {
        touch()
        if let effect = transport.select() { apply(effect); return }
        switch chrome {
        case .hidden:
            if model.goLiveUndo != nil { model.undoGoLive() }
            else if model.inBreak != nil { model.skipBreak() } else { showInfo() }
        case .scrub:
            showInfo()
        case .info where onBar:
            if model.inBreak != nil { model.skipBreak() } else { model.togglePause() }
        case .info:
            guard let item = cursor.current(in: buttons) else { return }
            run(item)
        case .tracks:
            // Apply the track but keep the card open so audio and subtitles can both be set; Back closes it.
            guard allTracks.indices.contains(trackCursor) else { return }
            model.selectTrack(allTracks[trackCursor].id)
        }
    }

    private func back() {
        touch()
        if let effect = transport.back() { apply(effect); return }
        if chrome == .hidden { close() } else { chrome = .hidden }
    }

    /// The remote's Play/Pause: plays from a scan or a scrub; otherwise pauses (the strip shows, as Apple's player) or
    /// plays. With the info or Audio & subtitles open it stays open.
    private func togglePause() {
        touch()
        if let effect = transport.playPause() { apply(effect); return }
        model.togglePause()
        if chrome == .hidden || chrome == .scrub { chrome = .scrub }
    }

    private func run(_ item: PlayerButton) {
        switch item {
        case .skipBreak:
            model.skipBreak()
            settle() // the nearest button left in the row (Pause)
        case .playPause: model.togglePause()
        case .autoSkip: model.autoSkip.toggle()
        case .tracks:
            trackCursor = max(0, allTracks.firstIndex { $0.selected } ?? 0)
            chrome = .tracks
        case .goLive:
            model.goLive()
            chrome = .hidden
        case .startOver, .favourite, .record, .quality, .lastChannel, .syncMarker:
            break // not a recording's
        }
    }

    private func autoHide(_ now: Date) {
        let limit: TimeInterval = chrome == .scrub ? 4 : chrome == .tracks ? 8 : 6
        if chrome != .hidden, !model.paused, !transport.scanning, now.timeIntervalSince(lastInput) > limit { chrome = .hidden }
    }

    // MARK: Transport (#378)

    /// The transport acts with nothing open, the strip showing, or the card's progress bar focused; elsewhere Left/Right
    /// move a cursor.
    private var transportOwnsArrows: Bool { chrome == .hidden || chrome == .scrub || onBar }

    private var swipes: Bool { PlayerTransport.swipes(paused: model.paused, onBar: onBar) }

    private func click(_ forward: Bool) {
        guard transportOwnsArrows, let bounds = model.transportBounds(current: scanAt) else { return }
        touch()
        apply(transport.click(forward: forward, in: bounds))
    }

    private func hold(_ forward: Bool) {
        guard transportOwnsArrows, let bounds = model.transportBounds(current: scanAt) else { return }
        touch()
        apply(transport.hold(forward: forward, in: bounds))
    }

    private func pan(_ dx: Double, _ velocity: Double, _ fresh: Bool) -> Bool {
        guard fresh || transport.scrubbing, swipes, transportOwnsArrows, let bounds = model.transportBounds() else { return false }
        touch()
        if !transport.scrubbing { pausedToScrub = !model.paused }
        if !model.paused { model.pause() }
        apply(transport.pan(dx: dx, velocity: velocity, fresh: fresh, in: bounds))
        return transport.scrubbing
    }

    private func apply(_ effect: PlayerTransport.Effect) {
        switch effect {
        case .none:
            return
        case .seek(let time):
            if transport.scanning { scanAt = time }
            model.seek(toTime: time, exact: !transport.scanning)
        case .startScan:
            scanAt = model.timeline()?.elapsed
            model.pause()
        case .endScan:
            if let scanAt { model.seek(toTime: scanAt) }
            scanAt = nil
            model.play()
        case .reachedEnd(_, let time):
            scanAt = nil
            model.seek(toTime: time)
            model.play()
        case .preview(let time):
            // With previews the thumbnail rides over the knob and the picture stays; without (not ready yet, a
            // recording still being made) the paused picture follows the knob, a few times a second.
            if model.thumbnails?.manifest == nil {
                let now = Date()
                if now.timeIntervalSince(previewedAt) >= PlayerTransport.tick {
                    previewedAt = now
                    model.seek(toTime: time, exact: false)
                }
            }
        case .commit(let time):
            model.seek(toTime: time)
            model.play()
        case .cancel(let origin):
            model.seek(toTime: origin, back: true)
            if pausedToScrub { model.play() }
        }
        model.transportActive = transport.scanning || transport.scrubbing
        if !onBar { chrome = .scrub } // the card's own bar shows it
    }

    // MARK: Info card (P-D5)

    private func icon(_ item: PlayerButton) -> String {
        switch item {
        case .playPause: return model.paused ? "play.fill" : "pause.fill"
        case .autoSkip: return PlayerButtonText.autoSkipIcon(on: model.autoSkip)
        case .goLive: return RecordingGoLive.icon
        default: return PlayerButtonText.icon(item)
        }
    }

    private func label(_ item: PlayerButton) -> String {
        switch item {
        case .playPause: return model.paused ? "Play" : "Pause"
        case .autoSkip: return PlayerButtonText.autoSkipShort
        case .goLive: return RecordingGoLive.label
        default: return PlayerButtonText.label(item)
        }
    }

    @ViewBuilder private func infoCard(timeline: RecordingTimeline?) -> some View {
        let shown = buttons
        let at = cursor.settled(in: shown)
        let end = timeline?.end ?? 0
        let moving = transport.scanning || transport.scrubbing
        let knob = transport.target ?? scanAt ?? timeline?.elapsed ?? 0
        let fraction = end > 0 ? min(1, max(0, knob / end)) : 0
        PlayerInfoCard(buttons: shown.row.map { (icon($0), label($0)) }, selected: at.line == .row ? at.index : nil,
                       tones: shown.row.map { tone($0) }, trailingGap: shown.trailingGap) {
            lead(buttons: shown.rowCells)
        } progress: {
            PlayerRecordingProgress(elapsed: RecordingTimeline.clock(knob),
                                    remaining: timeline == nil ? "" : "−" + RecordingTimeline.clock(max(0, end - knob)),
                                    fraction: fraction, breaks: breakFractions(timeline), focused: at.line == .track)
        }
        if moving {
            // The thumbnail rides above the knob, over the card's top edge so it covers none of the card's words; the
            // strip's speed ("2×") goes with the time.
            let grid = PlayerInfoGrid.self
            PlayerThumbnailReader(store: model.thumbnails, time: knob) { thumbnail in
                PlayerScrubPreview(thumbnail: thumbnail,
                                   time: [transport.rateText, RecordingTimeline.clock(knob)].compactMap { $0 }.joined(separator: " · "),
                                   bottom: grid.card.minY - PigSpacing.s,
                                   left: PlayerScrubLayout.previewLeft(fraction: fraction, track: grid.recordingBar,
                                                                       within: grid.card))
            }
        }
    }

    /// Item 30: Skip break's icon is the break colour (amber) at rest; Go to live is red glass (#335).
    private func tone(_ item: PlayerButton) -> PlayerCardButton.Tone {
        switch item {
        case .skipBreak: return .warning
        case .goLive: return .danger
        default: return .plain
        }
    }

    /// The card's left part, ending at least 56 before a row of `count` buttons (item 30: it narrows as the row grows).
    @ViewBuilder private func lead(buttons count: Int) -> some View {
        let recording = model.recording
        if let card = RecordingSportCard.make(recording, context: sport()) {
            PlayerRecordingSportLead(home: PlayerCardTeam(name: card.home.name, logo: card.home.logo),
                                     away: PlayerCardTeam(name: card.away.name, logo: card.away.logo),
                                     league: card.league, client: model.artworkClient, score: card.score,
                                     caption: card.caption, grey: card.grey,
                                     end: PlayerInfoGrid.recordingLeadEnd(buttons: count))
        } else {
            PlayerGeneralLead(artwork: recording.image, logo: recording.channel_logo,
                              channelName: recording.channel_name ?? "Recording", client: model.artworkClient,
                              title: recording.title, episode: nil, description: nil,
                              column: PlayerInfoGrid.recordingTextColumn(buttons: count)) {
                HStack(spacing: PigSpacing.s) {
                    Text(recording.channel_name ?? "Recording")
                    if let date = recording.started {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).pigFigures()
                    }
                }
                .font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1)
            }
        }
    }

    /// The breaks as fractions of the recording, for the marks on the bar.
    private func breakFractions(_ timeline: RecordingTimeline?) -> [ClosedRange<Double>] {
        guard let end = timeline?.end, end > 0 else { return [] }
        return model.breaks.filter(\.valid).compactMap { marker in
            let start = min(1, max(0, marker.startMs / 1000 / end)), stop = min(1, max(0, marker.endMs / 1000 / end))
            return stop > start ? start...stop : nil
        }
    }

    // MARK: Scrub strip (SPEC §4)

    private func scrubStrip(timeline: RecordingTimeline?) -> some View {
        let knob = transport.target ?? scanAt ?? timeline?.elapsed ?? 0
        let end = timeline?.end ?? 0
        let fraction = end > 0 ? min(1, max(0, knob / end)) : 0
        let glyph: String
        if let forward = transport.scanForward { glyph = forward ? "forward.fill" : "backward.fill" }
        else { glyph = model.paused ? "pause.fill" : "play.fill" }
        let moving = transport.scanning || transport.scrubbing
        return PlayerThumbnailReader(store: model.thumbnails, time: moving ? knob : nil) { thumbnail in
            PlayerScrubStrip(glyph: glyph, rate: transport.rateText, leading: RecordingTimeline.clock(knob),
                             trailing: "−" + RecordingTimeline.clock(max(0, end - knob)), fraction: fraction,
                             breaks: breakFractions(timeline), thumbnail: thumbnail,
                             knobTime: moving ? RecordingTimeline.clock(knob) : nil)
        }
    }
}

/// The preview at `time` from a recording's thumbnail store, redrawn as its sheets arrive; nil without one.
private struct PlayerThumbnailReader<Content: View>: View {
    let store: PlayerThumbnailStore?
    let time: Double?
    @ViewBuilder let content: (UIImage?) -> Content

    var body: some View {
        if let store { Observed(store: store, time: time, content: content) } else { content(nil) }
    }

    private struct Observed: View {
        let store: PlayerThumbnailStore
        let time: Double?
        let content: (UIImage?) -> Content
        var body: some View {
            let _ = store.revision
            content(time.flatMap { store.image(at: $0) })
        }
    }
}
#endif
