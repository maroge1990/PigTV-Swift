import GuideCore
import PigBase
import PigState
import PlayerCore
import SportCore
#if os(iOS)
import SwiftUI

// App 1.10.0 (SPEC-1.10.0, iPad parity part 3): the iPad players' pieces. The rules and numbers are PadPlayerModel.swift;
// the players that put them together are PadPlayerChrome.swift. Glass as on the Apple TV (player review P-D4): regular
// glass for the card and the lists, clear glass for the pills and the middle transport, no glass on glass (what sits on
// the card is a plain fill), rose only on what is open or playing. Always dark: it sits over video.

extension View {
    /// The iPad player's glass in `shape`: regular (the card, the lists, Audio & subtitles) or clear (the pills, the
    /// transport).
    @ViewBuilder
    func padGlass(clear: Bool = false, interactive: Bool = false, in shape: some Shape) -> some View {
        if clear {
            background(Color.pigMediaCanvas.opacity(0.2), in: shape) // brand: scrim (the local dimming under clear glass, P-D4)
                .glassEffect(interactive ? .clear.interactive() : .clear, in: shape)
        } else {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        }
    }

    /// Places this view in a top-leading ZStack (the card's or the screen's space): a `width` × `height` frame whose top
    /// left is (`x`, `y`).
    func padPlaced(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, alignment: Alignment = .leading) -> some View {
        frame(width: max(0, width), height: max(0, height), alignment: alignment)
            .offset(x: x, y: y)
    }
}

extension EnvironmentValues {
    /// The players' control sizes and plate: the iPad's unless the iPhone's player sets its own.
    var playerControlLook: PlayerControlLook {
        get { self[PlayerControlLookKey.self] }
        set { self[PlayerControlLookKey.self] = newValue }
    }
}

private struct PlayerControlLookKey: EnvironmentKey {
    static let defaultValue = PlayerControlLook.pad
}

/// What a pill or a round transport button sits on: clear glass on the iPad, a dark plate on the iPhone.
private struct PlayerControlPlate<Outline: Shape>: ViewModifier {
    let shape: Outline
    var interactive = true
    /// The transport's plate is lighter: its symbols are large and the picture's middle stays in view.
    var light = false
    @Environment(\.playerControlLook) private var look

    @ViewBuilder func body(content: Content) -> some View {
        if look.plain {
            if light {
                content.background(Color.pigMediaCanvas.opacity(0.62), in: shape) // brand: scrim (behind a large symbol, no text)
            } else {
                content.background(Color.pigMediaPanel, in: shape)
            }
        } else {
            content.padGlass(clear: true, interactive: interactive, in: shape)
        }
    }
}

/// The card's glass panel: regular glass, radius 28 (Layout).
struct PadCardSurface<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) { content() }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .padGlass(in: RoundedRectangle(cornerRadius: PadPlayerLayout.cornerRadius, style: .continuous))
            .foregroundStyle(Color.pigMediaText)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("player.pad.card")
    }
}

// MARK: Buttons (P5)

/// One round button of the card: a 52 pt circle (a plain translucent fill: no glass on glass), its name under it in two
/// lines at 12 pt, in an 80 pt cell. The button whose list is open is rose. Live games and Quality draw words in the
/// circle (the live count, the playing quality).
struct PadCardButton: View {
    /// Words in the circle: the live count or "4K" at 20, three or more characters ("–", "12+") a step smaller.
    static func circleType(_ text: String, look: PlayerControlLook = .pad) -> CGFloat {
        text.count > 2 ? look.circleTypeLong : look.circleType
    }

    let button: PadPlayerButton
    var icon: String? = nil
    var circleText: String? = nil
    var label: String? = nil
    var open = false
    var accessibility: String? = nil
    var value: String? = nil
    var identifier: String? = nil
    let action: () -> Void
    @Environment(\.playerControlLook) private var look

    var body: some View {
        Button(action: action) {
            VStack(spacing: look.buttonLabelGap) {
                ZStack {
                    Circle().fill(open ? Color.pigMediaAccent : PlayerButtonFill.rest)
                    if let circleText {
                        Text(circleText)
                            .font(.system(size: Self.circleType(circleText, look: look), weight: .bold)).pigFigures()
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, PigSpacing.xs)
                    } else {
                        Image(systemName: icon ?? button.icon).font(.system(size: look.circleType, weight: .semibold))
                    }
                }
                .frame(width: look.buttonCircle, height: look.buttonCircle)
                .foregroundStyle(open ? Color.pigOnAccent : Color.pigMediaText)
                Text(label ?? button.label)
                    .font(.system(size: look.buttonLabel, weight: .semibold))
                    .multilineTextAlignment(.center).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color.pigMediaText)
            }
            .frame(width: look.buttonCell, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(accessibility ?? label ?? button.label)
        .accessibilityValue(value ?? circleText ?? "")
        .accessibilityAddTraits(open ? .isSelected : [])
        .accessibilityIdentifier(identifier ?? button.identifier)
    }
}

// MARK: Identity

/// A team on the card.
struct PadCardTeam: Equatable {
    let name: String
    var shortName: String? = nil
    let logo: String?
    var code: String? = nil
}

/// The sport identity (P5): logos 56 at the identity's outer edges, the score 48 heavy centred between them (or "v"), the
/// red dot and the clock 13 semibold under it (live), the names 20 bold (home right-aligned before the score, away after;
/// scaled to 0.85, then the short name), and the grey line under it all. A recording draws "Full time" under a final
/// score it may show (the spoiler rules are `RecordingSportCard`'s, unchanged).
struct PadSportIdentity: View {
    let home: PadCardTeam
    let away: PadCardTeam
    let league: String
    let client: APIClient?
    let score: String?
    /// Live: where the game is up to (red, with the dot).
    var clock: String? = nil
    var caption: String? = nil
    let grey: String
    let span: ClosedRange<CGFloat>
    let orientation: PadPlayerLayout.Orientation

    var body: some View {
        let layout = PadPlayerLayout.self
        let centreY = layout.identityTop + 40
        let centreX = (span.lowerBound + span.upperBound) / 2
        let shortScore = score.map(SportScoreText.card)
        let slot = PadPlayerLayout.scoreWidth(shortScore)
        let homeLeft = span.lowerBound + layout.logo + PigSpacing.m
        let awayRight = span.upperBound - layout.logo - PigSpacing.m
        ZStack(alignment: .topLeading) {
            badge(home).padPlaced(x: span.lowerBound, y: centreY - layout.logo / 2, width: layout.logo, height: layout.logo)
            badge(away).padPlaced(x: span.upperBound - layout.logo, y: centreY - layout.logo / 2, width: layout.logo,
                                  height: layout.logo)
            name(home).padPlaced(x: homeLeft, y: centreY - 14, width: centreX - slot / 2 - layout.nameGap - homeLeft,
                                 height: 28, alignment: .trailing)
            name(away).padPlaced(x: centreX + slot / 2 + layout.nameGap, y: centreY - 14,
                                 width: awayRight - (centreX + slot / 2 + layout.nameGap), height: 28, alignment: .leading)
            scoreView(shortScore)
                .padPlaced(x: centreX - slot / 2, y: centreY - 32, width: slot, height: 56, alignment: .center)
            Group {
                if let clock {
                    PigLiveLabel(text: clock, font: .system(size: layout.clock, weight: .semibold), identifier: "player.card.clock")
                        .pigFigures()
                } else if let caption {
                    Text(caption).font(.system(size: layout.clock, weight: .semibold))
                }
            }
            .lineLimit(1)
            .padPlaced(x: centreX - 100, y: centreY + 22, width: 200, height: 18, alignment: .center)
            Text(grey).font(.system(size: layout.greyLine, weight: .medium)).lineLimit(1)
                .padPlaced(x: span.lowerBound, y: layout.greyLineCentre(orientation) - 9,
                           width: span.upperBound - span.lowerBound, height: 18)
                .accessibilityIdentifier("player.card.grey")
        }
        .environment(\.colorScheme, .dark)
    }

    private func badge(_ team: PadCardTeam) -> some View {
        SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: PadPlayerLayout.logo,
                   monogram: team.code)
    }

    /// P5: the full name at 20 bold; too long, the same scaled to 0.85; still too long, the short name.
    private func name(_ team: PadCardTeam) -> some View {
        let size = PadPlayerLayout.teamName
        return ViewThatFits(in: .horizontal) {
            Text(team.name).font(.system(size: size, weight: .bold)).lineLimit(1).fixedSize()
            Text(team.name).font(.system(size: size * PadPlayerCard.nameScale, weight: .bold)).lineLimit(1).fixedSize()
            Text(team.shortName ?? team.name).font(.system(size: size, weight: .bold)).lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityLabel(team.name)
    }

    @ViewBuilder private func scoreView(_ shortScore: String?) -> some View {
        if let score, let shortScore {
            Text(shortScore).font(.system(size: PadPlayerLayout.score, weight: .heavy)).pigFigures()
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityLabel(score)
                .accessibilityIdentifier("player.card.score")
        } else {
            Text(PlayerRecordingScore.hiddenMark).font(.system(size: PigType.display, weight: .regular))
                .accessibilityIdentifier("player.card.versus")
        }
    }
}

/// The general identity (the TV's general card): the artwork slot and, beside it and as high, the channel line, the
/// title, the episode and two lines of description (one when two do not fit).
struct PadGeneralIdentity<ChannelLine: View>: View {
    let artwork: String?
    let logo: String?
    let channelName: String
    let client: APIClient?
    let title: String
    var episode: String? = nil
    var description: String? = nil
    let span: ClosedRange<CGFloat>
    let orientation: PadPlayerLayout.Orientation
    @ViewBuilder let channelLine: () -> ChannelLine

    var body: some View {
        let size = PadPlayerLayout.artwork(orientation)
        let top = PadPlayerLayout.identityTop
        let column = span.lowerBound + size.width + PigSpacing.l
        ZStack(alignment: .topLeading) {
            PadArtworkSlot(artwork: artwork, logo: logo, name: channelName, client: client)
                .padPlaced(x: span.lowerBound, y: top, width: size.width, height: size.height)
            ViewThatFits(in: .vertical) {
                words(descriptionLines: 2)
                words(descriptionLines: 1)
                words(descriptionLines: 0)
            }
            .padPlaced(x: column, y: top, width: span.upperBound - column, height: size.height, alignment: .topLeading)
        }
    }

    private func words(descriptionLines: Int) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            channelLine()
            Text(title).font(.system(size: PigType.sectionTitle, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityIdentifier("player.card.title")
            if let episode, !episode.isEmpty {
                Text(episode).font(.system(size: PigType.secondary, weight: .semibold)).lineLimit(1)
            }
            if descriptionLines > 0, let description, !description.isEmpty {
                Text(description).font(.system(size: PadPlayerLayout.small))
                    .lineLimit(descriptionLines)
            }
        }
    }
}

/// The Guide panel's artwork rule (as the TV's `PlayerArtworkSlot`): 16:9 fills the slot; a poster sits whole over its
/// blurred, darkened copy; with none, the channel's logo tile.
struct PadArtworkSlot: View {
    let artwork: String?
    let logo: String?
    let name: String
    let client: APIClient?

    var body: some View {
        Group {
            if let artwork {
                ZStack {
                    ChannelArtwork(logo: artwork, client: client, fill: true)
                        .blur(radius: PigSpacing.m)
                        .overlay(Color.pigMediaCanvas.opacity(0.4)) // brand: scrim (darkens the poster's blurred copy)
                    ChannelArtwork(logo: artwork, client: client)
                }
            } else {
                LogoTile(logo: logo, client: client, name: name)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
    }
}

// MARK: Progress row pieces

/// A pill on the progress row (Go to live, Skip break): 15 semibold, 36 high (its touch target 44).
struct PadBarPill: View {
    let title: String
    let icon: String
    var red = false
    var white = false
    let action: () -> Void
    @Environment(\.playerControlLook) private var look

    var body: some View {
        Button(action: action) {
            Group {
                if look.plain { Text(title) } else { Label(title, systemImage: icon) }
            }
                .font(.system(size: look.barPillText, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, PigSpacing.m).frame(height: look.barPillHeight)
                .background(Capsule().fill(red ? Color.pigDanger : white ? Color.pigMediaText : PlayerButtonFill.prominent))
                .foregroundStyle(white ? Color.pigMediaCanvas : Color.pigMediaText)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(title)
    }
}

/// '● Live' and the clock (S1: the red dot and "Live" in the live-text red).
struct PadLiveSlot: View {
    let now: Date
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            PigLiveLabel(text: "Live", font: .system(size: PadPlayerLayout.small, weight: .semibold), identifier: "player.live")
            Text(now.formatted(date: .omitted, time: .shortened)).pigFigures().font(.system(size: PadPlayerLayout.small, weight: .semibold))
        }
        .lineLimit(1)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: Middle transport (P4)

/// Back 10 s, Pause/Play, forward 10 s in the middle of the picture: glass circles as Apple's own player (60, 80, 60; the
/// skips' centres 120 from Pause's). Without a buffer to move in, Pause alone.
struct PadTransport: View {
    let paused: Bool
    let canSkip: Bool
    var playPauseID = "player.playPause"
    let back: () -> Void
    let playPause: () -> Void
    let forward: () -> Void
    @Environment(\.playerControlLook) private var look

    var body: some View {
        ZStack {
            if canSkip {
                circle("gobackward.10", label: "Back 10 seconds", size: look.skipCircle, action: back)
                    .offset(x: -look.skipOffset)
                circle("goforward.10", label: "Forward 10 seconds", size: look.skipCircle, action: forward)
                    .offset(x: look.skipOffset)
            }
            circle(paused ? "play.fill" : "pause.fill", label: paused ? "Play" : "Pause", size: look.pauseCircle,
                   action: playPause)
                .accessibilityIdentifier(playPauseID)
        }
        .frame(width: look.skipOffset * 2 + look.skipCircle, height: look.pauseCircle)
    }

    private func circle(_ icon: String, label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Color.pigMediaText)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(PlayerPressStyle())
        .modifier(PlayerControlPlate(shape: Circle(), light: true))
        .accessibilityLabel(label)
    }
}

// MARK: Pills (P4)

/// Close, Picture in Picture and the sync warning: clear glass pills, 44 high, 15 semibold.
struct PadGlassPill: View {
    let title: String
    let icon: String
    var iconOnly = false
    let action: () -> Void
    @Environment(\.playerControlLook) private var look

    var body: some View {
        Button(action: action) {
            Group {
                if look.plain {
                    Text(title).padding(.horizontal, PigSpacing.l)
                } else if iconOnly {
                    Image(systemName: icon).frame(width: look.pillHeight)
                } else {
                    Label(title, systemImage: icon).padding(.horizontal, PigSpacing.l)
                }
            }
            .font(.system(size: look.pillText, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(Color.pigMediaText)
            .frame(height: look.pillHeight)
            .contentShape(Capsule().inset(by: min(0, (look.pillHeight - PigTouch.minTarget) / 2)))
        }
        .buttonStyle(PlayerPressStyle())
        .modifier(PlayerControlPlate(shape: Capsule()))
        .accessibilityLabel(title)
    }
}

/// A short message over the picture, above the card (favourite saved, record set, no other games live).
struct PadNotice: View {
    let text: String
    @Environment(\.playerControlLook) private var look
    var body: some View {
        Text(text).font(.system(size: PigType.secondary, weight: .semibold)).foregroundStyle(Color.pigMediaText)
            .padding(.horizontal, PigSpacing.l).frame(height: look.pillHeight)
            .modifier(PlayerControlPlate(shape: Capsule(), interactive: false))
            .accessibilityIdentifier("player.pad.notice")
    }
}

// MARK: Lists (P6)

/// The list's outline: a rounded rectangle with its caret under it, pointing at the button.
nonisolated struct PadCalloutShape: Shape {
    /// The caret's centre x in the shape.
    let caretX: CGFloat

    func path(in rect: CGRect) -> Path {
        let caret = PadPlayerList.caret
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - caret.height)
        var path = Path(roundedRect: body, cornerRadius: PadPlayerList.cornerRadius, style: .continuous)
        path.move(to: CGPoint(x: rect.minX + caretX - caret.width / 2, y: body.maxY - 1))
        path.addLine(to: CGPoint(x: rect.minX + caretX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + caretX + caret.width / 2, y: body.maxY - 1))
        path.closeSubpath()
        return path
    }
}

/// A list above its button (P6): its title, then up to `visible` rows of 44 (the rest scroll inside, the scroll bar
/// visible); the row playing has the rose ring. `rowID` scrolls the playing row into view when it opens.
struct PadPlayerListView<Row: View>: View {
    let title: String
    let count: Int
    let visible: Int
    let caretX: CGFloat
    var scrollTo: Int? = nil
    var identifier = "player.pad.list"
    @ViewBuilder let row: (Int) -> Row

    var body: some View {
        let list = PadPlayerList.self
        let shape = PadCalloutShape(caretX: caretX)
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: PigType.secondary, weight: .bold))
                .frame(height: list.header, alignment: .center)
                .padding(.horizontal, PigSpacing.l)
                .accessibilityAddTraits(.isHeader)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { index in
                            row(index).frame(height: list.rowHeight).id(index)
                        }
                    }
                    .padding(.horizontal, PigSpacing.s)
                }
                .scrollIndicators(visible < count ? .visible : .hidden)
                .scrollIndicatorsFlash(onAppear: true)
                .frame(height: CGFloat(visible) * list.rowHeight)
                .onAppear { if let scrollTo { proxy.scrollTo(scrollTo, anchor: .center) } }
            }
        }
        .padding(.vertical, list.padding)
        .padding(.bottom, list.caret.height)
        .foregroundStyle(Color.pigMediaText)
        .padGlass(in: shape)
        .contentShape(shape)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// A list row: a lead, a title and its detail; the row playing has the rose ring. One tap switches (P6).
struct PadListRow<Lead: View, TitleTrail: View>: View {
    let title: String
    var detail: String? = nil
    var trailing: String? = nil
    var trailingLive = false
    let playing: Bool
    var identifier: String
    let action: () -> Void
    @ViewBuilder let lead: () -> Lead
    /// #464: drawn right after the title (a Live games row's away badge, as the TV switcher's peek).
    @ViewBuilder let titleTrail: () -> TitleTrail

    var body: some View {
        // P6: the row playing has the rose ring (as the TV's highlighted row).
        let highlighted = playing
        return Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                lead()
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: PigSpacing.s) {
                        Text(title).font(.system(size: PigType.secondary, weight: .semibold)).lineLimit(1)
                        titleTrail()
                    }
                    if let detail, !detail.isEmpty {
                        Text(detail).font(.system(size: PigType.caption, weight: .medium))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: PigSpacing.s)
                if let trailing {
                    if trailingLive {
                        PigLiveLabel(text: trailing, font: .system(size: PigType.caption, weight: .semibold), identifier: "\(identifier).clock")
                            .pigFigures()
                    } else {
                        Text(trailing).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                    }
                }
            }
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous)
                    .strokeBorder(highlighted ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth)
                    .padding(PigSpacing.xxs)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityAddTraits(playing ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

extension PadListRow where TitleTrail == EmptyView {
    init(title: String, detail: String? = nil, trailing: String? = nil, trailingLive: Bool = false, playing: Bool,
         identifier: String, action: @escaping () -> Void, @ViewBuilder lead: @escaping () -> Lead) {
        self.init(title: title, detail: detail, trailing: trailing, trailingLive: trailingLive, playing: playing,
                  identifier: identifier, action: action, lead: lead, titleTrail: { EmptyView() })
    }
}

// MARK: Audio & subtitles (a centred card, A2)

/// Audio & subtitles as a centred card over the picture: the sound tracks and the subtitles, each a row with a tick;
/// a tap chooses and the card stays (both can be set); tap outside or Done closes it.
struct PadTracksCard: View {
    let audio: [PlaybackModel.MediaTrack]
    let subtitles: [PlaybackModel.MediaTrack]
    let select: (String) -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.pigMediaCanvas.opacity(PadPlayerList.dim).ignoresSafeArea() // brand: scrim (the light dim under a pop-up)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                HStack {
                    Text("Audio & subtitles").font(.system(size: PigType.cardTitle, weight: .bold))
                    Spacer()
                    Button("Done", action: close).font(.system(size: PigType.secondary, weight: .semibold))
                        .frame(minHeight: 44).accessibilityIdentifier("player.tracks.done")
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: PigSpacing.l) {
                        if audio.count > 1 { section("Audio", audio) }
                        if !subtitles.isEmpty { section("Subtitles", subtitles) }
                    }
                }
                .frame(maxHeight: 420)
            }
            .padding(PigSpacing.xl)
            .frame(width: 440)
            .foregroundStyle(Color.pigMediaText)
            .padGlass(in: RoundedRectangle(cornerRadius: PadPlayerLayout.cornerRadius, style: .continuous))
            .accessibilityIdentifier("player.tracks")
        }
        .environment(\.colorScheme, .dark)
    }

    private func section(_ title: String, _ tracks: [PlaybackModel.MediaTrack]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: PadPlayerLayout.small, weight: .semibold))
                .padding(.bottom, PigSpacing.xs)
            ForEach(tracks) { track in
                Button { select(track.id) } label: {
                    HStack {
                        Text(track.name).font(.system(size: PigType.body)).lineLimit(1)
                        Spacer()
                        if track.selected { Image(systemName: "checkmark").font(.system(size: PigType.secondary, weight: .semibold)) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityAddTraits(track.selected ? .isSelected : [])
            }
        }
    }
}

// MARK: Scrub preview

/// Thumbnails ride above the knob while a recording's bar is dragged, when the server has them.
struct PadThumbnailPreview: View {
    @ObservedObject var store: PlayerThumbnailStore
    let time: Double

    var body: some View {
        let _ = store.revision
        if let image = store.image(at: time) {
            Image(uiImage: image).resizable().aspectRatio(16 / 9, contentMode: .fill)
                .frame(width: 192, height: 108)
                .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                .shadow(color: Color.pigMediaCanvas.opacity(0.4), radius: 6)
                .accessibilityIdentifier("player.pad.thumbnail")
        }
    }
}
#endif
