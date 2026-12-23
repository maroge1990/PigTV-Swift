import SwiftUI
import PigBase
import PigState
import PlayerUI
import RecordingsCore
import SportCore

// 1.14.0 (SPEC-sport-home.md, Mock 4): the Sport home's cards on the Apple TV and iPad. No buttons on a card: the whole
// card is the target (press acts by its context, hold opens its menu). A top line (competition left; live status, stage
// right), then the sides (badge, name, the followed star after it; Live now adds each side's score) or a single event
// (competition logo, title, subtitle). Live is a red dot and red words (S1); nothing else is red. What each card says is
// `SportHomeRules`. #448 (1.20.1, Board E2): one card family (`SportHomeCard`): the competition top left; the live
// status, the day and time to come, or a recording's length top right; no bottom line (a recording's pink bar alone on
// the card's foot); the same badge, name and row places on every kind of card of a device.

/// The cards' sizes, from the card's own size (`base`: the smaller of its height and a share of its width), so the Apple
/// TV, the iPad in landscape (13 and 11 inch) and in portrait draw the same card at their scale.
nonisolated package struct SportHomeCardMetrics: Equatable, Sendable {
    package let width: CGFloat
    package let height: CGFloat
    /// 1.20.0 (L2b): the All live games pop-up's fixed sizes (`SportLiveGridRules.sizes`): its badge, name, score, top
    /// line and padding never follow the tile's size. #448 (1.20.1): the Sport home's E2 set too
    /// (`SportLiveGridRules.home`). nil: every size from `base`, as before (the Recordings page's cards).
    package var fixed: SportLiveGridRules.Sizes? = nil

    package var base: CGFloat { min(height, width * 0.62) }
    #if os(tvOS)
    /// The television's smallest text (brand 1.8 §15).
    private static let floor: CGFloat = PigType.minimum
    #else
    private static let floor: CGFloat = PigPadType.small
    #endif
    package var padding: CGFloat {
        if let fixed { return CGFloat(fixed.padding) }
        return (base * 0.085).rounded()
    }
    package var topLine: CGFloat {
        if let fixed { return CGFloat(fixed.topLine) }
        return max(Self.floor, (base * 0.075).rounded())
    }
    package var name: CGFloat { max(Self.floor, (base * 0.11).rounded()) }
    package var score: CGFloat { max(Self.floor, (base * 0.14).rounded()) }
    /// #448 (E2): a single event's title is at the name size (two lines allowed).
    package var title: CGFloat {
        if let family { return CGFloat(family.name) }
        return max(Self.floor, (base * 0.115).rounded())
    }
    /// #448 (E2): the session line under it.
    package var subtitle: CGFloat {
        if let session = family?.session { return CGFloat(session) }
        return max(Self.floor, (base * 0.08).rounded())
    }
    package var bottom: CGFloat { max(Self.floor, (base * 0.085).rounded()) }
    package var badge: CGFloat { (base * 0.16).rounded() }
    /// #448 (E2): a competition's logo is as tall as a badge and up to 1.6 badges wide.
    package var logoHeight: CGFloat {
        if let family { return CGFloat(family.badge) }
        return (base * 0.17).rounded()
    }
    package var logoWidth: CGFloat {
        if let family { return (CGFloat(family.badge) * 1.6).rounded() }
        return (base * 0.5).rounded()
    }
    package var bar: CGFloat {
        if let family, family.bar > 0 { return CGFloat(family.bar) }
        return max(4, (base * 0.02).rounded())
    }
    package var mark: CGFloat { max(12, (base * 0.075).rounded()) }
    package var liveDot: CGFloat { max(8, (base * 0.035).rounded()) }

    // MARK: #448 (1.20.1, Board E2): the card family

    /// The fixed set when it is Board E2's (or F1's) spread family; nil for the L2b Apple TV pop-up and derived cards.
    private var family: SportLiveGridRules.Sizes? { fixed?.spread == true ? fixed : nil }
    /// The top line, two rows and foot evenly spaced (E2, F1), else the top gap and side gap as given (L2b).
    package var spread: Bool { fixed?.spread ?? true }
    package var topLineHeight: CGFloat {
        if let fixed { return CGFloat(fixed.topLineHeight) }
        return (topLine * 1.3).rounded()
    }
    package var topGap: CGFloat { CGFloat(fixed?.topGap ?? 0) }
    package var sideGap: CGFloat { CGFloat(fixed?.sideGap ?? 0) }
    package var sidePadding: CGFloat {
        if let fixed { return CGFloat(fixed.side ?? fixed.padding) }
        return padding
    }
    package var bottomPadding: CGFloat {
        if let fixed { return CGFloat(fixed.bottom ?? fixed.padding) }
        return padding
    }
    /// A cricket score's overs beside it.
    package var overs: CGFloat {
        if let overs = fixed?.overs { return CGFloat(overs) }
        return topLine
    }
    /// Between a badge and its name (and a competition logo and its title).
    package var rowGap: CGFloat {
        if let family { return (CGFloat(family.badge) * 0.25).rounded() }
        return padding * 0.55
    }

    // #432 item 15 (Board B, B2; Mark 19 Dec 2026): on the iPad a Live now card's text was small in a box with lots of
    // empty height: the sides took a share of `base` whatever room the card had under its top line. Now the two side
    // rows share the card's height (less the padding and the top line), capped by a share of the width so a narrow
    // portrait card's names still fit, and never below the shared sizes. 13-inch landscape (432 x 185): badges 50, names
    // 26, scores 40 (B2). The Apple TV keeps the shared sizes (A2: nothing on a card changes but its height).
    #if os(tvOS)
    package static let fillsLiveRows = false
    #else
    package static let fillsLiveRows = true
    #endif
    /// The height each of a Live now card's two side rows has.
    package var liveRow: CGFloat { max(0, min((height - 2 * padding - topLine * 1.25) / 2, width * 0.16)) }
    package var liveBadge: CGFloat {
        if let fixed { return CGFloat(fixed.badge) }
        return Self.fillsLiveRows ? max(badge, (liveRow * 0.74).rounded()) : badge
    }
    package var liveName: CGFloat {
        if let fixed { return CGFloat(fixed.name) }
        return Self.fillsLiveRows ? max(name, (liveRow * 0.385).rounded()) : name
    }
    package var liveScore: CGFloat {
        if let fixed { return CGFloat(fixed.score) }
        return Self.fillsLiveRows ? max(score, (liveRow * 0.59).rounded()) : score
    }

    package init(width: CGFloat, height: CGFloat, fixed: SportLiveGridRules.Sizes? = nil) {
        self.width = width
        self.height = height
        self.fixed = fixed
    }
}

/// A card's surface: the league's colour fading into the raised surface, the rose follow tint over a followed team's
/// game (S4), the card's corner. #424 (1.19.0): the sport's line art over it, lower right and faded, under the card's
/// text (the card's clip shape cuts it at the corner; on a live card it sits behind the scores). #421 (1.19.0): a Sport
/// home game card with two sides passes `fill: .sides`: the first side's tint on the left and the second's on the right
/// along the 107.6 degree diagonal (solid 0-40 % and 60-100 %, blended between), the plum shade from the top (0) to the
/// bottom (38 %) over them, and no rose tint (`SportCardTint`).
package struct SportHomeCardSurface: View {
    package let league: String?
    package var followed = false
    /// `SportHomeRules.lineArt`: nil draws none.
    package var art: String? = nil
    /// #421: `.league` is the league gradient above; `.sides` the team tints.
    package var fill: SportCardTint.Fill = .league
    /// #416: a missed or failed recording's amber tint.
    package var warning = false
    package static let warningTint: Double = 0.2
    @Environment(\.colorScheme) private var scheme

    package var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let base = scheme == .light ? Color.pigSurface : Color.pigRaised
        ZStack {
            switch fill {
            case .sides(let first, let second):
                GeometryReader { proxy in
                    let line = SportCardTint.diagonal(width: Double(proxy.size.width), height: Double(proxy.size.height))
                    shape.fill(LinearGradient(stops: [.init(color: first.color, location: 0),
                                                      .init(color: first.color, location: SportCardTint.firstSolid),
                                                      .init(color: second.color, location: SportCardTint.secondSolid),
                                                      .init(color: second.color, location: 1)],
                                              startPoint: UnitPoint(x: line.startX, y: line.startY),
                                              endPoint: UnitPoint(x: line.endX, y: line.endY)))
                }
                shape.fill(LinearGradient(colors: [SportCardTint.shade.color.opacity(0),
                                                   SportCardTint.shade.color.opacity(SportCardTint.shadeOpacity)],
                                          startPoint: .top, endPoint: .bottom))
            case .league:
                shape.fill(base)
                if let league {
                    shape.fill(LinearGradient(colors: [Color(SportFrontText.leagueColorName(league)).opacity(0.32), .clear],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                if followed { shape.fill(Color.pigSelection) }
                if warning { shape.fill(Color.pigWarning.opacity(Self.warningTint)) }
            }
            if let art { SportLineArt(sport: art).clipShape(shape) }
        }
        .accessibilityHidden(true)
    }

    package init(league: String?, followed: Bool = false, art: String? = nil, fill: SportCardTint.Fill = .league, warning: Bool = false) {
        self.warning = warning
        self.league = league
        self.followed = followed
        self.art = art
        self.fill = fill
    }
}

extension SportCardTint.RGB {
    /// The colour in sRGB. Data (a team colour through SportCardTint), not a literal: no catalogue role can hold it.
    var color: Color { Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
}

/// A competition's or series' logo (F1, UFC, a tour), from the logo cache; nothing while it loads or when it fails
/// (never a drawn or invented logo).
package struct SportCompetitionLogo: View {
    package let logo: String
    package let client: APIClient?
    package let height: CGFloat
    package let maxWidth: CGFloat
    /// #448 item 3: the sport's line art in its place when the logo cannot be had (nil: nothing, as before).
    package var fallbackArt: String? = nil
    @State private var decoded: DecodedLogo?
    @State private var failed = false

    package var body: some View {
        Group {
            if let decoded {
                Image(uiImage: decoded.image).resizable().scaledToFit()
                    .frame(maxWidth: maxWidth, maxHeight: height)
            } else if failed, let fallbackArt {
                SportLineArtBadge(sport: fallbackArt, size: height)
            }
        }
        .accessibilityHidden(true)
        .task(id: logo) {
            decoded = nil
            failed = false
            guard let client, let key = client.artworkKey(logo) else {
                failed = true
                return
            }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: logo, client: client)
            guard !Task.isCancelled else { return }
            decoded = result
            failed = result == nil
        }
    }

    package init(logo: String, client: APIClient?, height: CGFloat, maxWidth: CGFloat, fallbackArt: String? = nil) {
        self.logo = logo
        self.client = client
        self.height = height
        self.maxWidth = maxWidth
        self.fallbackArt = fallbackArt
    }
}

/// One side: badge, name, the followed star after it (Q2: `SportFollowStar`), and on a live card its score (cricket: the
/// batting side's overs beside it).
struct SportHomeSideRow: View {
    let name: String
    let logo: String?
    let league: String
    var monogram: String? = nil
    var followed = false
    var score: SportHomeRules.Score? = nil
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    /// #432 item 15: a Live now card's rows fill its height (`SportHomeCardMetrics.liveBadge`).
    var fills = false
    /// #425 (1.19.0 Codex R1): the card's fill (a two-sided game card's team tints): the badge is judged against the
    /// colour drawn under it (`SportCardTint.surface`, at the badge's place in the card's `SportHomeCardSpace`).
    var fill: SportCardTint.Fill = .league
    /// #448 item 3: the badge's chain with no team logo (`SportBadgeFallback`); nil: the monogram as before.
    var fallback: SportBadgeFallback? = nil
    /// 1.20.0 (L2b, UI tests only): the badge's, name's and score's frames go out as "<probe>.badge" etc.
    /// (`SportLiveGridProbe`); nil reports none.
    var probe: String? = nil
    /// Where this row sits in its card (`SportHomeCardSpace`), once laid out.
    @State private var place: CGRect?

    /// #448 (E2): with a fixed set every kind of card draws its rows at that set's sizes.
    private var sized: Bool { fills || metrics.fixed != nil }
    private var badgeSize: CGFloat { sized ? metrics.liveBadge : metrics.badge }
    private var nameSize: CGFloat { sized ? metrics.liveName : metrics.name }
    private var scoreSize: CGFloat { sized ? metrics.liveScore : metrics.score }

    /// The card's colour at the badge's centre (the row's leading edge, half a badge in, at the row's middle).
    private var surface: PigLogoContrast.RGB? {
        guard case .sides = fill, let place else { return nil }
        let x = (place.minX + badgeSize / 2) / metrics.width, y = place.midY / metrics.height
        return SportCardTint.surface(fill, x: Double(x), y: Double(y), width: Double(metrics.width),
                                     height: Double(metrics.height)).map(PigLogoContrast.rgb)
    }

    var body: some View {
        HStack(spacing: metrics.rowGap) {
            SportBadge(name: name, logo: logo, league: league, client: client, size: badgeSize, monogram: monogram,
                       ground: .leagueCard, surface: surface, fallback: fallback)
                .sportLiveGridProbe(probe.map { "\($0).badge" })
            Text(name).font(.system(size: nameSize, weight: .bold)).lineLimit(1).truncationMode(.tail)
                .pigMinimumScale(0.8, size: nameSize) // an upright iPad cut "Liverpool"
                .sportLiveGridProbe(probe.map { "\($0).name" })
            if followed {
                Image(systemName: "star.fill").font(.system(size: nameSize * 0.6)).foregroundStyle(Color.pigAccentText)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: PigSpacing.xs)
            if let score {
                if let overs = score.overs {
                    Text(overs).font(.system(size: metrics.overs)).foregroundStyle(Color.pigSecondary).pigFigures()
                        .lineLimit(1).fixedSize()
                }
                Text(score.value).font(.system(size: scoreSize, weight: .heavy)).pigFigures().lineLimit(1)
                    .fixedSize().layoutPriority(1)
                    .sportLiveGridProbe(probe.map { "\($0).score" })
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SportHomeCardSpace.name)) } action: { frame in
            guard case .sides = fill else { return }
            place = frame
        }
    }
}

/// #425 (Codex R1): a game card's coordinate space, in which its side rows find where their badges sit.
nonisolated enum SportHomeCardSpace {
    static let name = "sportHomeCard"
}

/// A single event: the competition's logo (when there is one) beside the title and subtitle.
struct SportHomeEventLines: View {
    let title: String
    let subtitle: String?
    let logo: String?
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    /// #448 (E2): a followed driver's or player's event: the rose star after its name (S4), not after the
    /// session line ("Race").
    var followed = false
    /// #448 item 3: with no competition logo (or one that fails), the sport's line art in its slot.
    var lineArt: String? = nil

    var body: some View {
        HStack(spacing: metrics.fixed?.spread == true ? metrics.rowGap : metrics.padding) {
            if let logo {
                SportCompetitionLogo(logo: logo, client: client, height: metrics.logoHeight, maxWidth: metrics.logoWidth,
                                     fallbackArt: lineArt)
            } else if let lineArt {
                SportLineArtBadge(sport: lineArt, size: metrics.logoHeight)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(title).font(.system(size: metrics.title, weight: .bold)).lineLimit(2).pigMinimumScale(0.85, size: metrics.title)
                    if followed {
                        Image(systemName: "star.fill").font(.system(size: metrics.title * 0.6))
                            .foregroundStyle(Color.pigAccentText).accessibilityHidden(true)
                    }
                }
                if let subtitle {
                    Text(subtitle).font(.system(size: metrics.subtitle)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
        }
    }
}

/// #448 (E2): the top line of the card family: the competition at the left, `SportHomeCorner` at the right.
struct SportHomeCornerLine: View {
    let left: String?
    let corner: SportHomeCorner
    let metrics: SportHomeCardMetrics

    var body: some View {
        HStack(spacing: PigSpacing.xs) {
            if let left { Text(left).foregroundStyle(Color.pigSecondary).lineLimit(1) }
            Spacer(minLength: PigSpacing.s)
            right.lineLimit(1).layoutPriority(1)
        }
        .font(.system(size: metrics.topLine))
    }

    @ViewBuilder
    private var right: some View {
        switch corner {
        case .live(let status, let mark):
            HStack(spacing: PigSpacing.xs) {
                if let mark { PigRecordingMark(state: mark, size: metrics.mark) }
                Circle().fill(Color.pigDanger).frame(width: metrics.liveDot, height: metrics.liveDot)
                    .accessibilityHidden(true)
                Text(status).foregroundStyle(Color.pigLiveText).fontWeight(.semibold).pigFigures()
            }
        case .upcoming(let day, let time, let mark):
            HStack(spacing: PigSpacing.xs) {
                if let mark { PigRecordingMark(state: mark, size: metrics.mark) }
                Text(day).foregroundStyle(Color.pigSecondary)
                if !time.isEmpty { Text(time).foregroundStyle(Color.pigText).fontWeight(.bold).pigFigures() }
            }
        case .length(let length):
            if let length { Text(length).foregroundStyle(Color.pigText).fontWeight(.semibold).pigFigures() }
        case .problem(let word):
            Text(word).foregroundStyle(Color.pigWarningText).fontWeight(.semibold)
        }
    }
}

/// #448 items 8/18 (1.20.1, Board E2): the Sport home's one card, for Live now, Coming up and Catch up and for the All
/// live games pop-up (#454, F1; the Apple TV pop-up at its L2b sizes): the top line (`SportHomeCornerLine`), then two
/// side rows (badge, name, star, score) or a single event, and on a recording the pink bar edge to edge on the card's
/// foot (track at 20 %, fill rose; an unwatched recording an empty track). No words in the foot on any card. With a
/// spread set (E2, F1) the top line, the rows and the foot are evenly spaced, so the rows sit in the same places on
/// every kind of card of a device (the bar is laid over the foot and takes no height). The surface: the sides' team
/// tints (T4) when both colours are known, else the competition gradient; our line art lower right.
package struct SportHomeCard: View {
    package struct Side {
        package let name: String
        package let logo: String?
        package var monogram: String? = nil
        package var followed = false
        package var score: SportHomeRules.Score? = nil

        package init(
            name: String,
            logo: String?,
            monogram: String? = nil,
            followed: Bool = false,
            score: SportHomeRules.Score? = nil
        ) {
            self.name = name
            self.logo = logo
            self.monogram = monogram
            self.followed = followed
            self.score = score
        }
    }

    package enum Content {
        case sides([Side])
        case event(title: String, subtitle: String?, logo: String?, followed: Bool)
    }

    package let left: String?
    package let corner: SportHomeCorner
    package let content: Content
    /// The badges' league (their monogram colour) and the surface's.
    package let league: String?
    package let client: APIClient?
    package let metrics: SportHomeCardMetrics
    package var fill: SportCardTint.Fill = .league
    /// The rose follow tint (a followed single event, #421).
    package var rose = false
    /// `SportHomeRules.lineArt`: nil draws none.
    package var art: String? = nil
    /// A recording's bar: the share watched (0: an empty track); nil draws no bar.
    package var progress: Double? = nil
    /// #448 item 3: the badges' chain with no team logo (the competition's logo, the sport's line art, never initials);
    /// its `sport` is also a single event's line art when it has no competition logo.
    package var badgeFallback: SportBadgeFallback? = nil
    /// 1.20.0 (L2b, UI tests only): the side rows' probe prefix (`SportLiveGridProbe`).
    package var probe: String? = nil
    @Environment(\.colorScheme) private var scheme

    package var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            SportHomeCornerLine(left: left, corner: corner, metrics: metrics)
                .frame(height: metrics.topLineHeight)
            gap(metrics.topGap)
            switch content {
            case .sides(let sides):
                row(sides, 0)
                gap(metrics.sideGap)
                row(sides, 1)
            case .event(let title, let subtitle, let logo, let followed):
                SportHomeEventLines(title: title, subtitle: subtitle, logo: logo, client: client, metrics: metrics,
                                    followed: followed, lineArt: badgeFallback?.sport)
                    .frame(height: metrics.spread ? nil : 2 * metrics.liveBadge + metrics.sideGap, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: metrics.padding, leading: metrics.sidePadding, bottom: metrics.bottomPadding,
                            trailing: metrics.sidePadding))
        .frame(width: metrics.width, height: metrics.height, alignment: .topLeading)
        .coordinateSpace(name: SportHomeCardSpace.name)
        .background { SportHomeCardSurface(league: warns ? nil : league, followed: rose, art: art, fill: fill, warning: warns) }
        .overlay(alignment: .bottom) {
            if let progress { bar(progress) }
        }
        .clipShape(shape)
        // #421: team tints are dark (made for white text), so a tinted card's words are white in light mode too, as the
        // banners' team-coloured tops are.
        .environment(\.colorScheme, fill == .league ? scheme : .dark)
    }

    private var warns: Bool { if case .problem = corner { true } else { false } }

    /// A spread card's flexible gap (the three share the room equally), else the set's fixed gap.
    @ViewBuilder
    private func gap(_ fixed: CGFloat) -> some View {
        if metrics.spread {
            Spacer(minLength: 0)
        } else {
            Color.clear.frame(height: fixed)
        }
    }

    @ViewBuilder
    private func row(_ sides: [Side], _ index: Int) -> some View {
        if sides.indices.contains(index) {
            let side = sides[index]
            SportHomeSideRow(name: side.name, logo: side.logo, league: league ?? "", monogram: side.monogram,
                             followed: side.followed, score: side.score, client: client, metrics: metrics, fills: true,
                             fill: fill, fallback: badgeFallback,
                             probe: probe.map { "\($0).\(index)" })
                .frame(height: metrics.liveBadge)
        }
    }

    /// #448 (E2): edge to edge on the card's foot, square ends; the card's corner clips it.
    private func bar(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.pigText.opacity(0.2))
                Rectangle().fill(Color.pigAccent).frame(width: proxy.size.width * CGFloat(min(1, max(0, fraction))))
            }
        }
        .frame(height: metrics.bar)
        .accessibilityHidden(true)
    }

    package init(
        left: String?,
        corner: SportHomeCorner,
        content: Content,
        league: String?,
        client: APIClient?,
        metrics: SportHomeCardMetrics,
        fill: SportCardTint.Fill = .league,
        rose: Bool = false,
        art: String? = nil,
        progress: Double? = nil,
        badgeFallback: SportBadgeFallback? = nil,
        probe: String? = nil
    ) {
        self.left = left
        self.corner = corner
        self.content = content
        self.league = league
        self.client = client
        self.metrics = metrics
        self.fill = fill
        self.rose = rose
        self.art = art
        self.progress = progress
        self.badgeFallback = badgeFallback
        self.probe = probe
    }
}

/// A game card of Live now (scoreboard) or Coming up (day and time), and (1.20.0, L2b) the All live games pop-up's.
struct SportHomeGameCard: View {
    enum Kind { case live, comingUp }
    let kind: Kind
    let game: SportsGame
    let front: SportFront
    let labels: [String: String]
    let hidden: Bool
    let now: Date
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    let mark: PigRecordingState?
    /// #489: false for a later game whose time is not set yet: the day alone.
    var timed = true
    /// 1.20.0 (L2b, UI tests only): the side rows' probe prefix.
    var probe: String? = nil

    var body: some View {
        let top = SportHomeRules.topLine(game, labels: labels)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let scores = kind == .live ? SportHomeRules.scores(game, in: front, hidden: hidden) : nil
        let look = SportCardTint.look(game, followedSides: stars)
        let when = SportHomeRules.when(game.start, timed: timed)
        let corner: SportHomeCorner = kind == .live
            ? .live(status: SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now), mark: mark)
            : .upcoming(day: when.day, time: when.time, mark: mark)
        let art = SportHomeRules.lineArt(league: game.league, sport: SportFrontLayout.sport(of: game.league, in: front),
                                         compact: false)
        // #448 item 3: no team logo: the competition's (this game's, else its league's on the front), then the line art.
        let fallback = SportBadgeFallback(competitionLogo: game.cachedCompetitionLogo
                                            ?? SportHomeRules.competitionLogo(league: game.league, in: front.games),
                                          sport: art)
        SportHomeCard(left: top.competition, corner: corner, content: content(stars: stars, scores: scores),
                      league: game.league, client: client, metrics: metrics, fill: look.fill, rose: look.rose, art: art,
                      badgeFallback: fallback, probe: probe)
    }

    private func content(stars: [Int], scores: [SportHomeRules.Score]?) -> SportHomeCard.Content {
        guard game.competitors.count == 2 else {
            let lines = SportHomeRules.eventLines(game)
            return .event(title: lines.title, subtitle: lines.subtitle, logo: game.cachedCompetitionLogo,
                          followed: game.followed == true)
        }
        return .sides(game.competitors.indices.map { index in
            let side = game.competitors[index]
            return SportHomeCard.Side(name: side.name, logo: side.cachedLogo, monogram: side.abbreviation,
                                      followed: stars.contains(index),
                                      score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil })
        })
    }
}

/// A Catch up card: a sport recording, unwatched or partly watched. #448 (E2): the competition top left, the length top
/// right, the pink bar on the foot (no words), the sides' team tints and the line art.
struct SportHomeCatchUpCard: View {
    let card: SportHomeRules.CatchUpCard
    let logo: String?
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    /// #424: the sport's line art (`SportHomeRules.lineArt`); the Sport home passes it, other pages draw none.
    var art: String? = nil

    var body: some View {
        let content: SportHomeCard.Content = card.sides.count == 2
            ? .sides(card.sides.map { SportHomeCard.Side(name: $0.name, logo: $0.cachedLogo) })
            : .event(title: card.title, subtitle: card.subtitle, logo: logo, followed: false)
        SportHomeCard(left: card.competition, corner: SportHomeRules.catchUpCorner(card), content: content, league: card.league,
                      client: client, metrics: metrics, fill: card.fill, art: art,
                      progress: SportHomeRules.barFraction(card.bottom),
                      badgeFallback: SportBadgeFallback(competitionLogo: logo, sport: art))
    }
}

/// What VoiceOver reads for a home card (colour and shape are never the only cue).
nonisolated enum SportHomeSpeech {
    static func game(_ game: SportsGame, competition: String, status: String?, scores: [SportHomeRules.Score]?,
                     mark: PigRecordingState?, followed: Bool) -> String {
        var parts = [competition]
        if game.competitors.count == 2 {
            let names = game.competitors.map(\.name)
            if let scores, scores.count == 2 {
                parts.append("\(names[0]) \(scores[0].value), \(names[1]) \(scores[1].value)")
            } else {
                parts.append("\(names[0]) v \(names[1])")
            }
        } else {
            parts.append([game.title, game.session].compactMap { $0 }.joined(separator: ", "))
        }
        if let status { parts.append(status) }
        if followed { parts.append("Following") }
        if let mark { parts.append(mark.words) }
        if let clash = game.recordingMark?.clashLine { parts.append(clash) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func catchUp(_ card: SportHomeRules.CatchUpCard) -> String {
        var parts: [String] = [card.competition, card.stage].compactMap { $0 }
        parts.append(card.sides.count == 2 ? "\(card.sides[0].name) v \(card.sides[1].name)"
                     : [card.title, card.subtitle].compactMap { $0 }.joined(separator: ", "))
        if card.recordingNow { parts.append(RecordingsHome.recordingWord) } // item 11
        switch card.bottom {
        case .unwatched: parts.append("Unwatched")
        case .progress(let left, let total, _): parts.append("\(left), \(total)")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
