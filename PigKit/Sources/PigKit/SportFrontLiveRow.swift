import SwiftUI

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

/// 1.4.0 (T3 option A): the competition badge on a row tile: 34 pt tall, 19 pt heavy text, ~10 pt padding, ~8 pt
/// corners, in the colour of that sport's button below.
package struct SportCompetitionBadge: View {
    package let text: String
    package let colorName: String

    package var body: some View {
        Text(text)
            .font(.system(size: SportRowTile.badgeText, weight: .heavy)).lineLimit(1).fixedSize()
            .foregroundStyle(Color.pigOnStatus)
            .padding(.horizontal, SportRowTile.badgePadding)
            .frame(height: SportRowTile.badgeHeight)
            .background(Color(colorName), in: RoundedRectangle(cornerRadius: SportRowTile.badgeRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    package init(text: String, colorName: String) {
        self.text = text
        self.colorName = colorName
    }
}

/// 1.4.0 (D1): the row tile's geometry and words, pure (`SportFrontBannersTests`). `progress` 0 is the tile at rest, 1
/// open; every value between is one frame of the opening.
package enum SportRowTile {
    #if os(tvOS)
    package static let openWidth: CGFloat = 580
    package static let badgeHeight: CGFloat = 34
    package static let badgeText: CGFloat = 19
    package static let badgePadding: CGFloat = 10
    package static let badgeRadius: CGFloat = 8
    #else
    package static let openWidth: CGFloat = 390
    package static let badgeHeight: CGFloat = 22
    package static let badgeText: CGFloat = 12
    package static let badgePadding: CGFloat = 6
    package static let badgeRadius: CGFloat = 5
    #endif
    package static var restWidth: CGFloat { SportFrontMetrics.miniWidth }
    package static var height: CGFloat { SportFrontMetrics.miniHeight }
    package static var padding: CGFloat { SportFrontMetrics.miniPadding }
    /// The content's height inside the padding.
    package static var inner: CGFloat { height - 2 * padding }
    /// O1 row 3's height ("stadium · channel"): what the inside leaves between the two sides and the bottom line.
    package static var placeHeight: CGFloat { inner - SportLiveTileLayout.contentHeight }

    package static func clamped(_ progress: CGFloat) -> CGFloat { min(max(progress, 0), 1) }
    /// The tile's width: 236 at rest to 580 open (Apple TV).
    package static func width(progress: CGFloat) -> CGFloat { restWidth + (openWidth - restWidth) * clamped(progress) }
    /// O1: the one content column, the tile's inside at its width (no side column).
    package static func contentWidth(progress: CGFloat) -> CGFloat { width(progress: progress) - 2 * padding }
    /// O2: where the bottom line (time bottom-left, badge bottom-right) sits in the tile: the same offsets from the
    /// tile's bottom-left and bottom-right corners at every width.
    package static func bottomLine(progress: CGFloat) -> CGRect {
        CGRect(x: padding, y: height - padding - SportLiveTileLayout.footer, width: contentWidth(progress: progress),
               height: SportLiveTileLayout.footer)
    }
    /// O1: a record's font ("7-6"): the names' size, semibold (the score is heavy).
    package static var recordFont: Font { .system(size: PigType.secondary, weight: .semibold) }

    /// Row 3's opacity: it fades in with the width, never ahead of it, and is clear at rest.
    package static func fade(_ progress: CGFloat) -> CGFloat { clamped((clamped(progress) - 0.2) / 0.6) }

    /// How far the open tile's lift and ring reach above it (the row label sits `rowLabelGap` above).
    package static var openLiftAbove: CGFloat {
        let scale = PigFocusLift.tile.scale(forWidth: openWidth)
        return height * (scale - 1) / 2 + PigFocus.ringOutset * scale
    }

    package struct Words: Equatable, Sendable {
        /// The bottom line at rest AND open (O1: the time never gains a day): the clock ("Q3 12:04", "62'"; empty: the
        /// Live chip alone) or the start time alone ("7:15 pm").
        package let rest: String
        /// For VoiceOver: the clock, or the start with its day when not today ("Sun 5 am"). Never drawn on the tile.
        package let open: String
        package let live: Bool
        /// "Premier League", "International (men) · 3rd Test": the league in words, a stage that is not a league round.
        /// For VoiceOver only (O1: no competition words on the tile; the badge says it).
        package let competition: String
        package let channel: String?
        /// The badge's short words ("EPL", "TEST", "NBA") and its colour (the sport button's, `leagueColorName`).
        package let badge: String
        package let badgeColor: String
        /// O1 row 3: "Bank of America Stadium · CBS (Charlotte)", the channel alone with no stadium (`place`).
        package var place: String? = nil
    }

    package static func words(_ game: SportsGame, in front: SportFront, hidden: Bool, labels: [String: String], now: Date,
                      calendar: Calendar = .current) -> Words {
        let live = SportFrontText.showsLive(game)
        let rest: String
        let open: String
        if live {
            rest = SportFrontBannerRules.miniStatus(game, in: front, hidden: hidden, now: now, calendar: calendar)
            open = rest
        } else if SportFrontText.isNextRound(game) {
            rest = SportFrontText.startLine(game, now: now, calendar: calendar)
            open = rest
        } else {
            rest = time(SportFrontText.date(game.start), calendar: calendar)
            open = SportFrontBannerRules.compactStart(game, now: now, calendar: calendar)
        }
        var competition = SportLabels.label(game.league, in: labels)
        if let stage = game.stage?.value, !stage.isEmpty,
           SportFrontBannerRules.stageShown(stage, competition: competition) || SportFrontBannerRules.stageShown(stage, competition: game.league) {
            competition += " · \(stage)"
        }
        let channel = game.channels.first?.name
        return Words(rest: rest, open: open, live: live, competition: competition, channel: channel,
                     badge: badge(game), badgeColor: badgeColorName(game, in: front),
                     place: place(venue: game.venueName, channel: channel))
    }

    /// Statuses of a game that is over (its result shows).
    nonisolated package static let finishedStatuses: Set<String> = ["finished", "done", "final", "post"]

    /// Spec O3: each side's record for the open tile ("7-6", "3-10"), "" for a side without one (the space stays empty);
    /// nil, no records at all, while the game is live, at a break or finished (the score takes their place), whenever
    /// scores are hidden (Avoid spoilers: a record gives away past results; the server already leaves them out, this is
    /// belt and braces), and when neither side has one.
    nonisolated package static func records(_ game: SportsGame, in front: SportFront, hidden: Bool) -> [String]? {
        guard game.competitors.count == 2,
              !SportSpoilers.hidden(preference: false, answer: front.spoilerFree, page: hidden),
              !SportStatus.underWay(game.status), !finishedStatuses.contains(game.status) else { return nil }
        let shown = game.competitors.map { shownRecord($0.record) }
        return shown.allSatisfy(\.isEmpty) ? nil : shown
    }

    /// A record as the tile shows it: "" for none, and for one with no win, loss or draw yet ("0-0", "0-0-0"): never
    /// "0-0".
    nonisolated package static func shownRecord(_ record: String?) -> String {
        guard let record = record?.trimmingCharacters(in: .whitespacesAndNewlines), !record.isEmpty,
              record.contains(where: { $0.isNumber && $0 != "0" }) else { return "" }
        return record
    }

    /// O1 row 3: "stadium · channel"; with no stadium the channel alone, with no channel the stadium alone; nil: neither.
    nonisolated package static func place(venue: String?, channel: String?) -> String? {
        let parts = [venue, channel].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "7:15 pm", "5 am" (no ":00"): the start time without its day.
    package static func time(_ date: Date, calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted, timeZone: calendar.timeZone)
            .hour(.defaultDigits(amPM: .abbreviated))
        if calendar.component(.minute, from: date) != 0 { style = style.minute(.twoDigits) }
        return date.formatted(style)
    }

    /// A league's numbered round or week ("Round 20", "Week 5"): kept off tiles (D3).
    package static func leagueRound(_ stage: String) -> Bool {
        stage.range(of: #"^(round|week) \d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The badge's words: a cricket match's format ("TEST", "ODI", "T20"), else a short league code, else the league's
    /// initials.
    nonisolated package static func badge(_ game: SportsGame) -> String {
        if let format = game.format?.lowercased(), SportFrontBannerRules.internationalCricket.contains(game.league)
            || game.league.localizedCaseInsensitiveContains("cricket") {
            switch format {
            case "test", "first-class": return "TEST"
            case "odi", "list-a": return "ODI"
            case "t20", "t20i": return "T20"
            default: break
            }
        }
        if let known = shortLeagues[game.league] { return known }
        if game.league.count <= 5 { return game.league.uppercased() }
        let initials = game.league.split(whereSeparator: { $0 == " " || $0 == "-" }).compactMap(\.first).map { String($0) }
        return String(initials.joined().uppercased().prefix(4))
    }

    nonisolated package static let shortLeagues: [String: String] = ["Champions League": "UCL", "Europa League": "UEL", "A-League": "ALM",
                                                 "Big Bash": "BBL", "Six Nations": "6N", "Super Rugby": "SR",
                                                 "Rugby World Cup": "RWC", "Cricket": "INTL", "Women's Cricket": "INTL"]

    /// The colour of the sport button the game's sport has below the row (its first league's), so badge and button match.
    nonisolated package static func badgeColorName(_ game: SportsGame, in front: SportFront) -> String {
        let sport = front.sports.first { $0.league == game.league }?.sportName ?? game.league
        let chip = SportFrontBannerRules.chip(sport, in: front)
        return SportFrontText.leagueColorName(chip.league ?? game.league)
    }

    /// The games (of those to come) a divider goes before: the first of each day after today, with the day's name ("Sun").
    package static func dayBreaks(_ soon: [SportsGame], now: Date, calendar: Calendar = .current) -> [String: String] {
        var day = calendar.startOfDay(for: now)
        var out: [String: String] = [:]
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        for game in soon {
            let start = calendar.startOfDay(for: SportFrontText.date(game.start))
            guard start > day else { continue }
            out[game.id] = formatter.string(from: start)
            day = start
        }
        return out
    }

    /// What VoiceOver reads: the game, the score, live, its start or clock (with its day), the competition, the channel.
    package static func accessibilityLabel(_ game: SportsGame, words: Words, scores: [String]?, followed: Bool,
                                   mark: SportCardMark? = nil) -> String {
        var parts = [game.title]
        if let scores { parts.append(scores.joined(separator: "–")) }
        if words.live { parts.append("Live") }
        if !words.open.isEmpty { parts.append(words.open) }
        parts.append(words.competition)
        if let place = words.place ?? words.channel { parts.append(place) }
        // Codex 1.4.0 round 2: the recording and its clash are said whether the tile is at rest or open
        if let mark { parts.append(mark.label) }
        if followed { parts.append("Your team") }
        return parts.joined(separator: ", ")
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

/// The game tile's inner layout (A6; 1.4.0 D1: no channel line at rest; spec O1: the open tile's row 3 takes what is
/// left, `SportRowTile.placeHeight`). On Apple TV the two 36 pt sides and the 34 pt bottom line (the competition badge)
/// fit the 138 pt inside the 170 pt tile's 16 pt padding. Pure, for the tests.
package enum SportLiveTileLayout {
    #if os(tvOS)
    package static let sidesGap: CGFloat = PigSpacing.xxs
    package static let footer: CGFloat = SportRowTile.badgeHeight
    package static let disc: CGFloat = 30
    #else
    package static let sidesGap: CGFloat = PigSpacing.xs
    package static let footer: CGFloat = SportRowTile.badgeHeight
    package static let disc: CGFloat = 20
    #endif
    /// Between tiles: more than a lifted tile's growth and ring, so a lifted tile never reaches its neighbour.
    package static let spacing: CGFloat = PigSpacing.m

    /// A tile's layout size at rest (focused, `SportRowTile.width(progress: 1)` wide).
    package static var size: CGSize { CGSize(width: SportFrontMetrics.miniWidth, height: SportFrontMetrics.miniHeight) }

    /// What the content needs inside the padding at rest: the two sides and the bottom line.
    package static var contentHeight: CGFloat {
        2 * SportFrontMetrics.miniBadge + sidesGap + footer
    }

    /// How far a focused tile's lift and ring reach past its layout frame on each side (the larger of width and height).
    package static var liftReach: CGFloat {
        let scale = PigFocusLift.tile.scale(forWidth: size.width)
        return max(size.width, size.height) * (scale - 1) / 2 + PigFocus.ringOutset * scale
    }

    /// The room the row keeps round its tiles for the lift (the first and last tiles' lift is never clipped).
    package static var liftRoom: CGFloat { (liftReach + PigFocus.clearance / 2).rounded(.up) }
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
