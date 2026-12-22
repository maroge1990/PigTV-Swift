import SwiftUI
import PigBase
import SportCore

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
