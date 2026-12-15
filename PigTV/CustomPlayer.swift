#if os(tvOS)
import SwiftUI
import AVFoundation
import AVKit

// PigTV-owned live player (roadmap R07/R08). AVKit's controls are replaced by our own chrome, and every Siri Remote press
// is handled here. The only live player on Apple TV; the AVKit fallback was retired in build 13.
// App 1.3.0 (maroge1990/PigTV#378, player review SPEC P-D1..P-D7): every surface is Liquid Glass over the picture, the info
// card has one grid (sport and general versions), switching is a three-row stack bottom-left, and the transport is
// Apple's (`PlayerTransport`, `PlayerRemoteInput`).
//
// Remote map (SPEC §6)
//   Nothing on screen: Select → info · Up → the switcher (K20: nothing when there is nowhere to go) · Down → info
//                      (`PlayerRemoteMap.downOpensInfo`) · click Left/Right → ±10 s · hold → scan 2×, presses cycle
//                      3×, 4× · Play/Pause → pause (the strip shows) or play · Back → guide
//   Paused:            swipe the touch surface → scrub (the knob moves, the picture follows); Play/Pause or Select
//                      plays from there; Back returns to where it was
//   Scanning:          Play/Pause, Select or Back → play from where the scan is
//   Info shown:        two lines of buttons (#58 option B, `PlayerButtons`, `PlayerCursor`): the card's row (Pause,
//                      Audio & subtitles, Favourite, Record, Last channel, Labs' sync marker) and the progress row
//                      (Start over in the Live slot when a recording of the programme on now exists, #308; Go to live
//                      in the Next slot when behind or paused). It opens on the row's first button. Left/Right → choose
//                      in the line · Select → run it · Down → the progress row when it has a button · Up → back to
//                      the row · Up from the row, Down from the progress row, Back → hide. 1.12.0 (item 5, Q9 C): a
//                      play from Sport's card has Pause, Record, Quality, Audio & subtitles, Last channel (no Favourite)
//                      and no Next; Select on Quality opens the game's feeds above it (Up/Down, Select plays one and
//                      keeps it for the game, Back returns to the card)
//   Switcher:          Up/Down → move the rows past the cursor · Select → switch · Back → close. A play from Sport: two
//                      sections, Live games and This game (the game's other channels), Left/Right push between them.
//                      L4: Live games leaves out the game playing and opens on the game next to it in list order
// Overlays hide themselves after a few idle seconds (not while paused).

enum PlayerChrome: Equatable {
    /// `channels`: the switcher (its name kept for the UI tests' accessibility value). `quality` (1.12.0, item 5): the
    /// live sport card with its Quality list open above it.
    case hidden, info, channels, tracks, scrub, quality
}

struct CustomPlayerView: View {
    /// The switcher's rows: `PlayerSwitcherLayout.rowWidth`.
    static let channelListWidth: CGFloat = PlayerSwitcherLayout.rowWidth
    @ObservedObject var playback: PlaybackModel
    let app: AppModel
    let exit: () -> Void
    @State private var chrome: PlayerChrome = .info
    /// Where the remote is in the row and on the progress row (#58).
    @State private var buttonCursor = PlayerCursor()
    /// The switcher's row, and how the rows move to it (1.4.1, R1).
    @State private var cursor = 0
    /// 1.6.1 (A5): the Live games section's rows by id, as the switcher last drew or placed them; Select reads its row
    /// from these, then finds that game in the list read at the press (Codex round 1: never from the fresh list).
    @State private var drawnGames: [String] = []
    @State private var conveyor = PlayerConveyor(at: 0)
    @State private var paused = false
    @State private var lastInput = Date()
    @State private var notice: String?
    @State private var favourite = false
    @State private var busy = false
    /// #378: Apple's transport (clicks, scans, scrubbing).
    @State private var transport = PlayerTransport()
    /// Where a scan is (it runs ahead of the seeks it asks for).
    @State private var scanAt: Double?
    /// The transport's upper bound when its scan or scrub began (`PlayerTransport.Bounds.live`), until it ends.
    @State private var transportCeiling: Double?
    /// When the paused picture last followed a scrub (live has no thumbnails: the picture is the preview).
    @State private var previewedAt = Date.distantPast
    /// The last section change went right (the switcher's push).
    @State private var pushForward = true
    /// 1.12.0 (item 5): the remote's row in the Quality list.
    @State private var qualityCursor = 0
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // A4.2: Labs → Stream info overlay.
    @AppStorage(Labs.streamInfo) private var showsStreamInfo = false
    // #268: Labs → Sync marker button.
    @AppStorage(Labs.syncMarker) private var syncMarker = false

    private var browse: BrowseModel? { app.browse }
    private var channels: [Channel] { app.playerChannels }
    /// #334: the switcher holds the live games (a play from Sport).
    private var gamesMode: Bool { app.playerShowsGames && browse != nil }
    /// The live games as they are now, the one playing included (read at a press; the switcher itself observes the models).
    private var allGames: [PlayerGame] {
        guard let browse else { return [] }
        return PlayerGames.current(front: browse.sportFront, preferences: browse.f1Page)
    }
    /// L4: the Live games section's rows: every live game but the one playing.
    private var gameRows: [PlayerGame] {
        let games = allGames
        return PlayerGames.switcherGames(games, playing: playingGame(in: games))
    }
    private func playingGame(in games: [PlayerGame]) -> Int? {
        PlayerGames.playing(games, eventID: app.sportPlay?.eventID, channelID: playback.channel.id)
    }
    /// #348: the game's own channels, the This game section.
    private var gameChannels: [Channel] { gamesMode ? app.playerGameChannels : [] }
    /// Which of a play from Sport's two sections is open (Left/Right switches).
    @State private var listSection: PlayerListSection = .liveGames
    /// How many rows the open section has.
    private var listCount: Int {
        guard gamesMode else { return channels.count }
        return listSection == .otherChannels ? gameChannels.count : gameRows.count
    }
    /// 1.12.0 (item 5, Q9 C): the game's feeds, the Quality list's rows (#348's channels of the game, best first; the one
    /// playing listed first when a fallback put it outside them).
    private var qualityFeeds: [Channel] {
        PlayerQualityList.feeds(app.playerGameChannels, playing: playback.channel) { $0.id }
    }
    /// The switcher's rows by id, as it draws them.
    private struct OpenList: Equatable {
        let section: PlayerListSection?
        let ids: [String]
    }
    /// The drawn list changed: the cursor follows its item. Asked where the list is drawn: the live games are observed by
    /// `PlayerGamesReader`, not by this view (Codex 1.4.1 fix check).
    private func listChanged(from old: OpenList, to new: OpenList) {
        guard old.section == new.section else { return }
        let row = PlayerSwitcherStack.follow(cursor, from: old.ids, to: new.ids)
        if row != cursor { placeCursor(row) }
        if new.section == .liveGames { drawnGames = new.ids }
    }
    /// 1.6.1 (A5): the Live games rows as they are when the switcher opens or its section changes.
    private func noteDrawnGames() {
        drawnGames = gamesMode && listSection == .liveGames ? gameRows.map(\.id) : []
    }
    // #58 option B: Start over (#308) and Go to live (only when behind or paused) on the progress row, the rest in the row.
    // 1.12.0 (item 5, T5; Q9 C): a play from Sport has the live sport card's row (Quality, no Favourite).
    private func buttons(at now: Date = Date()) -> PlayerButtons {
        let startOver = startOverRecording(at: now) != nil, goLive = playback.behindLive || paused
        let lastChannel = app.previousChannel.map { $0.id != playback.channel.id } ?? false
        if gamesMode {
            return PlayerButtons.liveSport(startOver: startOver, goLive: goLive, tracks: playback.hasTrackChoice,
                                           lastChannel: lastChannel, syncMarker: syncMarker)
        }
        return PlayerButtons.live(startOver: startOver, goLive: goLive, tracks: playback.hasTrackChoice,
                                  lastChannel: lastChannel, syncMarker: syncMarker)
    }
    /// #308: the recording being made of the programme on this channel now, when it can be watched from its start.
    private func startOverRecording(at now: Date) -> Recording? {
        browse?.startOverRecording(channel: playback.channel, at: now)
    }
    @State private var trackCursor = 0
    private var allTracks: [PlaybackModel.MediaTrack] { playback.audioTracks + playback.subtitleTracks }

    var body: some View {
        // A Button owns the primary (Select) action: on tvOS this fires on the first click, where `.onTapGesture` needed
        // a second press and felt slow. Held and swiped presses are read in UIKit (`PlayerRemoteInput`).
        Button(action: select) {
            ZStack {
                PlayerLayerView(player: playback.player, criteria: playback.displayCriteria, mode: playback.displayCriteriaMode,
                                play: playback.id).ignoresSafeArea()
                PlayerRemoteInput(enabled: focused && transportOwnsArrows, panEnabled: paused && !transport.scanning && (chrome == .hidden || chrome == .scrub),
                                  click: click, hold: hold, pan: pan)
                    .frame(width: 0, height: 0)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    PlayerChromeLayer {
                        // 1.12.0 (item 5): the card stays under its open Quality list.
                        if chrome == .info || chrome == .quality { infoCard(now: context.date) }
                        if chrome == .quality { qualityList() }
                        if chrome == .channels { switcher(now: context.date) }
                        if chrome == .tracks {
                            PlayerTracksCard(audio: playback.audioTracks, subtitles: playback.subtitleTracks,
                                             highlighted: allTracks.indices.contains(trackCursor) ? allTracks[trackCursor].id : nil)
                        }
                        if chrome == .scrub { scrubStrip(now: context.date) }
                        if let notice { PlayerNotice(text: notice) }
                    }
                    .pigAnimation(value: notice)
                    .onChange(of: context.date) { _, now in
                        settle(now) // Start over and Go to live come and go with the clock and the playhead
                        playback.refreshStartOverIfDue(browse: browse, at: now, infoOpened: false) // a programme boundary
                        autoHide(now)
                    }
                }
            }
        }
        .buttonStyle(BlankButtonStyle())
        #if DEBUG
        .accessibilityIdentifier("review.livePlayer")
        .accessibilityValue("\(chrome); \(PlayerCursor.describe(buttonCursor, buttons())); row=\(buttons().row.map(\.rawValue).joined(separator: ",")); track=\(trackCursor); channel=\(cursor); section=\(listSection == .liveGames ? "liveGames" : "otherChannels"); quality=\(qualityCursor); playing=\(playback.channel.id); selected=\(allTracks.filter { $0.selected }.map(\.id).joined(separator: ","))")
        #endif
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
        .focused($focused)
        .onAppear {
            focused = true
            buttonCursor.open(in: buttons())
            playback.refreshStartOverIfDue(browse: browse, infoOpened: true)
            favourite = browse?.isFavourite(playback.channel) ?? false
            placeCursor(channels.firstIndex { $0.id == playback.channel.id } ?? 0)
        }
        // #132: the tuning card held focus until the first picture.
        .onChange(of: playback.hasPlayed) { _, played in if played { focused = true } }
        .task(id: playback.ready) { if playback.ready { await playback.loadTracks() } }
        // A new play (a channel or game switched) starts with the transport at rest.
        .onChange(of: playback.id) { _, _ in transport.reset(); scanAt = nil; transportCeiling = nil }
        // #378: a scan steps the picture every `PlayerTransport.tick` until it ends.
        .task(id: transport.scanning) {
            while transport.scanning, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(PlayerTransport.tick))
                guard transport.scanning, let bounds = liveBounds() else { continue }
                apply(transport.tick(in: bounds))
            }
        }
        // #334: a game picked from the switcher that is no longer on air.
        .onChange(of: app.playerNotice) { _, text in
            guard let text else { return }
            notice = text
            touch()
            app.playerNotice = nil
        }
        // #334: the live games are read again when a play from Sport begins (the Sport pages rest under the player),
        // and kept fresh while the switcher is open.
        .task(id: app.sportPlay) {
            guard gamesMode, let browse else { return }
            await browse.sportFront.refresh(preferences: browse.f1Page)
        }
        .task(id: chrome == .channels && gamesMode) {
            guard chrome == .channels, gamesMode, let browse else { return }
            await browse.sportFront.keepFresh(preferences: browse.f1Page)
        }
        .onMoveCommand(perform: move)
        .onPlayPauseCommand(perform: togglePause)
        .onExitCommand(perform: back)
    }

    // MARK: Remote

    private func touch() { lastInput = Date() }

    /// Every chrome change goes through here: the switcher rises and falls on `PigMotion.playerRise` (P-D7; 1.4.3 item 17:
    /// at about a row's speed), the rest fades.
    private func setChrome(_ new: PlayerChrome) {
        guard new != chrome else { return }
        let stack = new == .channels || chrome == .channels
        withAnimation(stack ? PigMotion.playerRise(game: gamesMode, reduceMotion: reduceMotion) : PigMotion.standard) { chrome = new }
    }

    private func move(_ direction: MoveCommandDirection) {
        touch()
        // The transport owns the remote while it scans or scrubs (Play/Pause, Select and Back end it).
        if transport.scanning || transport.scrubbing { return }
        switch (chrome, direction) {
        case (.hidden, .up), (.hidden, .down), (.scrub, .up), (.scrub, .down):
            vertical(up: direction == .up)
        case (.hidden, _), (.scrub, _):
            break // Left/Right: a click or a hold, read by `PlayerRemoteInput`
        case (.info, _):
            guard let move = PlayerCursor.Move(direction) else { return }
            if !buttonCursor.move(move, in: buttons()) { setChrome(.hidden) }
        case (.channels, .up):
            browseRows(by: -1)
        case (.channels, .down):
            browseRows(by: 1)
        case (.channels, .left):
            switchListSection(step: -1)
        case (.channels, .right):
            switchListSection(step: 1)
        case (.channels, _):
            break
        case (.quality, .up):
            qualityCursor = PlayerQualityList.step(qualityCursor, by: -1, count: qualityFeeds.count)
        case (.quality, .down):
            // The list sits above the card: Down from its last row goes back down to the card (on Quality).
            let count = qualityFeeds.count
            if qualityCursor >= count - 1 { setChrome(.info) }
            else { qualityCursor = PlayerQualityList.step(qualityCursor, by: 1, count: count) }
        case (.quality, _):
            break
        case (.tracks, .up):
            if !allTracks.isEmpty { trackCursor = (trackCursor - 1 + allTracks.count) % allTracks.count }
        case (.tracks, .down):
            if !allTracks.isEmpty { trackCursor = (trackCursor + 1) % allTracks.count }
        case (.tracks, _):
            break
        }
    }

    /// The switcher at rest on `row` (it opens, or its section changes).
    private func placeCursor(_ row: Int) {
        cursor = row
        conveyor = PlayerConveyor(at: row)
        noteDrawnGames()
    }

    /// Up or Down in the switcher: the rows slide through the ring (R1), stopping at the list's ends.
    private func browseRows(by delta: Int) {
        let next = PlayerSwitcherStack.step(cursor, by: delta, count: listCount)
        let now = ProcessInfo.processInfo.systemUptime
        guard next != cursor else { return }
        if reduceMotion { placeCursor(next); return }
        guard conveyor.accepts(next, at: now) else { return }
        cursor = next
        conveyor.move(to: next, at: now)
    }

    /// Up or Down with nothing open (or only the strip): SPEC §6.
    private func vertical(up: Bool) {
        switch PlayerRemoteMap.vertical(up: up, hasSwitcher: true, canSwitch: canSwitch) {
        case .info: showInfo()
        case .switcher: openSwitcher()
        case .nothing: break // K20: nowhere to go, no words
        }
    }

    private var canSwitch: Bool {
        guard gamesMode else { return channels.count > 1 }
        let games = self.allGames
        return PlayerGames.openingSection(PlayerGames.sections(games, playing: playingGame(in: games),
                                                               gameChannels: gameChannels)) != nil
    }

    // MARK: Transport (#378)

    /// The transport acts only with nothing open or the strip showing; elsewhere Left/Right move a cursor.
    private var transportOwnsArrows: Bool { chrome == .hidden || chrome == .scrub }

    /// The transport's bounds now: from where a scan is, under the ceiling the scan or scrub began with.
    private func liveBounds(fromScan: Bool = true) -> PlayerTransport.Bounds? {
        playback.transportBounds(current: fromScan ? scanAt : nil, ceiling: transportCeiling)
    }

    private func click(_ forward: Bool) {
        guard transportOwnsArrows, let bounds = liveBounds() else { return }
        touch()
        transportStep(bounds) { $0.click(forward: forward, in: bounds) }
    }

    private func hold(_ forward: Bool) {
        guard transportOwnsArrows, let bounds = liveBounds() else { return }
        touch()
        transportStep(bounds) { $0.hold(forward: forward, in: bounds) }
    }

    private func pan(_ dx: Double, _ velocity: Double, _ fresh: Bool) -> Bool {
        guard paused, transportOwnsArrows, let bounds = liveBounds(fromScan: false) else { return false }
        touch()
        transportStep(bounds) { $0.pan(dx: dx, velocity: velocity, fresh: fresh, in: bounds) }
        return transport.scrubbing
    }

    /// A press of the transport: when it starts a scan or a scrub, the bounds' ceiling is kept until it ends.
    private func transportStep(_ bounds: PlayerTransport.Bounds, _ press: (inout PlayerTransport) -> PlayerTransport.Effect) {
        let effect = press(&transport)
        if transportCeiling == nil, transport.scanning || transport.scrubbing { transportCeiling = bounds.upper }
        apply(effect)
    }

    private func apply(_ effect: PlayerTransport.Effect) {
        switch effect {
        case .none:
            return
        case .seek(let time):
            if transport.scanning { scanAt = time }
            playback.seek(toTime: time, exact: !transport.scanning, ceiling: transportCeiling)
        case .startScan:
            scanAt = playback.seekWindow()?.current
            playback.player.pause()
        case .endScan:
            if let scanAt { playback.seek(toTime: scanAt, ceiling: transportCeiling) }
            scanAt = nil
            play()
        case .reachedEnd(_, let time):
            // Codex round 1: the bounded end itself (never `goToLive`, which would pull a play nearer the edge back).
            scanAt = nil
            playback.seek(toTime: time, ceiling: transportCeiling)
            play()
        case .preview(let time):
            // No thumbnails on live TV: the paused picture follows the knob, a few times a second.
            let now = Date()
            if now.timeIntervalSince(previewedAt) >= PlayerTransport.tick {
                previewedAt = now
                playback.seek(toTime: time, exact: false, ceiling: transportCeiling)
            }
        case .commit(let time):
            playback.seek(toTime: time, ceiling: transportCeiling)
            play()
        case .cancel(let origin):
            playback.seek(toTime: origin, ceiling: transportCeiling)
        }
        if !transport.scanning, !transport.scrubbing { transportCeiling = nil }
        setChrome(.scrub)
    }

    private func play() {
        playback.player.play()
        paused = false
    }

    // MARK: Select, Play/Pause, Back

    private func select() {
        touch()
        if let effect = transport.select() { apply(effect); return }
        switch chrome {
        case .hidden, .scrub:
            showInfo()
        case .info:
            guard let item = buttonCursor.current(in: buttons()) else { return }
            run(item)
        case .channels:
            let liveGames = gamesMode && listSection == .liveGames
            // 1.6.1 (A5, Codex round 1): the Live games row is judged on the rows as drawn, not on a list read since
            cursor = conveyor.chosen(at: ProcessInfo.processInfo.systemUptime, count: liveGames ? drawnGames.count : listCount)
            if gamesMode {
                if listSection == .otherChannels {
                    let gameChannels = self.gameChannels
                    guard gameChannels.indices.contains(cursor) else { return }
                    // #348: another channel of the game playing (This game, inside the player).
                    let target = gameChannels[cursor]
                    setChrome(.hidden)
                    if target.id != playback.channel.id { app.switchPlayback(to: target) }
                    return
                }
                let games = self.allGames
                let playing = playingGame(in: games)
                let rows = PlayerGames.switcherGames(games, playing: playing)
                // 1.6.1 (A5): the game highlighted, by id, in the list as read now (a game above it may have ended)
                // Codex fix check: only a row the switcher drew plays (an empty drawn list plays nothing)
                guard drawnGames.indices.contains(cursor),
                      let index = PlayerSwitcherStack.chosen(cursor: cursor, highlighted: drawnGames[cursor],
                                                             in: rows.map(\.id)) else { return }
                setChrome(.hidden)
                // #334: the game on its preferred channel, no picker; the switcher stays the live games. L4: the rows
                // never hold the game playing, but a list read since may have made a drawn row the one playing.
                if rows[index].id != playing.map({ games[$0].id }) { app.playSportGame(rows[index]) }
                return
            }
            guard channels.indices.contains(cursor) else { return }
            let target = channels[cursor]
            setChrome(.hidden)
            // Browsing never resolved media; only this choice switches, via the existing release-before-switch path.
            if target.id != playback.channel.id { app.switchPlayback(to: target) }
        case .tracks:
            // Apply the track but keep the card open so audio and subtitles can both be set; Back closes it.
            guard allTracks.indices.contains(trackCursor) else { return }
            playback.selectTrack(allTracks[trackCursor].id)
        case .quality:
            chooseFeed()
        }
    }

    /// 1.12.0 (item 5; Q7 B, Q9 C): Select in the Quality list. Another feed plays (#348's switch, as This game's was)
    /// and is kept for the game (`AppModel.chosenFeeds`, read by `SportFeeds.pick`), so Select on the game plays it next
    /// time; the feed playing just closes the list.
    private func chooseFeed() {
        let feeds = qualityFeeds
        guard feeds.indices.contains(qualityCursor) else { return }
        let target = feeds[qualityCursor]
        guard target.id != playback.channel.id else { setChrome(.info); return }
        PlayerQualityList.keep(target.id, forEvents: playingGameIDs(), in: &app.chosenFeeds)
        setChrome(.hidden)
        app.switchPlayback(to: target)
    }

    /// Every id the game playing is known by: the play's event id, the Sport front game's and its event's.
    private func playingGameIDs() -> [String] {
        var ids = [app.sportPlay?.eventID].compactMap { $0 }
        let games = allGames
        if let at = playingGame(in: games) {
            ids.append(games[at].id)
            if let event = SportFrontText.event(games[at].game)?.id { ids.append(event) }
        }
        return ids
    }

    private func back() {
        touch()
        if let effect = transport.back() { apply(effect); return }
        switch chrome {
        case .hidden: exit()
        case .quality: setChrome(.info) // back to the card, on Quality
        default: setChrome(.hidden)
        }
    }

    /// Opens the switcher one row above the one playing (K4). #334: for a play from Sport, the Live games section on the
    /// game next to the one playing (L4), else This game, when no other game is live, else not at all (K20).
    private func openSwitcher() {
        if gamesMode {
            let games = self.allGames
            let playing = playingGame(in: games)
            let gameChannels = self.gameChannels
            let available = PlayerGames.sections(games, playing: playing, gameChannels: gameChannels)
            guard let section = PlayerGames.openingSection(available) else { return }
            listSection = section
            placeCursor(openingRow(section: section, games: games, playing: playing, gameChannels: gameChannels))
        } else {
            placeCursor(PlayerSwitcherStack.openingRow(playing: channels.firstIndex { $0.id == playback.channel.id },
                                                       count: channels.count))
        }
        setChrome(.channels)
    }

    /// This game: one row above the channel playing (K4). Live games (L4): the game next to the one playing in list order
    /// (the list leaves the one playing out).
    private func openingRow(section: PlayerListSection, games: [PlayerGame], playing: Int?, gameChannels: [Channel]) -> Int {
        if section == .liveGames {
            return PlayerGames.switcherOpeningRow(playing: playing,
                                                  count: PlayerGames.switcherGames(games, playing: playing).count)
        }
        let row = PlayerGames.openingRow(section: section, gameChannels: gameChannels, playingChannel: playback.channel.id,
                                         playingGame: playing)
        let playingRow = gameChannels.firstIndex { $0.id == playback.channel.id }
        return playingRow == nil ? row : PlayerSwitcherStack.openingRow(playing: playingRow, count: gameChannels.count)
    }

    /// Left/Right in a play from Sport's switcher: the section that way, one row above its row playing; the rows push
    /// sideways under still pills (P-D7).
    private func switchListSection(step: Int) {
        guard gamesMode else { return }
        let games = self.allGames
        let playing = playingGame(in: games)
        let gameChannels = self.gameChannels
        let available = PlayerGames.sections(games, playing: playing, gameChannels: gameChannels)
        guard let next = PlayerGames.neighbour(of: listSection, step: step, in: available) else { return }
        pushForward = step > 0
        withAnimation(PigMotion.playerStack(reduceMotion: reduceMotion)) {
            listSection = next
            placeCursor(openingRow(section: next, games: games, playing: playing, gameChannels: gameChannels))
        }
    }

    /// The remote's Play/Pause: plays from a scan or a scrub; otherwise pauses (the strip shows, as Apple's player) or
    /// plays. With the info or a panel open it stays open.
    private func togglePause() {
        touch()
        if let effect = transport.playPause() { apply(effect); return }
        pauseOrPlay()
        if chrome == .hidden || chrome == .scrub { setChrome(.scrub) }
    }

    private func pauseOrPlay() {
        if playback.player.rate == 0 { play() }
        else { playback.player.pause(); paused = true }
    }

    /// The info opens on the row's first button (#335: never Go to live); already open, it stays where it is.
    private func showInfo() {
        if chrome != .info {
            buttonCursor.open(in: buttons())
            playback.refreshStartOverIfDue(browse: browse, infoOpened: true) // Codex review of 406
        }
        setChrome(.info)
    }

    private func settle(_ now: Date = Date()) {
        let settled = buttonCursor.settled(in: buttons(at: now))
        if settled != buttonCursor { buttonCursor = settled }
    }

    private func autoHide(_ now: Date) {
        let limit: TimeInterval = chrome == .channels || chrome == .tracks || chrome == .quality ? 8 : chrome == .scrub ? 4 : 6
        if chrome != .hidden, !paused, !transport.scanning, now.timeIntervalSince(lastInput) > limit { setChrome(.hidden) }
        if notice != nil, now.timeIntervalSince(lastInput) > 3 { notice = nil }
    }

    private func run(_ item: PlayerButton) {
        switch item {
        case .playPause:
            pauseOrPlay()
        case .startOver:
            // #308: the Guide's Watch from start: this play ends, and the recording plays from the programme's start.
            guard let recording = startOverRecording(at: Date()) else { settle(); return }
            setChrome(.hidden)
            app.startOver(playback, recording: recording)
        case .skipBreak, .autoSkip:
            break // a recording's
        case .tracks:
            trackCursor = max(0, allTracks.firstIndex { $0.selected } ?? 0)
            setChrome(.tracks)
        case .quality:
            // 1.12.0 (item 5, Q9 C): the list rises above the button, the remote on the feed playing (its ✓).
            qualityCursor = PlayerQualityList.openingRow(qualityFeeds.map { $0.id }, playing: playback.channel.id)
            setChrome(.quality)
        case .goLive:
            playback.goToLive(); paused = false
            notice = "Back to live"
            settle()
        case .lastChannel:
            app.returnToPreviousChannel()
        case .syncMarker:
            // #268: one av-desync event; a second press within 10 s is ignored.
            if playback.markSoundOutOfStep() { notice = SyncMarker.confirmation }
        case .favourite:
            guard let browse, !busy else { return }
            let value = !favourite
            busy = true
            Task {
                let result = await PlayerCommands.setFavourite(value, channel: playback.channel, browse: browse)
                busy = false
                if result.ok { favourite = value }
                notice = result.notice
                touch()
            }
        case .record:
            guard let browse, !busy else { notice = "No programme information to record"; return }
            busy = true
            Task {
                notice = await PlayerCommands.recordNow(playback: playback, browse: browse)
                busy = false
                touch()
            }
        }
    }

    // MARK: Info card (P-D5)

    private func infoCard(now: Date) -> some View {
        let shown = buttons(at: now)
        let at = buttonCursor.settled(in: shown)
        let quality = shown.row.firstIndex(of: .quality)
        // 1.12.0 (item 5): while the Quality list is open the remote is in it: no button is focused, Quality is tinted.
        let listOpen = chrome == .quality
        return ZStack(alignment: .topLeading) {
            PlayerInfoCard(buttons: shown.row.map { (icon($0), label($0)) },
                           selected: at.line == .row && !listOpen ? at.index : nil,
                           discs: quality.map { [$0: qualityDisc] } ?? [:], open: listOpen ? quality : nil) {
                lead(now: now)
            } progress: {
                if gamesMode { sportProgress(now: now, shown: shown) } else { progress(now: now, shown: shown) }
            }
            if showsStreamInfo {
                StreamInfoLine(playback: playback)
                    .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
                    .playerGlass(.clear, in: Capsule())
                    .offset(x: PlayerInfoGrid.left, y: PlayerInfoGrid.card.minY - PigSpacing.s - PigType.caption * 2)
            }
        }
    }

    /// The game playing, when it is a play from Sport of a game with two sides: the sport version.
    private func sportGame() -> PlayerGame? {
        guard gamesMode else { return nil }
        let games = self.allGames
        guard let at = playingGame(in: games), games[at].sides?.count == 2 else { return nil }
        return games[at]
    }

    @ViewBuilder private func lead(now: Date) -> some View {
        if let game = sportGame(), let sides = game.sides {
            let status = PlayerGame.statusText(game.clock, live: game.live)
            let score = sides.allSatisfy { $0.score != nil } ? "\(sides[0].score ?? "") – \(sides[1].score ?? "")" : nil
            PlayerSportLead(home: PlayerCardTeam(name: sides[0].name, logo: sides[0].logo, code: sides[0].code),
                            away: PlayerCardTeam(name: sides[1].name, logo: sides[1].logo, code: sides[1].code),
                            league: game.game.league, client: browse?.client, score: score,
                            clock: game.live ? status : nil, caption: game.live ? nil : status,
                            grey: [game.league, game.game.session, channelWords].compactMap { $0 }.filter { !$0.isEmpty }
                                .joined(separator: " · ")) {
                qualityBadge
            }
        } else {
            // C-E: once rewound, describe what is on screen, not what is live.
            let programme = playback.programme(at: now)
            PlayerGeneralLead(artwork: programme?.image, logo: browse?.logo(for: playback.channel) ?? playback.channel.logo,
                              channelName: playback.channel.name, client: browse?.client,
                              title: programme?.title ?? "No programme information",
                              episode: programme.map { [$0.subtitle, $0.episode].compactMap { $0 }.filter { !$0.isEmpty }
                                  .joined(separator: " · ") },
                              description: programme?.description) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(playback.channel.name).font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1)
                    // C-A, build 29: the number small and muted after the name.
                    if let number = playback.channel.numberText {
                        ChannelNumberText(number: number, font: .system(size: PigType.caption, weight: .medium), onDark: true)
                    }
                    qualityBadge
                }
            }
        }
    }

    private var channelWords: String {
        [playback.channel.name, playback.channel.numberText].compactMap { $0 }.joined(separator: " ")
    }

    /// D-67: the measured quality when known, else the decoded picture's height.
    private var qualityBadge: some View {
        PlayerQualityBadge(measured: browse?.measured(for: playback.channel) ?? playback.channel.measured,
                           decodedHeight: playback.player.currentItem?.presentationSize.height ?? 0,
                           font: .system(size: PigType.caption, weight: .semibold))
    }

    /// 1.12.0 (item 5, Q9 C): the Quality disc: the feed playing ("4K", "HD"), from the decoded picture, else the measure,
    /// else the channel's name (the iPad's circle).
    private var qualityDisc: String {
        PlayerQualityList.disc(measured: browse?.measured(for: playback.channel) ?? playback.channel.measured,
                               channelName: playback.channel.name,
                               decodedHeight: playback.player.currentItem?.presentationSize.height ?? 0)
    }

    /// 1.12.0 (item 5; Q7 B, Q9 C, S17): the Quality list above the card's Quality button: the game's feeds, quality first,
    /// the channel's name under it, ✓ on the feed playing.
    @ViewBuilder private func qualityList() -> some View {
        let shown = buttons()
        if let button = shown.row.firstIndex(of: .quality) {
            let feeds = qualityFeeds
            PlayerQualityListView(rows: feeds.map { feed in
                PlayerQualityList.row(measured: browse?.measured(for: feed) ?? feed.measured, channelName: feed.name,
                                      playing: feed.id == playback.channel.id)
            }, cursor: min(qualityCursor, max(0, feeds.count - 1)), button: button, buttons: shown.rowCells)
        }
    }

    /// 1.12.0 (item 5, T6; Q9 C): the live sport card's progress row: start time, the bar, and at the right "● Live" and the
    /// clock (how far behind once rewound; Start over and Go to live while they apply). No "Next".
    private func sportProgress(now: Date, shown: PlayerButtons) -> some View {
        let programme = playback.programme(at: now)
        let programmeProgress = programme.map { PlayerTimeMath.fraction(of: now, from: $0.start, to: $0.end) } ?? 0
        let scrubbing = playback.behindLive
        let fraction = !scrubbing ? programmeProgress : (playback.bufferPosition() ?? programmeProgress)
        return PlayerSportProgress(start: programme?.start.formatted(date: .omitted, time: .shortened) ?? "",
                                   fraction: fraction, scrubbing: scrubbing) {
            if shown.bar.contains(.startOver) { barPill(.startOver, shown) }
            if shown.bar.contains(.goLive) {
                barPill(.goLive, shown)
            } else if !paused && !playback.behindLive {
                HStack(spacing: PigSpacing.s) {
                    PigLiveLabel(text: "Live", font: .system(size: PigType.caption, weight: .semibold), identifier: "player.live")
                    Text(now.formatted(date: .omitted, time: .shortened)).pigFigures()
                        .font(.system(size: PigType.caption, weight: .semibold))
                }
            } else {
                Text("\(PlayerTimeMath.behindText(playback.secondsBehindLive() ?? 0)) behind live").pigFigures()
                    .font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1)
                    .accessibilityIdentifier("player.behindLive")
            }
        }
    }

    /// The progress row: start time, the programme bar (the buffer once rewound), the Live slot (Start over when there
    /// is a recording to start over from, else Live and the clock, or how far behind), the Next slot (Go to live when
    /// behind or paused, else the next programme).
    private func progress(now: Date, shown: PlayerButtons) -> some View {
        let programme = playback.programme(at: now)
        let next = playback.nextProgramme(after: now)
        let programmeProgress = programme.map { PlayerTimeMath.fraction(of: now, from: $0.start, to: $0.end) } ?? 0
        let scrubbing = playback.behindLive
        let fraction = !scrubbing ? programmeProgress : (playback.bufferPosition() ?? programmeProgress)
        return PlayerLiveProgress(start: programme?.start.formatted(date: .omitted, time: .shortened) ?? "",
                                  fraction: fraction, scrubbing: scrubbing) {
            if shown.bar.contains(.startOver) {
                barPill(.startOver, shown)
            } else if !paused && !playback.behindLive {
                // S1 (D-85): at the edge the red dot and "Live" in the live-text red, then the clock.
                HStack(spacing: PigSpacing.s) {
                    PigLiveLabel(text: "Live", font: .system(size: PigType.caption, weight: .semibold), identifier: "player.live")
                    Text(now.formatted(date: .omitted, time: .shortened)).pigFigures()
                        .font(.system(size: PigType.caption, weight: .semibold))
                }
            } else {
                Text("\(PlayerTimeMath.behindText(playback.secondsBehindLive() ?? 0)) behind live").pigFigures()
                    .font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1)
                    .accessibilityIdentifier("player.behindLive")
            }
        } next: {
            if shown.bar.contains(.goLive) {
                barPill(.goLive, shown)
            } else {
                Text(next.map { "Next \($0.start.formatted(date: .omitted, time: .shortened)) · \($0.title)" } ?? "")
                    .font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1)
            }
        }
    }

    /// A button on the progress row, rose while the remote is on it.
    private func barPill(_ item: PlayerButton, _ shown: PlayerButtons) -> some View {
        PlayerBarPill(icon: icon(item), label: label(item),
                      selected: buttonCursor.settled(in: shown).line == .bar && buttonCursor.current(in: shown) == item)
    }

    private func icon(_ item: PlayerButton) -> String {
        switch item {
        case .favourite: return favourite ? "heart.fill" : "heart"
        case .playPause: return paused ? "play.fill" : "pause.fill"
        default: return PlayerButtonText.icon(item)
        }
    }

    private func label(_ item: PlayerButton) -> String {
        switch item {
        case .favourite: return favourite ? "Unfavourite" : "Favourite"
        case .playPause: return paused ? "Play" : "Pause"
        default: return PlayerButtonText.label(item)
        }
    }

    // MARK: Scrub strip (SPEC §4)

    /// The strip while paused, scanning, scrubbing or after a click: the buffer's start (the time of day), the track,
    /// and how far behind live (or Live at the edge); the knob's time rides above it while scanning or scrubbing.
    private func scrubStrip(now: Date) -> some View {
        let window = playback.seekWindow()
        let bounds = liveBounds()
        let knob = transport.target ?? scanAt ?? window?.current
        let fraction = bounds.flatMap { bounds in knob.map { bounds.fraction($0) } } ?? playback.bufferPosition() ?? 1
        /// The time of day a point in the buffer was live.
        func clock(_ time: Double) -> String {
            guard let window else { return "" }
            return now.addingTimeInterval(time - window.end).formatted(date: .omitted, time: .shortened)
        }
        let behind = window.map { max(0, $0.end - (knob ?? $0.current)) } ?? 0
        let glyph: String
        if let forward = transport.scanForward { glyph = forward ? "forward.fill" : "backward.fill" }
        else { glyph = paused ? "pause.fill" : "play.fill" }
        let moving = transport.scanning || transport.scrubbing
        return PlayerScrubStrip(glyph: glyph, rate: transport.rateText, leading: window.map { clock($0.start) } ?? "",
                                trailing: "\(PlayerTimeMath.behindText(behind)) behind live", fraction: fraction, breaks: [],
                                thumbnail: nil, knobTime: moving ? knob.map(clock) : nil,
                                atLive: !moving && !paused && behind <= PlayerSeekWindow.liveMargin)
    }

    // MARK: Switcher (P-D1, P-D2, P-D3, P-D7)

    @ViewBuilder private func switcher(now: Date) -> some View {
        if gamesMode, let browse {
            PlayerGamesReader(front: browse.sportFront, preferences: browse.f1Page) { games in
                let playing = playingGame(in: games)
                // L4: the game playing is not a Live games row, nor in the pill's count.
                let rows = PlayerGames.switcherGames(games, playing: playing)
                let gameChannels = self.gameChannels
                let available = PlayerGames.sections(games, playing: playing, gameChannels: gameChannels)
                let thisGame = listSection == .otherChannels
                PlayerSwitcher(sections: PlayerGames.tabs(open: listSection, available: available), current: listSection,
                               liveCount: PlayerGames.liveCount(rows), count: thisGame ? gameChannels.count : rows.count,
                               conveyor: conveyor, gameRows: !thisGame, pushForward: pushForward) { index in
                    if thisGame {
                        channelRow(gameChannels, index, now: now)
                    } else if rows.indices.contains(index) {
                        PlayerSwitcherGameRow(game: rows[index], client: browse.client)
                    }
                } peek: { index in
                    if thisGame {
                        channelPeek(gameChannels, index, now: now)
                    } else if rows.indices.contains(index) {
                        PlayerSwitcherGamePeek(game: rows[index], client: browse.client)
                    }
                }
                .onChange(of: OpenList(section: listSection,
                                       ids: thisGame ? gameChannels.map { "\($0.id)" } : rows.map { "\($0.id)" })) { old, new in
                    listChanged(from: old, to: new)
                }
            }
        } else {
            let channels = self.channels
            PlayerSwitcher(sections: [], current: .liveGames, liveCount: 0, count: channels.count, conveyor: conveyor,
                           gameRows: false, pushForward: true) { index in
                channelRow(channels, index, now: now)
            } peek: { index in
                channelPeek(channels, index, now: now)
            }
            .onChange(of: OpenList(section: nil, ids: channels.map { "\($0.id)" })) { old, new in listChanged(from: old, to: new) }
        }
    }

    @ViewBuilder private func channelRow(_ list: [Channel], _ index: Int, now: Date) -> some View {
        if list.indices.contains(index) {
            // Build 29: the row is shared with the iOS channel panel; here the switcher draws its glass and ring.
            PlayerChannelRow(channel: list[index], browse: browse, highlighted: false,
                             playing: list[index].id == playback.channel.id, now: now, bare: true)
        }
    }

    @ViewBuilder private func channelPeek(_ list: [Channel], _ index: Int, now: Date) -> some View {
        if list.indices.contains(index) {
            let channel = list[index]
            let programmes = browse?.programmes(for: channel) ?? []
            PlayerPeek(lead: channel.name, detail: GuideNavigation.programme(in: programmes, at: now)?.title,
                       playing: channel.id == playback.channel.id)
        }
    }
}

// A4.2 (Labs → Stream info overlay): codec, size and frame rate, bitrates,
// dropped frames, stalls, the server's route and build, refreshed every
// second while the info card is up (the task ends when it hides).
private struct StreamInfoLine: View {
    @ObservedObject var playback: PlaybackModel
    @State private var stats: StreamStats?
    var body: some View {
        Text(stats?.line ?? " ")
            .font(.system(size: PigType.caption, weight: .medium)).pigFigures()
            .foregroundStyle(Color.pigMediaText)
            .lineLimit(1).pigMinimumScale(0.7, size: PigType.caption)
            .frame(maxWidth: 1100, alignment: .leading)
            .accessibilityIdentifier("player.streamInfo")
            .task {
                while !Task.isCancelled {
                    stats = await playback.streamStats()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}
#endif
