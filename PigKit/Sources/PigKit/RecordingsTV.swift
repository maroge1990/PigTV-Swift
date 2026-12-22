import SwiftUI
import UIKit

// Round 53, F4 B (TV-TABS-DECISIONS.md, R53TvRecordings, R53TvRecEmpty): the Apple TV Recordings tab. Under the root
// header (All / Sport / Shows pills, Search) a banner hero (Continue, else the newest), then "Latest" as Sport's 116 pt
// two-line rows in two columns (the 196 pt status column, the mark top-right) ending on "All N recordings ›", and
// "Coming up" as a side column of 84 pt rows ending on "All N scheduled ›", a clash on the warning tint. The iPad keeps
// its own layout (RecordingsView). What it lists is `RecordingsTV` (pure, RecordingsTVTests).

nonisolated package enum RecordingsTV {
    /// The header's pills.
    package enum Filter: String, CaseIterable, Identifiable, Sendable {
        case all, sport, shows
        package var id: String { rawValue }
        package var title: String {
            switch self {
            case .all: "All"
            case .sport: "Sport"
            case .shows: "Shows"
            }
        }
    }

    /// Latest shows five recordings (three and two), the sixth cell is "All N recordings ›".
    package static let latestCount = 5

    /// Latest's rows: the whole shelf, the hero's recording included (1.4.2, TestFlight 1.4.1 item 12: the hero is a
    /// shortcut, not a replacement). Latest used to leave the hero's recording out, so three recordings showed two rows
    /// under "All 3 recordings".
    package static func latest(_ shelf: [Recording]) -> [Recording] { shelf }
    /// Coming up shows four schedules, then "All N scheduled ›".
    package static let comingUpCount = 4

    /// Latest's last row, "All N recordings ›"; 1.4.3 (item 22): none with nothing in the pill (Shows with no
    /// recordings was a blank Latest over "All 0 recordings ›"), where the pill's empty state stands instead.
    package static func allRecordingsTitle(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "All 1 recording" : "All \(count) recordings"
    }

    /// Coming up's last row, "All N scheduled ›"; 1.4.3 (item 22): none at 0, where the empty words are the row.
    package static func allScheduledTitle(_ count: Int) -> String? { count <= 0 ? nil : "All \(count) scheduled" }

    /// 1.4.3 (item 22): the words in the hero's place when the pill has no recording (as `PageWords.noRecordingsTitle`
    /// and its text); nil for All, whose empty page is the tab's own.
    package static func emptyTitle(_ filter: Filter) -> String? {
        switch filter {
        case .all: nil
        case .sport: "No sport recorded"
        case .shows: "No shows recorded"
        }
    }

    package static func emptyText(_ filter: Filter) -> String? {
        switch filter {
        case .all: nil
        case .sport: "Record a game from Sport. It shows here as soon as it starts."
        case .shows: "Record a programme from the TV Guide. It shows here as soon as it starts."
        }
    }

    /// The Sport game a recording is of: the one it links to (#345 `gameId`), else a loaded game whose two competitors
    /// are the title's two sides.
    package static func game(for item: Recording, in games: [SportsGame]) -> SportsGame? {
        if let id = item.gameId, let linked = games.first(where: { $0.id == id }) { return linked }
        guard let (a, b) = RecordingTeams.sides(item.title) else { return nil }
        return games.first { game in
            guard game.competitors.count == 2,
                  let first = game.competitors.first(where: { RecordingTeams.same($0.name, a) }),
                  let second = game.competitors.first(where: { RecordingTeams.same($0.name, b) }) else { return false }
            return first.id != second.id
        }
    }

    /// The league the row names (R53: "Premier League"), when the recording's game is known.
    package static func league(_ item: Recording, games: [SportsGame]) -> String? { game(for: item, in: games)?.league }

    /// Sport or a show: the server's sport metadata first (a game link, or a loaded game it is of); "A v B" in the
    /// title only as the fallback.
    package static func isSport(_ item: Recording, games: [SportsGame] = []) -> Bool {
        item.gameId != nil || game(for: item, in: games) != nil || RecordingTeams.sides(item.title) != nil
    }

    package static func filtered(_ items: [Recording], _ filter: Filter, games: [SportsGame] = []) -> [Recording] {
        switch filter {
        case .all: items
        case .sport: items.filter { isSport($0, games: games) }
        case .shows: items.filter { !isSport($0, games: games) }
        }
    }

    /// The tab with nothing recorded yet: whether the pills show, the pill in force, and Coming up through it.
    package struct EmptyPage: Equatable, Sendable {
        package let showsPills: Bool
        package let filter: Filter
        package let comingUp: [ScheduledRecording]
    }

    /// Codex round 1 (1.4.3 items 21, 22): with nothing recorded the tab dropped its pills and listed every schedule, so
    /// sport and shows scheduled could not be told apart, and removing the last recording brought a mixed Coming up back
    /// under Sport or Shows. With anything scheduled the pills stay and Coming up goes through the pill; with nothing,
    /// no pills and All.
    package static func emptyPage(comingUp items: [ScheduledRecording], filter: Filter, rules: [RecordingRule] = []) -> EmptyPage {
        guard !items.isEmpty else { return EmptyPage(showsPills: false, filter: .all, comingUp: []) }
        return EmptyPage(showsPills: true, filter: filter, comingUp: comingUp(items, filter, rules: rules))
    }

    /// The recording rules whose schedules are sport: one game (C-M `game`), every game of a team, a sport's.
    package static let sportRuleKinds: Set<String> = ["game", "team", "sport"]

    /// 1.4.3 (item 21): a Coming up schedule is sport by the same rule as a recording: the server's sport metadata first
    /// (a game link, a game waiting for its channel, or a sport rule that made it), "A v B" in the title only as the
    /// fallback.
    package static func isSport(_ item: ScheduledRecording, rules: [RecordingRule] = []) -> Bool {
        if item.game != nil || item.isWaitingForChannel { return true }
        if let id = item.rule_id, rules.contains(where: { $0.id == id && sportRuleKinds.contains($0.kind) }) { return true }
        return RecordingTeams.sides(item.title) != nil
    }

    /// 1.4.3 (item 21): Coming up through the same All / Sport / Shows pill as Latest. Before, Shows still listed the
    /// games (Arsenal v Bournemouth, Bulls v Rockets), and "All N scheduled" counted them.
    package static func comingUp(_ items: [ScheduledRecording], _ filter: Filter, rules: [RecordingRule] = []) -> [ScheduledRecording] {
        switch filter {
        case .all: items
        case .sport: items.filter { isSport($0, rules: rules) }
        case .shows: items.filter { !isSport($0, rules: rules) }
        }
    }

    /// The row's status column: its first line (strong) and its second (grey): the league when known (R53), else the
    /// channel.
    package static func status(_ item: Recording, progress: RecordingProgress, league: String? = nil, now: Date,
                       calendar: Calendar = .current) -> (String, String?) {
        let channel = league ?? item.channel_name
        let day = item.started.map { date(of: $0, now: now, calendar: calendar) }
        if item.status == "recording" { return (RecordingsHome.recordingWord, channel) }
        if item.isPreparingForPlayback { return ("Preparing", channel) }
        if progress.watched { return ("Watched", day) }
        return (day ?? channel ?? "Recorded", day == nil ? nil : channel)
    }

    /// "Today", "Yesterday", else "Fri 4 Dec".
    package static func date(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return GuideDayStrip.date(date, calendar: calendar)
    }

    /// The row's mark (N9: top-right): filled while it records and when not yet watched, half when partly watched,
    /// none once watched.
    package static func mark(_ item: Recording, progress: RecordingProgress) -> PigRecordingState? {
        if item.status == "recording" { return .recording }
        if progress.watched { return nil }
        return progress.fraction == nil ? .recorded : .partlyWatched
    }

    /// Latest's heading words: "1 recording now · 3 not watched".
    package static func latestSummary(_ items: [Recording], progress: (Recording) -> RecordingProgress) -> String? {
        let now = items.filter { $0.status == "recording" }.count
        let fresh = items.filter { $0.status != "recording" && !progress($0).watched }.count
        let parts = [now > 0 ? "\(now) recording now" : nil, fresh > 0 ? "\(fresh) not watched" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Coming up's heading words: "1 clash", "2 clashes".
    package static func clashSummary(_ items: [ScheduledRecording]) -> String? {
        let clashes = items.filter(RecordingsHome.clashes).count
        return clashes == 0 ? nil : clashes == 1 ? "1 clash" : "\(clashes) clashes"
    }

    /// A Coming up row's time: "7:30 pm" today, "Thu 7:30 pm" within the week, else "Sat 8 Nov 11:30 pm".
    package static func time(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone))
            .replacingOccurrences(of: "\u{202F}", with: " ")
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let day = RecordingsHome.day(date, now: now, calendar: calendar)
        // R53: the weekday for tomorrow too ("Thu 7:30 pm"), as every other day of the week.
        let weekday = calendar.shortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
        return "\(day == "Tomorrow" ? weekday : day) \(time)"
    }

    /// The banner's kicker, in sentence case: "Continue · Sun 6 Dec".
    package static func kicker(_ item: Recording, progress: RecordingProgress, now: Date, calendar: Calendar = .current) -> String {
        let lead = item.status == "recording" ? "Recording now" : progress.fraction != nil ? "Continue" : "Recorded"
        guard let started = item.started else { return lead }
        return "\(lead) · \(date(of: started, now: now, calendar: calendar))"
    }

    /// A team's monogram disc: its first three letters.
    package static func monogram(_ name: String) -> String {
        String(name.filter { $0.isLetter }.prefix(3)).uppercased()
    }
}

/// Sizes (R53TvRecordings, in points).
enum RecordingsTVMetrics {
    /// The banner's progress bar.
    static let bannerBar: CGFloat = 6
    /// Between the banner's lines, and above its buttons (their own top padding).
    static let bannerGap: CGFloat = PigSpacing.s
    /// Above and below the banner's content.
    static let bannerInset: CGFloat = PigSpacing.l

    /// The heights the banner's parts take (one line each; `bannerHeight` adds them up).
    struct BannerParts: Equatable {
        let kicker: CGFloat
        let title: CGFloat
        let meta: CGFloat
        let bar: CGFloat
        let buttons: CGFloat
        var total: CGFloat {
            // five rows (kicker, title, meta, bar, buttons) and four gaps between them, the buttons' own top padding, the
            // insets above and below
            2 * RecordingsTVMetrics.bannerInset + kicker + title + meta + bar + buttons + 5 * RecordingsTVMetrics.bannerGap
        }
    }

    /// One line of the system font at `size`, as SwiftUI lays it out (rounded up to the point).
    static func line(_ size: CGFloat, _ weight: UIFont.Weight) -> CGFloat {
        UIFont.systemFont(ofSize: size, weight: weight).lineHeight.rounded(.up)
    }

    static let bannerParts = BannerParts(
        kicker: line(PigType.secondary, .semibold), title: line(PigType.hero, .heavy), meta: line(PigType.body, .regular),
        bar: bannerBar,
        buttons: max(PigButtonType.tvMinHeight, line(PigButtonType.tvSize, .semibold) + 2 * PigSpacing.s))

    /// 1.6.2 (item 31, Mark 19:45Z): the hero's one exact height, the full banner's (with its bar, which item 28 always
    /// draws), for the banner, a pill with nothing in it and the tab's empty state alike, so moving between the Sport and
    /// Shows pills never moves the page. It was a 284 pt minimum the banner's content outgrew (and more with the bar),
    /// while the empty heroes stayed at 284.
    static let bannerHeight: CGFloat = bannerParts.total
    static let rowHeight: CGFloat = 116
    static let statusWidth: CGFloat = 196
    static let comingUpWidth: CGFloat = 570
    static let comingUpRowHeight: CGFloat = 84
    static let columnGap: CGFloat = 24
    /// A Latest row's space above and below its content.
    static let rowInset: CGFloat = PigSpacing.xs
    /// Between a game row's two team lines.
    static let discGap: CGFloat = PigSpacing.xs
    /// 1.3.1: a team disc is what the row leaves for two stacked discs and their gap (tvOS 49 pt); before, two 60 pt
    /// discs and the gap (126 pt) overflowed the 116 pt row, so the logos were cut off.
    static let disc: CGFloat = ((rowHeight - 2 * rowInset - discGap) / 2).rounded(.down)
}

extension View {
    /// Item 31: the Recordings hero's place, exactly `RecordingsTVMetrics.bannerHeight` tall whatever is in it (the
    /// banner, a pill with nothing in it, the tab's empty state).
    func recordingsHeroHeight(alignment: Alignment = .center) -> some View {
        frame(maxWidth: .infinity, minHeight: RecordingsTVMetrics.bannerHeight, maxHeight: RecordingsTVMetrics.bannerHeight,
              alignment: alignment)
    }
}

#if os(tvOS)
/// The banner hero: Continue (else the newest) over its art. 1.5.0 (R1): Watch · Watched · Details · Delete, one width,
/// words only; while it is still being made Watch from start · Watch from live · Details · Delete.
struct RecordingsTVBanner: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    let client: APIClient
    let canWatchFromStart: Bool
    /// R1, R4: from the start at once, or the Watch card on one partly watched (the page decides).
    let watch: () -> Void
    let watchFromStart: () -> Void
    let watchFromLive: () -> Void
    /// Watched / Unwatched (a recording marked watched leaves Continue, so the banner moves on to the next).
    let toggleWatched: () -> Void
    /// The recording's page (never lost: the banner's recording is not among Latest's rows).
    let details: () -> Void
    let delete: () -> Void
    @FocusState private var primaryFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous)
        VStack(alignment: .leading, spacing: RecordingsTVMetrics.bannerGap) {
            Text(RecordingsTV.kicker(item, progress: progress, now: Date()))
                .font(.system(size: PigType.secondary, weight: .semibold)).foregroundStyle(Color.pigText)
            Text(item.title).font(.system(size: PigType.hero, weight: .heavy)).lineLimit(1)
                .pigMinimumScale(0.7, size: PigType.hero)
            Text(RecordingsHome.meta(item, progress: progress)).font(.system(size: PigType.body)).pigFigures()
                .foregroundStyle(Color.pigText).lineLimit(1)
            // 1.6.2 (item 28): always there (empty, partly or fully watched), so Watched / Unwatched never moves the banner.
            PigProgressBar(fraction: progress.barFraction, height: RecordingsTVMetrics.bannerBar).frame(width: 640)
            PigOneWidthRow(spacing: PigSpacing.m) {
                if item.playLabel != nil {
                    Button(action: watch) { PigOneWidthLabel(RecordingActions.watch) }
                        .pigPrimaryButton().focused($primaryFocused)
                        .accessibilityLabel("Watch \(item.title)")
                        .accessibilityIdentifier("recordings.featured.play")
                    Button(action: toggleWatched) { PigOneWidthLabel(RecordingActions.watchedTitle(watched: progress.watched)) }
                        .pigSecondaryButton()
                        .accessibilityLabel(RecordingActions.watchedLabel(watched: progress.watched))
                        .accessibilityIdentifier("recordings.featured.watched")
                } else if canWatchFromStart {
                    Button(action: watchFromStart) { PigOneWidthLabel(RecordingActions.watchFromStart) }
                        .pigPrimaryButton().focused($primaryFocused)
                        .accessibilityIdentifier("recordings.featured.watchFromStart")
                    Button(action: watchFromLive) { PigOneWidthLabel(RecordingLiveEdge.title) }
                        .pigSecondaryButton()
                        .accessibilityIdentifier("recordings.featured.playFromLive")
                }
                Button(action: details) { PigOneWidthLabel("Details") }
                    .pigSecondaryButton()
                    .accessibilityLabel("Details of \(item.title)")
                    .accessibilityIdentifier("recordings.featured.details")
                Button(action: delete) { PigOneWidthLabel("Delete", colour: Color.pigDangerText) }
                    .pigSecondaryButton()
                    .accessibilityLabel("Delete \(item.title)")
                    .accessibilityIdentifier("recordings.featured.delete")
            }
            .padding(.top, RecordingsTVMetrics.bannerGap)
            .defaultFocus($primaryFocused, true)
        }
        .padding(.horizontal, PigSpacing.xl).padding(.vertical, RecordingsTVMetrics.bannerInset)
        .recordingsHeroHeight(alignment: .leading)
        .background {
            ZStack(alignment: .trailing) {
                Color.pigSurface
                RecordingArt(item: item, teams: teams, client: client, badge: RecordingsMetrics.featuredBadge)
                    .frame(width: 900)
                LinearGradient(stops: [.init(color: Color.pigSurface, location: 0.45), .init(color: Color.pigSurface.opacity(0), location: 0.85)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(shape)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(RecordingLabel.text(item, progress: progress))
        .accessibilityIdentifier("recordings.featured")
    }
}

/// A Latest row: the title (a game's two teams on two lines, each with its disc) left, the 196 pt status column right,
/// the mark top-right; a watched recording is dimmed.
struct RecordingsTVRow: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    var league: String? = nil
    /// A18: loads the teams' logos (the Sport cards' `SportBadge`, through the logo cache and the session).
    var client: APIClient? = nil
    let action: () -> Void

    var body: some View {
        let status = RecordingsTV.status(item, progress: progress, league: league, now: Date())
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                Group {
                    if let teams, teams.count == 2 {
                        VStack(alignment: .leading, spacing: RecordingsTVMetrics.discGap) {
                            ForEach(teams, id: \.name) { team in
                                HStack(spacing: PigSpacing.s) {
                                    // A18: the team's logo when the Sport data has one (before, the row only ever drew
                                    // the three-letter monogram, "ARI", whatever the team's logo); else the monogram disc.
                                    RecordingsTVTeamDisc(team: team, league: league ?? "", client: client)
                                    Text(team.name).lineLimit(1)
                                }
                            }
                        }
                    } else {
                        Text(item.title).lineLimit(2)
                    }
                }
                .font(.system(size: PigType.cardTitle, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Color.pigBorder).frame(width: 1, height: 60)
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(status.0).font(.system(size: PigType.cardTitle, weight: .semibold)).lineLimit(1)
                    if let second = status.1 {
                        Text(second).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
                .pigFigures()
                .frame(width: RecordingsTVMetrics.statusWidth - PigSpacing.m, alignment: .leading)
            }
            .padding(.horizontal, PigSpacing.l).padding(.vertical, RecordingsTVMetrics.rowInset)
            .frame(maxWidth: .infinity, minHeight: RecordingsTVMetrics.rowHeight, maxHeight: RecordingsTVMetrics.rowHeight)
            .opacity(progress.watched ? 0.55 : 1)
            .overlay(alignment: .topTrailing) {
                if let mark = RecordingsTV.mark(item, progress: progress) {
                    PigRecordingMark(state: mark).padding(PigSpacing.m).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: .clear))
        .accessibilityLabel(RecordingLabel.text(item, progress: progress))
        .accessibilityValue(RecordingsTV.mark(item, progress: progress)?.words ?? "")
        .accessibilityIdentifier("recordings.row")
    }
}

/// A18: a Latest row's team: its logo (`SportBadge`: the logo cache through the signed-in client, its three letters
/// while it loads or if it fails), else the three-letter monogram disc.
struct RecordingsTVTeamDisc: View {
    let team: RecordTeam
    let league: String
    let client: APIClient?

    var body: some View {
        if team.logo != nil {
            SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: RecordingsTVMetrics.disc,
                       monogram: RecordingsTV.monogram(team.name))
        } else {
            Text(RecordingsTV.monogram(team.name)).font(.system(size: PigType.caption, weight: .heavy)).lineLimit(1).fixedSize()
                .frame(width: RecordingsTVMetrics.disc, height: RecordingsTVMetrics.disc)
                .background(Color.pigRaised, in: Circle())
        }
    }
}

/// "All N recordings ›", "All N scheduled ›".
struct RecordingsTVAllRow: View {
    let title: String
    let height: CGFloat
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: PigType.cardTitle, weight: .semibold)).pigFigures()
                    .foregroundStyle(Color.pigSecondary)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: PigType.secondary, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: .clear))
        .accessibilityIdentifier(identifier)
    }
}

/// A section heading: "Latest  1 recording now · 3 not watched".
struct RecordingsTVHeading: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.m) {
            Text(title).font(.system(size: PigType.sectionTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary).pigFigures() }
        }
    }
}

/// 1.4.3 (item 22): the pill has no recording ("No shows recorded"): its words in the hero's place, as the tab's own
/// empty state (R53TvRecEmpty) and Sport's quiet note (N11); Latest is left out.
struct RecordingsTVFilterEmpty: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: PigSpacing.xs) {
            Text(title).font(.system(size: PigType.sectionTitle, weight: .bold))
            Text(text).font(.system(size: PigType.secondary)).foregroundStyle(Color.pigSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, PigSpacing.l)
        .recordingsHeroHeight()
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recordings.filterEmpty")
    }
}

/// Latest: five rows in two columns (three, then two and "All N recordings ›").
struct RecordingsTVLatest: View {
    let items: [Recording]
    let total: Int
    let summary: String?
    let progress: (Recording) -> RecordingProgress
    let teams: (Recording) -> [RecordTeam]?
    var league: (Recording) -> String? = { _ in nil }
    /// A18: for the teams' logos.
    var client: APIClient? = nil
    let open: (Recording) -> Void
    let openAll: () -> Void

    var body: some View {
        let shown = Array(items.prefix(RecordingsTV.latestCount))
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordingsTVHeading(title: "Latest", detail: summary)
            HStack(alignment: .top, spacing: RecordingsTVMetrics.columnGap) {
                column(Array(shown.prefix(3)), all: false)
                column(Array(shown.dropFirst(3)), all: true)
            }
        }
    }

    private func column(_ rows: [Recording], all: Bool) -> some View {
        let allTitle = all ? RecordingsTV.allRecordingsTitle(total) : nil
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                RecordingsTVRow(item: item, progress: progress(item), teams: teams(item), league: league(item), client: client) { open(item) }
                if index < rows.count - 1 || allTitle != nil { Rectangle().fill(Color.pigBorder).frame(height: 1) }
            }
            if let allTitle {
                RecordingsTVAllRow(title: allTitle, height: RecordingsTVMetrics.rowHeight, identifier: "recordings.all",
                                   action: openAll)
            }
        }
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .top)
        .focusSection()
    }
}

/// Coming up: the side column (84 pt rows, a ring top-right; a clash on the warning tint with the word "Clash").
struct RecordingsTVComingUp: View {
    let items: [ScheduledRecording]
    var empty = "Nothing scheduled"
    let open: () -> Void

    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordingsTVHeading(title: "Coming up", detail: RecordingsTV.clashSummary(items))
            VStack(spacing: 0) {
                if items.isEmpty {
                    // 1.4.3 (item 22): the empty words are the row (still the way to Scheduled), no "All 0 scheduled".
                    RecordingsTVAllRow(title: empty, height: RecordingsTVMetrics.comingUpRowHeight,
                                       identifier: "recordings.comingUp.all", action: open)
                        .accessibilityLabel("\(empty). All scheduled recordings")
                }
                ForEach(items.prefix(RecordingsTV.comingUpCount)) { item in
                    let clash = RecordingsHome.clashes(item)
                    Button(action: open) {
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            HStack(spacing: PigSpacing.s) {
                                Text(RecordingsTV.time(item.start, now: now)).fontWeight(.semibold).pigFigures()
                                if clash { Text("Clash").fontWeight(.semibold).foregroundStyle(Color.pigWarning) }
                                if item.isWaitingForChannel {
                                    Text(PendingGames.words).foregroundStyle(Color.pigSecondary).lineLimit(1)
                                }
                            }
                            .font(.system(size: PigType.cardTitle))
                            Text(item.title).font(.system(size: PigType.secondary)).lineLimit(1)
                        }
                        .padding(.horizontal, PigSpacing.l)
                        .frame(maxWidth: .infinity, minHeight: RecordingsTVMetrics.comingUpRowHeight, alignment: .leading)
                        .overlay(alignment: .topTrailing) {
                            if let mark = item.markState { PigRecordingMark(state: mark).padding(PigSpacing.m).accessibilityHidden(true) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row,
                                                       restingFill: clash ? Color.pigWarning.opacity(RecordingsMetrics.clashTint) : .clear))
                    .accessibilityLabel([item.title, RecordingsHome.chip(item, now: now), item.isWaitingForChannel ? PendingGames.words : nil]
                        .compactMap { $0 }.joined(separator: ", "))
                    .accessibilityIdentifier("recordings.comingUp.item")
                    Rectangle().fill(Color.pigBorder).frame(height: 1)
                }
                if let allTitle = RecordingsTV.allScheduledTitle(items.count) {
                    RecordingsTVAllRow(title: allTitle, height: RecordingsTVMetrics.comingUpRowHeight,
                                       identifier: "recordings.comingUp.all", action: open)
                        .accessibilityLabel("All scheduled recordings")
                }
            }
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
        .frame(width: RecordingsTVMetrics.comingUpWidth)
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.comingUp")
    }
}

/// "All N recordings": every recording (of the pill chosen) as Latest's rows, two columns.
struct RecordingsTVAllPage: View {
    let items: [Recording]
    let progress: (Recording) -> RecordingProgress
    let teams: (Recording) -> [RecordTeam]?
    var league: (Recording) -> String? = { _ in nil }
    /// A18: for the teams' logos.
    var client: APIClient? = nil
    let open: (Recording) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                Text("All recordings").font(.system(size: PigType.pageTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: RecordingsTVMetrics.columnGap),
                                    GridItem(.flexible())], spacing: PigSpacing.s) {
                    ForEach(items) { item in
                        RecordingsTVRow(item: item, progress: progress(item), teams: teams(item), league: league(item), client: client) { open(item) }
                            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, RecordingsMetrics.pagePadding).padding(.vertical, PigSpacing.l)
        }
        .pigPageBackdrop()
        .accessibilityIdentifier("recordings.allPage")
    }
}
#endif
