import SwiftUI

// sport-followed-redesign (8 Dec 2026, agreed board "AgreedTV"): under the Sport front page's banners, one row "Live and
// starting soon" from C-R's games (live first, the sports with most live first, then the games starting in the next
// three days), each sport's games under its label and a thin "today" line between live and to come. Every scoreboard is
// the same width; the focused one opens to the side names, the short status ("Q3 4:12", "62'", "Thu 7:00 am") and the
// competition code. A followed game has the pink outline and the star and shows its status only, never its score.
// Selecting a game is the cards' rule (`SportGamePress`), holding it the one menu (`SportCardMenu`, D-44). Then the
// sport chips, all the same size, each opening its sport's page.

struct SportFrontLiveRow: View {
    let front: SportFront
    let hidden: Bool
    let now: Date
    let app: AppModel
    let client: APIClient?
    let flow: SportRecordFlow
    /// A game asked for from outside the page (the Top Shelf, `SportFrontModel.reveal`), and what to call once shown.
    var reveal: SportFrontBannerRules.Reveal? = nil
    var revealed: () -> Void = {}
    @Environment(\.sportPresenter) private var presenter
    @FocusState private var focus: String?

    var body: some View {
        rows.onChange(of: reveal, initial: true) { _, value in
            // Codex round 1 (medium): a Top Shelf game link with no banner event focuses its tile.
            guard case .row(let id)? = value else { return }
            Task { focus = id }
            revealed()
        }
    }

    @ViewBuilder
    private var rows: some View {
        let groups = SportFrontBannerRules.liveRow(front)
        let firstSoon = groups.first { !$0.live }?.id
        let hasLive = groups.contains { $0.live }
        if groups.isEmpty {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(SportFrontBannerRules.quietTitle).font(SportFrontMetrics.noteTitle)
                Text(SportFrontBannerRules.quietText).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: SportFrontMetrics.miniHeight, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sport.front.quiet")
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: PigSpacing.l) {
                    ForEach(groups) { group in
                        if group.id == firstSoon && hasLive {
                            Capsule().fill(Color.pigText)
                                .frame(width: SportFrontMetrics.rowTodayLine.width, height: SportFrontMetrics.rowTodayLine.height)
                                .padding(.bottom, PigSpacing.s)
                                .accessibilityHidden(true)
                        }
                        // Cosmetic pass (8 Dec): clear of a focused tile's lift and ring (they crossed the label at xs)
                        VStack(alignment: .leading, spacing: PigSpacing.m) {
                            Text(group.sport).font(SportFrontMetrics.label).foregroundStyle(Color.pigSecondary).lineLimit(1)
                            HStack(spacing: PigSpacing.s) {
                                ForEach(group.games) { game in tile(game) }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("sport.front.row.\(group.id)")
                    }
                }
                .padding(.top, PigSpacing.xs)
                .padding(.bottom, PigSpacing.s)
                .pigAnimation(value: focus, moves: true)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .tvFocusSection()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(SportFrontBannerRules.rowTitle)
            .accessibilityIdentifier("sport.front.row")
        }
    }

    private func tile(_ game: SportsGame) -> some View {
        let open = focus == game.id
        let followed = game.followed == true
        let live = SportFrontText.showsLive(game)
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let status = SportFrontBannerRules.miniStatus(game, in: front, hidden: hidden, now: now)
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let mark = SportCardMark(game, waiting: game.recordWhenListed != nil)
        return Button { SportGamePress.select(game, app: app, presenter: presenter) } label: {
            HStack(spacing: PigSpacing.m) {
                sides(game, scores: scores, open: open, live: live, status: status)
                // A followed (or scoreless) live game shows its status where the scores would be (ExC: status only).
                if live && !open && scores == nil && !status.isEmpty {
                    Text(status).font(SportFrontMetrics.label).pigFigures().lineLimit(2)
                        .pigMinimumScale(0.85, size: PigType.caption)
                }
                if open {
                    Rectangle().fill(Color.pigBorder).frame(width: 1).padding(.vertical, PigSpacing.s).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: PigSpacing.xs) {
                        HStack(spacing: PigSpacing.s) {
                            if live { SportBannerChip(text: "LIVE") }
                            if !status.isEmpty {
                                Text(status).font(SportFrontMetrics.label).pigFigures().lineLimit(1)
                                    .pigMinimumScale(0.85, size: PigType.caption)
                            }
                            if followed { star }
                        }
                        Text(game.league).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, PigSpacing.m)
            .frame(width: open ? SportFrontMetrics.miniOpenWidth : SportFrontMetrics.miniWidth,
                   height: SportFrontMetrics.miniHeight, alignment: .leading)
            .overlay {
                // the focus ring takes the outline's place on the open tile (two pink outlines showed)
                if followed && !open { shape.strokeBorder(Color.pigAccent, lineWidth: 2).accessibilityHidden(true) }
            }
            .overlay(alignment: .bottomTrailing) {
                if followed && !open { star.padding(PigSpacing.xs) }
            }
            .overlay(alignment: .topTrailing) {
                if let mark { SportCardMarkIcon(mark: mark).padding(PigSpacing.xs) }
            }
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .focused($focus, equals: game.id)
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(label(game, scores: scores, status: status, live: live, followed: followed))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    private var star: some View {
        Image(systemName: "star.fill").font(SportFrontMetrics.small).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    /// The two sides: badge and score each (live), badges and the start (to come), with the short names when open.
    @ViewBuilder
    private func sides(_ game: SportsGame, scores: [String]?, open: Bool, live: Bool, status: String) -> some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                if live || open {
                    ForEach(0..<2, id: \.self) { index in
                        let side = game.competitors[index]
                        HStack(spacing: PigSpacing.s) {
                            SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: client,
                                       size: SportFrontMetrics.miniBadge, monogram: side.abbreviation)
                            if open {
                                Text(SportFrontBannerRules.shortName(side)).font(SportFrontMetrics.name).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if let scores {
                                Text(scores[index]).font(SportFrontMetrics.score).pigFigures().lineLimit(1)
                            }
                        }
                    }
                } else {
                    HStack(spacing: PigSpacing.xs) {
                        SportBadge(name: game.competitors[0].name, logo: game.competitors[0].cachedLogo, league: game.league,
                                   client: client, size: SportFrontMetrics.miniBadge, monogram: game.competitors[0].abbreviation)
                        Text("v").font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary)
                        SportBadge(name: game.competitors[1].name, logo: game.competitors[1].cachedLogo, league: game.league,
                                   client: client, size: SportFrontMetrics.miniBadge, monogram: game.competitors[1].abbreviation)
                    }
                    Text(status).font(SportFrontMetrics.label).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
                        .pigMinimumScale(0.85, size: PigType.caption)
                }
            }
            .frame(width: open ? SportFrontMetrics.miniNames : nil, alignment: .leading)
        } else {
            // A race, a session or a tournament: its name, then its state.
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(game.session ?? game.title).font(SportFrontMetrics.name).lineLimit(open ? 1 : 2)
                if live && !open { SportBannerChip(text: "LIVE") }
                if !live && !open {
                    Text(status).font(SportFrontMetrics.label).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
                        .pigMinimumScale(0.85, size: PigType.caption)
                }
            }
            .frame(width: open ? SportFrontMetrics.miniNames : nil, alignment: .leading)
        }
    }

    private func label(_ game: SportsGame, scores: [String]?, status: String, live: Bool, followed: Bool) -> String {
        var parts = [game.title]
        if let scores { parts.append(scores.joined(separator: "–")) }
        if live { parts.append("Live") }
        if !status.isEmpty { parts.append(status) }
        if followed { parts.append("Your team") }
        return parts.joined(separator: ", ")
    }
}

struct SportFrontChips: View {
    let chips: [SportFrontBannerRules.Chip]
    /// Live counts show only while something is live or soon (the quiet row drops them).
    let showsLive: Bool
    let open: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.l) {
                ForEach(chips) { chip in
                    Button { open(chip.sport) } label: {
                        Text(chip.sport).font(SportFrontMetrics.sport).lineLimit(1)
                            .pigMinimumScale(0.8, size: PigType.cardTitle)
                            .padding(.horizontal, PigSpacing.m)
                            .frame(width: SportFrontMetrics.chip.width, height: SportFrontMetrics.chip.height, alignment: .leading)
                            .overlay(alignment: .topTrailing) {
                                if showsLive && chip.live > 0 {
                                    Text("\(chip.live) live").font(SportFrontMetrics.chipText).pigFigures()
                                        .foregroundStyle(Color.pigOnStatus)
                                        .padding(.horizontal, PigSpacing.xs)
                                        .background(Color.pigDanger, in: Capsule())
                                        .offset(x: PigSpacing.xs, y: -PigSpacing.s)
                                }
                            }
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
                    .accessibilityLabel(chip.live > 0 && showsLive ? "\(chip.sport), \(chip.live) live" : chip.sport)
                    .accessibilityIdentifier("sport.chip.\(chip.sport)")
                }
            }
            .padding(.vertical, PigSpacing.s)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .tvFocusSection()
    }
}
