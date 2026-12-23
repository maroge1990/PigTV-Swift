import AVFoundation
import GuideCore
import PigBase
import PigState
import PlayerCore
import SportCore
#if os(iOS)
import SwiftUI

// The iPhone's players (SPEC-iphone section 5, board 6 B): the iPad's live and recording players (`PadLivePlayerChrome`,
// `PadRecordingChrome`: the same buttons, rules and identifiers) drawn as a slim card along the foot of a sideways iPhone.
// One tap on the picture shows Close and Picture in Picture, the transport and the card; a second hides them. The lists
// open above the card at its right. An iPad window too narrow for the iPad's card draws it too, in two tiers.

// MARK: Layout

/// The slim card's numbers (a 844 x 390 iPhone: the card 726 x 113 at x 59, y 256).
nonisolated enum PlayerPhoneLayout {
    /// The gap to the screen's edge where there is no safe area to keep clear of.
    static let edge: CGFloat = 16
    static let bottom: CGFloat = 21
    static let inset: CGFloat = 16
    static let paddingTop: CGFloat = 9
    static let paddingBottom: CGFloat = 10
    /// The buttons: a 42 circle and up to two lines of words.
    static let buttonRow: CGFloat = 72
    static let buttonGap: CGFloat = 4
    static let cell: CGFloat = 58
    static let rowGap: CGFloat = 6
    static let progress: CGFloat = 16
    static let identity: CGFloat = 40
    /// Under this width the identity has its own tier above the buttons.
    static let oneTierWidth: CGFloat = 560

    static let badge: CGFloat = 34
    static let name: CGFloat = 17
    static let score: CGFloat = 30
    static let small: CGFloat = 12.5
    static let clock: CGFloat = 13
    /// A game's words in a list.
    static let gameWords: CGFloat = 14

    static func tiers(cardWidth: CGFloat) -> Int { cardWidth < oneTierWidth ? 2 : 1 }

    static func cardHeight(cardWidth: CGFloat) -> CGFloat {
        let one = paddingTop + buttonRow + rowGap + progress + paddingBottom
        return tiers(cardWidth: cardWidth) == 1 ? one : one + identity + rowGap
    }

    /// The card, in the screen's points: as wide as the safe area, the same both sides whichever way the phone is turned.
    static func card(in screen: CGSize, safe: EdgeInsets) -> CGRect {
        let side = max(edge, safe.leading, safe.trailing)
        let width = max(0, screen.width - side * 2)
        let height = cardHeight(cardWidth: width)
        return CGRect(x: side, y: screen.height - max(bottom, safe.bottom) - height, width: width, height: height)
    }

    /// A button's cell: 58, less where five would not fit (a narrow iPad window).
    static func cell(cardWidth: CGFloat, count: Int) -> CGFloat {
        guard count > 0 else { return cell }
        let gaps = CGFloat(count - 1) * buttonGap
        return min(cell, ((cardWidth - inset * 2 - gaps) / CGFloat(count)).rounded(.down))
    }

    static func pillTop(safe: EdgeInsets) -> CGFloat { max(edge, safe.top) }

    /// Pause's centre: midway down the picture, higher where the card would crowd it.
    static func transportCentre(in screen: CGSize, card: CGRect) -> CGPoint {
        CGPoint(x: screen.width / 2, y: min(screen.height / 2, card.minY - 91))
    }

    // MARK: Lists

    static let listWidth: CGFloat = 330
    static let listGap: CGFloat = 6
    static let listPadding: CGFloat = 6
    static let listRow: CGFloat = 52
    static let listRowGap: CGFloat = 3
    /// The rows that show; the rest scroll.
    static let listRows = 4
    static let trackRow: CGFloat = 44
    static let trackHeader: CGFloat = 26

    static func rowsHeight(_ rows: Int) -> CGFloat { CGFloat(rows) * listRow + CGFloat(max(0, rows - 1)) * listRowGap }

    static func listHeight(count: Int) -> CGFloat { rowsHeight(min(max(1, count), listRows)) + listPadding * 2 }

    /// Audio & subtitles: its rows and headings, no higher than four rows of the other lists.
    static func tracksHeight(rows: Int, sections: Int) -> CGFloat {
        min(CGFloat(rows) * trackRow + CGFloat(sections) * trackHeader, rowsHeight(listRows)) + listPadding * 2
    }

    /// Above the card, in from its right edge. On a narrow card, no higher than under Close, with `noticeAbove` leaving Back
    /// to its place there: in a short window the rest scrolls.
    static func list(card: CGRect, height: CGFloat, safe: EdgeInsets, noticeAbove: Bool = false) -> CGRect {
        let width = min(listWidth, card.width)
        let right = card.maxX - min(inset, card.width - width)
        var height = height
        if tiers(cardWidth: card.width) == 2 {
            let top = pillTop(safe: safe) + PlayerControlLook.phone().pillHeight + PigSpacing.s
                + (noticeAbove ? PigTouch.minTarget + PigSpacing.s : 0)
            height = min(height, max(listRow + listPadding * 2, card.minY - listGap - top))
        }
        return CGRect(x: right - width, y: card.minY - listGap - height, width: width, height: height)
    }

    /// "Jumped to live · Back to …" above the card's right end; with a list open, beside it, or over it on a narrow card.
    static func notice(card: CGRect, list: CGRect?) -> CGRect {
        let row = CGRect(x: card.minX, y: card.minY - PigSpacing.s - PigTouch.minTarget, width: card.width, height: PigTouch.minTarget)
        guard let list else { return row }
        guard tiers(cardWidth: card.width) == 1 else {
            return CGRect(x: row.minX, y: list.minY - PigSpacing.s - row.height, width: row.width, height: row.height)
        }
        return CGRect(x: row.minX, y: row.minY, width: list.minX - PigSpacing.s - row.minX, height: row.height)
    }

    /// The buttons with a place on a recording's progress line. A narrow card has one place, Skip break's or Go to live's,
    /// held while either could come, so the bar never changes length under a finger.
    static func slots(_ kinds: [PlayerButton], inBreak: Bool, cardWidth: CGFloat) -> [PlayerButton] {
        guard tiers(cardWidth: cardWidth) == 2, !kinds.isEmpty else { return kinds }
        return [inBreak || !kinds.contains(.goLive) ? .skipBreak : .goLive]
    }

    // MARK: Progress line

    static let lineGap: CGFloat = 12
    static let startSlot: CGFloat = 60
    /// "● Live" or Go to live: one width, so the bar never changes length under a finger.
    static let liveSlot: CGFloat = 86
    static let timeSlot: CGFloat = 56
    static let recordingSlot: CGFloat = 92

    /// A recording's bar, in the card: between the times, and before `slots` places held for Skip break and Go to live. A
    /// narrow card leaves out the time remaining.
    static func recordingBar(cardWidth: CGFloat, slots: Int) -> ClosedRange<CGFloat> {
        let left = inset + timeSlot + lineGap
        let remaining = tiers(cardWidth: cardWidth) == 1 ? timeSlot + lineGap : 0
        let right = cardWidth - inset - remaining - CGFloat(slots) * (recordingSlot + lineGap)
        return left...max(left, right)
    }
}

nonisolated extension PlayerControlLook {
    /// The iPhone's (board 6 B). A button's words are 11, the smallest the app draws on touch.
    static func phone(cell: CGFloat = PlayerPhoneLayout.cell) -> PlayerControlLook {
        PlayerControlLook(buttonCell: cell, buttonCircle: 42, buttonLabel: PigType.micro, buttonLabelGap: 4,
                          circleType: 16, circleTypeLong: 14, skipCircle: 48, pauseCircle: 62, skipOffset: 94,
                          pillHeight: 40, pillText: 14.5, barPillHeight: 26, barPillText: PlayerPhoneLayout.small, plain: true)
    }
}

// MARK: The card

/// The slim card: who or what is playing, the buttons, and the progress line under them.
struct PlayerPhoneCard<Identity: View, Buttons: View, Line: View>: View {
    let size: CGSize
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let buttons: () -> Buttons
    @ViewBuilder let line: () -> Line
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let layout = PlayerPhoneLayout.self
        VStack(spacing: layout.rowGap) {
            if layout.tiers(cardWidth: size.width) == 1 {
                HStack(spacing: PigSpacing.m) {
                    identity().frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .top, spacing: layout.buttonGap) { buttons() }
                        .frame(height: layout.buttonRow, alignment: .top)
                }
                .frame(height: layout.buttonRow)
                .zIndex(1) // the scrub bar's touch area reaches up under the buttons' words
            } else {
                identity().frame(maxWidth: .infinity, alignment: .leading).frame(height: layout.identity)
                HStack(alignment: .top, spacing: layout.buttonGap) { buttons() }
                    .frame(maxWidth: .infinity).frame(height: layout.buttonRow, alignment: .top)
                    .zIndex(1)
            }
            HStack(spacing: layout.lineGap) { line() }
                .font(.system(size: layout.small, weight: .semibold))
                .lineLimit(1)
                .frame(height: layout.progress)
        }
        .padding(.horizontal, layout.inset)
        .padding(.top, layout.paddingTop)
        .padding(.bottom, layout.paddingBottom)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(reduceTransparency ? Color.pigMediaSolidPanel : Color.pigMediaPanel,
                    in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .contentShape(Rectangle()) // a tap beside a button is not a tap on the picture
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.pad.card")
    }
}

/// The two sides on one line: badge, short name, score, short name, badge, then where the game is up to. No league or
/// channel line. Names that don't fit are drawn a little smaller, then as codes.
struct PlayerPhoneSides: View {
    let home: PadCardTeam
    let away: PadCardTeam
    let league: String
    let client: APIClient?
    let score: String?
    /// Live: red, with the dot.
    var clock: String? = nil
    var caption: String? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(scale: 1) { $0.shortName ?? $0.name }
            row(scale: PadPlayerCard.nameScale) { $0.shortName ?? $0.name }
            row(scale: 1) { $0.code ?? $0.shortName ?? $0.name }
            row(scale: 1, tight: true) { $0.code ?? $0.shortName ?? $0.name }
        }
    }

    private func row(scale: CGFloat, tight: Bool = false, words: (PadCardTeam) -> String) -> some View {
        HStack(spacing: tight ? PigSpacing.xs : PigSpacing.s) {
            badge(home)
            name(words(home), home, scale: scale, tight: tight)
            scoreView(tight: tight).padding(.horizontal, tight ? 0 : PigSpacing.xs)
            name(words(away), away, scale: scale, tight: tight)
            badge(away)
            Group {
                if let clock {
                    PigLiveLabel(text: clock, font: .system(size: PlayerPhoneLayout.clock, weight: .bold), identifier: "player.card.clock")
                        .pigFigures()
                } else if let caption {
                    Text(caption).font(.system(size: PlayerPhoneLayout.clock, weight: .semibold))
                }
            }
            .lineLimit(1).fixedSize(horizontal: !tight, vertical: false)
        }
        .environment(\.colorScheme, .dark)
    }

    private func badge(_ team: PadCardTeam) -> some View {
        SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: PlayerPhoneLayout.badge,
                   monogram: team.code)
            .frame(width: PlayerPhoneLayout.badge, height: PlayerPhoneLayout.badge)
    }

    private func name(_ words: String, _ team: PadCardTeam, scale: CGFloat, tight: Bool) -> some View {
        Text(words).font(.system(size: PlayerPhoneLayout.name * scale, weight: .bold)).lineLimit(1)
            .minimumScaleFactor(tight ? 0.6 : 1).fixedSize(horizontal: !tight, vertical: false)
            .accessibilityLabel(team.name)
    }

    @ViewBuilder private func scoreView(tight: Bool) -> some View {
        if let score {
            Text(SportScoreText.card(score)).font(.system(size: PlayerPhoneLayout.score, weight: .heavy)).pigFigures()
                .lineLimit(1).minimumScaleFactor(tight ? 0.5 : 1).fixedSize(horizontal: !tight, vertical: false)
                .accessibilityLabel(score)
                .accessibilityIdentifier("player.card.score")
        } else {
            Text(PlayerRecordingScore.hiddenMark).font(.system(size: PigType.sectionTitle, weight: .regular))
                .accessibilityIdentifier("player.card.versus")
        }
    }
}

/// Anything else: the channel's logo, what is on, and when.
struct PlayerPhoneTitle: View {
    let logo: String?
    let channelName: String
    let client: APIClient?
    let title: String
    let time: String?

    var body: some View {
        HStack(spacing: PigSpacing.m) {
            LogoTile(logo: logo, client: client, name: channelName)
                .frame(width: 60, height: PlayerPhoneLayout.badge)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(channelName)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(title).font(.system(size: PlayerPhoneLayout.name, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityIdentifier("player.card.title")
                if let time {
                    Text(time).font(.system(size: PlayerPhoneLayout.clock, weight: .semibold)).pigFigures().lineLimit(1)
                        .accessibilityIdentifier("player.card.time")
                }
            }
        }
    }
}

// MARK: Lists

/// A list above the card: four rows show and the rest scroll. The open button is rose, so it needs no heading.
struct PlayerPhoneList<Content: View>: View {
    var scrollTo: Int? = nil
    let identifier: String
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: PlayerPhoneLayout.listRowGap) { content() }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .onAppear { if let scrollTo { proxy.scrollTo(scrollTo, anchor: .center) } }
        }
        .padding(PlayerPhoneLayout.listPadding)
        .background(Color.pigMediaSolidPanel.opacity(reduceTransparency ? 1 : 0.93),
                    in: RoundedRectangle(cornerRadius: PigRadius.hero - PigSpacing.xs, style: .continuous))
        .foregroundStyle(Color.pigMediaText)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// A live game: its sides one above the other with their scores, and its clock at the right. A race has its title and league.
struct PlayerPhoneGameRow: View {
    let game: PlayerGame
    let client: APIClient?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: PigSpacing.s) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    if let sides = game.sides, sides.count == 2 {
                        side(sides[0])
                        side(sides[1])
                    } else {
                        Text(game.title).font(.system(size: PlayerPhoneLayout.gameWords, weight: .semibold))
                        Text(game.league).font(.system(size: PigType.caption, weight: .medium))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    let status = PlayerGame.statusText(game.clock, live: game.live)
                    if game.live {
                        PigLiveLabel(text: status, font: .system(size: PlayerPhoneLayout.clock, weight: .bold),
                                     identifier: "player.pad.game.\(game.id).clock").pigFigures()
                    } else {
                        Text(status).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                    }
                }
                .minimumScaleFactor(0.8)
                .frame(width: 88, alignment: .trailing)
            }
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.s)
            .frame(maxWidth: .infinity).frame(height: PlayerPhoneLayout.listRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityIdentifier("player.pad.game.\(game.id)")
    }

    private func side(_ side: PlayerGame.Side) -> some View {
        HStack(spacing: PigSpacing.s) {
            SportBadge(name: side.name, logo: side.logo, league: game.game.league, client: client, size: 20, monogram: side.code)
                .frame(width: 20, height: 20)
            Text(side.switcherName).font(.system(size: PlayerPhoneLayout.gameWords, weight: .semibold))
            Spacer(minLength: PigSpacing.xs)
            if let score = side.score {
                Text(score).font(.system(size: PlayerPhoneLayout.gameWords, weight: .bold)).pigFigures()
            }
        }
        .frame(height: 22)
    }
}

/// Audio & subtitles above the card: a tap chooses and the list stays, so both can be set.
struct PlayerPhoneTracks: View {
    let audio: [PlaybackModel.MediaTrack]
    let subtitles: [PlaybackModel.MediaTrack]
    let select: (String) -> Void

    struct Section {
        let title: String
        let tracks: [PlaybackModel.MediaTrack]
    }

    static func sections(audio: [PlaybackModel.MediaTrack], subtitles: [PlaybackModel.MediaTrack]) -> [Section] {
        [Section(title: "Audio", tracks: audio.count > 1 ? audio : []), Section(title: "Subtitles", tracks: subtitles)]
            .filter { !$0.tracks.isEmpty }
    }

    static func height(audio: [PlaybackModel.MediaTrack], subtitles: [PlaybackModel.MediaTrack]) -> CGFloat {
        let sections = sections(audio: audio, subtitles: subtitles)
        return PlayerPhoneLayout.tracksHeight(rows: sections.reduce(0) { $0 + $1.tracks.count }, sections: sections.count)
    }

    var body: some View {
        PlayerPhoneList(identifier: "player.tracks") {
            VStack(spacing: 0) {
                ForEach(Self.sections(audio: audio, subtitles: subtitles), id: \.title) { section in
                    Text(section.title).font(.system(size: PlayerPhoneLayout.clock, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: PlayerPhoneLayout.trackHeader)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.tracks) { track in row(track) }
                }
            }
            .padding(.horizontal, PigSpacing.s)
        }
    }

    private func row(_ track: PlaybackModel.MediaTrack) -> some View {
        Button { select(track.id) } label: {
            HStack {
                Text(track.name).font(.system(size: PigType.secondary, weight: .semibold)).lineLimit(1)
                Spacer()
                if track.selected { Image(systemName: "checkmark").font(.system(size: PigType.secondary, weight: .semibold)) }
            }
            .frame(height: PlayerPhoneLayout.trackRow).contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityAddTraits(track.selected ? .isSelected : [])
    }
}

// MARK: Live

extension PadLivePlayerChrome {
    /// The iPhone's: the same buttons and lists as the iPad's `layers`, around the slim card.
    @ViewBuilder
    func phoneLayers(screen: PadScreen, now: Date, games: [PlayerGame]) -> some View {
        let layout = PlayerPhoneLayout.self
        let card = layout.card(in: screen.size, safe: screen.safe)
        let buttons = cardButtons()
        ZStack(alignment: .topLeading) {
            HStack(spacing: PigSpacing.xs) {
                PadGlassPill(title: "Close", icon: "xmark") { close() }
                    .accessibilityIdentifier("player.close")
                if let pip, pip.supported {
                    PadGlassPill(title: "Picture in Picture", icon: "pip.enter") { touch(); pip.start() }
                        .accessibilityIdentifier("player.pip")
                }
                Spacer(minLength: 0)
                // #268: under an open list there is no room for it.
                if syncMarker, !state.panelOpen {
                    PadGlassPill(title: SyncMarker.label, icon: "waveform.badge.exclamationmark") {
                        touch()
                        if playback.markSoundOutOfStep() { notice = SyncMarker.confirmation }
                    }
                    .accessibilityIdentifier("player.syncMarker")
                }
            }
            .frame(width: card.width)
            .offset(x: card.minX, y: layout.pillTop(safe: screen.safe))
            if state.showsTransport {
                PadTransport(paused: playback.player.timeControlStatus == .paused, canSkip: playback.seekWindow() != nil,
                             back: { touch(); playback.skip(-PadPlayerLayout.skipSeconds) },
                             playPause: {
                                 touch()
                                 if playback.player.rate == 0 { playback.player.play() } else { playback.player.pause() }
                             },
                             forward: { touch(); playback.skip(PadPlayerLayout.skipSeconds) })
                    .position(layout.transportCentre(in: screen.size, card: card))
                    .transition(.opacity)
            }
            PlayerPhoneCard(size: card.size) {
                phoneIdentity(games: games, now: now)
            } buttons: {
                ForEach(buttons, id: \.self) { cardButton($0, games: games, now: now) }
            } line: {
                phoneProgress(now: now)
            }
            .offset(x: card.minX, y: card.minY)
            if let notice {
                PadNotice(text: notice)
                    .frame(width: screen.size.width)
                    .offset(y: card.minY - PigSpacing.s - 40)
                    .transition(.opacity)
            }
            if let open = state.list {
                phoneList(open, card: card, safe: screen.safe, games: games, now: now)
            } else if state.tracks {
                placed(card: card, safe: screen.safe, height: PlayerPhoneTracks.height(audio: playback.audioTracks, subtitles: playback.subtitleTracks)) {
                    PlayerPhoneTracks(audio: playback.audioTracks, subtitles: playback.subtitleTracks) { touch(); playback.selectTrack($0) }
                }
            }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
        .environment(\.playerControlLook, .phone(cell: layout.cell(cardWidth: card.width, count: buttons.count)))
    }

    @ViewBuilder
    private func phoneIdentity(games: [PlayerGame], now: Date) -> some View {
        if let game = sportGame(games), let sides = game.sides {
            let status = PlayerGame.statusText(game.clock, live: game.live)
            let score = sides.allSatisfy { $0.score != nil } ? "\(sides[0].score ?? "") – \(sides[1].score ?? "")" : nil
            PlayerPhoneSides(home: team(sides[0]), away: team(sides[1]), league: game.game.league, client: browse.client,
                             score: score, clock: game.live ? status : nil, caption: game.live ? nil : status)
        } else {
            // Once rewound, what is on screen, not what is live.
            let programme = playback.programme(at: viewing(now))
            PlayerPhoneTitle(logo: browse.logo(for: playback.channel) ?? playback.channel.logo,
                             channelName: playback.channel.name, client: browse.client,
                             title: programme?.title ?? "No programme information",
                             time: programme.map { PlayerInfoText.timeRange($0) })
        }
    }

    @ViewBuilder
    private func phoneProgress(now: Date) -> some View {
        let layout = PlayerPhoneLayout.self
        let watched = viewing(now)
        let programme = playback.programme(at: watched)
        let window = playback.seekWindow()
        let fraction = dragFraction ?? window?.fraction
        let live = window.map { $0.isLive(at: fraction ?? $0.fraction) } ?? true
        Text(startText(programme: programme, window: window, fraction: fraction, now: watched)).pigFigures()
            .minimumScaleFactor(0.8)
            .frame(width: layout.startSlot, alignment: .leading)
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
        }
        Group {
            if live && dragFraction == nil {
                PigLiveLabel(text: "Live", font: .system(size: layout.small, weight: .semibold), identifier: "player.live")
            } else {
                PadBarPill(title: "Go to live", icon: "forward.end.fill") { touch(); playback.goToLive() }
                    .accessibilityIdentifier("player.goToLive")
            }
        }
        .frame(width: layout.liveSlot, alignment: .trailing)
    }

    @ViewBuilder
    private func phoneList(_ button: PadPlayerButton, card: CGRect, safe: EdgeInsets, games: [PlayerGame], now: Date) -> some View {
        switch button {
        case .liveGames:
            let rows = PadPlayerCard.liveGames(games, playing: playingGame(games))
            placed(card: card, safe: safe, height: PlayerPhoneLayout.listHeight(count: rows.count)) {
                PlayerPhoneList(identifier: "player.pad.list.liveGames") {
                    if rows.isEmpty {
                        // The last other game ended while the list was open.
                        Text(PlayerGames.noOthers).font(.system(size: PigType.secondary, weight: .semibold))
                            .frame(height: PlayerPhoneLayout.listRow)
                    }
                    ForEach(rows) { game in
                        PlayerPhoneGameRow(game: game, client: browse.client) {
                            touch(); state.choseRow()
                            app.playSportGame(game)
                        }
                    }
                }
            }
        case .quality:
            let feeds = qualityFeeds
            placed(card: card, safe: safe, height: PlayerPhoneLayout.listHeight(count: feeds.count)) {
                PlayerPhoneList(scrollTo: feeds.firstIndex { $0.id == playback.channel.id }, identifier: "player.pad.list.quality") {
                    ForEach(Array(feeds.enumerated()), id: \.offset) { index, _ in
                        qualityRow(feeds, index).frame(height: PlayerPhoneLayout.listRow).id(index)
                    }
                }
            }
        case .channels:
            let channels = app.playerChannels
            placed(card: card, safe: safe, height: PlayerPhoneLayout.listHeight(count: channels.count)) {
                PlayerPhoneList(scrollTo: channels.firstIndex { $0.id == playback.channel.id }, identifier: "player.pad.list.channels") {
                    ForEach(0..<channels.count, id: \.self) { index in
                        zapRow(channels, index, now: now).frame(height: PlayerPhoneLayout.listRow).id(index)
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    private func placed<Content: View>(card: CGRect, safe: EdgeInsets, height: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        let frame = PlayerPhoneLayout.list(card: card, height: height, safe: safe)
        return content()
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .transition(.opacity)
    }
}

// MARK: Recordings

extension PadRecordingChrome {
    @ViewBuilder
    func phoneLayers(screen: PadScreen, timeline: RecordingTimeline?) -> some View {
        let layout = PlayerPhoneLayout.self
        let card = layout.card(in: screen.size, safe: screen.safe)
        let buttons = self.buttons
        let bar = layout.recordingBar(cardWidth: card.width, slots: phoneSlots(cardWidth: card.width).count)
        let tracks = state.tracks
            ? layout.list(card: card, height: PlayerPhoneTracks.height(audio: model.audioTracks, subtitles: model.subtitleTracks),
                          safe: screen.safe, noticeAbove: true) : nil // held, so no row moves as Back to goes
        ZStack(alignment: .topLeading) {
            HStack(spacing: PigSpacing.xs) {
                PadGlassPill(title: "Close", icon: "xmark") { close() }
                    .accessibilityIdentifier("recording.close")
                if pip.supported {
                    PadGlassPill(title: "Picture in Picture", icon: "pip.enter") { touch(); pip.start() }
                        .accessibilityIdentifier("recording.pip")
                }
            }
            .offset(x: card.minX, y: layout.pillTop(safe: screen.safe))
            if state.showsTransport {
                PadTransport(paused: model.paused, canSkip: true, playPauseID: "recording.playPause",
                             back: { touch(); model.skip(-PadPlayerLayout.skipSeconds) },
                             playPause: { touch(); model.togglePause() },
                             forward: { touch(); model.skip(PadPlayerLayout.skipSeconds) })
                    .position(layout.transportCentre(in: screen.size, card: card))
                    .transition(.opacity)
            }
            PlayerPhoneCard(size: card.size) {
                phoneIdentity
            } buttons: {
                ForEach(buttons, id: \.self) { cardButton($0) }
            } line: {
                phoneProgress(timeline: timeline, bar: bar, cardWidth: card.width)
            }
            .offset(x: card.minX, y: card.minY)
            if let undo = model.goLiveUndo {
                let place = layout.notice(card: card, list: tracks)
                undoNotice(undo)
                    .frame(width: place.width, height: place.height, alignment: tracks == nil ? .trailing : .leading)
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
            if let drag = dragFraction, let timeline, let store = model.thumbnails {
                // The picture under the finger, above the knob.
                let x = card.minX + bar.lowerBound + (bar.upperBound - bar.lowerBound) * CGFloat(drag) - 96
                PadThumbnailPreview(store: store, time: timeline.end * drag)
                    .offset(x: min(max(x, card.minX), card.maxX - 192), y: card.minY - PigSpacing.s - 108)
                    .allowsHitTesting(false)
            }
            if let frame = tracks {
                PlayerPhoneTracks(audio: model.audioTracks, subtitles: model.subtitleTracks) { touch(); model.selectTrack($0) }
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .transition(.opacity)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
        .environment(\.playerControlLook, .phone(cell: layout.cell(cardWidth: card.width, count: buttons.count)))
    }

    private func phoneSlots(cardWidth: CGFloat) -> [PlayerButton] {
        // Held while a finger is on the bar: its length never changes under it, whatever arrives.
        if dragFraction != nil, let dragSlots { return dragSlots }
        return PlayerPhoneLayout.slots(slotKinds, inBreak: model.inBreak != nil, cardWidth: cardWidth)
    }

    @ViewBuilder
    private var phoneIdentity: some View {
        let recording = model.recording
        if let card = RecordingSportCard.make(recording, context: sport()) {
            PlayerPhoneSides(home: PadCardTeam(name: card.home.name, logo: card.home.logo),
                             away: PadCardTeam(name: card.away.name, logo: card.away.logo),
                             league: card.league, client: model.artworkClient, score: card.score, caption: card.caption)
        } else {
            PlayerPhoneTitle(logo: recording.channel_logo, channelName: recording.channel_name ?? "Recording",
                             client: model.artworkClient, title: recording.title,
                             time: recording.started.map { $0.formatted(date: .abbreviated, time: .shortened) })
        }
    }

    @ViewBuilder
    private func phoneProgress(timeline: RecordingTimeline?, bar: ClosedRange<CGFloat>, cardWidth: CGFloat) -> some View {
        let layout = PlayerPhoneLayout.self
        let end = timeline?.end ?? 0
        let fraction = dragFraction ?? timeline?.fraction ?? 0
        Text(RecordingTimeline.clock(end * fraction)).pigFigures().minimumScaleFactor(0.8)
            .frame(width: layout.timeSlot, alignment: .leading)
        Group {
            if let timeline {
                TouchScrubBar(fraction: fraction, changed: { value in
                    if dragFraction == nil { dragSlots = phoneSlots(cardWidth: cardWidth) }
                    dragFraction = value; touch()
                }, ended: { value in
                    model.seek(toFraction: value); dragFraction = nil; touch()
                }, skip: { seconds in touch(); model.skip(seconds) }, released: { dragFraction = nil })
                .accessibilityLabel("Position")
                .accessibilityValue("\(RecordingTimeline.clock(timeline.end * fraction)) of \(RecordingTimeline.clock(timeline.end))")
            } else {
                Color.clear
            }
        }
        .frame(width: bar.upperBound - bar.lowerBound)
        if layout.tiers(cardWidth: cardWidth) == 1 {
            Text("−" + RecordingTimeline.clock(max(0, end * (1 - fraction)))).pigFigures().minimumScaleFactor(0.8)
                .frame(width: layout.timeSlot, alignment: .trailing)
        }
        ForEach(phoneSlots(cardWidth: cardWidth), id: \.self) { kind in
            ZStack { slotButton(kind) }.frame(width: layout.recordingSlot)
        }
    }
}
#endif
