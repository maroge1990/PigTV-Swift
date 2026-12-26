import GuideCore
import PigBase
import PigState
import PlayerCore
import SportCore
#if os(iOS)
import SwiftUI
import AVFoundation

// App 1.10.0 (SPEC-1.10.0, iPad parity part 3): the iPad's live player (live sport and live TV) and its recording player.
// P1: one tap on the picture shows the card, the top pills and the middle transport together; a second tap hides them.
// P2-P3: a play from Sport has Live games and Quality as two buttons, no Favourite and no Next. P4: back 10 s, Pause/Play,
// forward 10 s as glass circles in the middle; Close and Picture in Picture top-left. P5: the TV's card at the iPad's
// grid. P6: the lists open above their button. Removed on iPad (they stay on iPhone): the top bar's game-channels and
// live-games pills, the side panel, Go to number, the previous/next chevrons, Start over and ±15 s. The iPhone
// draws the same players as a slim card (`slim`, PlayerPhone.swift); the rules are PadPlayerModel.swift.

/// The iPad player when the window is regular both ways (an iPad full screen or in a wide split); a narrow split has
/// the iPhone's slim card.
package enum PadPlayerGate {
    @MainActor package static func applies(horizontal: UserInterfaceSizeClass?, vertical: UserInterfaceSizeClass?) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad && horizontal == .regular && vertical == .regular
    }
}

/// The screen the chrome lays out on: the full screen and the safe area's top (the pills sit 16 under it).
struct PadScreen {
    let size: CGSize
    let safe: EdgeInsets
    var safeTop: CGFloat { safe.top }
    var orientation: PadPlayerLayout.Orientation { PadPlayerLayout.orientation(size) }
    var card: CGRect { PadPlayerLayout.card(in: size) }
}

// MARK: Live

package struct PadLivePlayerChrome: View {
    package let playback: PlaybackModel
    package let app: AppModel
    /// Not observed (audit R05): the controls draw the favourite heart and the EPG logo fallback.
    package let browse: BrowseModel
    package let pip: PiPHandle?
    /// The iPhone's slim card (PlayerPhone.swift) in place of the iPad's card.
    package let slim: Bool
    @Binding package var state: PadPlayerChromeState
    package let close: () -> Void
    /// Any interaction (keeps the chrome up).
    package let touch: () -> Void
    @State var dragFraction: Double?
    @State private var busy = false
    @State var notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// #268: Labs › Sync marker (the warning pill top-right).
    @AppStorage(Labs.syncMarker) var syncMarker = false

    /// A play from Sport (P2): Live games and Quality.
    private var sportMode: Bool { app.showsGames(for: playback) }

    package var body: some View {
        // The icon reads the player itself, inside the timeline: a pause nobody here pressed (a call, Siri) redraws it from here.
        let _ = playback.paused
        // Codex 1.10.0: the safe area's top is read outside the reader that ignores it (that one reports none).
        GeometryReader { safe in
            GeometryReader { geometry in
                let screen = PadScreen(size: geometry.size, safe: safe.safeAreaInsets)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    if sportMode {
                        PlayerGamesReader(front: browse.sportFront, preferences: browse.hideScores) { games in
                            content(screen: screen, now: context.date, games: games)
                        }
                    } else {
                        content(screen: screen, now: context.date, games: [])
                    }
                }
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .animation(PigMotion.padList(reduceMotion: reduceMotion), value: state.list)
        .pigAnimation(value: state.tracks)
        .pigAnimation(value: state.showsTransport)
        .task(id: playback.ready) { if playback.ready { await playback.loadTracks() } }
        // #334: the live games are read again when a play from Sport begins, and kept fresh while Live games is open.
        .task(id: app.sportPlay(of: playback)) {
            guard sportMode else { return }
            await browse.sportFront.refresh(preferences: browse.hideScores)
        }
        .task(id: state.list == .liveGames) {
            guard state.list == .liveGames else { return }
            await browse.sportFront.keepFresh(preferences: browse.hideScores)
        }
        .onChange(of: app.playerNotice) { _, text in
            guard let text else { return }
            notice = text
            app.playerNotice = nil
        }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            notice = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.pad")
    }

    @ViewBuilder
    private func content(screen: PadScreen, now: Date, games: [PlayerGame]) -> some View {
        if slim { phoneLayers(screen: screen, now: now, games: games) } else { layers(screen: screen, now: now, games: games) }
    }

    @ViewBuilder
    private func layers(screen: PadScreen, now: Date, games: [PlayerGame]) -> some View {
        let card = screen.card
        let buttons = cardButtons()
        ZStack(alignment: .topLeading) {
            if state.list != nil {
                // P6: a light dim; a tap on the picture closes the list.
                Color.pigMediaCanvas.opacity(PadPlayerList.dim) // brand: scrim (the light dim under a list)
                    .frame(width: screen.size.width, height: screen.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture { state.tapPicture(); touch() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
            pills(screen)
            if state.showsTransport {
                let centre = PadPlayerLayout.transportCentre(in: screen.size)
                PadTransport(paused: playback.player.timeControlStatus == .paused, canSkip: playback.seekWindow() != nil,
                             back: { touch(); playback.skip(-PadPlayerLayout.skipSeconds) },
                             playPause: {
                                 touch()
                                 if playback.player.rate == 0 { playback.player.play() } else { playback.player.pause() }
                             },
                             forward: { touch(); playback.skip(PadPlayerLayout.skipSeconds) })
                    .position(centre)
                    .transition(.opacity)
            }
            cardView(screen: screen, now: now, games: games, buttons: buttons)
                .offset(x: card.minX, y: card.minY)
            if let notice {
                PadNotice(text: notice)
                    .frame(width: screen.size.width)
                    .offset(y: card.minY - PadPlayerLayout.pillHeight - PigSpacing.l)
                    .transition(.opacity)
            }
            if let open = state.list, let index = buttons.firstIndex(of: open) {
                let buttonX = card.minX + PadPlayerLayout.buttonLeft(index, of: buttons.count, cardWidth: card.width,
                                                                    screen.orientation) + PadPlayerLayout.buttonCell / 2
                list(open, screen: screen, buttonX: buttonX, games: games, now: now)
            }
            if state.tracks {
                PadTracksCard(audio: playback.audioTracks, subtitles: playback.subtitleTracks,
                              select: { touch(); playback.selectTrack($0) },
                              close: { state.tracks = false; touch() })
                    .frame(width: screen.size.width, height: screen.size.height)
                    .transition(.opacity)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
    }

    // MARK: Pills (P4)

    private func pills(_ screen: PadScreen) -> some View {
        let card = screen.card
        return HStack(spacing: PigSpacing.m) {
            PadGlassPill(title: "Close", icon: "xmark") { close() }
                .accessibilityIdentifier("player.close")
            if let pip, pip.supported {
                PadGlassPill(title: "Picture in Picture", icon: "pip.enter") { touch(); pip.start() }
                    .accessibilityIdentifier("player.pip")
            }
            Spacer(minLength: 0)
            if syncMarker {
                // #268: stamps the moment into the server log (the sync warning pill, top-right).
                PadGlassPill(title: SyncMarker.label, icon: "waveform.badge.exclamationmark") {
                    touch()
                    if playback.markSoundOutOfStep() { notice = SyncMarker.confirmation }
                }
                .accessibilityIdentifier("player.syncMarker")
            }
        }
        .frame(width: card.width)
        .offset(x: card.minX, y: screen.safeTop + PadPlayerLayout.pillTopGap)
    }

    // MARK: Card

    /// Codex 1.10.0 (C-E): the time on screen: once behind live, the playhead's, so a rewind across a programme boundary
    /// shows the programme being watched, its start and what follows it.
    func viewing(_ now: Date) -> Date { playback.viewing(now) }

    private var hasLastChannel: Bool { app.previousChannel.map { !$0.isSameListing(as: playback.channel) } ?? false }

    func cardButtons() -> [PadPlayerButton] {
        sportMode ? PadPlayerButton.liveSport(tracks: playback.hasTrackChoice, lastChannel: hasLastChannel)
            : PadPlayerButton.liveGeneral(tracks: playback.hasTrackChoice, lastChannel: hasLastChannel)
    }

    func playingGame(_ games: [PlayerGame]) -> Int? {
        // Codex round 2: with the Sport event known, only that event (a channel match could pick another game on it).
        let event = app.sportPlay(of: playback)?.eventID
        return PlayerGames.playing(games, eventID: event, channelID: event == nil ? playback.channel.id : nil)
    }

    private func cardView(screen: PadScreen, now: Date, games: [PlayerGame], buttons: [PadPlayerButton]) -> some View {
        let way = screen.orientation
        let width = screen.card.width
        let layout = PadPlayerLayout.self
        let span = layout.identity(cardWidth: width, way)
        return PadCardSurface(size: screen.card.size) {
            identity(games: games, now: now, span: span, way: way)
            ForEach(Array(buttons.enumerated()), id: \.element) { index, button in
                cardButton(button, games: games, now: now)
                    .padPlaced(x: layout.buttonLeft(index, of: buttons.count, cardWidth: width, way), y: layout.buttonTop(way),
                               width: layout.buttonCell, height: layout.buttonCircle + layout.buttonLabelGap + 32,
                               alignment: .top)
            }
            progress(now: now, width: width, way: way)
        }
    }

    /// The game playing, when it is a play from Sport of a game with two sides: the sport identity.
    func sportGame(_ games: [PlayerGame]) -> PlayerGame? {
        guard sportMode, let at = playingGame(games), games[at].sides?.count == 2 else { return nil }
        return games[at]
    }

    private var channelWords: String {
        [playback.channel.name, playback.channel.numberText].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder
    private func identity(games: [PlayerGame], now: Date, span: ClosedRange<CGFloat>,
                          way: PadPlayerLayout.Orientation) -> some View {
        if let game = sportGame(games), let sides = game.sides {
            let status = PlayerGame.statusText(game.clock, live: game.live)
            let score = sides.allSatisfy { $0.score != nil } ? "\(sides[0].score ?? "") – \(sides[1].score ?? "")" : nil
            // P5, Layout: the grey line 'League · Round · Channel', no quality tag.
            PadSportIdentity(home: team(sides[0]), away: team(sides[1]), league: game.game.league, client: browse.client,
                             score: score, clock: game.live ? status : nil, caption: game.live ? nil : status,
                             grey: [game.league, game.game.session, channelWords].compactMap { $0 }.filter { !$0.isEmpty }
                                 .joined(separator: " · "),
                             span: span, orientation: way)
        } else {
            // C-E: once rewound, what is on screen, not what is live.
            let programme = playback.programme(at: viewing(now))
            PadGeneralIdentity(artwork: programme?.image, logo: browse.logo(for: playback.channel) ?? playback.channel.logo,
                               channelName: playback.channel.name, client: browse.client,
                               title: programme?.title ?? "No programme information",
                               episode: programme.map { [$0.subtitle, $0.episode].compactMap { $0 }.filter { !$0.isEmpty }
                                   .joined(separator: " · ") },
                               description: programme?.description, span: span, orientation: way) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(playback.channel.name).font(.system(size: PadPlayerLayout.small, weight: .semibold)).lineLimit(1)
                    if let number = playback.channel.numberText {
                        ChannelNumberText(number: number, font: .system(size: PadPlayerLayout.small, weight: .medium), onDark: true)
                    }
                    PlayerQualityBadge(measured: browse.measured(for: playback.channel) ?? playback.channel.measured,
                                       decodedHeight: playback.player.currentItem?.presentationSize.height ?? 0,
                                       font: .system(size: PigType.micro, weight: .semibold))
                }
            }
        }
    }

    func team(_ side: PlayerGame.Side) -> PadCardTeam {
        PadCardTeam(name: side.name, shortName: side.shortName, logo: side.logo, code: side.code)
    }

    @ViewBuilder
    func cardButton(_ button: PadPlayerButton, games: [PlayerGame], now: Date) -> some View {
        let open = state.list == button
        switch button {
        case .liveGames:
            let rows = PadPlayerCard.liveGames(games, playing: playingGame(games))
            let count = PadPlayerCard.liveGamesCircle(otherLiveGames: PlayerGames.liveCount(rows))
            PadCardButton(button: button, circleText: count, open: open,
                          accessibility: "Live games", value: "\(count) live") {
                touch()
                // #334: with no other game live it says so instead of opening.
                if rows.isEmpty, !open { notice = PlayerGames.noOthers } else { state.tapListButton(button) }
            }
        case .quality:
            let text = PadPlayerCard.qualityCircle(measured: browse.measured(for: playback.channel) ?? playback.channel.measured,
                                                   channelName: playback.channel.name,
                                                   decodedHeight: playback.player.currentItem?.presentationSize.height ?? 0)
            // 1.18.1 (#399 item 4, Q6 A): a single feed is not a choice: the circle shows its quality only, takes no
            // focus and opens no list.
            let choice = PlayerQualityList.isChoice(qualityFeeds)
            PadCardButton(button: button, circleText: text, open: open, accessibility: "Quality", value: text) {
                guard choice else { return }
                touch(); state.tapListButton(button)
            }
            .disabled(!choice)
        case .channels:
            PadCardButton(button: button, open: open, identifier: "player.channels") { touch(); state.tapListButton(button) }
        case .favourite:
            let favourite = browse.isFavourite(playback.channel)
            PadCardButton(button: button, icon: favourite ? "star.fill" : "star", label: favourite ? "Unfavourite" : "Favourite",
                          accessibility: favourite ? "Remove from favourites" : "Add to favourites") {
                touch(); busy = true
                Task {
                    let result = await PlayerCommands.setFavourite(!favourite, channel: playback.channel, browse: browse)
                    busy = false
                    notice = result.notice
                }
            }
            .disabled(busy)
        case .record:
            PadCardButton(button: button, accessibility: "Record this programme") {
                touch()
                guard playback.canRecord() else { return }
                busy = true
                Task {
                    notice = await PlayerCommands.recordNow(playback: playback, browse: browse, eventID: app.sportPlay(of: playback)?.eventID)
                    busy = false
                }
            }
            // Codex round 2: Record takes the programme on air; rewound into an earlier one (shown on the card), it waits.
            .disabled(busy || !playback.canRecord(at: now))
            .opacity(playback.canRecord(at: now) ? 1 : LiveViewing.waitingOpacity)
        case .lastChannel:
            PadCardButton(button: button, accessibility: "Last channel, \(app.previousChannel?.name ?? "")") {
                touch(); app.returnToPreviousChannelWithItsGame()
            }
        case .tracks:
            // On the iPhone the tracks open above the card like a list, so the button shows it and closes it.
            PadCardButton(button: button, open: slim && state.tracks) {
                touch()
                if state.tracks { state.tracks = false } else { state.openTracks() }
            }
        case .autoSkip:
            EmptyView() // a recording's
        }
    }

    // MARK: Progress row

    private func progress(now: Date, width: CGFloat, way: PadPlayerLayout.Orientation) -> some View {
        let layout = PadPlayerLayout.self
        let slots = layout.liveProgress(cardWidth: width, way, next: PadPlayerCard.showsNext(sport: sportMode))
        let top = layout.progressCentre(way) - layout.progressHeight / 2
        let height = layout.progressHeight
        let watched = viewing(now)
        let programme = playback.programme(at: watched)
        let window = playback.seekWindow()
        let fraction = dragFraction ?? window?.fraction
        let live = window.map { $0.isLive(at: fraction ?? $0.fraction) } ?? true
        return ZStack(alignment: .topLeading) {
            Text(startText(programme: programme, window: window, fraction: fraction, now: watched))
                .font(.system(size: PadPlayerLayout.small, weight: .semibold)).pigFigures().lineLimit(1)
                .padPlaced(x: slots.start.lowerBound, y: top, width: slots.start.upperBound - slots.start.lowerBound,
                           height: height)
            Group {
                if let window {
                    TouchScrubBar(fraction: fraction ?? window.fraction, changed: { value in
                        dragFraction = value; touch()
                    }, ended: { value in
                        playback.seek(toFraction: value); dragFraction = nil; touch()
                    }, skip: { seconds in touch(); playback.skip(seconds) }, released: { dragFraction = nil })
                    .accessibilityLabel("Position")
                    .accessibilityValue(window.readout(at: fraction ?? window.fraction))
                } else {
                    PigProgressBar(fraction: programme.map { PlayerInfoText.progress($0, at: watched) } ?? 0, height: 6)
                        .frame(height: 6)
                }
            }
            .padPlaced(x: slots.bar.lowerBound, y: top, width: slots.bar.upperBound - slots.bar.lowerBound, height: height)
            Group {
                if live && dragFraction == nil {
                    PadLiveSlot(now: now)
                } else {
                    // Go to live stays on the bar when behind live.
                    PadBarPill(title: "Go to live") { touch(); playback.goToLive() }
                        .accessibilityIdentifier("player.goToLive")
                }
            }
            .padPlaced(x: slots.live.lowerBound, y: top, width: slots.live.upperBound - slots.live.lowerBound, height: height,
                       alignment: sportMode ? .trailing : .leading)
            if let next = slots.next {
                Text(PlayerInfoText.next(playback.nextProgramme(after: watched)) ?? "")
                    .font(.system(size: PadPlayerLayout.small, weight: .semibold)).lineLimit(1)
                    .padPlaced(x: next.lowerBound, y: top, width: next.upperBound - next.lowerBound, height: height)
                    .accessibilityIdentifier("player.card.next")
            }
        }
    }

    /// The programme's start time; while the bar is dragged behind live, how far behind.
    func startText(programme: GuideProgramme?, window: PlayerSeekWindow?, fraction: Double?, now: Date) -> String {
        if let window, let fraction, dragFraction != nil, !window.isLive(at: fraction) {
            return "−\(PlayerTimeMath.behindText(window.behindLive(at: fraction)))"
        }
        return programme?.start.formatted(date: .omitted, time: .shortened) ?? now.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Lists (P6)

    @ViewBuilder
    private func list(_ button: PadPlayerButton, screen: PadScreen, buttonX: CGFloat, games: [PlayerGame],
                      now: Date) -> some View {
        switch button {
        case .liveGames:
            let rows = PadPlayerCard.liveGames(games, playing: playingGame(games))
            placedList(title: PlayerGames.header, count: rows.count, screen: screen, buttonX: buttonX,
                       identifier: "player.pad.list.liveGames") { index in
                if rows.indices.contains(index) { gameRow(rows[index]) }
            }
        case .quality:
            let feeds = qualityFeeds
            placedList(title: "Quality", count: feeds.count, screen: screen, buttonX: buttonX,
                       scrollTo: PlayerChannels.index(of: playback.channel, in: feeds), identifier: "player.pad.list.quality") { index in
                qualityRow(feeds, index)
            }
        case .channels:
            let channels = app.playerChannels(of: playback)
            placedList(title: PlayerGames.channelsHeader, count: channels.count, screen: screen, buttonX: buttonX,
                       scrollTo: PlayerChannels.index(of: playback.channel, in: channels), identifier: "player.pad.list.channels") { index in
                zapRow(channels, index, now: now)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    func qualityRow(_ feeds: [Channel], _ index: Int) -> some View {
        if feeds.indices.contains(index) {
            let feed = feeds[index]
            // 1.11.1 (item 16): the quality is the main line, the channel's name (no number, item 15) the sub text.
            let row = PadPlayerCard.qualityListRow(
                quality: PadPlayerCard.feedDetail(measured: browse.measured(for: feed) ?? feed.measured,
                                                  server: feed.serverQuality, channelName: feed.name),
                channelName: feed.name)
            channelRow(feed, playing: PlayerChannels.isPlaying(index, in: feeds, playing: playback.channel),
                       title: row.title, detail: row.detail, identifier: "player.pad.feed.\(index)", feed: true)
        }
    }

    @ViewBuilder
    func zapRow(_ channels: [Channel], _ index: Int, now: Date) -> some View {
        if channels.indices.contains(index) {
            let channel = channels[index]
            let row = PadPlayerCard.channelListRow(
                channelName: channel.name, programme: GuideNavigation.programme(in: browse.programmes(for: channel), at: now)?.title)
            channelRow(channel, playing: PlayerChannels.isPlaying(index, in: channels, playing: playback.channel),
                       title: row.title, detail: row.detail, identifier: "player.pad.channel.\(index)")
        }
    }

    /// P2: this match on its feeds (the one playing included, with the ring); without a list of them, the one playing.
    var qualityFeeds: [Channel] {
        let feeds = app.gameChannels(of: playback)
        // Codex 1.10.0: a server fallback can play a channel outside the game's list: it is listed (and ringed) first.
        return feeds.contains { $0.isSame(as: playback.channel) } ? feeds : [playback.channel] + feeds
    }

    private func placedList<Row: View>(title: String, count: Int, screen: PadScreen, buttonX: CGFloat, scrollTo: Int? = nil,
                                       identifier: String, @ViewBuilder row: @escaping (Int) -> Row) -> some View {
        let frame = PadPlayerList.frame(in: screen.size, buttonX: buttonX, count: count)
        let visible = PadPlayerList.visibleRows(in: screen.size, count: count)
        let caretX = PadPlayerList.caretX(listFrame: frame, buttonX: buttonX)
        return PadPlayerListView(title: title, count: count, visible: visible, caretX: caretX, scrollTo: scrollTo,
                                 identifier: identifier, row: row)
            .frame(width: frame.width, height: frame.height + PadPlayerList.caret.height)
            .offset(x: frame.minX, y: frame.minY)
            .transition(PigMotion.padListRise(anchor: UnitPoint(x: min(max(caretX / frame.width, 0), 1), y: 1),
                                              reduceMotion: reduceMotion))
    }

    /// #464 (live-switcher-rows B): the TV switcher's game peek: both sides' badges around "short name score short name",
    /// the league alone under it (`PadPlayerCard.gameListRow`).
    private func gameRow(_ game: PlayerGame) -> some View {
        let row = PadPlayerCard.gameListRow(game)
        return PadListRow(title: row.title, detail: row.detail,
                          trailing: PlayerGame.statusText(game.clock, live: game.live), trailingLive: game.live,
                          playing: false, identifier: "player.pad.game.\(game.id)") {
            touch(); state.choseRow()
            app.playSportGame(game)
        } lead: {
            if let home = row.home { gameBadge(home, league: game.game.league) }
        } titleTrail: {
            if let away = row.away { gameBadge(away, league: game.game.league) }
        }
    }

    private func gameBadge(_ side: PlayerGame.Side, league: String) -> some View {
        SportBadge(name: side.name, logo: side.logo, league: league, client: browse.client, size: PadPlayerList.rowBadge,
                   monogram: side.code)
            .frame(width: PadPlayerList.rowBadge, height: PadPlayerList.rowBadge)
    }

    /// 1.11.1 (item 15): list rows carry no channel number (the card's own title keeps it).
    /// `feed` (1.12.0 Codex R2 #5): a row of the Quality list, switched to only while it airs the game (`switchFeed`).
    private func channelRow(_ channel: Channel, playing: Bool, title: String, detail: String?, identifier: String,
                            feed: Bool = false) -> some View {
        PadListRow(title: title, detail: detail,
                          playing: playing, identifier: identifier) {
            touch(); state.choseRow()
            if !playing {
                if feed { app.switchFeed(to: channel) } else { app.switchPlayback(to: channel) }
            }
        } lead: {
            LogoTile(logo: browse.logo(for: channel) ?? channel.logo, client: browse.client, name: channel.name)
                .frame(width: PadPlayerList.rowLogo.width, height: PadPlayerList.rowLogo.height)
        }
    }

    package init(
        playback: PlaybackModel,
        app: AppModel,
        browse: BrowseModel,
        pip: PiPHandle?,
        slim: Bool = false,
        state: Binding<PadPlayerChromeState>,
        close: @escaping () -> Void,
        touch: @escaping () -> Void
    ) {
        self.playback = playback
        self.app = app
        self.browse = browse
        self.pip = pip
        self.slim = slim
        _state = state
        self.close = close
        self.touch = touch
    }
}

// MARK: Recordings

/// The iPad's recording player (SPEC-1.10.0, "Other players"): the TV's recordings card (sport and general versions,
/// spoiler rules unchanged) at the P5 grid. Buttons: Auto-skip (when breaks were found) and Audio & subtitles (when the file
/// has a choice); Pause in the middle transport; Skip break and Go to live (while recording) keep fixed slots on the
/// progress row; thumbnails ride above the knob when the server has them.
struct PadRecordingChrome: View {
    let model: RecordingPlayerModel
    let pip: PiPHandle
    /// The iPhone's slim card (PlayerPhone.swift) in place of the iPad's card.
    var slim = false
    @Binding var state: PadPlayerChromeState
    let close: () -> Void
    let touch: () -> Void
    @State var dragFraction: Double?
    /// The iPhone's card: the places beside the bar as the drag began.
    @State var dragSlots: [PlayerButton]?
    @Environment(\.pigRecordingSport) var sport
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = model.paused // as in the live player's
        GeometryReader { safe in
            GeometryReader { geometry in
                let screen = PadScreen(size: geometry.size, safe: safe.safeAreaInsets)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    if slim {
                        phoneLayers(screen: screen, timeline: model.timeline())
                    } else {
                        layers(screen: screen, timeline: model.timeline())
                    }
                }
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .pigAnimation(value: state.tracks)
        .pigAnimation(value: state.showsTransport)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.pad")
    }

    private func layers(screen: PadScreen, timeline: RecordingTimeline?) -> some View {
        let card = screen.card
        return ZStack(alignment: .topLeading) {
            HStack(spacing: PigSpacing.m) {
                PadGlassPill(title: "Close", icon: "xmark") { close() }
                    .accessibilityIdentifier("recording.close")
                if pip.supported {
                    PadGlassPill(title: "Picture in Picture", icon: "pip.enter") { touch(); pip.start() }
                        .accessibilityIdentifier("recording.pip")
                }
                Spacer(minLength: 0)
            }
            .frame(width: card.width)
            .offset(x: card.minX, y: screen.safeTop + PadPlayerLayout.pillTopGap)
            if state.showsTransport {
                PadTransport(paused: model.paused, canSkip: true, playPauseID: "recording.playPause",
                             back: { touch(); model.skip(-PadPlayerLayout.skipSeconds) },
                             playPause: { touch(); model.togglePause() },
                             forward: { touch(); model.skip(PadPlayerLayout.skipSeconds) })
                    .position(PadPlayerLayout.transportCentre(in: screen.size))
                    .transition(.opacity)
            }
            cardView(screen: screen, timeline: timeline)
                .offset(x: card.minX, y: card.minY)
            if let undo = model.goLiveUndo {
                // #335: "Jumped to live" and the way back, above the card at its right.
                undoNotice(undo)
                    .frame(width: card.width, alignment: .trailing)
                    .offset(x: card.minX, y: card.minY - PadPlayerLayout.pillHeight - PigSpacing.l)
            }
            if let timeline, let drag = dragFraction, let store = model.thumbnails {
                let progress = progressSlots(screen)
                let barLeft = card.minX + progress.bar.lowerBound
                let barWidth = progress.bar.upperBound - progress.bar.lowerBound
                let x = min(max(barLeft + barWidth * CGFloat(drag) - 96, card.minX), card.maxX - 192)
                PadThumbnailPreview(store: store, time: timeline.end * drag)
                    .offset(x: x, y: card.minY + PadPlayerLayout.progressCentre(screen.orientation) - 20 - 108 - PigSpacing.m)
                    .allowsHitTesting(false)
            }
            if state.tracks {
                PadTracksCard(audio: model.audioTracks, subtitles: model.subtitleTracks,
                              select: { touch(); model.selectTrack($0) },
                              close: { state.tracks = false; touch() })
                    .frame(width: screen.size.width, height: screen.size.height)
                    .transition(.opacity)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
    }

    var buttons: [PadPlayerButton] {
        PadPlayerButton.recording(hasBreaks: !model.breaks.isEmpty, tracks: model.hasTrackChoice)
    }

    /// The fixed slots: Skip break's while the recording has breaks, Go to live's while it is still being made (#335).
    var slotKinds: [PlayerButton] {
        (model.breaks.isEmpty ? [] : [.skipBreak]) + (model.holdsGoLive || model.canGoLive ? [.goLive] : [])
    }

    private func progressSlots(_ screen: PadScreen) -> PadPlayerLayout.RecordingProgress {
        PadPlayerLayout.recordingProgress(cardWidth: screen.card.width, screen.orientation, slots: slotKinds.count)
    }

    private func cardView(screen: PadScreen, timeline: RecordingTimeline?) -> some View {
        let way = screen.orientation
        let width = screen.card.width
        let layout = PadPlayerLayout.self
        let span = layout.identity(cardWidth: width, way)
        let buttons = self.buttons
        return PadCardSurface(size: screen.card.size) {
            identity(span: span, way: way)
            ForEach(Array(buttons.enumerated()), id: \.element) { index, button in
                cardButton(button)
                    .padPlaced(x: layout.buttonLeft(index, of: buttons.count, cardWidth: width, way), y: layout.buttonTop(way),
                               width: layout.buttonCell, height: layout.buttonCircle + layout.buttonLabelGap + 32,
                               alignment: .top)
            }
            progress(screen: screen, timeline: timeline)
        }
    }

    @ViewBuilder
    private func identity(span: ClosedRange<CGFloat>, way: PadPlayerLayout.Orientation) -> some View {
        let recording = model.recording
        if let card = RecordingSportCard.make(recording, context: sport()) {
            PadSportIdentity(home: PadCardTeam(name: card.home.name, logo: card.home.logo),
                             away: PadCardTeam(name: card.away.name, logo: card.away.logo),
                             league: card.league, client: model.artworkClient, score: card.score, caption: card.caption,
                             grey: card.grey, span: span, orientation: way)
        } else {
            PadGeneralIdentity(artwork: recording.image, logo: recording.channel_logo,
                               channelName: recording.channel_name ?? "Recording", client: model.artworkClient,
                               title: recording.title, span: span, orientation: way) {
                HStack(spacing: PigSpacing.s) {
                    Text(recording.channel_name ?? "Recording")
                    if let date = recording.started {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).pigFigures()
                    }
                }
                .font(.system(size: PadPlayerLayout.small, weight: .semibold)).lineLimit(1)
            }
        }
    }

    @ViewBuilder
    func cardButton(_ button: PadPlayerButton) -> some View {
        switch button {
        case .autoSkip:
            // #369: the state in the icon; the spoken label keeps "Auto-skip breaks: On/Off".
            PadCardButton(button: button, icon: PlayerButtonText.autoSkipIcon(on: model.autoSkip),
                          accessibility: PlayerButtonText.autoSkip(on: model.autoSkip), identifier: "recording.autoSkip") {
                touch(); model.autoSkip.toggle()
            }
        case .tracks:
            PadCardButton(button: button, open: slim && state.tracks, identifier: "recording.tracks") {
                touch()
                if state.tracks { state.tracks = false } else { state.openTracks() }
            }
        default:
            EmptyView()
        }
    }

    private func progress(screen: PadScreen, timeline: RecordingTimeline?) -> some View {
        let layout = PadPlayerLayout.self
        let slots = progressSlots(screen)
        let top = layout.progressCentre(screen.orientation) - layout.progressHeight / 2
        let height = layout.progressHeight
        let end = timeline?.end ?? 0
        let fraction = dragFraction ?? timeline?.fraction ?? 0
        let kinds = slotKinds
        return ZStack(alignment: .topLeading) {
            Text(RecordingTimeline.clock(end * fraction)).font(.system(size: PadPlayerLayout.small, weight: .semibold)).pigFigures()
                .padPlaced(x: slots.elapsed.lowerBound, y: top, width: slots.elapsed.upperBound - slots.elapsed.lowerBound,
                           height: height)
            if let timeline {
                TouchScrubBar(fraction: fraction, changed: { value in
                    dragFraction = value; touch()
                }, ended: { value in
                    model.seek(toFraction: value); dragFraction = nil; touch()
                }, skip: { seconds in touch(); model.skip(seconds) }, released: { dragFraction = nil })
                .accessibilityLabel("Position")
                .accessibilityValue("\(RecordingTimeline.clock(timeline.end * fraction)) of \(RecordingTimeline.clock(timeline.end))")
                .padPlaced(x: slots.bar.lowerBound, y: top, width: slots.bar.upperBound - slots.bar.lowerBound, height: height)
            }
            Text("−" + RecordingTimeline.clock(max(0, end * (1 - fraction)))).font(.system(size: PadPlayerLayout.small, weight: .semibold)).pigFigures()
                .padPlaced(x: slots.remaining.lowerBound, y: top,
                           width: slots.remaining.upperBound - slots.remaining.lowerBound, height: height, alignment: .trailing)
            ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                if slots.slots.indices.contains(index) {
                    slotButton(kind)
                        .padPlaced(x: slots.slots[index].lowerBound, y: top,
                                   width: slots.slots[index].upperBound - slots.slots[index].lowerBound, height: height,
                                   alignment: .center)
                }
            }
        }
    }

    @ViewBuilder
    func slotButton(_ kind: PlayerButton) -> some View {
        switch kind {
        case .skipBreak:
            if model.inBreak != nil {
                PadBarPill(title: PlayerButtonText.skipBreak, white: true) {
                    touch(); model.skipBreak()
                }
                .accessibilityIdentifier("recording.skipBreak")
            }
        case .goLive:
            if model.canGoLive {
                PadBarPill(title: RecordingGoLive.label, red: true) { touch(); model.goLive() }
                    .accessibilityIdentifier("recording.goLive")
            }
        default:
            EmptyView()
        }
    }

    /// #335: "Jumped to live" and the way back to exactly where the viewer was, for 8 s.
    func undoNotice(_ undo: RecordingGoLive.Undo) -> some View {
        HStack(spacing: PigSpacing.m) {
            Text(RecordingGoLive.notice).font(.system(size: PigType.secondary, weight: .semibold))
            Button { touch(); model.undoGoLive() } label: {
                Text(RecordingGoLive.backLabel(undo))
                    .font(.system(size: PigType.secondary, weight: .semibold)).pigFigures().lineLimit(1).fixedSize()
                    .padding(.horizontal, PigSpacing.l).frame(minHeight: 44)
                    .background(Color.pigMediaText, in: Capsule())
                    .foregroundStyle(Color.pigMediaCanvas)
                    .contentShape(Capsule())
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityIdentifier("recording.goLiveUndo")
        }
        .padding(.leading, PigSpacing.l)
        .padGlass(clear: true, in: Capsule())
        .foregroundStyle(Color.pigMediaText)
    }
}
#endif
