#if os(tvOS)
import SwiftUI

// The Apple TV players' surfaces (app 1.3.0, maroge1990/PigTV#378; player review SPEC P-D1..P-D7): Liquid Glass over
// the video, no black fades (P-D4). Regular glass for the text-heavy pieces (the info card, the switcher's rows, the scrub
// strip, Audio & subtitles), clear glass over a local 35 % dimming for small pills; no drawn hairline (the system draws
// the edge), no glass on glass (what sits on a card is a plain fill), rose only on what the remote is on. Reduce
// Transparency: the system's opaque glass. The rules and the grid are PlayerTVModel.swift.

/// Which glass a player surface is.
enum PlayerGlass {
    /// Text-heavy pieces: the info card, the switcher's cursor row, the strip, the tracks card.
    case regular
    /// A small pill over the picture: clear glass over a local dimming.
    case clear
}

extension View {
    /// The player's glass in `shape`.
    @ViewBuilder
    func playerGlass(_ kind: PlayerGlass, in shape: some Shape) -> some View {
        switch kind {
        case .regular:
            glassEffect(.regular, in: shape)
        case .clear:
            background(Color.pigMediaCanvas.opacity(0.35), in: shape) // brand: scrim (the local dimming under clear glass, P-D4)
                .glassEffect(.clear, in: shape)
        }
    }

    /// Regular glass over a local dimming of `dimming`: the switcher's rows, from a peek (0.35) to the full row (0) as they
    /// move (1.4.1), without changing what the glass is.
    func playerGlass(dimming: Double, in shape: some Shape) -> some View {
        background(Color.pigMediaCanvas.opacity(dimming), in: shape) // brand: scrim (a peek is darker than the full row)
            .glassEffect(.regular, in: shape)
    }

    /// Places this view on the info card: a frame `width` × `height` whose top-left is the screen point (`x`, `y`).
    func cardPlaced(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, alignment: Alignment = .leading) -> some View {
        frame(width: width, height: height, alignment: alignment)
            .offset(x: PlayerInfoGrid.local(x: x), y: PlayerInfoGrid.local(y: y))
    }

    /// Places this view on the screen (1920 × 1080): a frame whose top-left is (`x`, `y`).
    func screenPlaced(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, alignment: Alignment = .topLeading) -> some View {
        frame(width: width, height: height, alignment: alignment).offset(x: x, y: y)
    }
}

/// The player's chrome layer: the whole screen in its own points, so every surface is placed on the agreed grid.
struct PlayerChromeLayer<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ZStack(alignment: .topLeading) { content() }
            .frame(width: 1920, height: 1080, alignment: .topLeading)
            .ignoresSafeArea()
    }
}

// MARK: Info card (P-D5)

/// One round button of the card: a 68 pt circle on the centre line, its name under it. At rest a translucent white fill
/// (S5, no glass on glass), rose with the ring and the lift while the remote is on it (S10). Item 30: a recording's Skip
/// break has the break colour's (amber) icon at rest; its Go to live is red glass, so a jump that far is never a surprise.
struct PlayerCardButton: View {
    enum Tone: Equatable { case plain, warning, danger }

    let icon: String
    let label: String
    let selected: Bool
    var tone: Tone = .plain
    /// 1.12.0 (item 5, Q9 C): words in the disc instead of the icon (the Quality button: the feed playing, "HD", "4K").
    var disc: String? = nil
    /// 1.12.0 (item 5): its list is open above it (the remote is in the list): the rose tint, not focus's solid rose (S11).
    var open = false

    static func fill(selected: Bool, tone: Tone, open: Bool = false) -> Color {
        if open && !selected { return Color.pigMediaAccent.opacity(0.35) }
        switch tone {
        case .danger: return selected ? Color.pigDanger : Color.pigDanger.opacity(0.45)
        case .plain, .warning: return PlayerBarPill.fill(selected: selected, destructive: false)
        }
    }

    static func glyph(selected: Bool, tone: Tone) -> Color {
        switch tone {
        case .danger: return Color.pigMediaText
        case .warning: return selected ? Color.pigOnAccent : Color.pigWarning
        case .plain: return PlayerBarPill.glyph(selected: selected, destructive: false)
        }
    }

    var body: some View {
        VStack(spacing: PlayerInfoGrid.buttonLabelGap) {
            Group {
                if let disc {
                    Text(disc).font(.system(size: PigType.caption, weight: .heavy)).pigFigures().lineLimit(1)
                        .accessibilityIdentifier("player.card.qualityDisc")
                } else {
                    Image(systemName: icon).font(.system(size: PigType.cardTitle, weight: .semibold))
                }
            }
            .frame(width: PlayerInfoGrid.buttonCircle, height: PlayerInfoGrid.buttonCircle)
            .background(Self.fill(selected: selected, tone: tone, open: open), in: Circle())
            .foregroundStyle(Self.glyph(selected: selected, tone: tone))
            .overlay {
                let lit = selected
                Circle().strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth)
                    .padding(-PlayerInfoGrid.buttonRingOutset)
            }
            .scaleEffect(selected ? PlayerInfoGrid.buttonLift : 1)
            // 1.12.0 (item 5; Fable B0 panel 7): a long name breaks at its one fixed place (`cardLines`), never where the
            // cell happens to end.
            Text(PlayerButtonText.cardLines(label).joined(separator: "\n")).font(.system(size: PigType.caption, weight: .semibold))
                .multilineTextAlignment(.center).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.pigMediaText)
                .accessibilityLabel(label)
        }
        .accessibilityAddTraits(open ? .isSelected : [])
        .frame(width: PlayerInfoGrid.buttonCell, alignment: .top)
        .pigAnimation(value: selected, moves: true)
    }
}

/// The info card: one grid for every version (live sport, live general, recorded sport, recorded general). `lead` draws
/// the left part (teams and score, or artwork and text), `progress` the progress row; the buttons sit right-aligned to
/// x 1820 on the centre line.
struct PlayerInfoCard<Lead: View, Progress: View>: View {
    let buttons: [(icon: String, label: String)]
    /// The button the remote is on, when it is on the row.
    let selected: Int?
    /// Each button's tone, by position (none: all plain).
    var tones: [PlayerCardButton.Tone] = []
    /// Empty cells held after the last button (item 30: a recording's Go to live place), so the others never move.
    var trailingGap = 0
    /// 1.12.0 (item 5): words drawn in a button's disc instead of its icon, by position (the Quality button's feed).
    var discs: [Int: String] = [:]
    /// 1.12.0 (item 5): the button whose list is open above the card (tinted).
    var open: Int? = nil
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let progress: () -> Progress

    var body: some View {
        let grid = PlayerInfoGrid.self
        ZStack(alignment: .topLeading) {
            lead()
            ForEach(Array(buttons.enumerated()), id: \.offset) { index, item in
                PlayerCardButton(icon: item.icon, label: item.label, selected: index == selected,
                                 tone: tones.indices.contains(index) ? tones[index] : .plain,
                                 disc: discs[index], open: index == open)
                    .cardPlaced(x: grid.buttonLeft(index, of: buttons.count + trailingGap),
                                y: grid.centreLine - grid.buttonCircle / 2, width: grid.buttonCell,
                                height: grid.card.maxY - (grid.centreLine - grid.buttonCircle / 2) - PigSpacing.xl,
                                alignment: .top)
            }
            progress()
        }
        .frame(width: grid.card.width, height: grid.card.height, alignment: .topLeading)
        .playerGlass(.regular, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .offset(x: grid.card.minX, y: grid.card.minY)
        .transition(.opacity)
    }
}

/// A team on the sport card: its badge (88) on the centre line.
struct PlayerCardTeam: Equatable {
    let name: String
    let logo: String?
    var code: String? = nil
}

/// The sport version's left part: logos at the outer edges, the names around the score, the score (or "v") on the centre
/// line, the red dot and clock under it (live only), and the grey line.
struct PlayerSportLead<Detail: View>: View {
    let home: PlayerCardTeam
    let away: PlayerCardTeam
    let league: String
    let client: APIClient?
    /// The score ("2 – 1"); nil draws "v" (scores hidden, or a recording without an allowed final).
    let score: String?
    /// Live: where the game is up to, red with the dot. A recording never has one.
    let clock: String?
    /// The words under the score of a finished, allowed recording ("Full time").
    var caption: String? = nil
    /// The grey line's words ("League · Round · Channel number").
    let grey: String
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        let grid = PlayerInfoGrid.self
        let awayLogo = grid.awayLogo
        let layout = grid.scoreLayout(shortScore)
        let slot = layout.slot
        let scoreLeft = slot.lowerBound, scoreRight = slot.upperBound
        let nameTop = grid.centreLine - PigType.sectionTitle
        ZStack(alignment: .topLeading) {
            badge(home).cardPlaced(x: grid.homeLogo, y: grid.centreLine - grid.logo / 2, width: grid.logo, height: grid.logo)
            badge(away).cardPlaced(x: awayLogo, y: grid.centreLine - grid.logo / 2, width: grid.logo, height: grid.logo)
            name(home.name).multilineTextAlignment(.trailing)
                .cardPlaced(x: grid.homeLogo + grid.logo + PigSpacing.m, y: nameTop,
                            width: scoreLeft - grid.nameGap - (grid.homeLogo + grid.logo + PigSpacing.m),
                            height: PigType.sectionTitle * 2, alignment: .trailing)
            name(away.name)
                .cardPlaced(x: scoreRight + grid.nameGap, y: nameTop,
                            width: awayLogo - PigSpacing.m - (scoreRight + grid.nameGap),
                            height: PigType.sectionTitle * 2, alignment: .leading)
            scoreView(layout.type)
                .cardPlaced(x: scoreLeft, y: grid.centreLine - PigType.hero, width: scoreRight - scoreLeft,
                            height: PigType.hero * 2, alignment: .center)
            if let clock {
                PigLiveLabel(text: clock, font: .system(size: PigType.caption, weight: .semibold), identifier: "player.card.clock")
                    .pigFigures()
                    .cardPlaced(x: scoreLeft - PigSpacing.xl, y: grid.clockCentre - PigType.caption,
                                width: scoreRight - scoreLeft + PigSpacing.xl * 2, height: PigType.caption * 2, alignment: .center)
            } else if let caption {
                Text(caption).font(.system(size: PigType.caption, weight: .semibold))
                    .cardPlaced(x: scoreLeft - PigSpacing.xl, y: grid.clockCentre - PigType.caption,
                                width: scoreRight - scoreLeft + PigSpacing.xl * 2, height: PigType.caption * 2, alignment: .center)
            }
            HStack(spacing: PigSpacing.s) {
                Text(grey).font(.system(size: PigType.caption, weight: .medium)).lineLimit(1)
                detail()
            }
            .cardPlaced(x: grid.left, y: grid.greyLine - PigType.caption, width: grid.textColumn.upperBound - grid.left,
                        height: PigType.caption * 2)
        }
    }

    private func badge(_ team: PlayerCardTeam) -> some View {
        SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: PlayerInfoGrid.logo,
                   monogram: team.code)
    }

    private func name(_ text: String) -> some View {
        Text(text).font(.system(size: PigType.sectionTitle, weight: .heavy)).lineLimit(2)
            .pigMinimumScale(0.8, size: PigType.sectionTitle)
    }

    /// The sides' scores as drawn: the overs and goals.behinds left out, as the app's other short scores (#254).
    private var shortScore: String? { score.map(SportScoreText.card) }

    @ViewBuilder private func scoreView(_ type: PlayerInfoGrid.ScoreType) -> some View {
        if let score, let shortScore {
            let size = type == .hero ? PigType.hero : type == .display ? PigType.display : PigType.sectionTitle
            Text(shortScore).font(.system(size: size, weight: .heavy)).pigFigures().lineLimit(1)
                .pigMinimumScale(0.75, size: size)
                .accessibilityLabel(score)
                .accessibilityIdentifier("player.card.score")
        } else {
            // "v" while scores are hidden (S6: solid white, lighter weight for hierarchy).
            Text(PlayerRecordingScore.hiddenMark).font(.system(size: PigType.display, weight: .regular))
                .accessibilityIdentifier("player.card.versus")
        }
    }
}

/// A recorded game's left part (item 30, board PQ8 A): badge, name, score (or "v"), name, badge in one line from the
/// left inset, each badge beside its name, the whole block ending `end` (at least 56 before the round row): the names
/// narrow (two lines, then smaller) as the row grows, never under it. "Full time" under the score; the grey line below.
struct PlayerRecordingSportLead: View {
    let home: PlayerCardTeam
    let away: PlayerCardTeam
    let league: String
    let client: APIClient?
    /// The final score when allowed ("2 – 1"); nil draws "v".
    let score: String?
    var caption: String? = nil
    let grey: String
    /// Where the block ends (`PlayerInfoGrid.recordingLeadEnd`).
    let end: CGFloat

    var body: some View {
        let grid = PlayerInfoGrid.self
        let height = grid.logo + PigType.caption * 2 // room for "Full time" under the score
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                badge(home)
                name(home.name).multilineTextAlignment(.trailing).padding(.leading, PigSpacing.m)
                scoreView.padding(.horizontal, grid.nameGap)
                name(away.name).padding(.trailing, PigSpacing.m)
                badge(away)
            }
            .frame(height: grid.logo)
            .cardPlaced(x: grid.left, y: grid.centreLine - grid.logo / 2, width: end - grid.left, height: height,
                        alignment: .topLeading)
            Text(grey).font(.system(size: PigType.caption, weight: .medium)).lineLimit(1)
                .cardPlaced(x: grid.left, y: grid.greyLine - PigType.caption, width: end - grid.left,
                            height: PigType.caption * 2)
        }
    }

    private func badge(_ team: PlayerCardTeam) -> some View {
        SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: PlayerInfoGrid.logo,
                   monogram: team.code)
            .frame(width: PlayerInfoGrid.logo, height: PlayerInfoGrid.logo)
    }

    private func name(_ text: String) -> some View {
        Text(text).font(.system(size: PigType.sectionTitle, weight: .heavy)).lineLimit(2)
            .pigMinimumScale(0.8, size: PigType.sectionTitle)
            .layoutPriority(-1)
    }

    @ViewBuilder private var scoreView: some View {
        let shortScore = score.map(SportScoreText.card)
        let type = PlayerInfoGrid.scoreType(shortScore)
        Group {
            if let score, let shortScore {
                let size = type == .hero ? PigType.hero : type == .display ? PigType.display : PigType.sectionTitle
                Text(shortScore).font(.system(size: size, weight: .heavy)).pigFigures().lineLimit(1)
                    .accessibilityLabel(score)
                    .accessibilityIdentifier("player.card.score")
            } else {
                Text(PlayerRecordingScore.hiddenMark).font(.system(size: PigType.display, weight: .regular))
                    .accessibilityIdentifier("player.card.versus")
            }
        }
        .fixedSize()
        .overlay {
            if let caption {
                Text(caption).font(.system(size: PigType.caption, weight: .semibold)).fixedSize()
                    .offset(y: PlayerInfoGrid.clockCentre - PlayerInfoGrid.centreLine)
            }
        }
    }
}

/// The general version's left part: the artwork slot (300 × 169) and the text column exactly as high: the channel line,
/// the title, the episode and two lines of description.
struct PlayerGeneralLead<Channel: View>: View {
    /// The programme's artwork (`/api/logo/<key>`); nil falls back to the channel logo tile.
    let artwork: String?
    let logo: String?
    let channelName: String
    let client: APIClient?
    let title: String
    let episode: String?
    let description: String?
    /// The text column: the live card's, or a recording's (`PlayerInfoGrid.recordingTextColumn`, item 30).
    var column: ClosedRange<CGFloat> = PlayerInfoGrid.textColumn
    @ViewBuilder let channelLine: () -> Channel

    var body: some View {
        let grid = PlayerInfoGrid.self
        let top = grid.artworkTop
        ZStack(alignment: .topLeading) {
            PlayerArtworkSlot(artwork: artwork, logo: logo, name: channelName, client: client)
                .cardPlaced(x: grid.left, y: top, width: grid.artwork.width, height: grid.artwork.height)
            // Two lines of description where they fit the slot's height, else one: never half a line.
            ViewThatFits(in: .vertical) {
                words(descriptionLines: 2)
                words(descriptionLines: 1)
            }
            .cardPlaced(x: column.lowerBound, y: top, width: column.upperBound - column.lowerBound,
                        height: grid.artwork.height, alignment: .topLeading)
        }
    }

    private func words(descriptionLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) { // the line heights carry the gaps; 169 holds all five lines
            channelLine()
            Text(title).font(.system(size: PigType.display, weight: .bold)).lineLimit(1)
                .pigMinimumScale(0.8, size: PigType.display)
            if let episode, !episode.isEmpty {
                Text(episode).font(.system(size: PigType.cardTitle, weight: .semibold)).lineLimit(1)
            }
            if let description, !description.isEmpty {
                Text(description).font(.system(size: PigType.caption)).lineLimit(descriptionLines)
            }
        }
    }
}

/// The Guide panel's artwork rule (guide-categories SPEC C10): 16:9 fills the slot; a poster sits whole over its blurred,
/// darkened copy; with none, the channel's logo tile.
struct PlayerArtworkSlot: View {
    let artwork: String?
    let logo: String?
    let name: String
    let client: APIClient?
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous)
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
        .clipShape(shape)
    }
}

/// The live card's progress row: start time, the programme bar, Live (or Start over / Go to live), the divider, Next.
struct PlayerLiveProgress<Live: View, Next: View>: View {
    let start: String
    /// Through the programme (white), or the buffer once rewound (rose, with the knob).
    let fraction: Double
    let scrubbing: Bool
    @ViewBuilder let live: () -> Live
    @ViewBuilder let next: () -> Next

    var body: some View {
        let grid = PlayerInfoGrid.self
        let lineTop = grid.progressLine - PigButtonType.tvMinHeight / 2
        ZStack(alignment: .topLeading) {
            Text(start).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                .cardPlaced(x: grid.startTime, y: lineTop, width: grid.bar.lowerBound - grid.startTime - PigSpacing.s,
                            height: PigButtonType.tvMinHeight)
            PlayerCardTrack(fraction: fraction, knob: scrubbing, breaks: [])
                .cardPlaced(x: grid.bar.lowerBound, y: lineTop, width: grid.bar.upperBound - grid.bar.lowerBound,
                            height: PigButtonType.tvMinHeight)
            live()
                .cardPlaced(x: grid.liveSlot.lowerBound, y: lineTop, width: grid.liveSlot.upperBound - grid.liveSlot.lowerBound,
                            height: PigButtonType.tvMinHeight)
            Rectangle().fill(Color.pigMediaText.opacity(0.3)).frame(width: 2, height: PigType.caption)
                .cardPlaced(x: grid.divider, y: lineTop, width: 2, height: PigButtonType.tvMinHeight, alignment: .center)
            next()
                .cardPlaced(x: grid.nextSlot.lowerBound, y: lineTop, width: grid.nextSlot.upperBound - grid.nextSlot.lowerBound,
                            height: PigButtonType.tvMinHeight)
        }
    }
}

/// 1.12.0 (item 5, T6; Q9 C): the live sport card's progress row: the start time, the bar, and at the right inset "● Live
/// <clock>" (or how far behind, or Start over and Go to live while they apply). No divider and no "Next": a game's next
/// programme is not what the viewer is watching for. The bar runs up to what sits at its right.
struct PlayerSportProgress<Trailing: View>: View {
    let start: String
    let fraction: Double
    let scrubbing: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let grid = PlayerInfoGrid.self
        let lineTop = grid.progressLine - PigButtonType.tvMinHeight / 2
        HStack(spacing: PigSpacing.m) {
            Text(start).font(.system(size: PigType.caption, weight: .semibold)).pigFigures().lineLimit(1)
                .frame(width: grid.bar.lowerBound - grid.startTime - PigSpacing.m, alignment: .leading)
            PlayerCardTrack(fraction: fraction, knob: scrubbing, breaks: [])
                .frame(maxWidth: .infinity)
            HStack(spacing: PigSpacing.m) { trailing() }
                .fixedSize()
        }
        .cardPlaced(x: grid.startTime, y: lineTop, width: grid.buttonsRight - grid.startTime,
                    height: PigButtonType.tvMinHeight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.card.sportProgress")
    }
}

/// 1.12.0 (item 5; Q7 B, Q9 C, S17): the Quality list, rising above the card's Quality button: one row a feed, quality
/// first (26 semibold) and the channel's name under it (23, no number), on darker glass than the card's; ✓ on the feed
/// playing (S11), the remote's row ringed and lifted (S10). At most `PlayerQualityLayout.maxRows` rows show, the
/// remote's always among them.
struct PlayerQualityListView: View {
    let rows: [PlayerQualityList.Row]
    let cursor: Int
    /// The Quality button's place in the card's row.
    let button: Int
    let buttons: Int

    var body: some View {
        let layout = PlayerQualityLayout.self
        let window = PlayerQualityList.window(cursor: cursor, count: rows.count)
        let height = layout.height(rows: window.count)
        VStack(spacing: layout.gap) {
            ForEach(Array(window), id: \.self) { index in
                row(rows[index], lit: index == cursor)
                    .accessibilityIdentifier("player.quality.row.\(index)")
            }
        }
        .frame(width: layout.width, height: height, alignment: .top)
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .offset(x: layout.left(button: button, of: buttons), y: layout.bottom - height)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.quality")
    }

    private func row(_ row: PlayerQualityList.Row, lit: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius, style: .continuous)
        return HStack(spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(row.title).font(.system(size: PigType.cardTitle, weight: .semibold)).pigFigures().lineLimit(1)
                Text(row.detail).font(.system(size: PigType.caption, weight: .medium)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if row.checked {
                Image(systemName: "checkmark").font(.system(size: PigType.cardTitle, weight: .bold))
                    .accessibilityLabel("Playing")
            }
        }
        .padding(.horizontal, PigSpacing.l)
        .frame(width: PlayerQualityLayout.width, height: PlayerQualityLayout.rowHeight, alignment: .leading)
        .playerGlass(dimming: PlayerQualityLayout.rowDimming, in: shape)
        .overlay { shape.strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth) }
        .scaleEffect(lit ? PlayerRowPanel.lift : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.checked ? .isSelected : [])
    }
}

/// A recording card's progress row (item 30, board PQ8 A): one line across the card, elapsed at the left inset, the bar
/// with its break marks (x 232-1688), remaining at the right inset. Skip break and Go to live are round buttons in the
/// row above (`PlayerButtons.joinedRow`), so nothing else sits here and the bar never changes length.
struct PlayerRecordingProgress: View {
    let elapsed: String
    let remaining: String
    let fraction: Double
    let breaks: [ClosedRange<Double>]
    /// The remote is on the bar (1.4.1, R2).
    let focused: Bool

    var body: some View {
        let grid = PlayerInfoGrid.self
        let lineTop = grid.progressLine - PigButtonType.tvMinHeight / 2
        ZStack(alignment: .topLeading) {
            Text(elapsed).font(.system(size: PigType.caption, weight: focused ? .bold : .semibold)).pigFigures()
                .cardPlaced(x: grid.recordingElapsed.lowerBound, y: lineTop,
                            width: grid.recordingElapsed.upperBound - grid.recordingElapsed.lowerBound,
                            height: PigButtonType.tvMinHeight)
            PlayerCardTrack(fraction: fraction, knob: true, breaks: breaks, focused: focused)
                .cardPlaced(x: grid.recordingBar.lowerBound, y: lineTop,
                            width: grid.recordingBar.upperBound - grid.recordingBar.lowerBound,
                            height: PigButtonType.tvMinHeight)
            Text(remaining).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                .cardPlaced(x: grid.recordingRemaining.lowerBound, y: lineTop,
                            width: grid.recordingRemaining.upperBound - grid.recordingRemaining.lowerBound,
                            height: PigButtonType.tvMinHeight, alignment: .trailing)
        }
    }
}

/// One track for every bar (P10): 10 pt, rose behind the knob (26), the break marks on it in amber.
struct PlayerCardTrack: View {
    let fraction: Double
    let knob: Bool
    /// The breaks, as fractions of the track.
    let breaks: [ClosedRange<Double>]
    /// The remote is on it (a recording's card, 1.4.1): thicker, with a larger rose knob in the focus ring.
    var focused = false
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let at = min(1, max(0, fraction))
            let height = focused ? PlayerInfoGrid.focusedBarHeight : PlayerInfoGrid.barHeight
            let size = focused ? PlayerInfoGrid.focusedKnob : PlayerScrubMetrics.knob
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pigMediaText.opacity(0.3)).frame(height: height)
                ForEach(Array(breaks.enumerated()), id: \.offset) { _, range in
                    Capsule().fill(Color.pigWarning)
                        .frame(width: max(PigSpacing.xs, width * (range.upperBound - range.lowerBound)), height: height)
                        .offset(x: width * range.lowerBound)
                }
                Capsule().fill(knob ? Color.pigMediaAccent : Color.pigMediaText)
                    .frame(width: width * at, height: height)
                if knob {
                    Circle().fill(focused ? Color.pigMediaAccent : Color.pigMediaText).frame(width: size, height: size)
                        .overlay {
                            let lit = focused
                            Circle().strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth)
                                .padding(-PigFocus.ringOutset)
                        }
                        .offset(x: min(width - size, max(0, width * at - size / 2)))
                }
            }
            .frame(height: geometry.size.height)
            .pigAnimation(value: focused, moves: true)
        }
    }
}

nonisolated enum PlayerScrubMetrics {
    static let knob: CGFloat = 26
}

// MARK: Scrub strip (SPEC §4)

/// The transport strip across the bottom while seeking, scanning or paused: the state glyph (pause, or the scan's
/// direction and speed), elapsed, the track with its break marks, remaining; the thumbnail rides above the knob with
/// its time under it.
struct PlayerScrubStrip: View {
    /// The state glyph: "pause.fill", "forward.fill", "backward.fill" or "play.fill".
    let glyph: String
    /// "2×" while scanning.
    let rate: String?
    let leading: String
    let trailing: String
    /// Where the knob is (the scrub target while scrubbing).
    let fraction: Double
    let breaks: [ClosedRange<Double>]
    /// The thumbnail at the knob, while scrubbing a recording whose previews are ready; else the time alone rides above.
    let thumbnail: UIImage?
    /// The knob's time, shown under the thumbnail (or alone) while scrubbing.
    let knobTime: String?
    /// Live at the edge: the red dot and "Live" in the trailing place.
    var atLive = false

    var body: some View {
        let strip = PlayerScrubLayout.strip
        let track = PlayerScrubLayout.track
        let shape = RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: PigSpacing.xs) {
                    Image(systemName: glyph)
                    if let rate { Text(rate).pigFigures() }
                }
                .font(.system(size: PigType.cardTitle, weight: .semibold))
                .screenPlaced(x: 0, y: 0, width: 140, height: strip.height, alignment: .center)
                Text(leading).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                    .screenPlaced(x: 140, y: 0, width: track.lowerBound - strip.minX - 140 - PigSpacing.m, height: strip.height,
                                  alignment: .trailing)
                PlayerCardTrack(fraction: fraction, knob: true, breaks: breaks)
                    .screenPlaced(x: track.lowerBound - strip.minX, y: 0, width: track.upperBound - track.lowerBound,
                                  height: strip.height, alignment: .center)
                Group {
                    if atLive {
                        PigLiveLabel(text: "Live", font: .system(size: PigType.caption, weight: .semibold), identifier: "player.live")
                    } else {
                        Text(trailing).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                    }
                }
                .screenPlaced(x: track.upperBound - strip.minX + PigSpacing.m, y: 0,
                              width: strip.maxX - track.upperBound - PigSpacing.m * 2, height: strip.height, alignment: .leading)
            }
            .frame(width: strip.width, height: strip.height, alignment: .topLeading)
            .playerGlass(.regular, in: shape)
            .offset(x: strip.minX, y: strip.minY)
            if let knobTime {
                PlayerScrubPreview(thumbnail: thumbnail, time: knobTime, bottom: strip.minY - PigSpacing.s,
                                   left: PlayerScrubLayout.thumbnailLeft(fraction: fraction))
            }
        }
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.scrubStrip")
    }
}

/// What rides above the knob while the transport moves: the thumbnail (when its preview is ready) and its time, ending at
/// `bottom` on the screen. The strip's and the recording card's.
struct PlayerScrubPreview: View {
    let thumbnail: UIImage?
    let time: String
    let bottom: CGFloat
    let left: CGFloat

    var body: some View {
        let size = PlayerScrubLayout.thumbnail
        let height = size.height + PigSpacing.xs + PigType.caption * 1.6
        VStack(spacing: PigSpacing.xs) {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                    .overlay {
                        // The knob's picture is where the remote is: drawn as focus (S7).
                        let lit = true
                        RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous).strokeBorder(lit ? Color.pigMediaText : .clear, lineWidth: PigFocus.ringWidth)
                    }
                    .accessibilityIdentifier("player.scrub.thumbnail")
            }
            Text(time).font(.system(size: PigType.caption, weight: .semibold)).pigFigures()
                .padding(.horizontal, PigSpacing.s)
                .playerGlass(.clear, in: Capsule())
        }
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        .frame(width: size.width, height: height, alignment: .bottom)
        .offset(x: left, y: bottom - height)
    }
}

// MARK: Pills and notices

/// A pill over the picture that Select acts on (K13: Skip break, "Back to …"): clear glass, rose with the ring because
/// Select runs it; at the card's place (right 90, bottom 80).
struct PlayerFloatingPill: View {
    let icon: String
    let label: String
    var identifier = "player.floatingPill"
    var body: some View {
        Label(label, systemImage: icon)
            .font(PigButtonType.tv).lineLimit(1).fixedSize().pigFigures()
            .padding(.horizontal, PigSpacing.l)
            .frame(minHeight: PigButtonType.tvMinHeight)
            .background(Color.pigMediaAccent, in: Capsule())
            .foregroundStyle(Color.pigOnAccent)
            .overlay {
                // Select runs it, so it is drawn as the remote's focus (K13, S10).
                let lit = true
                Capsule().strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth).padding(-PigFocus.clearance)
            }
            .playerGlass(.clear, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, PigSpacing.tvSafeSide).padding(.bottom, PigSpacing.empty)
            .transition(.opacity)
            .accessibilityIdentifier(identifier)
    }
}

/// K14: the player's one notice: 26 semibold on clear glass, top 60, never takes focus.
struct PlayerNotice: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: PigType.cardTitle, weight: .semibold)).foregroundStyle(Color.pigMediaText)
            .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
            .playerGlass(.clear, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, PigSpacing.tvSafeTop)
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
            .accessibilityIdentifier("player.notice")
    }
}

// MARK: Audio & subtitles (K16)

/// The tracks card: regular glass at the left, sentence-case grey section names, ✓ for the chosen track (S11), the remote's
/// row ringed.
struct PlayerTracksCard: View {
    let audio: [PlaybackModel.MediaTrack]
    let subtitles: [PlaybackModel.MediaTrack]
    /// The id of the row the remote is on.
    let highlighted: String?

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            Text(PlayerButtonText.label(.tracks)).font(.system(size: PigType.sectionTitle, weight: .bold))
            if !audio.isEmpty { section("Audio", audio) }
            if !subtitles.isEmpty { section("Subtitles", subtitles) }
        }
        .foregroundStyle(Color.pigMediaText)
        .frame(width: PlayerSwitcherLayout.rowWidth, alignment: .leading)
        .padding(PigSpacing.xl)
        .playerGlass(.regular, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.leading, PigSpacing.section).padding(.bottom, PigSpacing.empty)
        .transition(.opacity)
        .accessibilityIdentifier("player.tracks")
    }

    private func section(_ title: String, _ tracks: [PlaybackModel.MediaTrack]) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            Text(title).font(.system(size: PigType.caption, weight: .semibold)).foregroundStyle(Color.pigSecondary)
            ForEach(tracks) { track in
                let lit = track.id == highlighted
                HStack(spacing: PigSpacing.m) {
                    Text(track.name).font(.system(size: PigType.body, weight: .medium))
                    Spacer(minLength: 0)
                    if track.selected { Image(systemName: "checkmark").font(.system(size: PigType.body, weight: .bold)) }
                }
                .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
                .background(lit ? Color.pigMediaText.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: PigRadius.compact))
                .overlay { RoundedRectangle(cornerRadius: PigRadius.compact).strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth) }
                .scaleEffect(lit ? PlayerRowPanel.lift : 1, anchor: .leading)
            }
        }
    }
}

// MARK: Switcher (P-D1, P-D2, P-D3, P-D7)

/// The switcher: the section pills (Sport) and a three-row stack bottom-left, one piece: the full row in the ring, a peek
/// above and below on darker glass. 1.4.1 (R1): a conveyor: the ring stays where it is and the rows slide through it, all
/// placed from `conveyor`'s one clock (`PlayerConveyorSlot`). A section change pushes the rows sideways under still pills.
struct PlayerSwitcher<Row: View, Peek: View>: View {
    /// The pills (a Sport play); empty for live TV.
    let sections: [PlayerListSection]
    let current: PlayerListSection
    /// The games under way (the Live games pill's red dot and count).
    let liveCount: Int
    let count: Int
    let conveyor: PlayerConveyor
    /// Game rows (116) or channel rows (84).
    let gameRows: Bool
    /// The last section change went right (the push's direction).
    let pushForward: Bool
    /// A row's words alone: its glass, its ring and its lift are the conveyor's.
    @ViewBuilder let row: (Int) -> Row
    @ViewBuilder let peek: (Int) -> Peek
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Item: Identifiable {
        let id: Int
        let row: Row
        let peek: Peek
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        let layout = PlayerSwitcherLayout.self
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                // Made once a press, not on every frame: a frame only places them.
                let items = conveyor.window(count: count).map { Item(id: $0, row: row($0), peek: peek($0)) }
                if reduceMotion {
                    still(items)
                } else {
                    TimelineView(.animation(paused: conveyor.settled(at: Self.now))) { _ in
                        // A list that got shorter while open ends at its last row.
                        let position = min(conveyor.position(at: Self.now), Double(max(0, count - 1)))
                        ZStack(alignment: .topLeading) {
                            ForEach(items) { item in
                                let place = Double(item.id) - position
                                if abs(place) < 2 { slot(item, at: place) }
                            }
                        }
                        .frame(width: 1920, height: 1080, alignment: .topLeading)
                    }
                }
                if count > 0 { ring }
            }
            .frame(width: 1920, height: 1080, alignment: .topLeading)
            .id(current)
            .transition(PigMotion.push(forward: pushForward, reduceMotion: reduceMotion))
            // After the rows: nothing is drawn over the pills.
            if !sections.isEmpty {
                HStack(spacing: PigSpacing.s) {
                    ForEach(sections, id: \.self) { section in pill(section) }
                }
                .screenPlaced(x: layout.left, y: layout.pillTop, width: layout.rowWidth, height: layout.pillHeight,
                              alignment: .leading)
            }
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .foregroundStyle(Color.pigMediaText)
        .environment(\.colorScheme, .dark)
        // 1.4.3 (item 17): far enough for the pills (or the peek above the cursor row) to clear the screen.
        .transition(PigMotion.rise(game: gameRows || !sections.isEmpty, reduceMotion: reduceMotion))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.switcher")
    }

    /// Reduce Motion: nothing slides; what each place holds fades to the next row, the ring solid.
    private func still(_ items: [Item]) -> some View {
        let at = min(conveyor.row, max(0, count - 1))
        return ZStack(alignment: .topLeading) {
            ForEach(items.filter { abs($0.id - at) <= 1 }) { item in
                let place = item.id - at
                slot(item, at: Double(place)).id("\(item.id) at \(place)").transition(.opacity)
            }
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .animation(PigMotion.standard, value: at)
    }

    private func slot(_ item: Item, at place: Double) -> some View {
        let layout = PlayerSwitcherLayout.self
        let slot = PlayerConveyorSlot(place: place, game: gameRows)
        let full = layout.rowHeight(game: gameRows)
        let shape = RoundedRectangle(cornerRadius: PlayerConveyorSlot.mix(PigRadius.compact, PlayerMetrics.rowRadius, slot.growth),
                                     style: .continuous)
        return ZStack(alignment: .leading) {
            item.row
                .frame(width: layout.rowWidth, height: full, alignment: .leading)
                .scaleEffect(slot.height / full, anchor: .leading)
                .opacity(slot.rowOpacity)
            item.peek
                .frame(width: layout.peekWidth(game: gameRows), height: layout.peekHeight, alignment: .leading)
                .opacity(slot.peekOpacity)
        }
        .frame(width: slot.width, height: slot.height, alignment: .leading)
        .clipShape(shape)
        .playerGlass(dimming: 0.35 * (1 - slot.growth), in: shape)
        .scaleEffect(1 + (PlayerRowPanel.lift - 1) * slot.growth, anchor: .leading)
        .opacity(slot.opacity)
        .offset(x: layout.left, y: layout.cursorCentre(game: gameRows) + slot.offset - slot.height / 2)
    }

    /// Where the remote is: one fixed place, lifted as the full row in it.
    private var ring: some View {
        let layout = PlayerSwitcherLayout.self
        let height = layout.rowHeight(game: gameRows)
        let lit = true
        return RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius, style: .continuous)
            .strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: PigFocus.ringWidth)
            .frame(width: layout.rowWidth, height: height)
            .scaleEffect(PlayerRowPanel.lift, anchor: .leading)
            .offset(x: layout.left, y: layout.cursorCentre(game: gameRows) - height / 2)
            .accessibilityHidden(true)
    }

    /// K7, K8: every pill semibold (only the fill changes, so nothing shifts), no heading line, no arrow; the open one rose.
    private func pill(_ section: PlayerListSection) -> some View {
        let open = section == current
        return HStack(spacing: PigSpacing.xs) {
            Text(PlayerSwitcherText.title(section))
            if section == .liveGames, liveCount > 0 {
                Circle().fill(Color.pigDanger).frame(width: PigLiveLabelMetrics.dot, height: PigLiveLabelMetrics.dot)
                Text("\(liveCount)").pigFigures()
            }
        }
        .font(.system(size: PigType.caption, weight: .semibold))
        .foregroundStyle(open ? Color.pigOnAccent : Color.pigMediaText)
        .padding(.horizontal, PigSpacing.m)
        .frame(height: PlayerSwitcherLayout.pillHeight)
        .background(open ? Color.pigMediaAccent : Color.clear, in: Capsule())
        .playerGlass(.clear, in: Capsule())
        .accessibilityAddTraits(open ? [.isHeader, .isSelected] : .isHeader)
        .accessibilityIdentifier("player.section.\(section == .liveGames ? "liveGames" : "otherChannels")")
    }
}

/// A peek: one line (the conveyor draws its darker glass): the channel (logo, name, what is on) or the game (names, scores when Scores is on,
/// the live clock); the row playing keeps its rose play mark.
struct PlayerPeek: View {
    let lead: String
    let detail: String?
    /// The live clock, red with the dot (a game peek).
    var clock: String? = nil
    let playing: Bool
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            Text(lead).font(.system(size: PigType.caption, weight: .semibold)).lineLimit(1).pigFigures()
            if let detail { Text(detail).font(.system(size: PigType.caption)).foregroundStyle(Color.pigSecondary).lineLimit(1) }
            if playing {
                Image(systemName: "play.fill").font(.system(size: PigType.caption)).foregroundStyle(Color.pigMediaAccent)
            }
            Spacer(minLength: 0)
            if let clock {
                PigLiveLabel(text: clock, font: .system(size: PigType.caption, weight: .semibold), identifier: "player.peek.clock")
            }
        }
        .padding(.horizontal, PigSpacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(playing ? .isSelected : [])
    }
}

/// The live switcher's game rows (option B, Mark 13 Dec 2026; L1, L2): what both the open row and the peeks draw at the
/// right edge: the clock (red with the dot while under way) just left of the competition badge, the badge trailing in
/// its fixed slot so clock and badge sit at one x on every row. The open row has the channel under the clock.
struct PlayerSwitcherGameStatus: View {
    let game: PlayerGame
    let size: CGFloat
    /// The open row: the channel under the clock (never league words or brackets).
    var channel: String? = nil

    var body: some View {
        let layout = PlayerSwitcherLayout.self
        HStack(spacing: PigSpacing.s) {
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: PigSpacing.xs) {
                    if let mark = game.recordingMark { PigRecordingMark(state: mark, overVideo: true) }
                    clock
                }
                if let channel {
                    Text(channel).font(.system(size: PigType.caption)).foregroundStyle(Color.pigSecondary)
                        .lineLimit(1).pigMinimumScale(0.8, size: PigType.caption)
                }
            }
            .frame(width: layout.gameClockColumn, alignment: .trailing)
            Group {
                if let badge = game.badge, let color = game.badgeColor {
                    SportCompetitionBadge(text: badge, colorName: color)
                }
            }
            .frame(width: layout.gameBadgeSlot, alignment: .trailing)
        }
    }

    @ViewBuilder private var clock: some View {
        let text = PlayerGame.statusText(game.clock, live: game.live)
        let font = Font.system(size: size, weight: .semibold)
        Group {
            if game.live {
                PigLiveLabel(text: text, font: font, identifier: "player.switcher.clock")
            } else {
                Text(text).font(font).foregroundStyle(Color.pigSecondary)
            }
        }
        .pigFigures().lineLimit(1).pigMinimumScale(0.8, size: size)
    }
}

/// The switcher's open game row (L1): two lines, each a team's logo, short name (a star for a followed side, the
/// possession dot beside the team with the ball) and score; then the clock, the channel under it, and the competition
/// badge. A game without two sides (a race) has its title. The conveyor draws its glass, ring and lift.
struct PlayerSwitcherGameRow: View {
    let game: PlayerGame
    let client: APIClient?

    var body: some View {
        let layout = PlayerSwitcherLayout.self
        HStack(spacing: PigSpacing.s) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                if let sides = game.sides, sides.count == 2 {
                    ForEach(Array(sides.enumerated()), id: \.offset) { index, side in
                        line(side, followed: game.followedSides.contains(index))
                    }
                } else {
                    Text(game.title).font(.system(size: layout.gameRowText, weight: .heavy)).lineLimit(2)
                        .pigMinimumScale(0.8, size: layout.gameRowText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PlayerSwitcherGameStatus(game: game, size: PigType.caption, channel: game.channel)
        }
        .padding(.horizontal, PigSpacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Color.pigMediaText)
        .accessibilityElement(children: .combine)
        .accessibilityValue(game.recordingWords ?? "")
    }

    private func line(_ side: PlayerGame.Side, followed: Bool) -> some View {
        let layout = PlayerSwitcherLayout.self
        return HStack(spacing: PigSpacing.s) {
            SportBadge(name: side.name, logo: side.logo, league: game.game.league, client: client, size: layout.gameRowLogo,
                       monogram: side.code)
                .frame(width: layout.gameRowLogo, height: layout.gameRowLogo)
            Text(side.switcherName).font(.system(size: layout.gameRowText, weight: .semibold)).lineLimit(1)
                .pigMinimumScale(0.8, size: layout.gameRowText)
            if followed {
                Image(systemName: "star.fill").font(.system(size: PigType.caption)).foregroundStyle(Color.pigMediaAccent)
                    .accessibilityLabel("Followed")
            }
            if side.possession {
                Circle().fill(Color.pigMediaText).frame(width: layout.possessionDot, height: layout.possessionDot)
                    .accessibilityLabel("Has the ball")
            }
            Spacer(minLength: PigSpacing.s)
            if let score = side.score {
                Text(score).font(.system(size: layout.gameRowText, weight: .heavy)).pigFigures().lineLimit(1)
            }
        }
    }
}

/// A game peek (L1, L2): logo · short name · score · short name · logo on one line (the scores only when the row draws
/// them, else "v"), then the clock and the competition badge at the open row's x. About 70 % of the open row's size and
/// dimmed by opacity, never shrunk; the conveyor draws its darker glass.
struct PlayerSwitcherGamePeek: View {
    let game: PlayerGame
    let client: APIClient?

    var body: some View {
        let layout = PlayerSwitcherLayout.self
        HStack(spacing: PigSpacing.s) {
            HStack(spacing: PigSpacing.s) {
                if let sides = game.sides, sides.count == 2 {
                    logo(sides[0])
                    name(sides[0].switcherName)
                    Text(score(sides)).font(.system(size: layout.gamePeekText, weight: .heavy)).pigFigures()
                        .lineLimit(1).fixedSize()
                    name(sides[1].switcherName)
                    logo(sides[1])
                } else {
                    name(game.title)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(layout.gamePeekOpacity)
            PlayerSwitcherGameStatus(game: game, size: layout.gamePeekText)
                .opacity(layout.gamePeekOpacity)
        }
        .padding(.horizontal, PigSpacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Color.pigMediaText)
        .accessibilityElement(children: .combine)
    }

    /// "21 – 17" when the row draws both scores, else "v" (Scores off, a recording, none sent: D-66).
    private func score(_ sides: [PlayerGame.Side]) -> String {
        guard let home = sides[0].score, let away = sides[1].score else { return PlayerRecordingScore.hiddenMark }
        return "\(home) – \(away)"
    }

    private func name(_ text: String) -> some View {
        Text(text).font(.system(size: PlayerSwitcherLayout.gamePeekText, weight: .semibold)).lineLimit(1)
            .pigMinimumScale(0.8, size: PlayerSwitcherLayout.gamePeekText)
    }

    private func logo(_ side: PlayerGame.Side) -> some View {
        SportBadge(name: side.name, logo: side.logo, league: game.game.league, client: client,
                   size: PlayerSwitcherLayout.gamePeekLogo, monogram: side.code)
            .frame(width: PlayerSwitcherLayout.gamePeekLogo, height: PlayerSwitcherLayout.gamePeekLogo)
    }
}
#endif
