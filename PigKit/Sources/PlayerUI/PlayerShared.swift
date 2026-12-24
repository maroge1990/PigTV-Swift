import SwiftUI
import PigBase
import PigState
import PlayerCore
import SportCore

// Build 29: player pieces shared by the tvOS custom player and the iOS/iPadOS
// AVKit player, so iPhone and iPad look like the TV (Mark: the iPad showed no
// "Tuning…" and the old channel sheet). Sizes differ per platform
// (`PlayerMetrics`); behaviour and wording are the same.

enum PlayerMetrics {
    #if os(tvOS)
    // Brand 1.8 §15 (#279): no text under 23 pt on the television (rowIcon is a symbol).
    static let tuningNext: CGFloat = 23, tuningPadding: CGFloat = 48, tuningWidth: CGFloat = 720
    static let rowLogo = CGSize(width: 120, height: 66)
    static let rowName: CGFloat = 23, rowNumber: CGFloat = 23, rowTitle: CGFloat = 24, rowIcon: CGFloat = 16
    static let rowPadding = CGSize(width: 16, height: 10), rowRadius = PigRadius.compact, rowBar: CGFloat = 4
    /// #334: a live game row's score bug, in fixed columns (badge, team code, score) so the divider after it is at the
    /// same x on every row.
    static let gameBadge: CGFloat = 28
    #else
    static let tuningNext: CGFloat = 13, tuningPadding: CGFloat = 28, tuningWidth: CGFloat = 440
    static let rowLogo = CGSize(width: 92, height: 52)
    static let rowName: CGFloat = 14, rowNumber: CGFloat = 12, rowTitle: CGFloat = 17, rowIcon: CGFloat = 13
    static let rowPadding = CGSize(width: 12, height: 8), rowRadius = PigRadius.compact, rowBar: CGFloat = 3
    static let gameBadge: CGFloat = 20
    #endif
}

/// Pure text and numbers for the player's overlays (tested in
/// `PlayerSharedTests`).
nonisolated enum PlayerInfoText {
    /// "6:35 am – 9:35 am".
    static func timeRange(_ programme: GuideProgramme) -> String {
        "\(programme.start.formatted(date: .omitted, time: .shortened)) – \(programme.end.formatted(date: .omitted, time: .shortened))"
    }

    /// "Next: NRL 360 at 9:35 am", or nil.
    static func next(_ programme: GuideProgramme?) -> String? {
        programme.map { "Next: \($0.title) at \($0.start.formatted(date: .omitted, time: .shortened))" }
    }

    /// Share of the programme elapsed at `now`, 0…1.
    static func progress(_ programme: GuideProgramme, at now: Date) -> Double {
        PlayerTimeMath.fraction(of: now, from: programme.start, to: programme.end)
    }

    /// "29 min left" (at least one minute).
    static func remaining(_ programme: GuideProgramme, at now: Date) -> String {
        let minutes = max(1, Int((programme.end.timeIntervalSince(now) / 60).rounded(.up)))
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min left" : "\(minutes) min left"
    }
}

// Neutral translucent logo tile shared by the player overlays (matches the
// guide's tile treatment, R04). Moved here from CustomPlayer.swift in build 29
// so the iOS tuning card, channel panel and info overlay use it too.
struct LogoTile: View {
    let logo: String?
    let client: APIClient?
    let name: String
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: PigRadius.compact).fill(Color.logoTile(.dark))
            if logo != nil {
                ChannelArtwork(logo: logo, client: client).padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            } else {
                Text(name).font(.system(size: PigType.secondary, weight: .semibold)).lineLimit(2)
                    .multilineTextAlignment(.center).pigMinimumScale(0.6, size: PigType.secondary).padding(PigSpacing.s)
            }
        }
    }
}

// A1.2 (tvOS), build 29 (iOS too): shown centred over black while resolving
// media or reconnecting, so a channel change reads as "tuning to something"
// rather than a blank wait. Built entirely from cached data (the guide's `playback.programme()`; 1.12.0, T17: the
// cached Sport answer for a play from Sport), so there is no network wait.
/// What the tuning card says while a start takes longer than usual (16 Oct: the iPhone sat on "Tuning…" with no
/// explanation while the provider was busy with a recording). The server answers a known conflict with a 409 and the
/// player asks; this covers the cases where it can't tell yet.
nonisolated enum TuningText {
    static let slowAfter: TimeInterval = 20

    static func hint(elapsed: TimeInterval) -> String? {
        guard elapsed >= slowAfter else { return nil }
        return "This is taking longer than usual. The provider may be busy with a recording or another device."
    }
}

/// #6: a mid-play wait for data, so a stall reads as buffering rather than a frozen app.
package struct BufferingPill: View {
    package var body: some View {
        HStack(spacing: PigSpacing.s) {
            ProgressView()
            Text("Buffering…").font(.headline)
        }
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
        .background(Color.pigMediaPanel, in: Capsule())
        .foregroundStyle(.white)
        .padding(.top, PigSpacing.section)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Buffering")
    }

    package init() {}
}

/// #348: "Sportsnet Event has nothing on · Playing Sportsnet One": a short, non-blocking pill at the top of the player
/// (BufferingPill's look) for `seconds`, read by VoiceOver once; it takes no touch, press or focus and has no button.
package struct FallbackNotice: View {
    @ObservedObject package var playback: PlaybackModel
    package static let seconds: Double = 4
    @State private var shown: String?

    package var body: some View {
        Group {
            if let shown {
                HStack(spacing: PigSpacing.s) {
                    Image(systemName: "arrow.triangle.swap").accessibilityHidden(true)
                    Text(shown).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                }
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
                .background(Color.pigMediaPanel, in: Capsule())
                .foregroundStyle(.white)
                .padding(.top, PigSpacing.section).padding(.horizontal, PigSpacing.l)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("player.fallbackNotice")
                #if os(tvOS)
                .focusable(false)
                #endif
                .pigSlide(from: .top)
            }
        }
        .onChange(of: playback.fallbackNotice, initial: true) { _, text in
            guard let text else { return }
            playback.fallbackNotice = nil
            shown = text
            AccessibilityNotification.Announcement(text).post()
        }
        .task(id: shown) {
            guard shown != nil else { return }
            try? await Task.sleep(for: .seconds(Self.seconds))
            if !Task.isCancelled { shown = nil }
        }
    }

    package init(playback: PlaybackModel) {
        _playback = ObservedObject(wrappedValue: playback)
    }
}

/// 1.12.0 (item 4, T17): the tuning card's sizes (SPEC-1.12.0 tuning-screen TC2, TC3). On the television no text is under
/// 23 pt except the letters inside the badge (`PlayerTuningCardTests` reads the tvOS branch).
enum TuningMetrics {
    #if os(tvOS)
    static let badge: CGFloat = 34
    static let badgeText: CGFloat = 19
    static let identity: CGFloat = 24
    static let logo: CGFloat = 96
    static let teamName: CGFloat = 26
    static let score: CGFloat = 56
    static let title: CGFloat = 36
    static let detail: CGFloat = 24
    static let art = CGSize(width: 240, height: 135)
    static let bar: CGFloat = 300
    static let liveDot: CGFloat = 12
    #else
    static let badge: CGFloat = 24
    static let badgeText: CGFloat = 13
    static let identity: CGFloat = 15
    static let logo: CGFloat = 64
    static let teamName: CGFloat = 17
    static let score: CGFloat = 36
    static let title: CGFloat = 22
    static let detail: CGFloat = 14
    static let art = CGSize(width: 160, height: 90)
    static let bar: CGFloat = 200
    static let liveDot: CGFloat = 8
    #endif
    /// The channel badge's width: a 16:9 logo tile at the badge's height.
    static var channelBadge: CGSize { CGSize(width: badge * 16 / 9, height: badge) }
}

/// 1.12.0 (item 4, T17; TC1): one card, two contents (`TuningCardContent`), its rows always in this order: identity row,
/// middle, timing row, grey line, spinner + "Tuning…" (or "Reconnecting…"), then the slow-start line. No "Next" row. On
/// Apple TV nothing is drawn under it (TC4: Menu/Back closes the player; the call site makes the card hold the focus).
package struct TuningCard: View {
    @ObservedObject package var playback: PlaybackModel
    package let browse: BrowseModel?
    /// `AppModel.sportPlay?.eventID`: the play came from Sport (TC2), nil for every other play.
    package var sportEventID: String? = nil
    package let message: String
    @State private var shownAt = Date()

    /// TC2/TC3 from cached data only (no network wait): the Sport answer as the player's Live games rows read it.
    private func content(at date: Date) -> TuningCardContent {
        let programme = playback.programme(at: date)
        guard sportEventID != nil, let browse else {
            return .programme(TuningCardContent.programme(channel: playback.channel.name, programme: programme))
        }
        let front = browse.sportFront.front
        let hidden = SportSpoilers.hidden(preference: browse.f1Page.hidesSpoilers, answer: front?.spoilerFree, page: false)
        return TuningCardContent.make(sportEventID: sportEventID, front: front, hidesScores: hidden,
                                      labels: browse.sportFront.labels, channel: playback.channel.name, programme: programme)
    }

    package var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: PlayerMetrics.tuningPadding * 0.375) {
                switch content(at: context.date) {
                case .sport(let sport):
                    TuningSportRows(sport: sport, client: browse?.client)
                case .programme(let programme):
                    TuningProgrammeRows(programme: programme, now: context.date, client: browse?.client,
                                        logo: browse?.logo(for: playback.channel) ?? playback.channel.logo)
                }
                HStack(spacing: PigSpacing.s) {
                    ProgressView().tint(.white)
                    Text(message).font(.system(size: PlayerMetrics.tuningNext, weight: .medium)).foregroundStyle(Color.pigMediaText)
                }
                .padding(.top, PigSpacing.xs)
                if let hint = TuningText.hint(elapsed: context.date.timeIntervalSince(shownAt)) {
                    Text(hint).font(.system(size: PlayerMetrics.tuningNext)).foregroundStyle(Color.pigMediaText)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("tuning.slow")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(PlayerMetrics.tuningPadding)
        .frame(maxWidth: PlayerMetrics.tuningWidth)
        .background(Color.pigMediaPanel, in: RoundedRectangle(cornerRadius: PigRadius.hero))
        .accessibilityElement(children: .combine)
        #if DEBUG
        // #349, UI tests only: the card's identity (when it first appeared), so a test sees a rebuilt card.
        .modifier(TuningCardProbe(shownAt: shownAt))
        #endif
    }

    package init(playback: PlaybackModel, browse: BrowseModel?, sportEventID: String? = nil, message: String) {
        _playback = ObservedObject(wrappedValue: playback)
        self.browse = browse
        self.sportEventID = sportEventID
        self.message = message
    }
}

#if DEBUG
private struct TuningCardProbe: ViewModifier {
    let shownAt: Date
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] != nil {
            content.accessibilityIdentifier("tuning.card")
                .accessibilityValue(String(format: "%.3f", shownAt.timeIntervalSince1970))
        } else {
            content
        }
    }
}
#endif

/// 1.12.0 (T17, TC2): the sport content's rows: the competition badge and "Competition · Round", the two teams (logo,
/// name under it) with the score or "v" between them (or an event's name and session), the live state in red, and the
/// channel as the grey line.
private struct TuningSportRows: View {
    let sport: TuningSport
    let client: APIClient?

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            TuningBadge(text: sport.badge, colorName: sport.badgeColor)
            Text(sport.competition).font(.system(size: TuningMetrics.identity, weight: .medium)).lineLimit(1)
                .foregroundStyle(Color.pigMediaText)
        }
        if let sides = sport.sides, sides.count == 2 {
            HStack(alignment: .top, spacing: PigSpacing.m) {
                side(sides[0])
                Group {
                    if let score = sport.score {
                        Text(score).font(.system(size: TuningMetrics.score, weight: .bold)).pigFigures().lineLimit(1).fixedSize()
                    } else {
                        Text(TuningCardContent.versus).font(.system(size: TuningMetrics.title, weight: .semibold))
                            .foregroundStyle(Color.pigMediaText)
                    }
                }
                .frame(height: TuningMetrics.logo)
                side(sides[1])
            }
        } else {
            Text(sport.event).font(.system(size: TuningMetrics.title, weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
            if let session = sport.session {
                Text(session).font(.system(size: TuningMetrics.detail, weight: .medium)).foregroundStyle(Color.pigMediaText)
            }
        }
        HStack(spacing: PigSpacing.xs) {
            if sport.live {
                Circle().fill(Color.pigDanger).frame(width: TuningMetrics.liveDot, height: TuningMetrics.liveDot)
                    .accessibilityHidden(true)
            }
            Text(sport.timing).font(.system(size: TuningMetrics.detail, weight: .semibold)).pigFigures().lineLimit(1)
                .foregroundStyle(sport.live ? Color.pigLiveText : Color.pigMediaText)
        }
        Text(sport.channel).font(.system(size: TuningMetrics.detail)).foregroundStyle(Color.pigMediaText).lineLimit(1)
    }

    private func side(_ side: TuningSport.Side) -> some View {
        VStack(spacing: PigSpacing.xs) {
            SportBadge(name: side.name, logo: side.logo, league: sport.league, client: client, size: TuningMetrics.logo,
                       monogram: side.code)
            Text(side.name).font(.system(size: TuningMetrics.teamName, weight: .semibold))
                .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 1.12.0 (T17, TC3): the programme content's rows: the channel's logo as a small badge and its name, the programme's
/// art (the Guide panel's rule, C10) and title, start, bar and end, and the episode as the grey line. With no programme
/// information, its title alone: no timing row.
private struct TuningProgrammeRows: View {
    let programme: TuningProgramme
    let now: Date
    let client: APIClient?
    let logo: String?

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            LogoTile(logo: logo, client: client, name: programme.channel)
                .frame(width: TuningMetrics.channelBadge.width, height: TuningMetrics.channelBadge.height)
            Text(programme.channel).font(.system(size: TuningMetrics.identity, weight: .medium)).lineLimit(1)
                .foregroundStyle(Color.pigMediaText)
        }
        TuningArtwork(image: programme.image, logo: logo, name: programme.channel, client: client)
        Text(programme.title).font(.system(size: TuningMetrics.title, weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
        if let start = programme.start, let end = programme.end {
            HStack(spacing: PigSpacing.s) {
                Text(TuningCardContent.time(start)).pigFigures()
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.25))
                        Capsule().fill(Color.white)
                            .frame(width: geometry.size.width * PlayerTimeMath.fraction(of: now, from: start, to: end))
                    }
                }
                .frame(width: TuningMetrics.bar, height: 6)
                Text(TuningCardContent.time(end)).pigFigures()
            }
            .font(.system(size: TuningMetrics.detail, weight: .medium))
            .foregroundStyle(Color.pigMediaText)
        }
        if let episode = programme.episode {
            Text(episode).font(.system(size: TuningMetrics.detail)).foregroundStyle(Color.pigMediaText).lineLimit(1)
        }
    }
}

/// 1.12.0 (T17): the competition badge at the tuning card's height (34 TV / 24 touch), in the Sport home badge's look
/// (`SportCompetitionBadge`: heavy letters on the colour of that sport's button).
private struct TuningBadge: View {
    let text: String
    let colorName: String

    var body: some View {
        Text(text)
            .font(.system(size: TuningMetrics.badgeText, weight: .heavy)).lineLimit(1).fixedSize()
            .foregroundStyle(Color.pigOnStatus)
            .padding(.horizontal, SportRowTile.badgePadding)
            .frame(height: TuningMetrics.badge)
            .background(Color(colorName), in: RoundedRectangle(cornerRadius: SportRowTile.badgeRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// 1.12.0 (T17, TC3): the programme's art at the tuning card's size, by the Guide panel's rule (C10,
/// `GuidePanelArtwork`): the poster whole over a blurred copy of itself; no art, or art that cannot be loaded, the
/// channel's logo tile.
private struct TuningArtwork: View {
    let image: String?
    let logo: String?
    let name: String
    let client: APIClient?
    /// The art that could not be loaded.
    @State private var failed: String?

    var body: some View {
        ZStack {
            if let image, !image.isEmpty, failed != image {
                ChannelArtwork(logo: image, client: client, fill: true)
                    .blur(radius: 16, opaque: true)
                ChannelArtwork(logo: image, client: client, whole: true, failed: { failed = $0 })
            } else {
                LogoTile(logo: logo, client: client, name: name)
            }
        }
        .frame(width: TuningMetrics.art.width, height: TuningMetrics.art.height)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
        .accessibilityHidden(true)
        .onChange(of: image) { failed = nil }
    }
}

/// One row of the player's channel list: logo tile, name (and a muted
/// number), what is on now and its progress. The TV's side list and the
/// iOS channel panel (build 29) both draw it.
struct PlayerChannelRow: View {
    let channel: Channel
    let browse: BrowseModel?
    let highlighted: Bool
    let playing: Bool
    let now: Date
    /// The Apple TV switcher's row: its words alone (the conveyor draws the glass, the ring and the lift, 1.4.1).
    var bare = false

    var body: some View {
        let programmes = browse?.programmes(for: channel) ?? []
        let current = GuideNavigation.programme(in: programmes, at: now)
        HStack(spacing: PlayerMetrics.rowPadding.width) {
            LogoTile(logo: browse?.logo(for: channel) ?? channel.logo, client: browse?.client, name: channel.name)
                .frame(width: PlayerMetrics.rowLogo.width, height: PlayerMetrics.rowLogo.height)
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
                    Text(channel.name).font(.system(size: PlayerMetrics.rowName)).foregroundStyle(Color.pigMediaText).lineLimit(1)
                    if let number = channel.numberText {
                        ChannelNumberText(number: number, font: .system(size: PlayerMetrics.rowNumber, weight: .medium), onDark: true)
                    }
                    if playing {
                        Image(systemName: "play.fill").font(.system(size: PlayerMetrics.rowIcon)).foregroundStyle(Color.pigMediaAccent)
                    }
                }
                Text(current?.title ?? "No programme information")
                    .font(.system(size: PlayerMetrics.rowTitle, weight: .semibold)).lineLimit(1)
                if let current {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule().fill(Color.pigMediaAccent)
                                .frame(width: geometry.size.width * PlayerInfoText.progress(current, at: now))
                        }
                    }.frame(height: PlayerMetrics.rowBar)
                }
            }
            Spacer(minLength: 0)
            // D-67: the channel's measured quality, small and trailing (nothing when it has not been measured).
            if let chip = PlayerQualityTag.chip(measured: browse?.measured(for: channel) ?? channel.measured) {
                QualityBadge(chip: chip, font: .system(size: PlayerMetrics.rowNumber, weight: .bold), onDark: true)
            }
        }
        .modifier(PlayerRowPanel(highlighted: highlighted, playing: playing, bare: bare))
    }
}

/// D-67 (#265): the players' quality tag: the playing channel's measured badge when the server has measured it, else
/// the decoded picture's height ("1080p"), else nothing (before the first frame is sized).
struct PlayerQualityBadge: View {
    let measured: MeasuredQuality?
    let decodedHeight: CGFloat
    let font: Font

    var body: some View {
        if let chip = PlayerQualityTag.chip(measured: measured) {
            QualityBadge(chip: chip, font: font, onDark: true)
        } else if let tag = PlayerQualityTag.decoded(height: decodedHeight) {
            Text(tag).font(font).foregroundStyle(.white)
                .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xxs)
                .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: PigRadius.inner))
        }
    }
}

/// The panel every row of the player's list sits on (#334: the channel rows and the live game rows share it, so the two
/// lists look the same): padding, the black panel, the accent tint and stroke when highlighted, the TV's lift.
struct PlayerRowSurface: ViewModifier {
    /// None: the Apple TV switcher draws its rows' glass itself.
    let bare: Bool

    func body(content: Content) -> some View {
        content.background(bare ? Color.clear : Color.pigMediaPanel, in: RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius))
    }
}

struct PlayerRowPanel: ViewModifier {
    /// The TV's lift of the highlighted row, anchored at its leading edge (so it grows to the right).
    static let lift: CGFloat = 1.03

    /// The room a list of these rows keeps on its trailing side, so the lifted row (its quality badge last) ends a focus
    /// clearance inside a list `width` wide instead of touching or being clipped by its edge. None on touch (no lift).
    static func trailingRoom(listWidth width: CGFloat) -> CGFloat {
        #if os(tvOS)
        ((width * (lift - 1) + PigFocus.clearance) / lift).rounded(.up)
        #else
        0
        #endif
    }

    let highlighted: Bool
    let playing: Bool
    /// The TV switcher's rows have no surface of their own (`PlayerSwitcher` draws it).
    var bare = false

    /// S7 and rule 26 (D-85): only the TV's remote cursor (its focus) draws the tint and ring; on touch no row is drawn
    /// as selected, the playing one keeps its rose play glyph and its selected trait.
    static func drawsHighlight(_ highlighted: Bool) -> Bool {
        #if os(tvOS)
        highlighted
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        let lit = Self.drawsHighlight(highlighted)
        content
            .foregroundStyle(.white)
            .padding(.horizontal, PlayerMetrics.rowPadding.width).padding(.vertical, PlayerMetrics.rowPadding.height)
            .background(lit && !bare ? Color.pigMediaAccent.opacity(0.14) : Color.clear,
                        in: RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius))
            .modifier(PlayerRowSurface(bare: bare))
            .overlay {
                RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius)
                    .strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: 3)
            }
            #if os(tvOS)
            .scaleEffect(highlighted ? Self.lift : 1, anchor: .leading)
            #endif
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(playing ? .isSelected : [])
    }
}

/// The TV list's heading for a play from Sport. Q7 C (D-85): the sections as pills (the open one on the rose selection
/// tint, rule 26 allows it on pills), Left/Right switches; under them the open list's heading, "Live games · 3 live".
struct PlayerSectionTabs: View {
    let sections: [PlayerListSection]
    let current: PlayerListSection
    /// The games under way (the heading's count); nil: no count.
    var live: Int? = nil
    /// Touch (Codex review of 465, finding 10): the pills are buttons that switch the list in place; nil on the TV
    /// (Left/Right switches).
    var choose: ((PlayerListSection) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            if sections.count > 1 {
                HStack(spacing: PigSpacing.s) {
                    ForEach(sections, id: \.self) { section in
                        let selected = section == current
                        let pill = Text(PlayerGames.title(section))
                            .font(PlayerSectionTabs.pillFont.weight(selected ? .semibold : .regular))
                            .foregroundStyle(Color.pigMediaText)
                            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.xs)
                            .background(selected ? Color.pigMediaAccent.opacity(0.22) : Color.pigMediaText.opacity(0.1),
                                        in: Capsule())
                        if let choose {
                            Button { choose(section) } label: { pill.pigTouchTarget() }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("player.section.\(section == .liveGames ? "liveGames" : "otherChannels")")
                        } else {
                            pill.accessibilityAddTraits(selected ? [.isHeader, .isSelected] : .isHeader)
                        }
                    }
                    if choose == nil {
                        Image(systemName: "arrow.left.and.right")
                            #if os(tvOS)
                            .font(.system(size: PigType.caption, weight: .semibold))
                            #endif
                            .foregroundStyle(Color.pigMediaText)
                            .accessibilityHidden(true)
                    }
                }
            }
            Text(PlayerGames.heading(current, live: live))
                .font(PlayerSectionTabs.headingFont)
                .foregroundStyle(Color.pigMediaText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("player.list.heading")
        }
        .lineLimit(1)
    }

    #if os(tvOS)
    static let pillFont: Font = .system(size: PigType.body)
    static let headingFont: Font = .system(size: PigType.cardTitle, weight: .semibold)
    #else
    static let pillFont: Font = .subheadline
    static let headingFont: Font = .headline
    #endif
}

/// #334: reads the live games for the player's list from the Sport front page's model and the account's preference,
/// observing both (a refreshed answer or a changed Hide scores redraws the rows).
struct PlayerGamesReader<Content: View>: View {
    @ObservedObject var front: SportFrontModel
    @ObservedObject var preferences: F1PageModel
    @ViewBuilder let content: ([PlayerGame]) -> Content

    var body: some View { content(PlayerGames.current(front: front, preferences: preferences)) }
}

/// #334, Q7 C (D-85): one row of the player's live games list, in the Sport game row's design
/// (`SportSkeletonRowLabel`: 116 pt on the TV, 92 on touch): each side's disc, name (a star after a followed one, the row
/// on the follow tint) and score, a thin line, then the status column: the clock in red with the red dot while live
/// (grey, no dot, on air before play), and "League · channel" or "League · Watching". A recording is the rose mark in the
/// top-trailing corner. No row is drawn as selected (rule 26); on the TV the remote's cursor is its focus: the ring and
/// the lift. A game without two sides (a race) has its title in the sides' place.
struct PlayerGameRow: View {
    let game: PlayerGame
    let client: APIClient?
    let highlighted: Bool
    let playing: Bool
    /// The TV switcher's rows have no surface of their own (`PlayerSwitcher` draws it).
    var bare = false

    var body: some View {
        let lit = PlayerRowPanel.drawsHighlight(highlighted)
        let shape = RoundedRectangle(cornerRadius: PlayerMetrics.rowRadius)
        SportSkeletonRowLabel(sides: Self.sides(game), league: game.game.league, status: game.status(playing: playing),
                              kicker: game.waitingLine, client: client)
            .overlay(alignment: .topTrailing) {
                if let mark = game.recordingMark {
                    PigRecordingMark(state: mark, disc: true, overVideo: true).padding(PigSpacing.s)
                }
            }
            .modifier(PlayerRowSurface(bare: bare))
            .clipShape(shape)
            .overlay { shape.strokeBorder(lit ? Color.pigMediaAccent : .clear, lineWidth: 3) }
            #if os(tvOS)
            .scaleEffect(lit ? PlayerRowPanel.lift : 1, anchor: .leading)
            #endif
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(playing ? .isSelected : [])
            .accessibilityValue([game.waitingLine == nil ? game.recordingWords : nil, playing ? "Watching" : nil]
                .compactMap { $0 }.joined(separator: ", "))
    }

    /// The rows' sides: both competitors, or the title alone (no badge) for a game without two.
    static func sides(_ game: PlayerGame) -> [SportSkeletonSide] {
        guard let sides = game.sides else { return [SportSkeletonSide(name: game.title, badge: false)] }
        return sides.enumerated().map { index, side in
            SportSkeletonSide(name: side.name, logo: side.logo, score: side.score, followed: game.followedSides.contains(index))
        }
    }
}

/// The player's Favourite and Record actions, shared by the TV info overlay's
/// action row and the iOS info overlay. Each returns the notice to show.
@MainActor
enum PlayerCommands {
    static func setFavourite(_ value: Bool, channel: Channel, browse: BrowseModel) async -> (ok: Bool, notice: String) {
        let ok = await browse.setFavourite(channel, value)
        return (ok, ok ? (value ? "Added to favourites" : "Removed from favourites") : "Couldn't update favourites")
    }

    /// The game `programme` on `channel` shows, for its recording (#617): one, not over, whose airing the Sport front lists there
    /// in this very guide slot, start and end (`guideEndTime`: never an overrun's rolled-on end). An answer read before the
    /// guide changed, or before the previous game ran over, names none. Every airing its card records is looked at
    /// (`recordSlots`). Stable ids decide when both sides have one. A game not live yet counts, as on its card. The game the
    /// play began with (`eventID`) when several match, else the only one; nil when that would be a guess.
    static func recordedGame(_ front: SportFront?, eventID: String?, channel: GuideChannel, programme: GuideProgramme) -> String? {
        let shown = (front?.games ?? []).compactMap { game -> (game: String, event: String)? in
            guard !game.terminal, let event = SportFrontText.event(game), game.recordSlots.contains(where: { feed in
                guard feed.sourceId == channel.sourceId else { return false }
                guard feed.stableId != nil && channel.stableId != nil ? feed.stableId == channel.stableId : feed.rawID == channel.rawID
                else { return false }
                let airing = event.airing(on: feed)
                return abs(airing.start - programme.startTime) < 60_000
                    && abs((feed.guideEndTime ?? airing.end) - programme.endTime) < 60_000
            }) else { return nil }
            return (game.id, event.id)
        }
        if let eventID, let playing = shown.first(where: { $0.game == eventID || $0.event == eventID }) { return playing.game }
        return shown.count == 1 ? shown[0].game : nil
    }

    /// The guide's row of the channel playing: by its stable id when it has one, so a playlist position another channel has
    /// taken since the play began is never recorded in its place.
    static func guideRow(of playing: Channel, browse: BrowseModel) -> GuideChannel? {
        let there = browse.guideChannel(id: playing.id)
        guard playing.stableId != nil, there?.identityKey != playing.identityKey else { return there }
        return browse.guide.first { $0.identityKey == playing.identityKey }
    }

    /// How long Record waits for the Sport front before it goes without a game.
    static let frontWait: Duration = .seconds(4)

    /// The Sport front asked for at the press, so from the server's guide as it is now: an answer read or asked for earlier
    /// may name the game a changed guide has replaced. Nil without the feature, on a failure or after `frontWait`, and not
    /// asked for in a programme's last seconds: the recording never depends on it.
    private static func frontNow(_ client: APIClient, for programme: GuideProgramme) async -> SportFront? {
        guard client.info?.features.sportFront == true, programme.end.timeIntervalSinceNow > 10 else { return nil }
        let read = Task { () async -> SportFront? in try? await client.decodedOffMain("sports/front") }
        let limit = Task {
            try? await Task.sleep(for: frontWait)
            read.cancel()
        }
        defer { limit.cancel() }
        return await read.value
    }

    /// Records what is on now on the playing channel as every other Record does (#617): the server's own start-early and
    /// finish-late minutes, and the game's id when the Sport front names it, so the recording ends with the game. Without it (no
    /// answer, a league not followed) it is the Guide's Record: the programme and the minutes after.
    /// `eventID`: the game the play began with (`AppModel.sportPlay`), nil for a play not from Sport.
    static func recordNow(playback: PlaybackModel, browse: BrowseModel, eventID: String?) async -> String {
        // The programmes on now, also while the Guide shows a later day (#639).
        guard let channel = guideRow(of: playback.channel, browse: browse).map({ $0.withProgrammes(browse.programmesNow(on: $0, of: playback.channel)) }),
              let programme = GuideNavigation.programme(in: channel.programmes, at: Date()) else {
            return "No programme information to record"
        }
        if browse.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: programme.startTime)) {
            return "Already scheduled — manage it in Recordings"
        }
        let front = await frontNow(browse.client, for: programme)
        let ok = await browse.schedule(channel: channel, programme: programme, before: nil, after: nil,
                                       gameId: recordedGame(front, eventID: eventID, channel: channel, programme: programme))
        guard ok else { return browse.actionError ?? "Couldn't schedule the recording" }
        if let already = browse.scheduleAlready { return already } // #329
        // #148 (D-28): a clash is said at once, in the player too.
        return browse.scheduleClash.map { "Recording \(programme.title). \($0)" } ?? "Recording \(programme.title)"
    }
}

extension AppModel {
    /// #348: the channels of the game playing, above the live games in the player's list (`PlayerGames.gameChannels`).
    var playerGameChannels: [Channel] { PlayerGames.gameChannels(sportPlay: sportPlay, zapList: zapList) }

    /// The player's channel list: the guide's row order when playback began
    /// (the zap list), else the whole guide.
    var playerChannels: [Channel] {
        playerZapList // #372: without the guide's section headings
    }
}

/// What a live play has on screen (Mark, 22 Dec 2026: every device as the iPad): once behind live the card names the
/// programme of the picture, not the one on air, and Record, which takes the programme on air, waits until the picture is
/// back in it. Pure (tests `LiveViewingTests`).
nonisolated enum LiveViewing {
    /// Record's look while it waits.
    static let waitingOpacity: Double = 0.4

    /// The picture's time: now at the live edge (or with nothing to rewind), else as far back as the play is.
    static func date(now: Date, window: PlayerSeekWindow?) -> Date {
        guard let window, !window.isLive(at: window.fraction) else { return now }
        return now.addingTimeInterval(-window.behindLive(at: window.fraction))
    }

    /// Whether the picture is in the programme on air (or neither is known: Record then says so).
    static func isInProgrammeOnAir(_ programmes: [GuideProgramme], now: Date, window: PlayerSeekWindow?) -> Bool {
        GuideNavigation.programme(in: programmes, at: date(now: now, window: window))?.start
            == GuideNavigation.programme(in: programmes, at: now)?.start
    }
}

extension PlaybackModel {
    /// The time on screen (`LiveViewing.date`).
    func viewing(_ now: Date) -> Date { LiveViewing.date(now: now, window: seekWindow()) }
    /// Record is offered: the picture is in the programme on air.
    func canRecord(at now: Date = Date()) -> Bool {
        LiveViewing.isInProgrammeOnAir(programmes, now: now, window: seekWindow())
    }
}

/// iOS/iPadOS player chrome visibility (build 31: PigTV's controls are the
/// only ones; AVKit's are off). A tap on the picture toggles the controls;
/// they hide after 4 idle seconds unless playback is paused or a panel (the
/// channel list, Go to number) is open. Dragging the scrub bar counts as
/// input, so the controls never hide under the finger.
nonisolated package enum PlayerChromeTimer {
    package static let idle: TimeInterval = 4

    /// Visibility after a tap on the picture (taps on PigTV's own buttons
    /// never reach it).
    package static func afterTap(visible: Bool) -> Bool { !visible }

    /// `held` (Codex review of 406): a finger is down on one of the player's controls or scrubbing: the controls stay
    /// until it lifts (idle counts from then: `PlayerControlHold.lastInput`).
    package static func shouldHide(visible: Bool, lastInput: Date, now: Date, paused: Bool, panelOpen: Bool, held: Bool = false) -> Bool {
        visible && !paused && !panelOpen && !held && now.timeIntervalSince(lastInput) >= idle
    }
}
