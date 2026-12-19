import SwiftUI

// 1.14.0 (SPEC-sport-home.md, Mock 4): the Sport home's cards on the Apple TV and iPad. No buttons on a card: the whole
// card is the target (press acts by its context, hold opens its menu). A top line (competition left; live status, stage
// right), then the sides (badge, name, the followed star after it; Live now adds each side's score) or a single event
// (competition logo, title, subtitle), then the bottom line (Catch up: time left and total with the bar, or the pink
// word "Unwatched"; Coming up: the day and the bold time, and the rose ring when it will record). Live is a red dot and
// red words (S1); nothing else is red. What each card says is `SportHomeRules`.

/// The cards' sizes, from the card's own size (`base`: the smaller of its height and a share of its width), so the Apple
/// TV, the iPad in landscape (13 and 11 inch) and in portrait draw the same card at their scale.
nonisolated struct SportHomeCardMetrics: Equatable, Sendable {
    let width: CGFloat
    let height: CGFloat

    var base: CGFloat { min(height, width * 0.62) }
    #if os(tvOS)
    /// The television's smallest text (brand 1.8 §15).
    private static let floor: CGFloat = PigType.minimum
    #else
    private static let floor: CGFloat = PigPadType.small
    #endif
    var padding: CGFloat { (base * 0.085).rounded() }
    var topLine: CGFloat { max(Self.floor, (base * 0.075).rounded()) }
    var name: CGFloat { max(Self.floor, (base * 0.11).rounded()) }
    var score: CGFloat { max(Self.floor, (base * 0.14).rounded()) }
    var title: CGFloat { max(Self.floor, (base * 0.115).rounded()) }
    var subtitle: CGFloat { max(Self.floor, (base * 0.08).rounded()) }
    var bottom: CGFloat { max(Self.floor, (base * 0.085).rounded()) }
    var badge: CGFloat { (base * 0.16).rounded() }
    var logoHeight: CGFloat { (base * 0.17).rounded() }
    var logoWidth: CGFloat { (base * 0.5).rounded() }
    var bar: CGFloat { max(4, (base * 0.02).rounded()) }
    var mark: CGFloat { max(12, (base * 0.075).rounded()) }
    var liveDot: CGFloat { max(8, (base * 0.035).rounded()) }

    // #432 item 15 (Board B, B2; Mark 19 Dec 2026): on the iPad a Live now card's text was small in a box with lots of
    // empty height: the sides took a share of `base` whatever room the card had under its top line. Now the two side
    // rows share the card's height (less the padding and the top line), capped by a share of the width so a narrow
    // portrait card's names still fit, and never below the shared sizes. 13-inch landscape (432 x 185): badges 50, names
    // 26, scores 40 (B2). The Apple TV keeps the shared sizes (A2: nothing on a card changes but its height).
    #if os(tvOS)
    static let fillsLiveRows = false
    #else
    static let fillsLiveRows = true
    #endif
    /// The height each of a Live now card's two side rows has.
    var liveRow: CGFloat { max(0, min((height - 2 * padding - topLine * 1.25) / 2, width * 0.16)) }
    var liveBadge: CGFloat { Self.fillsLiveRows ? max(badge, (liveRow * 0.74).rounded()) : badge }
    var liveName: CGFloat { Self.fillsLiveRows ? max(name, (liveRow * 0.385).rounded()) : name }
    var liveScore: CGFloat { Self.fillsLiveRows ? max(score, (liveRow * 0.59).rounded()) : score }
}

/// A card's surface: the league's colour fading into the raised surface, the rose follow tint over a followed team's
/// game (S4), the card's corner. #424 (1.19.0): the sport's line art over it, lower right and faded, under the card's
/// text (the card's clip shape cuts it at the corner; on a live card it sits behind the scores). #421 (1.19.0): a Sport
/// home game card with two sides passes `fill: .sides`: the first side's tint on the left and the second's on the right
/// along the 107.6 degree diagonal (solid 0-40 % and 60-100 %, blended between), the plum shade from the top (0) to the
/// bottom (38 %) over them, and no rose tint (`SportCardTint`).
struct SportHomeCardSurface: View {
    let league: String?
    var followed = false
    /// `SportHomeRules.lineArt`: nil draws none.
    var art: String? = nil
    /// #421: `.league` is the league gradient above; `.sides` the team tints.
    var fill: SportCardTint.Fill = .league
    @Environment(\.colorScheme) private var scheme

    var body: some View {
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
            }
            if let art { SportLineArt(sport: art).clipShape(shape) }
        }
        .accessibilityHidden(true)
    }
}

extension SportCardTint.RGB {
    /// The colour in sRGB. Data (a team colour through SportCardTint), not a literal: no catalogue role can hold it.
    var color: Color { Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
}

/// A competition's or series' logo (F1, UFC, a tour), from the logo cache; nothing while it loads or when it fails
/// (never a drawn or invented logo).
struct SportCompetitionLogo: View {
    let logo: String
    let client: APIClient?
    let height: CGFloat
    let maxWidth: CGFloat
    @State private var decoded: DecodedLogo?

    var body: some View {
        Group {
            if let decoded {
                Image(uiImage: decoded.image).resizable().scaledToFit()
                    .frame(maxWidth: maxWidth, maxHeight: height)
            }
        }
        .accessibilityHidden(true)
        .task(id: logo) {
            decoded = nil
            guard let client, let key = client.artworkKey(logo) else { return }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: logo, client: client)
            guard !Task.isCancelled else { return }
            decoded = result
        }
    }
}

/// The top line: the competition at the left; at the right the live status (red dot, red words), a stage or day.
struct SportHomeTopLine: View {
    let left: String?
    var right: String? = nil
    var live = false
    var mark: PigRecordingState? = nil
    let metrics: SportHomeCardMetrics

    var body: some View {
        HStack(spacing: PigSpacing.xs) {
            if let left { Text(left).foregroundStyle(Color.pigSecondary).lineLimit(1) }
            Spacer(minLength: PigSpacing.s)
            if let mark { PigRecordingMark(state: mark, size: metrics.mark) }
            if live {
                Circle().fill(Color.pigDanger).frame(width: metrics.liveDot, height: metrics.liveDot)
                    .accessibilityHidden(true)
            }
            if let right {
                Text(right).foregroundStyle(live ? Color.pigLiveText : Color.pigSecondary)
                    .fontWeight(live ? .semibold : .regular).pigFigures().lineLimit(1).layoutPriority(1)
            }
        }
        .font(.system(size: metrics.topLine))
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
    /// #425: the Sport home's cards back a badge that would vanish on the card (`PigLogoContrast`).
    var checksContrast = false
    /// #425 (1.19.0 Codex R1): the card's fill (a two-sided game card's team tints): the badge is judged against the
    /// colour drawn under it (`SportCardTint.surface`, at the badge's place in the card's `SportHomeCardSpace`).
    var fill: SportCardTint.Fill = .league
    /// Where this row sits in its card (`SportHomeCardSpace`), once laid out.
    @State private var place: CGRect?

    private var badgeSize: CGFloat { fills ? metrics.liveBadge : metrics.badge }
    private var nameSize: CGFloat { fills ? metrics.liveName : metrics.name }
    private var scoreSize: CGFloat { fills ? metrics.liveScore : metrics.score }

    /// The card's colour at the badge's centre (the row's leading edge, half a badge in, at the row's middle).
    private var surface: PigLogoContrast.RGB? {
        guard checksContrast, case .sides = fill, let place else { return nil }
        let x = (place.minX + badgeSize / 2) / metrics.width, y = place.midY / metrics.height
        return SportCardTint.surface(fill, x: Double(x), y: Double(y), width: Double(metrics.width),
                                     height: Double(metrics.height)).map(PigLogoContrast.rgb)
    }

    var body: some View {
        HStack(spacing: metrics.padding * 0.55) {
            SportBadge(name: name, logo: logo, league: league, client: client, size: badgeSize, monogram: monogram,
                       checksContrast: checksContrast, surface: surface)
            Text(name).font(.system(size: nameSize, weight: .bold)).lineLimit(1).truncationMode(.tail)
            if followed {
                Image(systemName: "star.fill").font(.system(size: nameSize * 0.6)).foregroundStyle(Color.pigAccentText)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: PigSpacing.xs)
            if let score {
                if let overs = score.overs {
                    Text(overs).font(.system(size: metrics.topLine)).foregroundStyle(Color.pigSecondary).pigFigures()
                        .lineLimit(1).fixedSize()
                }
                Text(score.value).font(.system(size: scoreSize, weight: .heavy)).pigFigures().lineLimit(1)
                    .fixedSize().layoutPriority(1)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SportHomeCardSpace.name)) } action: { frame in
            guard checksContrast, case .sides = fill else { return }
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

    var body: some View {
        HStack(spacing: metrics.padding) {
            if let logo {
                SportCompetitionLogo(logo: logo, client: client, height: metrics.logoHeight, maxWidth: metrics.logoWidth)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(title).font(.system(size: metrics.title, weight: .bold)).lineLimit(2).pigMinimumScale(0.85, size: metrics.title)
                if let subtitle {
                    Text(subtitle).font(.system(size: metrics.subtitle)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
        }
    }
}

/// A game card of Live now (scoreboard) or Coming up (day and time).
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let top = SportHomeRules.topLine(game, labels: labels)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let scores = kind == .live ? SportHomeRules.scores(game, in: front, hidden: hidden) : nil
        let look = SportCardTint.look(game, followedSides: stars)
        VStack(alignment: .leading, spacing: 0) {
            if kind == .live {
                SportHomeTopLine(left: top.competition,
                                 right: SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now),
                                 live: true, mark: mark, metrics: metrics)
            } else {
                SportHomeTopLine(left: top.competition, right: top.stage, metrics: metrics)
            }
            Spacer(minLength: PigSpacing.xs)
            if game.competitors.count == 2 {
                VStack(alignment: .leading, spacing: metrics.padding * 0.7) {
                    ForEach(0..<2, id: \.self) { index in
                        let side = game.competitors[index]
                        SportHomeSideRow(name: side.name, logo: side.cachedLogo, league: game.league,
                                         monogram: side.abbreviation, followed: stars.contains(index),
                                         score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                         client: client, metrics: metrics, fills: kind == .live, checksContrast: true,
                                         fill: look.fill)
                    }
                }
            } else {
                let lines = SportHomeRules.eventLines(game)
                SportHomeEventLines(title: lines.title, subtitle: lines.subtitle, logo: game.cachedCompetitionLogo,
                                    client: client, metrics: metrics)
            }
            Spacer(minLength: PigSpacing.xs)
            if kind == .comingUp { comingUpBottom }
        }
        .padding(metrics.padding)
        .frame(width: metrics.width, height: metrics.height, alignment: .topLeading)
        .coordinateSpace(name: SportHomeCardSpace.name)
        .background {
            SportHomeCardSurface(league: game.league, followed: look.rose,
                                 art: SportHomeRules.lineArt(league: game.league,
                                                             sport: SportFrontLayout.sport(of: game.league, in: front),
                                                             compact: false),
                                 fill: look.fill)
        }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        // #421: team tints are dark (made for white text), so a tinted card's words are white in light mode too, as the
        // banners' team-coloured tops are.
        .environment(\.colorScheme, look.fill == .league ? scheme : .dark)
    }

    private var comingUpBottom: some View {
        let when = SportHomeRules.when(game.start)
        return HStack(alignment: .firstTextBaseline, spacing: PigSpacing.s) {
            Text(when.day).font(.system(size: metrics.bottom)).foregroundStyle(Color.pigSecondary)
            Text(when.time).font(.system(size: metrics.bottom * 1.15, weight: .bold)).pigFigures()
            Spacer(minLength: 0)
            if let mark { PigRecordingMark(state: mark, size: metrics.mark) }
        }
        .lineLimit(1)
    }
}

/// A Catch up card: a sport recording, unwatched or partly watched.
struct SportHomeCatchUpCard: View {
    let card: SportHomeRules.CatchUpCard
    let logo: String?
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    /// #424: the sport's line art (`SportHomeRules.lineArt`); the Sport home passes it, other pages draw none.
    var art: String? = nil
    /// #425: back a badge that would vanish on the card; the Sport home passes true.
    var checksContrast = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SportHomeTopLine(left: card.competition, right: card.stage, metrics: metrics)
            Spacer(minLength: PigSpacing.xs)
            if card.sides.count == 2 {
                VStack(alignment: .leading, spacing: metrics.padding * 0.7) {
                    ForEach(0..<2, id: \.self) { index in
                        SportHomeSideRow(name: card.sides[index].name, logo: card.sides[index].cachedLogo,
                                         league: card.league ?? "", client: client, metrics: metrics,
                                         checksContrast: checksContrast)
                    }
                }
            } else {
                SportHomeEventLines(title: card.title, subtitle: card.subtitle, logo: logo, client: client, metrics: metrics)
            }
            Spacer(minLength: PigSpacing.xs)
            bottom
        }
        .padding(metrics.padding)
        .frame(width: metrics.width, height: metrics.height, alignment: .topLeading)
        .background { SportHomeCardSurface(league: card.league, art: art) }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    @ViewBuilder
    private var bottom: some View {
        switch card.bottom {
        case .unwatched:
            Text("Unwatched").font(.system(size: metrics.bottom, weight: .bold)).foregroundStyle(Color.pigAccentText)
                .lineLimit(1)
        case .progress(let left, let total, let fraction):
            VStack(alignment: .leading, spacing: metrics.padding * 0.5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(left).font(.system(size: metrics.bottom, weight: .bold)).pigFigures()
                    Spacer(minLength: PigSpacing.xs)
                    Text(total).font(.system(size: metrics.topLine)).foregroundStyle(Color.pigSecondary).pigFigures()
                }
                .lineLimit(1)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.pigFillSecondary)
                        Capsule().fill(Color.pigAccent).frame(width: proxy.size.width * min(1, max(0, fraction)))
                    }
                }
                .frame(height: metrics.bar)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Live now's compact tile in the All live games pop-up (Mock 5 B): the top line (competition, red live status), then
/// the two sides with their scores; a single event's title.
struct SportHomeLiveTile: View {
    let game: SportsGame
    let front: SportFront
    let labels: [String: String]
    let hidden: Bool
    let now: Date
    let client: APIClient?
    let metrics: SportHomeCardMetrics
    let mark: PigRecordingState?
    /// The Coming up list's tiles say the day and time in place of the live status and scores.
    var upcoming = false

    var body: some View {
        let top = SportHomeRules.topLine(game, labels: labels)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let scores = upcoming ? nil : SportHomeRules.scores(game, in: front, hidden: hidden)
        let when = SportHomeRules.when(game.start)
        VStack(alignment: .leading, spacing: metrics.padding * 0.4) {
            SportHomeTopLine(left: top.competition,
                             right: upcoming ? "\(when.day) \(when.time)"
                                 : SportHomeRules.liveStatus(game, in: front, hidden: hidden, now: now),
                             live: !upcoming, mark: mark, metrics: metrics)
            if game.competitors.count == 2 {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    SportHomeSideRow(name: side.name, logo: side.cachedLogo, league: game.league, monogram: side.abbreviation,
                                     followed: stars.contains(index),
                                     score: scores.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                                     client: client, metrics: metrics)
                }
            } else {
                let lines = SportHomeRules.eventLines(game)
                SportHomeEventLines(title: lines.title, subtitle: lines.subtitle, logo: game.cachedCompetitionLogo,
                                    client: client, metrics: metrics)
            }
        }
        .padding(.horizontal, metrics.padding)
        .padding(.vertical, metrics.padding * 0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // #424: a compact tile draws no line art (`SportHomeRules.lineArt(compact: true)`).
        .background { SportHomeCardSurface(league: game.league, followed: game.followed == true) }
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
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
        switch card.bottom {
        case .unwatched: parts.append("Unwatched")
        case .progress(let left, let total, _): parts.append("\(left), \(total)")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
