import SwiftUI
import UIKit
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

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
                                if clash { Text("Clash").fontWeight(.semibold).foregroundStyle(Color.pigWarningText) }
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
