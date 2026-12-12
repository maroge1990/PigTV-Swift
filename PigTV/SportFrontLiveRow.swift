import SwiftUI

// Build 2 (D6, D13; Mark 11 Dec 2026, Q3 option B and M3 option A): under the Apple TV Sport home's banners, ONE game row:
// every live game first (any sport, the most recent start first), a 4 pt divider, then the games starting in the next
// 12 hours (by start). Its label: "● N live · then starting soon" ("Starting soon" with nothing live); nothing live or
// soon: the quiet card (N11). Tiles 170 high: the two sides (badge, code, the score unless hidden; the follow star
// beside the followed name), the channel line, then the bottom line (a live game's red dot, clock and competition; a
// game to come's time and competition). Focus lifts the tile in place (scale 1.08 and a soft shadow, PigFocusLift.tile)
// and fades its channel line in: no tile changes its layout size and neighbours never move (before build 2 the focused
// tile widened to `miniOpenWidth` and opened a side column, 504 item 36). Selecting a game is the cards' rule
// (`SportGamePress`), holding it the one menu (`SportCardMenu`, D-44). Then the sport chips, each opening its page.

struct SportFrontLiveRow: View {
    let front: SportFront
    /// Round 50: the catalogue's labels (kept for the callers; the row no longer titles sports).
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
        let row = SportFrontBannerRules.tvRow(front)
        let room = SportLiveTileLayout.liftRoom
        if row.isEmpty {
            // N11: nothing live or starting soon.
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(SportFrontBannerRules.quietTitle).font(SportFrontMetrics.noteTitle)
                Text(SportFrontBannerRules.quietText).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: SportFrontMetrics.miniHeight, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sport.front.quiet")
        } else {
            VStack(alignment: .leading, spacing: SportFrontMetrics.rowLabelGap) {
                label(live: row.live.count, soon: !row.soon.isEmpty)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: SportLiveTileLayout.spacing) {
                        ForEach(row.live) { game in tile(game) }
                        if !row.live.isEmpty && !row.soon.isEmpty {
                            // The 4 pt divider between the last live tile and the first to come.
                            Capsule().fill(Color.pigText)
                                .frame(width: SportFrontMetrics.rowTodayLine.width, height: SportFrontMetrics.miniHeight)
                                .accessibilityHidden(true)
                        }
                        ForEach(row.soon) { game in tile(game) }
                    }
                    // D13: room inside the scroll for the first and last tiles' lift (and every tile's above and below),
                    // given back outside so the tiles still line up with the banner.
                    .padding(room)
                    // the channel line's fade (nothing moves or resizes on focus)
                    .pigAnimation(value: focus)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                // Round 47b: the row keeps its full height on the one-screen Apple TV page
                .fixedSize(horizontal: false, vertical: true)
                .padding(-room)
                .tvFocusSection()
                .accessibilityElement(children: .contain)
                .accessibilityLabel(SportFrontBannerRules.rowTitle)
                .accessibilityIdentifier("sport.front.row")
            }
        }
    }

    /// "● 9 live · then starting soon", "● 9 live", or "Starting soon".
    private func label(live: Int, soon: Bool) -> some View {
        let words = SportFrontBannerRules.rowLabel(live: live, soon: soon)
        return HStack(spacing: PigSpacing.xs) {
            if let count = words.live {
                Circle().fill(Color.pigDanger).frame(width: SportFrontMetrics.liveDot, height: SportFrontMetrics.liveDot)
                    .accessibilityHidden(true)
                Text(count).foregroundStyle(Color.pigLiveText)
            }
            if let rest = words.rest { Text(rest).foregroundStyle(Color.pigSecondary) }
        }
        .font(SportFrontMetrics.label).pigFigures().lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("sport.front.row.label")
    }

    /// One game: the two sides (the follow star beside the followed name), the channel line (always laid out; only its
    /// opacity follows focus), then the bottom line inside the padding. The tile's size never depends on focus.
    private func tile(_ game: SportsGame) -> some View {
        let open = focus == game.id
        let followed = game.followed == true
        let live = SportFrontText.showsLive(game)
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let status = SportFrontBannerRules.miniStatus(game, in: front, hidden: hidden, now: now)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let channel = game.channels.first?.name
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        let mark = SportCardMark(game, waiting: game.recordWhenListed != nil)
        let light = scheme == .light
        return Button { SportGamePress.select(game, app: app, presenter: presenter) } label: {
            VStack(alignment: .leading, spacing: 0) {
                sides(game, scores: SportFrontBannerRules.tileScores(scores, open: open), stars: stars, followed: followed)
                Spacer(minLength: 0)
                // D13: laid out in every tile (a space without a channel), faded in on focus.
                Text(channel ?? " ").font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    .frame(height: SportLiveTileLayout.channelLine, alignment: .leading)
                    .opacity(open && channel != nil ? 1 : 0)
                    .accessibilityHidden(true)
                // 504 item 14: the time sits on the tile's bottom line, inside the padding.
                HStack(spacing: PigSpacing.xs) {
                    statusLine(status, live: live)
                    Text(game.league).font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        .pigMinimumScale(0.8, size: PigType.caption)
                    Spacer(minLength: 0)
                    if let mark {
                        SportCardMarkIcon(mark: mark)
                            .frame(width: SportLiveTileLayout.disc, height: SportLiveTileLayout.disc)
                            .background(Circle().fill(Color.pigSurface))
                    }
                }
                .frame(height: SportLiveTileLayout.footer)
            }
            .padding(SportFrontMetrics.miniPadding)
            .frame(width: SportLiveTileLayout.size.width, height: SportLiveTileLayout.size.height, alignment: .topLeading)
            // The tile draws its own surface, the whole tile
            .background {
                ZStack {
                    shape.fill(light ? Color.pigSurface : Color.pigRaised)
                    if followed { shape.fill(Color.pigSelection) }
                    // the focus fill, on the whole tile
                    if open { shape.fill(PigFocus.fill) }
                }
                .accessibilityHidden(true)
            }
            .overlay {
                if light { shape.strokeBorder(Color.pigBorder, lineWidth: 1.5).accessibilityHidden(true) }
            }
            .clipShape(shape) // nothing inside a tile draws past it
        }
        // D13: the lift in place (scale 1.08, soft shadow) and the ring, drawn round the whole tile
        .buttonStyle(SportGameTileStyle())
        .focused($focus, equals: game.id)
        .zIndex(open ? 1 : 0) // the lifted tile above its neighbours' edges
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(label(game, scores: scores, status: status, live: live, followed: followed, channel: channel))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }

    private var star: some View {
        Image(systemName: "star.fill").font(SportFrontMetrics.small).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    /// The bottom line's state: a live game's red dot and clock (Live alone without a clock), a game to come's start.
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
            Text(status).font(SportFrontMetrics.label).pigFigures().lineLimit(1)
                .pigMinimumScale(0.85, size: PigType.caption)
        }
    }

    /// The two sides, one line each: badge, code, the star beside a followed name (centred on its line), the score when
    /// shown; a race, a session or a tournament: its name.
    @ViewBuilder
    private func sides(_ game: SportsGame, scores: [String]?, stars: [Int], followed: Bool) -> some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: SportLiveTileLayout.sidesGap) {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    HStack(alignment: .center, spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: client,
                                   size: SportFrontMetrics.miniBadge, monogram: side.abbreviation)
                        Text(SportFrontBannerRules.shortName(side))
                            .font(SportFrontMetrics.name).lineLimit(1)
                            .pigMinimumScale(0.85, size: PigType.secondary)
                        if stars.contains(index) { star }
                        Spacer(minLength: 0)
                        if let scores {
                            // Mark, 12 Dec 2026 (1.3.1): never cut short: its full width, laid out before the name,
                            // which gives way (at rest a cricket side shows its current innings, `tileScores`).
                            Text(scores[index]).font(SportFrontMetrics.score).pigFigures().lineLimit(1)
                                .fixedSize()
                                .layoutPriority(1)
                        }
                    }
                    .frame(height: SportFrontMetrics.miniBadge)
                }
            }
        } else {
            HStack(alignment: .center, spacing: PigSpacing.s) {
                Text(game.session ?? game.title).font(SportFrontMetrics.name).lineLimit(2)
                if followed { star }
            }
        }
    }

    private func label(_ game: SportsGame, scores: [String]?, status: String, live: Bool, followed: Bool,
                       channel: String?) -> String {
        var parts = [game.title]
        if let scores { parts.append(scores.joined(separator: "–")) }
        if live { parts.append("Live") }
        if !status.isEmpty { parts.append(status) }
        parts.append(game.league)
        if let channel { parts.append(channel) }
        if followed { parts.append("Your team") }
        return parts.joined(separator: ", ")
    }
}

/// D13 (build 2, M3 option A): a game tile's focus: the shared lift (`PigFocusLift.tile`: scale 1.08, the soft
/// shadow) and the ring round the whole tile; the tile draws its own surface and focus fill. Touch: the press dim.
struct SportGameTileStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .pigFocus(focused, in: shape, lift: .tile)
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
        #endif
    }
}

/// The game tile's inner layout (A6, D13). On Apple TV the two 36 pt sides, the channel line and the bottom line fit the
/// 138 pt inside the 170 pt tile's 16 pt padding, so the time sits 16 pt from the bottom as the names sit 16 pt from the
/// top. Pure, for the tests: the tile's size is one constant, whatever is focused.
enum SportLiveTileLayout {
    #if os(tvOS)
    static let sidesGap: CGFloat = PigSpacing.xxs
    static let footer: CGFloat = 30
    static let channelLine: CGFloat = 28
    static let disc: CGFloat = 30
    #else
    static let sidesGap: CGFloat = PigSpacing.xs
    static let footer: CGFloat = 22
    static let channelLine: CGFloat = 16
    static let disc: CGFloat = 20
    #endif
    /// Between tiles: more than a lifted tile's growth and ring, so a lifted tile never reaches its neighbour.
    static let spacing: CGFloat = PigSpacing.m

    /// Every tile's layout size, focused or not (D13: focus never resizes a tile).
    static var size: CGSize { CGSize(width: SportFrontMetrics.miniWidth, height: SportFrontMetrics.miniHeight) }
    static func size(focused: Bool) -> CGSize { size }

    /// What the content needs inside the padding: the two sides, the channel line and the bottom line.
    static var contentHeight: CGFloat {
        2 * SportFrontMetrics.miniBadge + sidesGap + channelLine + footer
    }

    /// How far a focused tile's lift and ring reach past its layout frame on each side (the larger of width and height).
    static var liftReach: CGFloat {
        let scale = PigFocusLift.tile.scale(forWidth: size.width)
        return max(size.width, size.height) * (scale - 1) / 2 + PigFocus.ringOutset * scale
    }

    /// The room the row keeps round its tiles for the lift (D13: the first and last tiles' lift is never clipped).
    static var liftRoom: CGFloat { (liftReach + PigFocus.clearance / 2).rounded(.up) }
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
