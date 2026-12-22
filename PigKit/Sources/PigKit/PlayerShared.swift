import SwiftUI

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
            SportBadge(name: side.name, logo: side.logo, league: sport.league, client: client, size: TuningMetrics.logo)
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

/// #334 (D-67): one live game in the player's list, as drawn. Pure (`PlayerGames`, tests `PlayerGamesTests`).
nonisolated package struct PlayerGame: Equatable, Identifiable, Sendable {
    package struct Side: Equatable, Sendable {
        package let name: String
        /// The competitor's abbreviation, else the first three letters of its name in capitals.
        package let code: String
        /// A same-server logo path, or nil (the monogram disc).
        package let logo: String?
        /// Nil: no score drawn (hidden, recording, no scores feed, or none sent).
        package let score: String?
        /// L1 (live switcher, 14 Dec 2026): the TV switcher's name, ESPN's short name ("Eagles"), else the abbreviation,
        /// else the name (`SportsGame.Competitor.switcherName`).
        package var shortName: String? = nil
        /// L1: this side has the ball (NFL, the served `situation.possession`, while play is on).
        package var possession = false

        /// The name the TV switcher's rows draw.
        package var switcherName: String { shortName ?? name }

        package init(
            name: String,
            code: String,
            logo: String?,
            score: String?,
            shortName: String? = nil,
            possession: Bool = false
        ) {
            self.name = name
            self.code = code
            self.logo = logo
            self.score = score
            self.shortName = shortName
            self.possession = possession
        }
    }

    package let game: SportsGame
    package let league: String
    /// Where the game is up to ("Q4 0:17", "2nd half 67'", "On air · starts 3:10 pm", "LIVE").
    package let clock: String
    /// Both competitors in the server's order; nil for a game without two (a race): its title and clock only.
    package let sides: [Side]?
    /// The household has a schedule for it: no score is drawn (D-66). The mark comes from `recordingStatus`.
    package let recording: Bool
    /// S1, N7 (D-85): under way (the red dot and red clock); false for coverage on air before play (grey, no dot).
    package var live: Bool = true
    /// S4: the sides the household follows (the follow tint and a star after the name).
    package var followedSides: [Int] = []
    /// The channel it plays on now (the status column's detail: "League · channel"): the playable airing's, not the
    /// first listed (Codex review of 465, finding 5).
    package var channel: String? = nil
    /// Codex review of 465 (finding 3): the schedule's status ("scheduled", "waiting", "recording", "completed"); the mark
    /// and the spoken words come from it: a ring when set, the words while waiting, filled only while it captures.
    package var recordingStatus: String? = nil
    /// L2: the competition badge, as on the Sport home tiles (`SportRowTile.badge`, `badgeColorName`); nil: none.
    package var badge: String? = nil
    package var badgeColor: String? = nil

    package var id: String { game.id }

    /// The rose mark in the row's corner, from the schedule's status.
    package var recordingMark: PigRecordingState? { PigScheduleMark.state(status: recordingStatus) }
    /// What the row says about its recording ("Set to record", "Waiting to record", "Recording").
    package var recordingWords: String? { PigScheduleMark.words(status: recordingStatus) }

    /// Q7 C (D-85): the status column: the clock (red with the dot while live), then "League · channel", or
    /// "League · Watching" for the game playing.
    package func status(playing: Bool) -> SportSkeletonStatus {
        SportSkeletonStatus(text: Self.statusText(clock, live: live), tone: live ? .live : .upcoming,
                            detail: Self.statusDetail(league: league, channel: channel, playing: playing))
    }

    /// Codex review of 478 (finding E): a waiting schedule says so above the sides ("Waiting to record"), so the status
    /// column keeps the channel that will play the game.
    package var waitingLine: String? { recordingStatus == "waiting" ? PigScheduleMark.waitingWords : nil }

    /// The status column's first line. Codex review of 465 (finding 6): the column is 124 pt on touch, so coverage on air
    /// before play says "Starts 3:10 pm" (it was "On air · starts 3:10 pm", clipped); N2: the Sport fallback word in
    /// sentence case.
    package static func statusText(_ clock: String, live: Bool) -> String {
        if clock.caseInsensitiveCompare("live") == .orderedSame { return "Live" }
        guard !live, let range = clock.range(of: "starts ", options: .caseInsensitive) else { return clock }
        let rest = clock[range.upperBound...]
        return "Starts \(rest)"
    }

    /// The status column's detail. "Watching" leads for the game playing, so a truncated line never loses it (finding 6);
    /// otherwise the league and the channel it plays on, also while its schedule waits (that is `waitingLine`, Codex
    /// review of 478, finding E).
    package static func statusDetail(league: String, channel: String?, playing: Bool) -> String {
        if playing { return ["Watching", league].joined(separator: " · ") }
        return [league, channel].compactMap { $0 }.joined(separator: " · ")
    }
    package var title: String { game.title }

    package init(
        game: SportsGame,
        league: String,
        clock: String,
        sides: [Side]?,
        recording: Bool,
        live: Bool = true,
        followedSides: [Int] = [],
        channel: String? = nil,
        recordingStatus: String? = nil,
        badge: String? = nil,
        badgeColor: String? = nil
    ) {
        self.game = game
        self.league = league
        self.clock = clock
        self.sides = sides
        self.recording = recording
        self.live = live
        self.followedSides = followedSides
        self.channel = channel
        self.recordingStatus = recordingStatus
        self.badge = badge
        self.badgeColor = badgeColor
    }
}

/// #334 (D-67): a live play started from Sport lists the live games instead of the channels: the Sport front page's
/// games that are under way (live, at a break, suspended) or on air before play, with a channel to play them on,
/// followed games first, each group in the answer's order. Scores follow D-66: hidden when the household hides them
/// (or the preference is unknown), when the game is being recorded, without the scores feed, or when the server sent
/// none (fail closed).
nonisolated package enum PlayerGames {
    package static let header = "Live games"
    package static let channelsHeader = "Channels"
    package static let noOthers = "No other games live"

    /// A game picked from the list is no longer on air on its channel.
    package static func notOnAir(_ title: String) -> String { "\(title) isn’t on air now" }

    /// `hidden`: the screen's decision (`SportSpoilers.hidden`, from the account's preference); the answer's own switch
    /// still hides here. `labels`: the catalogue's league names.
    /// `now`: a game none of whose channels airs it now (a cached answer) is left out (`SportFrontText.playable`, #345:
    /// any channel on air, not only the preferred one).
    /// `sportOrder` (Codex review of 465, finding 7; rule 48): the server's sport order (`sportOrder`), leagues or sports
    /// in the household's order. Within the followed group and the rest, games take that order; ties and older servers
    /// (nil) keep the feed's order. The production callers (`current`, `TopShelfGames`) pass
    /// the answer's `SportFront.sportOrder`.
    package static func list(_ front: SportFront?, hidden: Bool, labels: [String: String] = [:], sportOrder: [String]? = nil,
                     calendar: Calendar = .current, now: Date = Date()) -> [PlayerGame] {
        guard let front else { return [] }
        let live = front.games.filter {
            SportFrontText.showsLive($0) && !$0.channels.isEmpty && SportFrontText.playable($0, at: now) != nil
        }
        let sportOf = Dictionary(front.sports.map { ($0.league, $0.sportName) }, uniquingKeysWith: { first, _ in first })
        let ordered = ordered(live.filter { $0.followed == true }, sportOrder: sportOrder, sportOf: sportOf)
            + ordered(live.filter { $0.followed != true }, sportOrder: sportOrder, sportOf: sportOf)
        let withheld = SportSpoilers.hidden(preference: hidden, answer: front.spoilerFree, page: false)
        return ordered.map { row($0, in: front, hidden: withheld, labels: labels, calendar: calendar, now: now) }
    }

    /// Rule 48: the games in the server's sport order (by league, else the league's sport), stable: the feed's order for
    /// ties and for games the order does not name (after those it does).
    package static func ordered(_ games: [SportsGame], sportOrder: [String]?, sportOf: [String: String] = [:]) -> [SportsGame] {
        guard let sportOrder, !sportOrder.isEmpty else { return games }
        func rank(_ game: SportsGame) -> Int {
            if let index = sportOrder.firstIndex(of: game.league) { return index }
            if let sport = sportOf[game.league], let index = sportOrder.firstIndex(of: sport) { return index }
            return sportOrder.count
        }
        return games.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }

    package static func row(_ game: SportsGame, in front: SportFront, hidden: Bool, labels: [String: String] = [:],
                    calendar: Calendar = .current, now: Date = Date()) -> PlayerGame {
        let recording = game.recording != nil
        let withheld = hidden || recording
        let scores = SportFrontText.drawn(game, in: front, hidden: withheld).scores
        var sides: [PlayerGame.Side]?
        if game.competitors.count == 2, game.family != .motorsport {
            // Codex 1.6.2 round 1 (medium): who has the ball is a spoiler too: shown only with the scores.
            let holder = scores == nil ? nil : possession(game)
            sides = game.competitors.enumerated().map { index, team in
                PlayerGame.Side(name: team.name, code: code(team), logo: team.cachedLogo,
                                score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                shortName: team.switcherName, possession: holder != nil && team.id == holder)
            }
        }
        let followedSides = game.followedSides ?? []
        return PlayerGame(game: game, league: labels[game.league] ?? game.league,
                          clock: clock(game, in: front, hidden: withheld, calendar: calendar),
                          sides: sides, recording: recording, live: !game.isOnAir,
                          followedSides: followedSides,
                          channel: SportFrontText.playable(game, at: now)?.channels.first?.name ?? game.channels.first?.name,
                          recordingStatus: game.recording.map { $0.status ?? "scheduled" },
                          badge: SportRowTile.badge(game), badgeColor: SportRowTile.badgeColorName(game, in: front))
    }

    /// Where the game is up to. L2: at a break, its served words ("Half", "End Q1", "HT"), else "Break": never the clock
    /// it stopped on ("Q2 0:00", photo 13 Dec 2026). 1.12.0 (fix 5): `SportFrontText.cardClock` (the Sport home tiles) does
    /// that itself now, so this is the same line.
    package static func clock(_ game: SportsGame, in front: SportFront, hidden: Bool, calendar: Calendar = .current) -> String {
        SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar)
    }

    /// L1: the competitor id with the ball: NFL, while play is on, from the served `situation.possession`.
    package static func possession(_ game: SportsGame) -> String? {
        guard game.family == .americanFootball, game.status == "live",
              let holder = game.situation?.possession, !holder.isEmpty else { return nil }
        return holder
    }

    /// L4 (live switcher, Mark 13 Dec 2026): the Apple TV's Live games rows: every live game but the one playing (the same
    /// match on its other channels is This game). The pill's count is `liveCount` of these.
    package static func switcherGames(_ games: [PlayerGame], playing: Int?) -> [PlayerGame] {
        guard let playing, games.indices.contains(playing) else { return games }
        let id = games[playing].id
        return games.filter { $0.id != id }
    }

    /// L4: the row Live games opens on: the game next to the one playing in list order (the one after it, or before it
    /// when it was last), with the one playing left out; the first when no game in the list is playing. Replaces K4 for
    /// Live games.
    package static func switcherOpeningRow(playing: Int?, count: Int) -> Int {
        guard let playing, count > 0 else { return 0 }
        return min(max(0, playing), count - 1)
    }

    /// The competitor's abbreviation, else the first three letters (or digits) of its name in capitals.
    package static func code(_ team: SportsGame.Competitor) -> String {
        if let abbreviation = team.abbreviation { return abbreviation }
        let letters = String(team.name.filter { $0.isLetter || $0.isNumber }.prefix(3)).uppercased()
        return letters.isEmpty ? "?" : letters
    }

    /// A badge without a logo shows the team code ("GB"), as the row does, not the name's initials ("GP").
    package static func monogram(_ side: PlayerGame.Side) -> String { side.code }

    /// L1 (the switcher's game peek), #464 (the iPad's Live games rows): "21 – 17" when the row draws both scores, else
    /// "v" (Scores off, a recording, none sent: D-66).
    package static func switcherScore(_ sides: [PlayerGame.Side]) -> String {
        guard sides.count == 2, let home = sides[0].score, let away = sides[1].score else { return PlayerRecordingScore.hiddenMark }
        return "\(home) – \(away)"
    }

    /// The row of the game playing: the event the play began with, else the game whose preferred channel is the one
    /// playing, else one that is on it at all.
    package static func playing(_ games: [PlayerGame], eventID: String?, channelID: String?) -> Int? {
        if let eventID, let index = games.firstIndex(where: { $0.id == eventID || SportFrontText.event($0.game)?.id == eventID }) {
            return index
        }
        guard let channelID else { return nil }
        return games.firstIndex { $0.game.channels.first?.id == channelID }
            ?? games.firstIndex { $0.game.channels.contains { $0.id == channelID } }
    }

    /// The section that lists the channels of the game playing ("Watch another channel" inside the player, #348).
    package static let gameChannelsHeader = "Other channels"

    /// #348: the channels of the game playing, as its C-I event lists them (best first), when it has more than one: the
    /// Other channels section. A play not from Sport, or a game on one channel, has none.
    @MainActor
    package static func gameChannels(sportPlay: SportPlay?, zapList: [Channel]) -> [Channel] {
        guard sportPlay != nil, zapList.count > 1 else { return [] }
        return zapList
    }

    /// The sections a play from Sport has somewhere to go in, in the order they are drawn (Mark, 8 Dec 2026: the game's
    /// other channels and the other live games are separate lists, no longer one list under two sub-headers): Other
    /// channels when the game is on more than one, Live games when a game other than the one playing is live.
    @MainActor
    package static func sections(_ games: [PlayerGame], playing: Int?, gameChannels: [Channel]) -> [PlayerListSection] {
        var result: [PlayerListSection] = []
        if games.indices.contains(where: { $0 != playing }) { result.append(.liveGames) }
        if gameChannels.count > 1 { result.append(.otherChannels) }
        return result
    }

    /// The section a list opens on: the one asked for when it has somewhere to go, else the other one; nil when
    /// neither has (the list stays closed and the player says `noOthers`).
    package static func openingSection(_ available: [PlayerListSection],
                               preferred: PlayerListSection = .liveGames) -> PlayerListSection? {
        available.contains(preferred) ? preferred : available.first
    }

    /// The TV's Left/Right in the open list: the section beside the open one in the heading's order (Live games, then
    /// Other channels), in the direction pressed, when it has somewhere to go; nil at the end or with nowhere to go.
    package static func neighbour(of current: PlayerListSection, step: Int,
                          in available: [PlayerListSection]) -> PlayerListSection? {
        let order = PlayerListSection.order
        guard let index = order.firstIndex(of: current) else { return nil }
        var next = index + step
        while order.indices.contains(next) {
            if available.contains(order[next]) { return order[next] }
            next += step
        }
        return nil
    }

    /// The TV heading's tabs: the sections with somewhere to go, and the open one even if it has emptied since it opened
    /// (Codex review of #373: the heading never hides the section shown or the one Left/Right still reaches).
    package static func tabs(open: PlayerListSection, available: [PlayerListSection]) -> [PlayerListSection] {
        PlayerListSection.order.filter { $0 == open || available.contains($0) }
    }

    /// The row a section opens on: Other channels on the channel playing, Live games on the game playing, else the first.
    @MainActor
    package static func openingRow(section: PlayerListSection, gameChannels: [Channel], playingChannel: String,
                           playingGame: Int?) -> Int {
        switch section {
        case .otherChannels: gameChannels.firstIndex { $0.id == playingChannel } ?? 0
        case .liveGames: playingGame ?? 0
        }
    }

    /// The heading's count: the games under way (coverage on air before play is not counted).
    package static func liveCount(_ games: [PlayerGame]) -> Int { games.filter(\.live).count }

    /// Q7 C (D-85): the open list's heading: "Live games · 3 live" (the count of games under way), else its title.
    package static func heading(_ section: PlayerListSection, live: Int?) -> String {
        guard section == .liveGames, let live, live > 0 else { return title(section) }
        return "\(header) · \(live) live"
    }

    /// The section's title (the panel's and the TV list's heading, the touch player's pill).
    package static func title(_ section: PlayerListSection) -> String {
        switch section {
        case .otherChannels: gameChannelsHeader
        case .liveGames: header
        }
    }
}

/// The player's two lists for a play from Sport (Mark, 8 Dec 2026): the other channels of the game playing (alternative
/// coverage, #348), and the other live games with their scores (#334). Each is its own list: the touch player opens
/// each from its own pill, the TV's list switches between them with Left/Right.
nonisolated package enum PlayerListSection: Hashable, Sendable {
    case liveGames, otherChannels

    /// The heading's order, left to right.
    package static let order: [PlayerListSection] = [.liveGames, .otherChannels]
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

extension PlayerGames {
    /// The list from the models as they are now (the TV player's remote reads it at the moment of a press).
    @MainActor package static func current(front: SportFrontModel, preferences: F1PageModel) -> [PlayerGame] {
        let hidden = SportSpoilers.hidden(preference: preferences.hidesSpoilers, answer: front.front?.spoilerFree, page: false)
        return list(front.front, hidden: hidden, labels: front.labels, sportOrder: front.front?.sportOrder)
    }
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

    /// Records what is on now on the playing channel (no padding).
    static func recordNow(playback: PlaybackModel, browse: BrowseModel) async -> String {
        guard let channel = browse.guideChannel(id: playback.channel.id), let programme = playback.programme() else {
            return "No programme information to record"
        }
        if browse.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: programme.startTime)) {
            return "Already scheduled — manage it in Recordings"
        }
        let ok = await browse.schedule(channel: channel, programme: programme, before: 0, after: 0)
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

/// The seekable (live buffer) window in the player item's
/// seconds, for the touch scrub bar (build 31). Pure: position ↔ fraction
/// mapping and the behind-live readout, tested in `PlayerSharedTests`.
/// #7 (D-36, build 72): a live play starts without a fixed hold, which turned a new play's first delivery pause into a
/// ~26 s frozen picture, and builds the same hold by playing slightly slower (pitch kept) until it is
/// `PlayerSeekWindow.liveOffset` behind the edge; measured in the server's docs/evidence/2026-10-30-live-hold-variants.
nonisolated enum LiveCatchUp {
    static let slowRate: Float = 0.97
    /// The rate for a play `behind` seconds behind the live edge (not finite while unknown). A source that ends plays at 1.
    static func rate(behind: Double, live: Bool) -> Float {
        guard live else { return 1 }
        return behind.isFinite && behind >= PlayerSeekWindow.liveOffset ? 1 : slowRate
    }
}

nonisolated package struct PlayerSeekWindow: Equatable, Sendable {
    package var start: Double
    package var end: Double
    package var current: Double
    /// A live playlist (no end): only then is a play held back from the end (build 57, Codex review of 56).
    package var live: Bool = true
    /// How far behind the live edge a live play is held (build 56). Some providers deliver in bursts with pauses of up
    /// to ~16 s, and a healthy one fell 18.3 s behind (server FINDINGS FR-8); AVPlayer's default start, about three
    /// target durations (~12 s), runs dry in one. The server calls a feed lost at 24 s, before this runs out.
    /// Since build 72 (#7, D-36) a play builds this hold at `LiveCatchUp.slowRate` instead of starting with it.
    package static let liveOffset: Double = 30
    /// Within this many seconds of the end reads as live (as on the TV): the held offset plus slack.
    package static let liveMargin: Double = liveOffset + 10

    /// The furthest a seek goes: for a live playlist the held offset from the end, never before the window's
    /// start; for one that ends (a finite source), the end itself.
    package static func liveTarget(start: Double, end: Double, live: Bool) -> Double { live ? max(start, end - liveOffset) : end }

    /// Nil when there is nothing meaningful to scrub (under 5 s, or not finite).
    package init?(start: Double, end: Double, current: Double, live: Bool = true) {
        guard start.isFinite, end.isFinite, current.isFinite, end - start > 5 else { return nil }
        self.start = start; self.end = end; self.current = current; self.live = live
    }

    package var duration: Double { end - start }
    /// Where the picture is, 0…1 through the window.
    package var fraction: Double { Self.clamp((current - start) / duration) }
    package func time(at fraction: Double) -> Double { start + Self.clamp(fraction) * duration }
    package func behindLive(at fraction: Double) -> Double { max(0, end - time(at: fraction)) }
    package func isLive(at fraction: Double) -> Bool { behindLive(at: fraction) <= Self.liveMargin }
    /// The target of a ±seconds skip, clamped to the window and never nearer the edge than the held offset. A play still
    /// building its hold (nearer the edge than the offset, build 72) is never moved back by a forward skip.
    package func skipTarget(_ seconds: Double) -> Double {
        min(max(current + seconds, start), max(current, Self.liveTarget(start: start, end: end, live: live)))
    }
    /// Where a scrub released at `fraction` lands: never nearer the edge than the held offset, and, for a play still
    /// building its hold, never further forward than where it is (#159).
    package func scrubTarget(at fraction: Double) -> Double {
        min(time(at: fraction), max(current, Self.liveTarget(start: start, end: end, live: live)))
    }

    /// A drag's x position on a track `width` wide → fraction.
    package static func fraction(forX x: Double, width: Double) -> Double {
        guard width > 0 else { return 0 }
        return clamp(x / width)
    }

    /// "Live", or "2:15 behind live" / "1 h 05 min behind live" (S1, N2: sentence case).
    package func readout(at fraction: Double) -> String {
        isLive(at: fraction) ? "Live" : "\(PlayerTimeMath.behindText(behindLive(at: fraction))) behind live"
    }

    private static func clamp(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}

/// #37 (Mark, 30 Oct; C-W): a paused live play keeps its stream up to 30 minutes on the server. The
/// server keeps about 6 minutes of the channel, so a longer pause resumes at live, and past 30 minutes the stream has
/// gone and the play starts again at live. A warning 2 minutes before the end.
nonisolated enum LivePause {
    static let maxSeconds: TimeInterval = 30 * 60
    static let warnSeconds: TimeInterval = 28 * 60
    /// The server's window (90 four-second pieces) less a margin.
    static let windowSeconds: TimeInterval = 5 * 60 + 30

    enum Resume: Equatable { case inPlace, toLive, again }

    static func resume(after paused: TimeInterval) -> Resume {
        paused >= maxSeconds ? .again : paused >= windowSeconds ? .toLive : .inPlace
    }

    /// What the player says while paused, or nil.
    static func notice(after paused: TimeInterval) -> String? {
        if paused >= maxSeconds { return "Paused for 30 minutes, so the stream was stopped. Play goes back to live." }
        if paused >= warnSeconds { return "Paused for 28 minutes: the stream stops in 2 minutes unless you play." }
        return nil
    }
}
