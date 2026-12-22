import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore

// Build 2 (D6; Mark 11 Dec 2026, Q3 option B): under the Apple TV Sport home's banners, ONE game row: every live game
// first (any sport, the most recent start first), a 4 pt divider, then the games starting in the next 12 hours (by
// start). Its label: "● N live" ("Starting soon" with nothing live; 1.4.2 item 10); nothing live or soon: the quiet
// card (N11). Selecting a game is the cards' rule (`SportGamePress`), holding it the one menu (`SportCardMenu`, D-44).
// Then the sport chips, each opening its page.
// 1.4.0 (D1, T1 option A; replaces build 2's D13 lift in place on this row only): a tile at rest (236 x 170) is the two
// sides (badge, code, score), then the bottom line: the clock (red dot) or the start time ALONE, and the competition
// badge at the right in that sport's button colour (T3 option A: 34 pt tall, 19 pt heavy text). The day is never on a
// tile: where the row crosses midnight a divider carries it once ("Sun"). Focused, the tile opens in place to 580 (the
// 504/510 width): full names, then a side column with the clock or start, the competition in words and the channel;
// the tiles after it slide right. Fixed against 510 (504 item 36): the open tile's content is laid out at fixed widths
// and revealed by the tile's own animated width, clipped to its shape (`SportRowTile`, `SportRowTileFace`): the side
// column never shows ahead of the width, and a live <-> upcoming change never draws outside the tile.
// Spec O1-O3 (Mark, 13 Dec 2026, board GC2OpenTileB2; replaces D1's open layout, the rest tile unchanged): the open tile
// (580, the same height) has no side column: rows 1-2 are logo, full name and at the right the score (live, finished)
// or the team's record (secondary colour), row 3 "stadium · channel", and the bottom line is the rest tile's, the same
// view at the same corner offsets (O2: the badge no longer leaves and comes back as focus moves along the row).

struct SportFrontLiveRow: View {
    let front: SportFront
    /// Round 50: the catalogue's labels (the competition in words, for VoiceOver; spec O1: never drawn on the tile).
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
        let days = SportRowTile.dayBreaks(row.soon, now: now)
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
                label(live: row.live.count, soon: !row.soon.isEmpty, day: row.soon.first.flatMap { days[$0.id] })
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: SportLiveTileLayout.spacing) {
                        ForEach(row.live) { game in tile(game) }
                        ForEach(Array(row.soon.enumerated()), id: \.element.id) { index, game in
                            // The 4 pt divider between the last live tile and the first to come, and one where the
                            // row crosses midnight, with the new day once ("Sun"). When the first game to come is
                            // already on another day the row's label says it: there the divider is under the label.
                            if index == 0 {
                                if !row.live.isEmpty { SportRowDivider(day: nil) }
                            } else if let day = days[game.id] {
                                SportRowDivider(day: day)
                            }
                            tile(game)
                        }
                    }
                    // room inside the scroll for the focused tile's lift and ring (and every tile's above and below),
                    // given back outside so the tiles still line up with the banner
                    .padding(room)
                    // D1: the open tile's width (and so the tiles after it) follows focus as one animation
                    .pigAnimation(value: focus, moves: true)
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

    /// "● 9 live", or "Starting soon" (with the first game's day when it is not today).
    private func label(live: Int, soon: Bool, day: String?) -> some View {
        let words = SportFrontBannerRules.rowLabel(live: live, soon: soon, day: day)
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

    /// One game: the face (`SportRowTileFace`) at rest or open, the shared lift and ring round it.
    private func tile(_ game: SportsGame) -> some View {
        let open = focus == game.id
        let followed = game.followed == true
        let scores = SportFrontBannerRules.miniScores(game, in: front, hidden: hidden)
        let words = SportRowTile.words(game, in: front, hidden: hidden, labels: labels, now: now)
        let stars = SportFrontLayout.cardStars(game, names: front.follows.map(\.name), firstWhenUnknown: true).sides
        let mark = SportCardMark(game, waiting: game.recordWhenListed != nil)
        return Button { SportGamePress.select(game, app: app, presenter: presenter) } label: {
            SportRowTileFace(game: game, words: words, scores: SportFrontBannerRules.tileScores(scores, open: open),
                             records: open ? SportRowTile.records(game, in: front, hidden: hidden) : nil,
                             stars: stars, followed: followed, light: scheme == .light, focused: open, mark: mark, client: client, progress: open ? 1 : 0)
        }
        .buttonStyle(SportGameTileStyle())
        .focused($focus, equals: game.id)
        .zIndex(open ? 1 : 0) // the open tile above its neighbours' edges
        .contextMenu { SportCardMenu(flow: flow, game: game) }
        .accessibilityLabel(SportRowTile.accessibilityLabel(game, words: words, scores: scores, followed: followed,
                                                            mark: mark))
        .accessibilityIdentifier("sport.front.game.\(game.id)")
    }
}

/// The row's 4 pt divider, a tile high; with `day`, the day's name above it on the label's line.
struct SportRowDivider: View {
    let day: String?

    var body: some View {
        Capsule().fill(Color.pigText)
            .frame(width: SportFrontMetrics.rowTodayLine.width, height: SportFrontMetrics.miniHeight)
            .overlay(alignment: .top) {
                if let day {
                    // no height of its own, its foot on the line's top: an alignment guide was ignored here and the day
                    // sat on the line (T3, 13 Dec)
                    Text(day).font(SportFrontMetrics.label).foregroundStyle(Color.pigSecondary).lineLimit(1)
                        .fixedSize()
                        .frame(height: 0, alignment: .bottom)
                        .offset(y: -SportFrontMetrics.rowLabelGap)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Spec O1/O2 (13 Dec 2026; replaces 1.4.0 D1's open layout): one row tile's face, the same views at rest and open.
/// Everything sits in one content column, the tile's inside at its width (`SportRowTile.contentWidth`), so while the
/// tile's width animates the scores (or records) and the competition badge move with its right edge and the time stays
/// bottom-left. O2: the bottom line (the clock or start, the recording mark, the competition badge) is ONE view in both
/// states, never in an if/else on the state. 1.4.0 drew it only while the tile was not open and opened into a side
/// column with no badge, so every focus move along the row removed one tile's badge and brought another's back: the
/// flicker. Only the names, the records and row 3 ("stadium · channel") change on open, clipped to the tile (D1's
/// "must fix", 504 item 36, still holds).
struct SportRowTileFace: View {
    let game: SportsGame
    let words: SportRowTile.Words
    let scores: [String]?
    /// O1/O3: open, each side's record where a score would be (`SportRowTile.records`); nil at rest and whenever not shown.
    var records: [String]? = nil
    let stars: [Int]
    let followed: Bool
    let light: Bool
    let focused: Bool
    let mark: SportCardMark?
    let client: APIClient?
    var progress: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            sides
            place.opacity(SportRowTile.fade(progress))
            Spacer(minLength: 0)
            bottomLine
        }
        .frame(width: SportRowTile.contentWidth(progress: progress), height: SportRowTile.inner, alignment: .topLeading)
        .padding(SportRowTile.padding)
        .frame(width: SportRowTile.width(progress: progress), height: SportRowTile.height, alignment: .topLeading)
        .background {
            ZStack {
                shape.fill(light ? Color.pigSurface : Color.pigRaised)
                if followed { shape.fill(Color.pigSelection) }
                if focused { shape.fill(PigFocus.fill) }
            }
            .accessibilityHidden(true)
        }
        .overlay {
            if light { shape.strokeBorder(Color.pigBorder, lineWidth: 1.5).accessibilityHidden(true) }
        }
        .clipShape(shape) // D1 (504 item 36): nothing inside the tile draws past it, at any width
    }

    /// The two sides, one line each: badge, code (open, O1: the full name, shortened before the score), the star
    /// (dropped before the name shortens), the score (never shortened); a race, a session or a tournament: its name.
    @ViewBuilder
    private var sides: some View {
        if game.competitors.count == 2 {
            VStack(alignment: .leading, spacing: SportLiveTileLayout.sidesGap) {
                ForEach(0..<2, id: \.self) { index in
                    let side = game.competitors[index]
                    let code = SportFrontBannerRules.shortName(side)
                    let star = stars.contains(index)
                    HStack(alignment: .center, spacing: PigSpacing.s) {
                        SportBadge(name: side.name, logo: side.cachedLogo, league: game.league, client: client,
                                   size: SportFrontMetrics.miniBadge, monogram: side.abbreviation, ground: light ? .surface : .raised)
                        ViewThatFits(in: .horizontal) {
                            if progress > 0.5 {
                                name(side.name, star: star)
                                name(side.name, star: false)
                                Text(side.name).font(SportFrontMetrics.name).lineLimit(1).truncationMode(.tail)
                            } else {
                                name(code, star: star)
                                Text(code).font(SportFrontMetrics.name).lineLimit(1).pigMinimumScale(0.7, size: PigType.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if let scores, scores.indices.contains(index) {
                            // Mark, 12 Dec 2026 (1.3.1): never cut short: its full width, laid out before the name,
                            // which gives way (at rest a cricket side shows its current innings, `tileScores`).
                            Text(scores[index]).font(SportFrontMetrics.score).pigFigures().lineLimit(1)
                                .fixedSize()
                                .layoutPriority(1)
                        } else if let records, records.indices.contains(index), !records[index].isEmpty {
                            // O1: the record where the score would be, secondary colour, semibold; the name gives way
                            Text(records[index]).font(SportRowTile.recordFont).foregroundStyle(Color.pigSecondary)
                                .pigFigures().lineLimit(1)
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
                if followed { starImage }
            }
        }
    }

    private func name(_ text: String, star: Bool) -> some View {
        HStack(spacing: PigSpacing.xs) {
            Text(text).font(SportFrontMetrics.name).lineLimit(1).fixedSize()
            if star { starImage }
        }
    }

    private var starImage: some View {
        Image(systemName: "star.fill").font(SportFrontMetrics.small).foregroundStyle(Color.pigAccentText)
            .accessibilityHidden(true)
    }

    /// O1 row 3: "stadium · channel" in the secondary colour, one line, cut at the end; shown open only (it fades in
    /// with the width and is clear at rest, so nothing is inserted or removed on focus).
    private var place: some View {
        Text(words.place ?? "")
            .font(SportFrontMetrics.small).foregroundStyle(Color.pigSecondary)
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: SportRowTile.placeHeight, alignment: .leading)
            .accessibilityHidden(true)
    }

    /// The bottom line, the same at rest and open (O1/O2): the clock or the start time alone (never a day: "5 am" at
    /// rest is "5 am" open), the recording mark, and the competition badge at the right.
    private var bottomLine: some View {
        HStack(spacing: PigSpacing.xs) {
            status(words.rest)
            Spacer(minLength: 0)
            if let mark {
                // 1.4.2 item 20: the mark's own dark disc alone, no surface circle behind it
                SportCardMarkIcon(mark: mark)
                    .frame(width: SportLiveTileLayout.disc, height: SportLiveTileLayout.disc)
            }
            SportCompetitionBadge(text: words.badge, colorName: words.badgeColor)
        }
        .frame(height: SportLiveTileLayout.footer)
    }

    /// A live game's red dot and clock ("Live" alone without a clock); a game to come's start.
    @ViewBuilder
    private func status(_ text: String) -> some View {
        if words.live && text.isEmpty {
            SportBannerChip(text: "Live")
        } else if words.live {
            HStack(spacing: PigSpacing.xs) {
                Circle().fill(Color.pigDanger).frame(width: SportFrontMetrics.liveDot, height: SportFrontMetrics.liveDot)
                    .accessibilityHidden(true)
                Text(text).font(SportFrontMetrics.label).pigFigures().lineLimit(1)
                    .pigMinimumScale(0.85, size: PigType.caption)
            }
        } else {
            Text(text).font(SportFrontMetrics.label).pigFigures().lineLimit(1)
                .pigMinimumScale(0.85, size: PigType.caption)
        }
    }
}

/// D13 (build 2, M3 option A): a game tile's focus: the shared lift (`PigFocusLift.tile`: scale 1.08, the soft
/// shadow) and the ring round the whole tile; the tile draws its own surface and focus fill. Touch: the press dim.
/// 1.4.0 (D1): the Sport home row's tile opens in place under the same lift (capped to 10 pt an edge at 580 wide).
/// 1.19.0 (#429): a full list's rows hand in `press`, where a press's start and end are noted, so a hold never also
/// fires the row's action (`SportListPress.take`; one press at a time, so one state serves the whole list).
package struct SportGameTileStyle: ButtonStyle {
    package var press: Binding<SportListPress>? = nil
    @Environment(\.isFocused) private var focused

    package init(press: Binding<SportListPress>? = nil) {
        self.press = press
    }

    package func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .pigFocus(focused, in: shape, lift: .tile)
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
            // #521: the hold menu takes the remote's press and the row never hears its end, so the next press ended "that hold" and did
            // nothing. The focus comes back from the menu, or from a pop-up its action opened: what was pressed before is over.
            .onChange(of: focused) { _, focused in if focused { press?.wrappedValue = SportListPress() } }
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
        #endif
    }

    private func note(_ pressed: Bool) {
        guard let press else { return }
        press.wrappedValue.note(pressed: pressed, at: Date())
    }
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
