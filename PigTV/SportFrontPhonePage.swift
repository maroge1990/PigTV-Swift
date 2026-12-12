import SwiftUI

// sport-followed-redesign (Mark, 8 Dec 2026; agreed boards "AgreedPhone" and "AgreedIPadP"): the iPhone's Sport front
// page, which an iPad in portrait draws too, widened (`wide`; in landscape it draws the Apple TV page). Under the tab's
// header: the follow cards (C-Z, `SportFollowCards`; built from C-R's follows on a server without it); then one part per
// sport with a game live or starting in the next three days ("Cricket ›" and its "4 live", which opens the sport's page;
// at most three games, live first: crests, names and scores, then the short status and the competition's code; a
// followed game has the pink outline and the star, and its score since 1.3.1); then "More sports", the followed
// sports with nothing on. An iPad in portrait puts the sports two by two and More sports four across. Scores hidden (the account's choice or
// the answer's) hide scores and results; without the scores feed the page says so once. Pressing a game is the cards'
// rule (`SportGamePress`), holding it the one menu (`SportCardMenu`, D-44). Before this (D-44, Apple 139 to 420) the
// iPhone drew a carousel of follow cards with Watch and Record, fixture rows per sport and a pinned strip (#264, #352).

#if os(iOS)
enum SportPhoneMetrics {
    /// A sport page's carousel card (`SportPhoneCarousel`).
    static let cardWidth: CGFloat = 330
    /// #280 (Mark, 10 Nov): the sport page's card's height in the design, now its minimum: a card grows with its content.
    static let cardMinHeight: CGFloat = 212
    static let heroBadge: CGFloat = 48
    /// #254: the hero card's score column between the two names (a longer score takes a smaller size).
    static let heroScoreWidth: CGFloat = 100
    static let rowBadge: CGFloat = 22
    static let edge: CGFloat = 16
    /// The follow card's crests ("ARS v BRE").
    static let crest: CGFloat = 40
    /// An event box's height and its logo.
    static let box: CGFloat = 56
    static let boxLogo: CGFloat = 30
    /// Up to this many boxes in a row hold a whole line of words; with more, each box is a narrow column.
    static let wideBoxes = 3
    /// The follow's logo, faded, behind the card's top right.
    static let backdrop: CGFloat = 150
    static let sessionWidth: CGFloat = 96
    static let todayLine = CGSize(width: 2, height: 40)
    /// The carousel's dots: the others' size, the current one's width, and how many at most.
    static let dot: CGFloat = 6
    static let dotCurrent: CGFloat = 18
    static let maxDots = 12
    /// A game row's right-hand column (the short status and the competition's code).
    static let statusColumn: CGFloat = 76
    /// A "More sports" tile's height.
    static let moreTile: CGFloat = 64
}

struct SportFrontPhonePage: View {
    let app: AppModel
    let browse: BrowseModel
    /// An iPad in portrait: the cards widened, the sports two by two, More sports four across (AgreedIPadP).
    let wide: Bool
    /// Pushes a sport page.
    let open: (String) -> Void
    @ObservedObject private var model: SportFrontModel
    /// The preferences every sport page shares (whether scores are hidden).
    @ObservedObject private var f1: F1PageModel
    @StateObject private var flow = SportRecordFlow()
    @Environment(\.sportPresenter) private var presenter

    init(app: AppModel, browse: BrowseModel, wide: Bool = false, open: @escaping (String) -> Void) {
        self.app = app
        self.browse = browse
        self.wide = wide
        self.open = open
        _model = ObservedObject(wrappedValue: browse.sportFront)
        _f1 = ObservedObject(wrappedValue: browse.f1Page)
        // C-Z: this page draws the follow cards, so the shared model asks for the banners with each answer.
        browse.sportFront.bannersWanted = true
    }

    /// #278: the same inputs as the Apple TV page.
    private var hidden: Bool { SportSpoilers.hidden(preference: f1.hidesSpoilers, answer: model.front?.spoilerFree, page: false) }

    private var edge: CGFloat { wide ? PigSpacing.xl : SportPhoneMetrics.edge }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            content(now: context.date)
        }
        .whileVisible { await model.keepFresh(preferences: f1) }
        // #342: the splash lands on this page once its first answer (or error) is in, not on its placeholders.
        .splashPageReady("Sport", when: model.state != .loading)
        .task { await model.loadLabels(enabled: browse.sportFollowsEnabled) }
        .onChange(of: f1.hidesSpoilers) { Task { await model.load() } }
        .sportRecordFlow(flow, app: app)
    }

    private func content(now: Date) -> some View {
        // #263: the header stays put above the page, as the TV Guide's does.
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            SportTabHeader(now: now)
            page(now: now)
        }
    }

    private func page(now: Date) -> some View {
        ScrollView(.vertical) {
            // #280: the four states (PageState), as on the Apple TV page: placeholders shaped like the page, the error
            // with its retry ring, the page with the empty card (nothing followed), or the content (with the slim notice
            // when its refresh failed).
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                switch model.state {
                case .loading:
                    SportFrontPhonePlaceholder()
                case .failed(let failure):
                    PigErrorState(failure: failure, retry: { await model.load() }, identifier: "sport.front.error", schedule: model.schedule)
                        .pigStateFillsPage()
                case .empty, .emptyStale, .content, .stale:
                    if model.state.isStale {
                        PigStaleNotice(since: model.state.staleSince, retry: { await model.load() }, identifier: "sport.front.stale")
                            .padding(.horizontal, edge)
                    }
                    if let front = model.front { sections(front, now: now) }
                }
            }
            .padding(.bottom, PigSpacing.section)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sport.front")
        }
    }

    @ViewBuilder
    private func sections(_ front: SportFront, now: Date) -> some View {
        let banners = model.banners ?? SportFrontBannerRules.fallback(front)
        let shown = SportSpoilers.hidden(preference: false, answer: banners.spoilerFree, page: hidden)
        let parts = SportFrontBannerRules.sections(front)
        let more = SportFrontBannerRules.moreTiles(front, sections: parts, labels: model.labels)
        // Without the scores feed the page says so once, above everything.
        if front.scoresUnavailable {
            note(SportFrontBannerRules.noScoresTitle, SportFrontBannerRules.noScoresText, "sport.front.scoresUnavailable")
        }
        SportFollowCards(banners: banners, front: front, hidden: shown, now: now, app: app, client: browse.client, flow: flow,
                         settings: browse.sportFollowsEnabled, wide: wide, labels: model.labels)
        if parts.isEmpty {
            note(SportFrontBannerRules.quietTitle, SportFrontBannerRules.quietText, "sport.front.quiet")
        } else if wide {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PigSpacing.l, alignment: .top), count: 2),
                      alignment: .leading, spacing: PigSpacing.l) {
                ForEach(parts) { part in sport(part, front: front, hidden: shown, now: now, tiles: more) }
            }
            .padding(.horizontal, edge)
        } else {
            ForEach(parts) { part in
                sport(part, front: front, hidden: shown, now: now, tiles: more).padding(.horizontal, edge)
            }
        }
        if !more.isEmpty { moreSports(more, now: now) }
    }

    /// A line or two in place of a part of the page (no scores feed; nothing live or soon).
    private func note(_ title: String, _ text: String, _ identifier: String) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            Text(title).font(.subheadline.weight(.bold))
            Text(text).font(.footnote).foregroundStyle(Color.pigSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, edge)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    // MARK: A sport's games

    private func sport(_ part: SportFrontBannerRules.Section, front: SportFront, hidden: Bool, now: Date,
                       tiles: [SportFrontBannerRules.Chip]) -> some View {
        let title = SportFrontLayout.sportTitle(part.sport, in: front, labels: model.labels)
        return VStack(alignment: .leading, spacing: PigSpacing.s) {
            if SportFrontBannerRules.headingOpens(part.sport, besides: tiles) {
                Button { open(part.sport) } label: {
                    HStack(spacing: PigSpacing.s) {
                        (Text(title) + Text(" ›").foregroundStyle(Color.pigSecondary))
                            .font(.title3.weight(.heavy)).lineLimit(2)
                        if part.live > 0 { liveCount(part.live) }
                        Spacer(minLength: 0)
                    }
                    .pigTouchTarget(alignment: .leading)
                }
                .pigPressable()
                .accessibilityLabel(part.live > 0 ? "\(title), \(part.live) live, open its page" : "\(title), open its page")
                .accessibilityIdentifier("sport.rail.header.\(part.sport)")
            } else {
                // N8: a tile already opens this page, so the heading is a plain label.
                HStack(spacing: PigSpacing.s) {
                    Text(title).font(.title3.weight(.heavy)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    if part.live > 0 { liveCount(part.live) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sport.rail.label.\(part.sport)")
            }
            VStack(spacing: 0) {
                ForEach(Array(part.games.enumerated()), id: \.element.id) { index, game in
                    if index > 0 { Rectangle().fill(Color.pigBorder).frame(height: 1).accessibilityHidden(true) }
                    row(game, front: front, hidden: hidden, now: now)
                }
            }
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front.group.\(part.sport)")
    }

    /// "● 4 live" beside a sport's name (S1: a red dot and red words, never a red badge).
    private func liveCount(_ count: Int) -> some View {
        HStack(spacing: PigSpacing.xs) {
            Circle().fill(Color.pigDanger).frame(width: SportSkeletonMetrics.liveDot, height: SportSkeletonMetrics.liveDot)
            Text("\(count) live").font(.subheadline.weight(.bold)).pigFigures().foregroundStyle(Color.pigDanger)
        }
        .accessibilityHidden(true)
    }

    /// A game: crests, names and scores (none while scores are hidden), then its short status and
    /// competition code. A followed game: the pink outline and the star.
    private func row(_ game: SportsGame, front: SportFront, hidden: Bool, now: Date) -> some View {
        let followed = game.followed == true
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let words = SportFrontBannerRules.rowStatus(game, in: front, hidden: hidden, now: now)
        // TestFlight 504: a live row's status in S1's live style (the red dot and red words), as the sport pages draw it.
        let live = SportFrontText.rowStatusIsLive(game, status: words.status)
        let star: Int? = followed ? SportFrontLayout.followedSide(game, names: front.follows.map(\.name)) ?? 0 : nil
        let mark = SportCardMark(game, waiting: game.recordWhenListed != nil)
        return Button { SportGamePress.select(game, app: app, presenter: presenter) } label: {
            HStack(spacing: PigSpacing.s) {
                sides(game, scores: scores, star: star)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Color.pigBorder).frame(width: 1).padding(.vertical, PigSpacing.xxs).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    HStack(spacing: PigSpacing.xs) {
                        if live { SportLiveDot() }
                        Text(words.status).font(.subheadline.weight(.bold)).pigFigures().lineLimit(1)
                            .foregroundStyle(live ? Color.pigLiveText : Color.primary)
                            .pigMinimumScale(0.8, size: PigType.secondary)
                    }
                    Text(words.code).font(.caption).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                .frame(width: SportPhoneMetrics.statusColumn, alignment: .leading)
            }
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: PigTouch.minTarget, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                // S4 (D-85): the follow tint, never an outline; edge to edge, as the sport pages' rows (the section's
                // rounded corners clip it), not a rounded shape inside the square row (TestFlight 504).
                if followed { Rectangle().fill(Color.pigAccent.opacity(SportSkeletonMetrics.followTint)).accessibilityHidden(true) }
            }
        }
        .pigPressable()
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(label(game, scores: scores, words: words, followed: followed, live: live))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
        // The record mark in the corner, its own element (VoiceOver reads it after the row; a tap goes to the row).
        .overlay(alignment: .topTrailing) {
            if let mark { SportCardMarkIcon(mark: mark).padding(PigSpacing.xs).allowsHitTesting(false) }
        }
    }

    /// Two sides, a line each; a race, a session or a tournament: its name.
    @ViewBuilder
    private func sides(_ game: SportsGame, scores: [String]?, star: Int?) -> some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    HStack(spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: browse.client,
                                   size: SportPhoneMetrics.rowBadge, monogram: side.abbreviation)
                        Text(side.name).font(.subheadline.weight(.bold)).lineLimit(1)
                        if star == index { starMark }
                        Spacer(minLength: PigSpacing.s)
                        if let scores {
                            Text(scores[index]).font(.subheadline.weight(.heavy)).pigFigures().lineLimit(1).fixedSize()
                        }
                    }
                }
            }
        } else {
            HStack(spacing: PigSpacing.s) {
                Text(game.session ?? game.title).font(.subheadline.weight(.bold)).lineLimit(2)
                if star != nil { starMark }
            }
        }
    }

    private var starMark: some View {
        Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.pigAccentText).accessibilityHidden(true)
    }

    private func label(_ game: SportsGame, scores: [String]?, words: (status: String, code: String), followed: Bool,
                       live: Bool) -> String {
        var parts = [game.title]
        if live && words.status != "Live" { parts.append("Live") }
        if let scores { parts.append(scores.joined(separator: "–")) }
        parts += [words.status, words.code].filter { !$0.isEmpty }
        if followed { parts.append("Your team") }
        return parts.joined(separator: ", ")
    }

    // MARK: More sports

    /// The followed sports with nothing on: two across (four on an iPad in portrait), each opening its page. D1 (build 2):
    /// a sport with nothing live shows its next date (`more[].next`).
    private func moreSports(_ sports: [SportFrontBannerRules.Chip], now: Date) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text(SportFrontBannerRules.moreSportsTitle).font(.title3.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PigSpacing.s), count: wide ? 4 : 2),
                      alignment: .leading, spacing: PigSpacing.s) {
                ForEach(sports) { tile in
                    // TestFlight 504 (FrontPhone mock): each tile in its sport's league colour, as the Apple TV's chips.
                    let colour = Color(SportFrontText.leagueColorName(tile.league ?? ""))
                    Button { open(tile.sport) } label: {
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            Text(tile.title.isEmpty ? tile.sport : tile.title)
                                .font(.headline.weight(.heavy)).lineLimit(2).multilineTextAlignment(.leading)
                                .pigMinimumScale(0.8, size: PigType.body)
                            // Rule 40: the live count on every sport button.
                            if tile.live > 0 {
                                HStack(spacing: PigSpacing.xs) {
                                    Circle().fill(Color.pigDanger).frame(width: SportSkeletonMetrics.liveDot, height: SportSkeletonMetrics.liveDot)
                                    Text("\(tile.live) live").font(.subheadline.weight(.bold)).pigFigures()
                                }
                            } else if let next = SportFrontBannerRules.nextWords(tile.next, now: now) {
                                Text(next).font(.subheadline.weight(.semibold)).pigFigures().lineLimit(1)
                                    .pigMinimumScale(0.8, size: PigType.secondary)
                            }
                        }
                        .foregroundStyle(Color.pigOnStatus)
                        .padding(.horizontal, PigSpacing.m).padding(.bottom, PigSpacing.s)
                        .frame(maxWidth: .infinity, minHeight: SportPhoneMetrics.moreTile, alignment: .bottomLeading)
                        .background(LinearGradient(colors: [colour, colour.opacity(0.25)], startPoint: .topLeading,
                                                   endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .background(Color.pigMediaSolidPanel, in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                    }
                    .pigPressable()
                    .accessibilityLabel([tile.title.isEmpty ? tile.sport : tile.title, SportFrontBannerRules.chipLine(tile, now: now)]
                        .compactMap { $0 }.joined(separator: ", "))
                    .accessibilityIdentifier("sport.also.\(tile.sport)")
                }
            }
        }
        .padding(.horizontal, edge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sport.front.more")
    }
}

/// D-44's fixture row (#205, #213): logo · Team v Team · logo on the left, the score on the right; the state (red while
/// live), time and channel on a second line. A session's row has its league's square badge and title instead. Real
/// logos from the logo cache; the monogram disc only without one. VoiceOver reads the row's label (no hidden score).
struct SportFixtureRow: View {
    let row: SportFixtureRowModel
    let client: APIClient?

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            HStack(spacing: PigSpacing.s) {
                if row.sides.count == 2 {
                    SportBadge(name: row.sides[0].name, logo: row.sides[0].logo, league: row.league, client: client,
                               size: SportPhoneMetrics.rowBadge)
                    title.font(.subheadline.weight(.bold)).lineLimit(1)
                    SportBadge(name: row.sides[1].name, logo: row.sides[1].logo, league: row.league, client: client,
                               size: SportPhoneMetrics.rowBadge)
                } else {
                    // #280: 11 pt letters (they were 9): the badge widens to hold them rather than cut them off.
                    Text(row.badge ?? "").font(.system(size: PigType.micro, weight: .heavy)).foregroundStyle(Color.pigOnStatus)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, PigSpacing.xxs)
                        .frame(minWidth: SportPhoneMetrics.rowBadge, minHeight: SportPhoneMetrics.rowBadge)
                        .background(Color(SportFrontText.leagueColorName(row.league)),
                                    in: RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
                        .accessibilityHidden(true)
                    Text(row.title).font(.subheadline.weight(.bold)).lineLimit(1)
                }
                Spacer(minLength: 10)
                if let score = row.shortScore ?? row.score {
                    Text(score).font(.system(.subheadline, design: .rounded).weight(.heavy)).pigFigures().lineLimit(1)
                        .fixedSize()
                }
            }
            HStack(spacing: PigSpacing.s) {
                if let live = row.live {
                    Text("● \(live)").font(.caption.weight(.bold)).foregroundStyle(Color.pigDanger).pigFigures()
                        .fixedSize()
                    if !row.sub.isEmpty { Text("·") }
                }
                Text(row.sub).lineLimit(1)
            }
            .font(.caption).foregroundStyle(.secondary).pigFigures()
            .padding(.leading, PigSpacing.section)
        }
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }

    /// "★ Packers v Lions": the followed side starred in pink.
    private var title: Text {
        var text = Text("")
        for (index, side) in row.sides.enumerated() {
            if index > 0 { text = text + Text(" v ") }
            if side.followed { text = text + Text("★ ").foregroundStyle(Color.pigAccentText) }
            text = text + Text(side.name)
        }
        return text
    }
}

#endif
