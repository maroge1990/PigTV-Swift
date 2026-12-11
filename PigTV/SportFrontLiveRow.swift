import SwiftUI

// sport-followed-redesign (8 Dec 2026, agreed board "AgreedTV"): under the Sport front page's banners, one row "Live and
// starting soon" from C-R's games (live first, the sports with most live first, then the games starting in the next
// 12 hours, Mark 9 Dec 2026), each sport's games under its label and a thin "today" line between live and to come. Every scoreboard is
// the same width; the focused one opens to the side names, the short status ("Q3 4:12", "62'", "Thu 7:00 am") and the
// competition code. A followed game has the pink outline and the star and shows its status only, never its score.
// Selecting a game is the cards' rule (`SportGamePress`), holding it the one menu (`SportCardMenu`, D-44). Then the
// sport chips, all the same size, each opening its sport's page.

struct SportFrontLiveRow: View {
    let front: SportFront
    /// Round 50: the catalogue's labels, for a one-league sport's title.
    var labels: [String: String] = [:]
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
    @Environment(\.colorScheme) private var scheme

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
                        VStack(alignment: .leading, spacing: SportFrontMetrics.rowLabelGap) {
                            Text(SportFrontLayout.sportTitle(group.sport, in: front, labels: labels)).font(SportFrontMetrics.label).foregroundStyle(Color.pigSecondary).lineLimit(1)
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
            // Round 47b screenshots: on the one-screen Apple TV page the row was squeezed (to ~110 of its 150 pt
            // tiles), so the focus ring, sized to what the row was given, sat inside the tile: the row keeps its height
            .fixedSize(horizontal: false, vertical: true)
            .tvFocusSection()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(SportFrontBannerRules.rowTitle)
            .accessibilityIdentifier("sport.front.row")
        }
    }

    /// Mark, 9 Dec 2026 (TestFlight 423, round 47): one tile for live games and games to come: the two sides (badge,
    /// code, score), then the status line (a red dot and the clock, or the start). Focused, it opens to the names and
    /// a column with LIVE, the competition and the channel. A followed game has the pink fill and the star (option B:
    /// no outline beside the focus ring); light mode draws white tiles with a border (the grey was lost on the canvas).
    private func tile(_ game: SportsGame) -> some View {
        let open = focus == game.id
        let followed = game.followed == true
        let live = SportFrontText.showsLive(game)
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let status = SportFrontBannerRules.miniStatus(game, in: front, hidden: hidden, now: now)
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let mark = SportCardMark(game, waiting: game.recordWhenListed != nil)
        let light = scheme == .light
        return Button { SportGamePress.select(game, app: app, presenter: presenter) } label: {
            HStack(alignment: .top, spacing: PigSpacing.m) {
                VStack(alignment: .leading, spacing: SportLiveTileLayout.stackGap) {
                    sides(game, scores: scores, open: open)
                    Spacer(minLength: 0)
                    // Codex round 47 (medium): the recording mark and the star on the bottom line, never over a score.
                    // A6 (Apple TV): the line has a fixed height and the sides a tighter gap, so the content fits inside
                    // the tile's padding; it overflowed the 108 pt inside a 140 pt tile by ~6 pt, which pushed the
                    // time and the star down into the bottom margin (16 pt above, ~10 below).
                    HStack(spacing: PigSpacing.xs) {
                        statusLine(status, live: live)
                        Spacer(minLength: 0)
                        // Codex sign-off: the star stays when the tile opens; the mark on its own surface disc keeps
                        // 3:1 on the focus and followed fills
                        // #21 (Codex sign-off, medium): on its own surface disc, so it keeps 3:1 over the selection and
                        // focus fills (2.7:1 in dark mode with Increase Contrast)
                        if followed {
                            star.frame(width: SportLiveTileLayout.disc, height: SportLiveTileLayout.disc)
                                .background(Circle().fill(Color.pigSurface))
                        }
                        if let mark {
                            SportCardMarkIcon(mark: mark)
                                .frame(width: SportLiveTileLayout.disc, height: SportLiveTileLayout.disc)
                                .background(Circle().fill(Color.pigSurface))
                        }
                    }
                    .frame(height: SportLiveTileLayout.footer)
                }
                .frame(width: open ? SportFrontMetrics.miniNames : nil, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                if open {
                    Rectangle().fill(Color.pigBorder).frame(width: 1).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: PigSpacing.xs) {
                        if live { SportBannerChip(text: "Live") }
                        Text(game.league).font(SportFrontMetrics.label).lineLimit(1)
                        if let channel = game.channels.first?.name {
                            Text(channel).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .padding(SportFrontMetrics.miniPadding)
            .frame(width: open ? SportFrontMetrics.miniOpenWidth : SportFrontMetrics.miniWidth,
                   height: SportFrontMetrics.miniHeight, alignment: .topLeading)
            // The tile draws its own surface, the whole tile (the style's hugged the content: round 47 screenshots)
            .background {
                ZStack {
                    shape.fill(light ? Color.pigSurface : Color.pigRaised)
                    if followed { shape.fill(Color.pigSelection) }
                    // the focus fill, on the whole tile (the shared style's surface hugged the content)
                    if open { shape.fill(PigFocus.fill) }
                }
                .accessibilityHidden(true)
            }
            .overlay {
                if light { shape.strokeBorder(Color.pigBorder, lineWidth: 1.5).accessibilityHidden(true) }
            }
        }
        // the shared lift and ring drawn round the whole tile (SportBannerCardStyle), its surface and fill drawn above
        .buttonStyle(SportBannerCardStyle(cornerRadius: PigRadius.card))
        .focused($focus, equals: game.id)
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(label(game, scores: scores, status: status, live: live, followed: followed))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    private var star: some View {
        Image(systemName: "star.fill").font(SportFrontMetrics.small).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    /// The bottom line: a live game's red dot and clock (LIVE alone without a clock), a game to come's start.
    @ViewBuilder
    private func statusLine(_ status: String, live: Bool) -> some View {
        if live && status.isEmpty {
            SportBannerChip(text: "Live")
        } else if live {
            HStack(spacing: PigSpacing.xs) {
                Circle().fill(Color.pigDanger).frame(width: SportFrontMetrics.liveDot, height: SportFrontMetrics.liveDot)
                    .accessibilityHidden(true)
                Text(status).font(SportFrontMetrics.label).pigFigures().lineLimit(1)
                    .pigMinimumScale(0.85, size: PigType.caption)
            }
        } else {
            Text(status).font(SportFrontMetrics.label).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
                .pigMinimumScale(0.85, size: PigType.caption)
        }
    }

    /// The two sides, one row each: badge, code (the name when open) and the score when shown; a race, a session or a
    /// tournament: its name.
    @ViewBuilder
    private func sides(_ game: SportsGame, scores: [String]?, open: Bool) -> some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: SportLiveTileLayout.sidesGap) {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    HStack(spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: client,
                                   size: SportFrontMetrics.miniBadge, monogram: side.abbreviation)
                        Text(open ? side.name : SportFrontBannerRules.shortName(side))
                            .font(SportFrontMetrics.name).lineLimit(1)
                            .pigMinimumScale(0.85, size: PigType.secondary)
                        Spacer(minLength: 0)
                        if let scores {
                            Text(scores[index]).font(SportFrontMetrics.score).pigFigures().lineLimit(1)
                                .fixedSize()
                        }
                    }
                }
            }
        } else {
            Text(game.session ?? game.title).font(SportFrontMetrics.name).lineLimit(2)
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

/// A6: the "Live and starting soon" tile's inner layout. On Apple TV the two 36 pt sides, their gap and the bottom line
/// fit the 108 pt inside the tile's 16 pt padding (75 + 30), so the time and the star sit 16 pt from the bottom, as the
/// names sit 16 pt from the top.
enum SportLiveTileLayout {
    #if os(tvOS)
    static let sidesGap: CGFloat = PigSpacing.xxs
    static let stackGap: CGFloat = 0
    static let footer: CGFloat = 30
    static let disc: CGFloat = 30
    #else
    static let sidesGap: CGFloat = PigSpacing.xs
    static let stackGap: CGFloat = PigSpacing.xs
    static let footer: CGFloat = 22
    static let disc: CGFloat = 20
    #endif
}

struct SportFrontChips: View {
    let chips: [SportFrontBannerRules.Chip]
    /// Live counts show only while something is live or soon (the quiet row drops them).
    let showsLive: Bool
    /// D1 (build 2): a sport with nothing live shows its next date (`more[].next`) under its name.
    var now: Date = Date()
    let open: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.l) {
                ForEach(chips) { chip in
                    // Round 47 (Mark, 9 Dec 2026: no colour anywhere): each sport in its league's colour, the live
                    // count under its name.
                    let colour = Color(SportFrontText.leagueColorName(chip.league ?? ""))
                    Button { open(chip.sport) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(chip.title.isEmpty ? chip.sport : chip.title).font(SportFrontMetrics.sport).lineLimit(1)
                                .pigMinimumScale(0.8, size: PigType.cardTitle)
                            if showsLive && chip.live > 0 {
                                HStack(spacing: PigSpacing.xs) {
                                    Circle().fill(Color.pigDanger)
                                        .frame(width: SportFrontMetrics.liveDot, height: SportFrontMetrics.liveDot)
                                    Text("\(chip.live) live").font(SportFrontMetrics.chipText).pigFigures()
                                }
                                .accessibilityHidden(true)
                            } else if chip.live == 0, let next = SportFrontBannerRules.nextWords(chip.next, now: now) {
                                Text(next).font(SportFrontMetrics.chipText).pigFigures().lineLimit(1)
                                    .pigMinimumScale(0.8, size: PigType.caption)
                                    .accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(Color.pigOnStatus)
                        .padding(.horizontal, PigSpacing.m)
                        .frame(width: SportFrontMetrics.chip.width, height: SportFrontMetrics.chip.height, alignment: .leading)
                        .background(LinearGradient(colors: [colour, colour.opacity(0.25)], startPoint: .topLeading,
                                                   endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: PigRadius.card))
                        .background(Color.pigMediaSolidPanel, in: RoundedRectangle(cornerRadius: PigRadius.card))
                    }
                    .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card))
                    .accessibilityLabel(Self.label(chip, showsLive: showsLive, now: now))
                    .accessibilityIdentifier("sport.chip.\(chip.sport)")
                }
            }
            .padding(.vertical, PigSpacing.s)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .fixedSize(horizontal: false, vertical: true)
        .tvFocusSection()
    }

    /// What VoiceOver reads: the sport, then its live count (while counts show) or its next date.
    static func label(_ chip: SportFrontBannerRules.Chip, showsLive: Bool, now: Date) -> String {
        let name = chip.title.isEmpty ? chip.sport : chip.title
        if chip.live > 0 { return showsLive ? "\(name), \(chip.live) live" : name }
        return [name, SportFrontBannerRules.nextWords(chip.next, now: now)].compactMap { $0 }.joined(separator: ", ")
    }
}
