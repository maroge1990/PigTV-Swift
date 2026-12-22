#if os(iOS)
import SwiftUI
import AVFoundation

// The iPhone/iPad player's own chrome. Build 29 matched the TV (Mark, on
// iPad: no "Tuning…", and the old channel sheet). Build 31 (Mark: "clashing
// between the new player and avkit, there are controls for both on screen …
// the new player controls are a bit small"): AVKit's controls are off
// (`showsPlaybackControls = false`) and PigTV's are the only ones:
// - `TouchPlayerChrome`: top bar (Close, channel, **Channels**; 18 Oct: no TV Guide pill, it only closed the player
//   like Close does),
//   centre transport (−15 s, play/pause, +15 s), and one bottom panel with
//   the programme, a draggable scrub bar over the seekable window
//   (`PlayerSeekWindow`), Go to live, and the actions (Favourite, Record,
//   Last channel, channel down/up, Go to number). All targets ≥ 44 pt, white
//   glyphs on dark translucent circles and pills.
// - `PlayerChannelPanel`: the TV's side channel list, as a translucent side
//   panel on iPad (regular width) or the same panel from the bottom edge on
//   iPhone (#334), opened from Channels; tap a row to switch (switchPlayback,
//   which releases the old stream first). A play from Sport has two lists
//   there instead, each from its own pill (Mark, 8 Dec 2026): Live games
//   (#334) and the game's Other channels (#348).

/// The channel list: current channel highlighted and scrolled to. #334: for a play from Sport, the live games instead
/// (selecting one plays it on its preferred channel), on the same rows' panels; or (#348, `section`) the other channels
/// of the game playing.
struct PlayerChannelPanel: View {
    let app: AppModel
    var section: PlayerListSection = .liveGames
    /// The live games, as the panel's header counts them: `PlayerSidePanel` observes the models once for both (Codex
    /// review of 478, finding F).
    var games: [PlayerGame] = []
    let close: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if app.playerShowsGames, let browse = app.browse {
            gamesList(browse)
        } else {
            channelList
        }
    }

    private func gamesList(_ browse: BrowseModel) -> some View {
        Group {
            let playing = PlayerGames.playing(games, eventID: app.sportPlay?.eventID, channelID: app.playback?.channel.id)
            let gameChannels = app.playerGameChannels
            let current = app.playback?.channel.id
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: PigSpacing.s) {
                        if section == .otherChannels {
                            // #348: the game's own channels (best first, the one playing marked): Watch another channel
                            // inside the player.
                            ForEach(gameChannels) { channel in
                                let isPlaying = channel.id == current
                                Button {
                                    if !isPlaying { app.switchPlayback(to: channel) }
                                    close()
                                } label: {
                                    PlayerChannelRow(channel: channel, browse: browse, highlighted: isPlaying,
                                                     playing: isPlaying, now: Date())
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PlayerRowPressStyle())
                                .id(channel.id)
                            }
                        } else {
                            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                                let isPlaying = index == playing
                                Button {
                                    if !isPlaying { app.playSportGame(game) }
                                    close()
                                } label: {
                                    PlayerGameRow(game: game, client: browse.client, highlighted: isPlaying, playing: isPlaying)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PlayerRowPressStyle())
                                .id(game.id)
                            }
                        }
                    }
                    .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
                }
                .scrollIndicators(.hidden)
                .playerListEdgeFade(!reduceTransparency)
                .onAppear {
                    if section == .otherChannels {
                        if let current { proxy.scrollTo(current, anchor: .center) }
                    } else if let playing, games.indices.contains(playing) {
                        proxy.scrollTo(games[playing].id, anchor: .center)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        // Kept fresh while the panel is open (the Sport pages rest under the player).
        .task { await browse.sportFront.keepFresh(preferences: browse.f1Page) }
    }

    private var channelList: some View {
        let current = app.playback?.channel.id
        return TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: PigSpacing.s) {
                        ForEach(app.playerChannels) { channel in
                            let playing = channel.id == current
                            Button {
                                if !playing { app.switchPlayback(to: channel) }
                                close()
                            } label: {
                                PlayerChannelRow(channel: channel, browse: app.browse, highlighted: playing,
                                                 playing: playing, now: context.date)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PlayerRowPressStyle())
                            .id(channel.id)
                        }
                    }
                    .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
                }
                .scrollIndicators(.hidden)
                .playerListEdgeFade(!reduceTransparency)
                .onAppear {
                    if let current { proxy.scrollTo(current, anchor: .center) }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// iPad: the panel slides in from the leading edge over the picture (like
/// the TV's), with a header and close button; a tap beside it closes it.
/// Its backdrop is progressively transparent, as the TV's list is (Mark, 8 Dec 2026): dark and blurred at the screen's
/// edge, fading into the picture past the rows (`PlayerPanelBackdrop`); the rows fade out at the list's top and bottom.
/// #334: on iPhone (`bottom`) the same see-through panel rises from the bottom edge, in place of the opaque system sheet.
package struct PlayerSidePanel: View {
    package let app: AppModel
    /// A play from Sport: which of its two lists this opens on (Live games or the game's Other channels).
    package var section: PlayerListSection = .liveGames
    package var bottom = false
    package let close: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Codex review of 465 (finding 10): the list shown; the section pills switch it without closing the panel.
    @State private var shown: PlayerListSection?

    private var current: PlayerListSection { shown ?? section }
    /// The section's title for a play from Sport ("Live games", #334; "Other channels", #348), else "Channels".
    private var title: String { app.playerShowsGames ? PlayerGames.title(current) : PlayerGames.channelsHeader }
    /// Q7 C on touch: the sections and the count of games under way (pre-game coverage is not counted).
    private func sections(_ games: [PlayerGame]) -> [PlayerListSection] {
        let playing = PlayerGames.playing(games, eventID: app.sportPlay?.eventID, channelID: app.playback?.channel.id)
        return PlayerGames.sections(games, playing: playing, gameChannels: app.playerGameChannels)
    }

    /// Codex review of 478 (finding F): the header (its pills and live count) and the rows read one observed snapshot
    /// of the live games, so a refreshed Sport answer redraws both (the header read the models unobserved, and went
    /// stale while the rows moved on).
    @ViewBuilder
    private func observingGames<Content: View>(@ViewBuilder _ content: @escaping ([PlayerGame]) -> Content) -> some View {
        if app.playerShowsGames, let browse = app.browse {
            PlayerGamesReader(front: browse.sportFront, preferences: browse.f1Page, content: content)
        } else {
            content([])
        }
    }

    package var body: some View {
        ZStack(alignment: bottom ? .bottom : .leading) {
            Color.pigMediaCanvas.opacity(0.2).ignoresSafeArea() // brand: scrim (dims the video behind the panel; not a panel)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            observingGames { games in VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    if app.playerShowsGames {
                        PlayerSectionTabs(sections: sections(games), current: current,
                                          live: PlayerGames.liveCount(games)) { shown = $0 }
                    } else {
                        Text(title).font(.title2.bold())
                    }
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title2).pigTouchTarget() }
                        .accessibilityLabel("Close \(title.lowercased())")
                }
                .padding(.horizontal, bottom ? PigSpacing.l : PigSpacing.xl).padding(.top, PigSpacing.l).padding(.bottom, PigSpacing.xs)
                PlayerChannelPanel(app: app, section: current, games: games, close: close)
            } }
            .foregroundStyle(.white)
            .frame(width: bottom ? nil : Self.rowsWidth)
            .frame(maxWidth: bottom ? .infinity : nil, maxHeight: .infinity)
            .modifier(PhonePanelHeight(active: bottom))
            .background(alignment: .leading) {
                if bottom {
                    // iPhone: the panel's top corners are rounded.
                    let shape = UnevenRoundedRectangle(topLeadingRadius: PigRadius.hero, topTrailingRadius: PigRadius.hero,
                                                       style: .continuous)
                    Group {
                        if reduceTransparency { shape.fill(Color.pigMediaSolidPanel) }
                        else {
                            ZStack {
                                shape.fill(.ultraThinMaterial)
                                shape.fill(Color.pigMediaPanel)
                            }
                        }
                    }
                    .ignoresSafeArea()
                } else {
                    PlayerPanelBackdrop(width: Self.backdropWidth, solidTo: Self.solidTo, reduceTransparency: reduceTransparency)
                }
            }
            .environment(\.colorScheme, .dark)
        }
    }

    package init(
        app: AppModel,
        section: PlayerListSection = .liveGames,
        bottom: Bool = false,
        close: @escaping () -> Void
    ) {
        self.app = app
        self.section = section
        self.bottom = bottom
        self.close = close
    }
}

extension PlayerSidePanel {
    /// The iPad panel's width (its rows and header).
    package static let rowsWidth: CGFloat = 420
    /// Its backdrop runs on past the rows and fades into the picture.
    package static let backdropWidth: CGFloat = 680
    /// How far across the backdrop (0–1) it stays full before it starts to fade: most of the rows' width, so their text
    /// sits on at least ~85 % of the panel.
    package static let solidTo: Double = 0.55
}

/// The iPad side panel's progressively transparent backdrop, as the TV's list has (`CustomPlayerView.channelList`): the
/// blur and the media panel full behind the rows' text at the leading edge, then fading to nothing towards the trailing
/// edge, so the picture shows through beside the rows. Reduce Transparency: the solid media panel, the rows' width only
/// (an opaque fallback, DESIGN.md).
struct PlayerPanelBackdrop: View {
    let width: CGFloat
    let solidTo: Double
    let reduceTransparency: Bool

    /// The mask: opaque up to `solidTo` of the width, then a linear fade to clear at the trailing edge.
    static func fade(solidTo: Double) -> Gradient {
        Gradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: solidTo),
                         .init(color: .clear, location: 1)])
    }

    var body: some View {
        Group {
            if reduceTransparency {
                Rectangle().fill(Color.pigMediaSolidPanel).frame(width: PlayerSidePanel.rowsWidth)
            } else {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Rectangle().fill(Color.pigMediaPanel)
                }
                .frame(width: width)
                .mask(LinearGradient(gradient: Self.fade(solidTo: solidTo), startPoint: .leading, endPoint: .trailing))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// The rows fade out at the list's top and bottom edges instead of being cut off there (progressive transparency).
    /// Off under Reduce Transparency (Codex review of #373): the first and last rows are never left dimmed.
    @ViewBuilder func playerListEdgeFade(_ active: Bool) -> some View {
        if active {
            mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                        .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                startPoint: .top, endPoint: .bottom))
        } else {
            self
        }
    }
}

/// #334: the iPhone's panel takes the lower part of the screen, so the picture stays in view above it.
private struct PhonePanelHeight: ViewModifier {
    let active: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if active {
            content.containerRelativeFrame(.vertical) { height, _ in height * 0.62 }
        } else {
            content
        }
    }
}

private struct PlayerRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Build 31: the touch player's controls, shown and hidden together (a tap
/// on the picture toggles them; `PlayerChromeTimer` hides them after 4 idle
/// seconds unless paused). Always dark: it sits over video.
package struct TouchPlayerChrome: View {
    @ObservedObject package var playback: PlaybackModel
    package let app: AppModel
    /// Not observed (audit R05): the controls draw the favourite heart and
    /// the EPG logo fallback.
    package let browse: BrowseModel
    /// Starts Picture in Picture (nil: no button).
    package let pip: PiPHandle?
    private let library: LibraryStore
    package let close: () -> Void
    /// Opens the list: the channels, or for a play from Sport one of its two sections.
    package let openChannels: (PlayerListSection) -> Void
    package let enterNumber: () -> Void
    /// Any interaction (keeps the controls up).
    package let touch: () -> Void
    /// While the scrub bar is being dragged: where the finger is.
    @State private var dragFraction: Double?
    @State private var busy = false
    @State private var notice: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// #268: Labs › Sync marker button.
    @AppStorage(Labs.syncMarker) private var syncMarker = false

    package init(playback: PlaybackModel, app: AppModel, browse: BrowseModel, pip: PiPHandle? = nil, close: @escaping () -> Void,
         openChannels: @escaping (PlayerListSection) -> Void, enterNumber: @escaping () -> Void,
         touch: @escaping () -> Void) {
        self.playback = playback
        self.app = app
        self.browse = browse
        self.pip = pip
        self.library = browse.library
        self.close = close
        self.openChannels = openChannels
        self.enterNumber = enterNumber
        self.touch = touch
    }

    /// iPad (both size classes regular): labels everywhere, bigger type.
    private var regular: Bool { sizeClass == .regular && verticalSizeClass == .regular }
    /// iPhone in landscape: little height, so the bottom panel drops a line.
    private var short: Bool { verticalSizeClass == .compact }

    package var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let window = playback.seekWindow()
            let paused = playback.player.timeControlStatus == .paused
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 8)
                transport(window: window, paused: paused)
                Spacer(minLength: 8)
                bottomPanel(now: context.date, window: window)
            }
            .padding(.horizontal, regular ? PigSpacing.section : PigSpacing.l)
            .padding(.top, regular ? PigSpacing.l : PigSpacing.s)
            .padding(.bottom, regular ? PigSpacing.xl : PigSpacing.s)
            // Codex review of 406: Start over's eligibility at a programme boundary while the controls show.
            .onChange(of: context.date) { _, now in playback.refreshStartOverIfDue(browse: browse, at: now, infoOpened: false) }
        }
        .onAppear { playback.refreshStartOverIfDue(browse: browse, infoOpened: true) } // the controls opened
        .foregroundStyle(.white)
        .background { shades.allowsHitTesting(false) }
        .environment(\.colorScheme, .dark)
        // #334: a game picked from the live games list that is no longer on air.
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
    }

    // MARK: Top bar

    private var topBar: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(spacing: PigSpacing.m) {
                PlayerCircleButton(icon: "xmark", label: "Close player", size: 44, action: close)
                if regular || short { channelTitle }
                Spacer(minLength: 8)
                if let pip, pip.supported {
                    PlayerCircleButton(icon: "pip.enter", label: "Picture in Picture", size: 44) { touch(); pip.start() }
                        .accessibilityIdentifier("player.pip")
                }
                if syncMarker {
                    // #268: stamps the moment into the server log; the secondary pill, its label the same words.
                    PlayerPillButton(title: SyncMarker.label, icon: "waveform.badge.exclamationmark", compactLabel: true) {
                        touch()
                        if playback.markSoundOutOfStep() { notice = SyncMarker.confirmation }
                    }
                    .accessibilityIdentifier("player.syncMarker")
                }
                // #348 (Mark, 8 Dec 2026: its own list, no longer above the live games): the game's other channels,
                // when it is on more than one.
                if app.playerShowsGames, !app.playerGameChannels.isEmpty {
                    PlayerPillButton(title: PlayerGames.gameChannelsHeader, icon: "tv", compactLabel: true) {
                        touch()
                        openChannels(.otherChannels)
                    }
                    .accessibilityIdentifier("player.otherChannels")
                }
                // #334: "Live games" for a play from Sport; with no other game live it says so instead of opening.
                PlayerPillButton(title: app.playerShowsGames ? PlayerGames.header : PlayerGames.channelsHeader,
                                 icon: "list.bullet.rectangle", prominent: true) {
                    touch()
                    if app.playerShowsGames, !PlayerGames.sections(liveGames, playing: playingGame(liveGames), gameChannels: [])
                        .contains(.liveGames) {
                        notice = PlayerGames.noOthers
                    } else {
                        openChannels(.liveGames)
                    }
                }
                .accessibilityIdentifier("player.channels")
            }
            // iPhone upright: the channel gets its own line under the buttons.
            if !regular && !short { channelTitle.padding(.leading, PigSpacing.xs) }
        }
    }

    /// #334: the live games as they are now (read at the press).
    private var liveGames: [PlayerGame] { PlayerGames.current(front: browse.sportFront, preferences: browse.f1Page) }
    private func playingGame(_ games: [PlayerGame]) -> Int? {
        PlayerGames.playing(games, eventID: app.sportPlay?.eventID, channelID: playback.channel.id)
    }

    private var channelTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(playback.channel.name).font(regular ? .title3.weight(.semibold) : .headline).lineLimit(1)
            if let number = playback.channel.numberText {
                ChannelNumberText(number: number, font: regular ? .subheadline : .caption, onDark: true)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 4)
    }

    // MARK: Centre transport

    private func transport(window: PlayerSeekWindow?, paused: Bool) -> some View {
        HStack(spacing: regular ? PigSpacing.empty : PigSpacing.section) {
            if window != nil {
                PlayerCircleButton(icon: "gobackward.15", label: "Back 15 seconds", size: regular ? 68 : 56) {
                    touch(); playback.skip(-15)
                }
            }
            PlayerCircleButton(icon: paused ? "play.fill" : "pause.fill", label: paused ? "Play" : "Pause",
                               size: regular ? 92 : (short ? 64 : 76)) {
                touch()
                if playback.player.rate == 0 { playback.player.play() } else { playback.player.pause() }
            }
            .accessibilityIdentifier("player.playPause")
            if window != nil {
                PlayerCircleButton(icon: "goforward.15", label: "Forward 15 seconds", size: regular ? 68 : 56) {
                    touch(); playback.skip(15)
                }
            }
        }
    }

    // MARK: Bottom panel

    private func bottomPanel(now: Date, window: PlayerSeekWindow?) -> some View {
        let programme = playback.programme(at: now)
        let next = playback.nextProgramme(after: now)
        return VStack(alignment: .leading, spacing: regular ? PigSpacing.m : PigSpacing.s) {
            // iPad landscape: the actions beside the programme; otherwise
            // (iPad upright, iPhone) on their own row below it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: PigSpacing.l) {
                    programmeInfo(programme: programme, next: next, watching: now)
                    Spacer(minLength: 12)
                    if regular { actions }
                }
                VStack(alignment: .leading, spacing: regular ? PigSpacing.m : PigSpacing.s) {
                    programmeInfo(programme: programme, next: next, watching: now)
                    if regular { ScrollView(.horizontal) { actions }.scrollIndicators(.hidden) }
                }
            }
            scrubRow(now: now, window: window, programme: programme, watching: now)
            if !regular {
                ScrollView(.horizontal) { actions }.scrollIndicators(.hidden)
            }
            if let notice {
                Text(notice).font(.footnote.weight(.semibold)).foregroundStyle(Color.pigMediaAccent)
                    .transition(.opacity)
            }
        }
        .padding(regular ? PigSpacing.xl : PigSpacing.m)
        .background(reduceTransparency ? AnyShapeStyle(Color.pigMediaSolidPanel) : AnyShapeStyle(Color.pigMediaPanel),
                    in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }

    private func programmeInfo(programme: GuideProgramme?, next: GuideProgramme?, watching: Date) -> some View {
            HStack(alignment: .center, spacing: PigSpacing.l) {
                LogoTile(logo: browse.logo(for: playback.channel) ?? playback.channel.logo, client: browse.client,
                         name: playback.channel.name)
                    .frame(width: regular ? 112 : 72, height: regular ? 63 : 40)
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(programme?.title ?? "No programme information")
                        .font(regular ? .title2.bold() : .headline).lineLimit(1)
                    HStack(spacing: PigSpacing.s) {
                        if let programme {
                            Text("\(PlayerInfoText.timeRange(programme)) · \(PlayerInfoText.remaining(programme, at: watching))")
                                .font(regular ? .subheadline : .footnote).foregroundStyle(Color.pigMediaText).lineLimit(1)
                        }
                        // D-67: the measured quality when known, else the decoded picture's height (as the Apple TV's).
                        PlayerQualityBadge(measured: browse.measured(for: playback.channel) ?? playback.channel.measured,
                                           decodedHeight: playback.player.currentItem?.presentationSize.height ?? 0,
                                           font: (regular ? Font.caption : Font.caption2).weight(.semibold))
                    }
                    if !short, let next = PlayerInfoText.next(next) {
                        Text(next).font(.footnote).foregroundStyle(Color.pigMediaText).lineLimit(1)
                    }
                }
                .layoutPriority(1)
            }
    }

    /// #58 option B: Start over (#308, when a recording of the programme on now exists) at the bar's start, Go to live at
    /// its end; the iPhone draws them as icons.
    @ViewBuilder
    private func scrubRow(now: Date, window: PlayerSeekWindow?, programme: GuideProgramme?, watching: Date) -> some View {
        HStack(spacing: PigSpacing.m) {
            if let recording = browse.startOverRecording(channel: playback.channel, at: now) {
                PlayerPillButton(title: PlayerButtonText.startOver, icon: PlayerButtonText.icon(.startOver), compactLabel: true) {
                    touch(); app.startOver(playback, recording: recording)
                }
                .accessibilityIdentifier("player.startOver")
            }
            if let window {
                let fraction = dragFraction ?? window.fraction
                let live = window.isLive(at: fraction)
                Text(leftReadout(window: window, fraction: fraction, now: now))
                    .font(.footnote.weight(.semibold)).pigFigures()
                    .frame(minWidth: regular ? 96 : 64, alignment: .leading)
                    .lineLimit(1)
                TouchScrubBar(fraction: fraction, changed: { value in
                    dragFraction = value
                    touch()
                }, ended: { value in
                    playback.seek(toFraction: value)
                    dragFraction = nil
                    touch()
                }, skip: { seconds in touch(); playback.skip(seconds) })
                .accessibilityLabel("Position")
                .accessibilityValue(window.readout(at: fraction))
                liveControl(live: live && dragFraction == nil)
            } else if let programme {
                // No buffer to scrub: the programme's progress, live.
                Text(now.formatted(date: .omitted, time: .shortened))
                    .font(.footnote.weight(.semibold)).pigFigures()
                PigProgressBar(fraction: PlayerInfoText.progress(programme, at: watching), height: 6)
                liveControl(live: true)
            }
        }
    }

    /// At the live edge the clock; otherwise how far behind.
    private func leftReadout(window: PlayerSeekWindow, fraction: Double, now: Date) -> String {
        if window.isLive(at: fraction) { return now.formatted(date: .omitted, time: .shortened) }
        return "−\(PlayerTimeMath.behindText(window.behindLive(at: fraction)))"
    }

    @ViewBuilder
    private func liveControl(live: Bool) -> some View {
        if live {
            // S1 (D-85): the red dot and "Live" in the live-text red, no capitals.
            PigLiveLabel(text: "Live", font: .footnote.weight(.semibold), identifier: "player.live")
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, PigSpacing.m).frame(minHeight: 44)
        } else {
            PlayerPillButton(title: "Go to live", icon: "forward.end.fill", compactLabel: true) {
                touch(); playback.goToLive()
            }
            .accessibilityIdentifier("player.goToLive")
        }
    }

    private var actions: some View {
        let favourite = browse.isFavourite(playback.channel)
        return HStack(spacing: PigSpacing.m) {
            PlayerPillButton(title: favourite ? "In favourites" : "Favourite", icon: favourite ? "heart.fill" : "heart",
                             iconOnly: !regular, accessibility: favourite ? "Remove from favourites" : "Add to favourites") {
                touch(); busy = true
                Task {
                    let result = await PlayerCommands.setFavourite(!favourite, channel: playback.channel, browse: browse)
                    busy = false
                    notice = result.notice
                }
            }
            PlayerPillButton(title: "Record", icon: "record.circle", iconOnly: !regular, accessibility: "Record this programme") {
                touch(); busy = true
                Task {
                    notice = await PlayerCommands.recordNow(playback: playback, browse: browse)
                    busy = false
                }
            }
            if let previous = app.previousChannel, previous.id != playback.channel.id {
                PlayerPillButton(title: "Last channel", icon: "arrow.uturn.backward", iconOnly: !regular,
                                 accessibility: "Last channel, \(previous.name)") {
                    touch(); app.returnToPreviousChannel()
                }
            }
            PlayerCircleButton(icon: "chevron.down", label: "Previous channel", size: 44) { touch(); app.zap(-1) }
            PlayerCircleButton(icon: "chevron.up", label: "Next channel", size: 44) { touch(); app.zap(1) }
            PlayerPillButton(title: "Go to number", icon: "number", iconOnly: !regular, accessibility: "Go to channel number") {
                touch(); enterNumber()
            }
        }
        .disabled(busy)
    }

    private var shades: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Color.pigMediaCanvas.opacity(reduceTransparency ? 0.9 : 0.82), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: regular ? 170 : 130)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, Color.pigMediaCanvas.opacity(reduceTransparency ? 0.95 : 0.82)], startPoint: .top, endPoint: .bottom)
                .frame(height: regular ? 340 : 260)
        }
        .ignoresSafeArea()
    }

}

/// Rule 33 (D-85): the touch player's controls are a translucent white fill (18% at rest, 20% prominent) over the dark
/// panel, never outlined.
nonisolated enum PlayerButtonFill {
    static let restOpacity: Double = 0.18
    static let prominentOpacity: Double = 0.2
    @MainActor static var rest: Color { Color.pigMediaText.opacity(restOpacity) }
    @MainActor static var prominent: Color { Color.pigMediaText.opacity(prominentOpacity) }
}

/// A round control: white glyph on a dark translucent circle.
package struct PlayerCircleButton: View {
    package let icon: String
    package let label: String
    package var size: CGFloat = 44
    package let action: () -> Void
    package var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                // Rule 33 (D-85): a translucent white fill over the panel, never an outline.
                .background(Circle().fill(PlayerButtonFill.rest))
                .background(Circle().fill(Color.pigMediaPanel))
                .contentShape(Circle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(label)
    }

    package init(icon: String, label: String, size: CGFloat = 44, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.action = action
    }
}

/// A pill control: icon and label (or the icon alone in a 44 pt circle).
package struct PlayerPillButton: View {
    package let title: String
    package let icon: String
    package var prominent = false
    package var iconOnly = false
    /// Label only on wide screens (the icon stays).
    package var compactLabel = false
    package var accessibility: String? = nil
    package let action: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    package var body: some View {
        Button(action: action) {
            Group {
                if iconOnly {
                    Image(systemName: icon).frame(width: 44, height: 44)
                } else {
                    Label(title, systemImage: icon)
                        .labelStyle(compactLabel && sizeClass != .regular ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, prominent ? PigSpacing.l : PigSpacing.l)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .font(prominent ? .body.weight(.semibold) : .subheadline.weight(.semibold))
            // Rule 33 (D-85): a translucent white fill, never an outline.
            .background(Capsule().fill(prominent ? PlayerButtonFill.prominent : PlayerButtonFill.rest))
            .background(Capsule().fill(prominent ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.pigMediaPanel)))
            .contentShape(Capsule())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(accessibility ?? title)
    }

    package init(
        title: String,
        icon: String,
        prominent: Bool = false,
        iconOnly: Bool = false,
        compactLabel: Bool = false,
        accessibility: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.prominent = prominent
        self.iconOnly = iconOnly
        self.compactLabel = compactLabel
        self.accessibility = accessibility
        self.action = action
    }
}

/// The touch players' press look. Codex review of 406: it also tells the player's `PlayerControlHold` while a finger is
/// down on the control, so the idle timer never hides a control from under a press.
package struct PlayerPressStyle: ButtonStyle {
    package func makeBody(configuration: Configuration) -> some View {
        PlayerPressLabel(configuration: configuration)
    }

    package init() {}
}

private struct PlayerPressLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.playerControlHold) private var hold
    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in hold?.set(pressed) }
            .onDisappear { if configuration.isPressed { hold?.set(false) } }
    }
}

/// Codex review of 406: the controls a finger is on (a player button from touch-down to release or cancel, the scrub
/// bar while dragging). The touch players' idle timers do not hide the controls while it is held, and count the idle
/// time from its release.
@MainActor final package class PlayerControlHold {
    private var pressed = 0
    private(set) package var releasedAt: Date?
    package var held: Bool { pressed > 0 }

    package func set(_ down: Bool, now: Date = Date()) {
        if down { pressed += 1; return }
        guard pressed > 0 else { return }
        pressed -= 1
        if pressed == 0 { releasedAt = now }
    }

    /// The later of `input` and the last release.
    package func lastInput(_ input: Date) -> Date { max(input, releasedAt ?? .distantPast) }
}

private struct PlayerControlHoldKey: EnvironmentKey {
    static let defaultValue: PlayerControlHold? = nil
}

extension EnvironmentValues {
    /// The touch player's `PlayerControlHold` (nil outside one).
    var playerControlHold: PlayerControlHold? {
        get { self[PlayerControlHoldKey.self] }
        set { self[PlayerControlHoldKey.self] = newValue }
    }
}

/// The draggable scrub bar: a 44 pt tall touch area around a 6 pt track.
/// `changed` follows the finger; `ended` seeks. VoiceOver adjusts by 15 s.
package struct TouchScrubBar: View {
    package let fraction: Double
    package let changed: (Double) -> Void
    package let ended: (Double) -> Void
    package let skip: (Double) -> Void
    /// 1.10.0 (Codex): the drag let go or was cancelled; the iPad clears its preview (a cancel never seeks).
    package var released: (() -> Void)? = nil
    /// Codex review of 406: a drag in progress (reset by SwiftUI on a cancel too) holds the controls up.
    @GestureState private var dragging = false
    @Environment(\.playerControlHold) private var hold
    package var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knob: CGFloat = 22
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.3)).frame(height: 6)
                Capsule().fill(Color.pigMediaAccent).frame(width: max(0, width * fraction), height: 6)
                Circle().fill(Color.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.4), radius: 3)
                    .offset(x: min(max(0, width * fraction - knob / 2), max(0, width - knob)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { changed(PlayerSeekWindow.fraction(forX: $0.location.x, width: width)) }
                .onEnded { ended(PlayerSeekWindow.fraction(forX: $0.location.x, width: width)) })
        }
        .frame(height: 44)
        .onChange(of: dragging) { _, down in hold?.set(down); if !down { released?() } }
        .onDisappear { if dragging { hold?.set(false) } }
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            skip(direction == .increment ? 15 : -15)
        }
        .accessibilityIdentifier("player.scrub")
    }

    package init(
        fraction: Double,
        changed: @escaping (Double) -> Void,
        ended: @escaping (Double) -> Void,
        skip: @escaping (Double) -> Void,
        released: (() -> Void)? = nil
    ) {
        self.fraction = fraction
        self.changed = changed
        self.ended = ended
        self.skip = skip
        self.released = released
    }
}
#endif
