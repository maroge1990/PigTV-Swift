import SwiftUI

// 1.11.0 (iPad parity, SPEC-1.11.0 R1-R7; board S4RecordingsAgreed): the iPad Recordings tab. No banner (R1): a full-width
// Continue row of the part-watched recordings, newest first, then Latest and Coming up. Every row is the Apple TV's
// recording row (R2: 116 high, two teams with their logos for a game, the status column, the mark top-right); a
// Continue card is as wide as a Latest column and has the rose progress bar along its foot. Landscape is three equal
// columns (Continue across all three, Latest in the first two, Coming up in the third, level with Latest and ending on
// its line); portrait is two (Continue's two newest, Latest, then Coming up under it). "All N recordings ›" and "All N
// scheduled ›" are the Sport pages' rose link (R4). A row opens the recording card, "All N scheduled ›" the Scheduled
// card, both centred (A2). What it lists and where it goes is pure (`RecordingsPad`, `RecordingsPadLayout`;
// RecordingsPadTests).

nonisolated enum RecordingsPad {
    static let continueTitle = "Continue"
    static let latestTitle = "Latest"
    static let comingUpTitle = "Coming up"

    /// R1: the part-watched recordings, newest first (a recording is part-watched while it has a resume point and is not
    /// marked watched, so Watched and Unwatched both take it out: R5).
    static func continueRow(_ shelf: [Recording], progress: (Recording) -> RecordingProgress) -> [Recording] {
        RecordingsRows.continueWatching(shelf, progress: progress)
    }

    /// Latest: the rest of the shelf in its order (recording now first, then newest), so a recording leaving Continue is
    /// back in its place by date (R5).
    static func latest(_ shelf: [Recording], continuing: [Recording]) -> [Recording] {
        let ids = Set(continuing.map(\.id))
        return shelf.filter { !ids.contains($0.id) }
    }

    /// Also fix: the provider's live prefix is not part of a programme's name (Scheduled, Coming up); never an empty
    /// title.
    static func title(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("live:") {
            let rest = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? raw : rest
        }
        // A rule's name quotes the programme's (Series: the prefix, then the name).
        if let range = trimmed.range(of: ": live: ", options: .caseInsensitive) {
            return trimmed.replacingCharacters(in: range, with: ": ")
        }
        return raw
    }

    /// R6: the recording card's Download button, words only.
    static func downloadTitle(_ state: RecordingDownload.State?, progress: String? = nil) -> String {
        switch state {
        case nil: "Download"
        case .preparing, .downloading: progress ?? "Downloading"
        case .failed: "Download again"
        case .done: "Downloaded"
        }
    }

    /// R4: "All 12 recordings", "All 1 recording" (the link adds its "›").
    static func allRecordings(_ count: Int) -> String? { RecordingsTV.allRecordingsTitle(count) }
    static func allScheduled(_ count: Int) -> String? { RecordingsTV.allScheduledTitle(count) }
}

/// R3: where the page's parts go, in the window's points (A3: the content starts at y 100 (1.11.1 R1; 80 before) under the tab line).
nonisolated struct RecordingsPadLayout: Equatable, Sendable {
    /// R2: the Apple TV's recording row.
    static let rowHeight: Double = 116
    /// Coming up's row at its own height (a full docket's rows grow to end on Latest's line).
    static let comingUpRow: Double = 84
    /// Between the rows of a column.
    static let divider: Double = 1
    static let columnGap: Double = 16
    /// A6: a section's label and the gap under it.
    static let heading: Double = labelHeight + PadMetrics.labelBelow
    static let labelHeight: Double = 16
    /// A6: above a section's label.
    static let sectionGap: Double = PadMetrics.labelAbove
    /// R4: the link line, 8 under its section.
    static let linkHeight: Double = 20
    static let linkGap: Double = PadMetrics.gap
    /// Portrait: Coming up's most rows (two columns of two).
    static let portraitComingUp = 4

    let metrics: PadMetrics
    let landscape: Bool
    /// One column's width: a Continue card's, a Latest column's and Coming up's alike.
    let columnWidth: Double
    let continueSlots: Int
    let continueShown: Int
    let continueTop: Double
    let latestTop: Double
    /// Rows in each of Latest's two columns, and the recordings they hold.
    let latestRows: Int
    let latestShown: Int
    let latestHeight: Double
    let comingUpTop: Double
    let comingUpColumns: Int
    let comingUpShown: Int
    let comingUpRowHeight: Double
    /// Where the page ends: the margin, or above a tab bar at the foot (iPadOS 17) when the bottom safe area is deeper.
    let pageBottom: Double
    /// The empty words' height when there are no recordings (portrait leaves Coming up's block under them).
    let emptyHeight: Double

    var latestBottom: Double { latestTop + latestHeight }
    /// Coming up's rows (one for its empty words when nothing is scheduled).
    var comingUpRows: Int {
        let rows = (comingUpShown + comingUpColumns - 1) / comingUpColumns
        return max(1, rows)
    }
    var comingUpHeight: Double {
        Double(comingUpRows) * comingUpRowHeight + Double(comingUpRows - 1) * Self.divider
    }
    var comingUpBottom: Double { comingUpTop + comingUpHeight }

    /// `notice`: a slim notice's height above the page (a failed refresh), which moves everything under it down.
    static func make(width: Double, height: Double, continuing: Int, latest: Int, comingUp: Int,
                     notice: Double = 0, total: Int? = nil, bottomInset: Double = 0) -> RecordingsPadLayout {
        let metrics = PadMetrics(width: width, height: height)
        let landscape = metrics.landscape
        let columns = landscape ? 3 : 2
        let columnWidth = (metrics.contentWidth - columnGap * Double(columns - 1)) / Double(columns)
        let continueSlots = landscape ? 3 : 2
        let continueShown = min(max(0, continuing), continueSlots)
        let continueTop = PadMetrics.contentTop + notice + heading
        let latestHeadingTop = continueShown > 0 ? continueTop + rowHeight + sectionGap : PadMetrics.contentTop + notice
        let latestTop = latestHeadingTop + heading
        // Codex r2: a bottom tab bar (iPadOS 17) is kept clear; a home indicator inset under the margin changes nothing.
        let bottom = height - (bottomInset > metrics.margin ? bottomInset + PadMetrics.gap : metrics.margin)
        // Codex r2: "All N recordings ›" shows whenever there are recordings, Latest empty (all part-watched) included.
        let showsAll = (total ?? latest) > 0

        // Portrait: Coming up's block under Latest is kept clear first.
        let portraitRows = max(1, (min(max(0, comingUp), portraitComingUp) + 1) / 2)
        let comingUpBlock = landscape ? 0
            : sectionGap + heading + Double(portraitRows) * comingUpRow + Double(portraitRows - 1) * divider + linkGap + linkHeight
        let room = bottom - latestTop - linkGap - linkHeight - comingUpBlock
        let fit = max(1, Int(((room + divider) / (rowHeight + divider)).rounded(.down)))
        let needed = (max(0, latest) + 1) / 2
        let latestRows = latest <= 0 ? 0 : min(fit, needed)
        let latestShown = min(max(0, latest), latestRows * 2)
        let latestHeight = latestRows == 0 ? 0 : Double(latestRows) * rowHeight + Double(latestRows - 1) * divider

        let comingUpTop: Double
        let comingUpShown: Int
        var comingUpRowHeight = comingUpRow
        if landscape {
            comingUpTop = latestTop
            if latestHeight >= comingUpRow {
                // R3: as many 84 pt rows as Latest's height holds; on a full docket they share its height exactly.
                let capacity = max(1, Int(((latestHeight + divider) / (comingUpRow + divider)).rounded(.down)))
                comingUpShown = min(max(0, comingUp), capacity)
                if comingUp >= capacity {
                    comingUpRowHeight = (latestHeight - Double(capacity - 1) * divider) / Double(capacity)
                }
            } else {
                comingUpShown = min(max(0, comingUp), portraitComingUp)
            }
        } else {
            comingUpTop = latestTop + latestHeight + (showsAll ? linkGap + linkHeight + sectionGap : 0) + heading
            comingUpShown = min(max(0, comingUp), portraitComingUp)
        }
        return RecordingsPadLayout(metrics: metrics, landscape: landscape, columnWidth: columnWidth,
                                   continueSlots: continueSlots, continueShown: continueShown, continueTop: continueTop,
                                   latestTop: latestTop, latestRows: latestRows, latestShown: latestShown,
                                   latestHeight: latestHeight, comingUpTop: comingUpTop,
                                   comingUpColumns: landscape ? 1 : 2, comingUpShown: comingUpShown,
                                   comingUpRowHeight: comingUpRowHeight, pageBottom: bottom,
                                   emptyHeight: max(0, bottom - PadMetrics.contentTop - notice - comingUpBlock))
    }
}

#if os(iOS)
/// The page's type (A6: the smallest 12, labels 14).
private enum RecordingsPadType {
    static let label: Font = .system(size: PigPadType.label, weight: .bold)
    static let name: Font = .system(size: PigPadType.rowTitle, weight: .semibold)
    static let status: Font = .system(size: PigPadType.rowTitle, weight: .semibold)
    static let second: Font = .system(size: PigPadType.meta)
    static let disc: CGFloat = ((RecordingsPadLayout.rowHeight - 2 * PigSpacing.s - PigSpacing.xs) / 2).rounded(.down)
    static let statusWidth: CGFloat = 150
    static let bar: CGFloat = 4
}

/// What the page shows (RecordingsView decides; this view only draws).
struct RecordingsPadPage: View {
    let state: PageState
    let continuing: [Recording]
    let latest: [Recording]
    let total: Int
    let comingUp: [ScheduledRecording]
    let comingUpEmpty: String
    let progress: (Recording) -> RecordingProgress
    let teams: (Recording) -> [RecordTeam]?
    let league: (Recording) -> String?
    let client: APIClient
    /// Downloads on this device (R4's link style, top-right on Continue's or Latest's label line).
    let showsDownloads: Bool
    let open: (Recording) -> Void
    let openAll: () -> Void
    let openScheduled: () -> Void
    let openDownloads: () -> Void
    let openGuide: () -> Void
    let retry: () async -> Void
    var schedule: RefreshSchedule? = nil
    /// Codex r2: a failed delete or cancel (or another action's words), on the page under the tab line.
    var message: String? = nil

    var body: some View {
        GeometryReader { outer in
            GeometryReader { proxy in
                page(size: proxy.size, bottomInset: outer.safeAreaInsets.bottom)
            }
            // A3: the page lays itself out in the window's points; the tab bar floats over its top.
            .ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.pad")
    }

    @ViewBuilder
    private func page(size: CGSize, bottomInset: Double) -> some View {
        // Codex r2 check: a failed action shows under the stale notice too (each takes a 44 pt line).
        let staleLine: Double = state.isStale ? 44 : 0
        let notice: Double = staleLine + (message != nil ? 44 : 0)
        let layout = RecordingsPadLayout.make(width: size.width, height: size.height, continuing: continuing.count,
                                              latest: latest.count, comingUp: comingUp.count, notice: notice,
                                              total: total, bottomInset: bottomInset)
        ZStack(alignment: .topLeading) {
            switch state {
            case .loading:
                RecordingsPlaceholder().padding(.top, PadMetrics.contentTop)
            case .failed(let failure):
                PigErrorState(failure: failure, retry: retry, identifier: "recordings.error", schedule: schedule)
                    .pigStateFillsPage()
                    .padding(.top, PadMetrics.contentTop)
            case .empty, .emptyStale:
                // Codex r1 (low): Coming up keeps its own place: column three in landscape, the full width upright.
                // Codex r2 (high): the empty words take only the room Coming up leaves, so Scheduled stays on screen:
                // beside them in column three in landscape, under them upright.
                let empty = RecordingsEmpty(openGuide: openGuide)
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(layout.emptyHeight))
                if layout.landscape {
                    HStack(alignment: .top, spacing: CGFloat(RecordingsPadLayout.columnGap)) {
                        empty
                        comingUpSection(layout: layout).frame(width: CGFloat(layout.columnWidth), alignment: .topLeading)
                    }
                    .frame(width: CGFloat(layout.metrics.contentWidth))
                    .padding(.top, PadMetrics.contentTop + notice)
                } else {
                    VStack(alignment: .leading, spacing: CGFloat(RecordingsPadLayout.sectionGap)) {
                        empty
                        comingUpSection(layout: layout)
                    }
                    .frame(width: CGFloat(layout.metrics.contentWidth))
                    .padding(.top, PadMetrics.contentTop + notice)
                }
            case .content, .stale:
                content(layout: layout)
            }
        }
        .overlay(alignment: .topLeading) {
            if let message {
                Text(message).font(RecordingsPadType.second).foregroundStyle(Color.pigSecondary)
                    .lineLimit(2)
                    .frame(width: CGFloat(layout.metrics.contentWidth) - 160, height: 44, alignment: .leading)
                    .offset(y: CGFloat(PadMetrics.contentTop + staleLine))
                    .accessibilityIdentifier("recordings.message")
            }
        }
        .overlay(alignment: .topTrailing) {
            // Codex r1 (medium): Downloads in one place in every state (loading, failed, empty, content), so the files on
            // this device are always reachable from Recordings.
            if showsDownloads { downloadsLink.offset(y: CGFloat(PadMetrics.contentTop + notice) - 12) }
        }
        .padding(.horizontal, layout.metrics.margin)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private var downloadsLink: some View {
        Button(action: openDownloads) {
            Text("Downloads ›").font(.system(size: CGFloat(PadMetrics.linkSize), weight: .semibold))
                .foregroundStyle(Color.pigAccentText)
                .frame(minHeight: CGFloat(PadMetrics.minTarget))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("recordings.downloads")
    }

    @ViewBuilder
    private func content(layout: RecordingsPadLayout) -> some View {
        let width = CGFloat(layout.columnWidth)
        let gap = CGFloat(RecordingsPadLayout.columnGap)
        ZStack(alignment: .topLeading) {
            if state.isStale {
                PigStaleNotice(since: state.staleSince, retry: retry, identifier: "recordings.stale")
                    .frame(height: 44)
                    .offset(y: PadMetrics.contentTop)
            }
            if layout.continueShown > 0 {
                heading(RecordingsPad.continueTitle, width: layout.metrics.contentWidth)
                    .offset(y: layout.continueTop - RecordingsPadLayout.heading)
                HStack(spacing: gap) {
                    ForEach(continuing.prefix(layout.continueShown)) { item in
                        row(item, bar: true)
                            .frame(width: width)
                            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("recordings.continue")
                .offset(y: layout.continueTop)
            }
            heading(RecordingsPad.latestTitle,
                    width: layout.landscape ? 2 * layout.columnWidth + RecordingsPadLayout.columnGap : layout.metrics.contentWidth)
                .offset(y: layout.latestTop - RecordingsPadLayout.heading)
            latestColumns(layout: layout)
                .offset(y: layout.latestTop)
            if let all = RecordingsPad.allRecordings(total) {
                SportPadAllLink(text: all, identifier: "recordings.all", action: openAll)
                    .frame(width: layout.landscape ? 2 * width + gap : CGFloat(layout.metrics.contentWidth))
                    .offset(y: layout.latestBottom + RecordingsPadLayout.linkGap)
            }
            comingUpSection(layout: layout)
                .frame(width: layout.landscape ? width : CGFloat(layout.metrics.contentWidth), alignment: .topLeading)
                .offset(x: layout.landscape ? 2 * (width + gap) : 0, y: layout.comingUpTop - RecordingsPadLayout.heading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func heading(_ title: String, width: Double) -> some View {
        HStack {
            Text(title).font(RecordingsPadType.label).foregroundStyle(Color.pigText).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(width: CGFloat(width), height: CGFloat(RecordingsPadLayout.heading - PadMetrics.labelBelow), alignment: .leading)
    }

    @ViewBuilder
    private func latestColumns(layout: RecordingsPadLayout) -> some View {
        let shown = Array(latest.prefix(layout.latestShown))
        let rows = layout.latestRows
        HStack(alignment: .top, spacing: CGFloat(RecordingsPadLayout.columnGap)) {
            column(Array(shown.prefix(rows)))
            column(Array(shown.dropFirst(rows)))
        }
        .frame(width: CGFloat(layout.landscape ? 2 * layout.columnWidth + RecordingsPadLayout.columnGap : layout.metrics.contentWidth),
               alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.latest")
    }

    @ViewBuilder
    private func column(_ items: [Recording]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, bar: false)
                if index < items.count - 1 { Rectangle().fill(Color.pigBorder).frame(height: CGFloat(RecordingsPadLayout.divider)) }
            }
        }
        .background(items.isEmpty ? Color.clear : Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func row(_ item: Recording, bar: Bool) -> some View {
        RecordingsPadRow(item: item, progress: progress(item), teams: teams(item), league: league(item), client: client,
                         showsBar: bar) { open(item) }
    }

    @ViewBuilder
    private func comingUpSection(layout: RecordingsPadLayout) -> some View {
        let shown = Array(comingUp.prefix(layout.comingUpShown))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: PigSpacing.s) {
                Text(RecordingsPad.comingUpTitle).font(RecordingsPadType.label).foregroundStyle(Color.pigText)
                    .accessibilityAddTraits(.isHeader)
                if let clashes = RecordingsTV.clashSummary(comingUp) {
                    Text(clashes).font(RecordingsPadType.label).foregroundStyle(Color.pigWarning)
                }
            }
            .frame(height: CGFloat(RecordingsPadLayout.heading - PadMetrics.labelBelow), alignment: .leading)
            .padding(.bottom, CGFloat(PadMetrics.labelBelow))
            if shown.isEmpty {
                Button(action: openScheduled) {
                    Text(comingUpEmpty).font(RecordingsPadType.second).foregroundStyle(Color.pigSecondary)
                        .padding(.horizontal, PigSpacing.m)
                        .frame(maxWidth: .infinity, minHeight: CGFloat(RecordingsPadLayout.comingUpRow), alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .accessibilityIdentifier("recordings.comingUp.empty")
            } else {
                let columns = layout.comingUpColumns
                let perColumn = (shown.count + columns - 1) / columns
                HStack(alignment: .top, spacing: CGFloat(RecordingsPadLayout.columnGap)) {
                    ForEach(0..<columns, id: \.self) { index in
                        let part = Array(shown.dropFirst(index * perColumn).prefix(perColumn))
                        VStack(spacing: 0) {
                            ForEach(Array(part.enumerated()), id: \.element.id) { offset, item in
                                RecordingsPadComingUpRow(item: item, height: layout.comingUpRowHeight, action: openScheduled)
                                if offset < part.count - 1 {
                                    Rectangle().fill(Color.pigBorder).frame(height: CGFloat(RecordingsPadLayout.divider))
                                }
                            }
                        }
                        .background(part.isEmpty ? Color.clear : Color.pigSurface,
                                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            if let all = RecordingsPad.allScheduled(comingUp.count) {
                SportPadAllLink(text: all, identifier: "recordings.comingUp.all", action: openScheduled)
                    .padding(.top, CGFloat(RecordingsPadLayout.linkGap))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recordings.comingUp")
    }
}

/// R2: the Apple TV's recording row at the iPad's size: a game's two teams (logo and name each), else the title on one or
/// two lines; the status column (Recording in red, Preparing, Watched or the date, with the league or channel under
/// it); the mark top-right; Continue's rose progress bar along the foot.
struct RecordingsPadRow: View {
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    var league: String? = nil
    var client: APIClient? = nil
    var showsBar = false
    let action: () -> Void

    var body: some View {
        let status = RecordingsTV.status(item, progress: progress, league: league, now: Date())
        let recording = item.status == "recording"
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                Group {
                    if let teams, teams.count == 2 {
                        VStack(alignment: .leading, spacing: PigSpacing.xs) {
                            ForEach(Array(teams.enumerated()), id: \.offset) { _, team in
                                HStack(spacing: PigSpacing.s) {
                                    RecordingsPadTeamBadge(team: team, league: league ?? "", client: client)
                                    Text(team.name).lineLimit(1)
                                }
                            }
                        }
                    } else {
                        Text(item.title).lineLimit(2)
                    }
                }
                .font(RecordingsPadType.name)
                .foregroundStyle(Color.pigText)
                .frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(Color.pigBorder).frame(width: 1, height: 56)
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(status.0).font(RecordingsPadType.status).lineLimit(1)
                        .foregroundStyle(recording ? Color.pigLiveText : Color.pigText)
                    if let second = status.1 {
                        Text(second).font(RecordingsPadType.second).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
                .pigFigures()
                .frame(width: RecordingsPadType.statusWidth, alignment: .leading)
            }
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: CGFloat(RecordingsPadLayout.rowHeight),
                   maxHeight: CGFloat(RecordingsPadLayout.rowHeight))
            .opacity(progress.watched ? 0.55 : 1)
            .overlay(alignment: .topTrailing) {
                if let mark = RecordingsTV.mark(item, progress: progress) {
                    PigRecordingMark(state: mark).padding(PigSpacing.s).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if showsBar {
                    PigProgressBar(fraction: progress.barFraction, height: RecordingsPadType.bar)
                        .padding(.horizontal, PigSpacing.m).padding(.bottom, PigSpacing.xs)
                        .accessibilityIdentifier("recordings.row.bar")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(RecordingLabel.text(item, progress: progress))
        .accessibilityValue(RecordingsTV.mark(item, progress: progress)?.words ?? "")
        .accessibilityIdentifier("recordings.row")
    }
}

/// Also fix: a game's team always draws its logo (`SportBadge`, through the logo cache; its letters only while the logo
/// loads or when the team has none), beside its name: never two grey one-letter discs.
private struct RecordingsPadTeamBadge: View {
    let team: RecordTeam
    let league: String
    let client: APIClient?

    var body: some View {
        SportBadge(name: team.name, logo: team.logo, league: league, client: client, size: RecordingsPadType.disc,
                   monogram: RecordingsTV.monogram(team.name))
            .frame(width: RecordingsPadType.disc, height: RecordingsPadType.disc)
    }
}

/// A Coming up row: the time (with "Clash"), the title under it (the provider's live prefix dropped), the ring top-right.
private struct RecordingsPadComingUpRow: View {
    let item: ScheduledRecording
    let height: Double
    let action: () -> Void

    var body: some View {
        let now = Date()
        let clash = RecordingsHome.clashes(item)
        Button(action: action) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.s) {
                    Text(RecordingsTV.time(item.start, now: now)).font(RecordingsPadType.status).pigFigures()
                    if clash { Text("Clash").font(RecordingsPadType.status).foregroundStyle(Color.pigWarning) }
                    if item.isWaitingForChannel {
                        Text(PendingGames.words).font(RecordingsPadType.second).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                }
                Text(RecordingsPad.title(item.title)).font(RecordingsPadType.second).foregroundStyle(Color.pigText).lineLimit(1)
            }
            .foregroundStyle(Color.pigText)
            .padding(.horizontal, PigSpacing.m)
            .frame(maxWidth: .infinity, minHeight: CGFloat(height), maxHeight: CGFloat(height), alignment: .leading)
            .overlay(alignment: .topTrailing) {
                if let mark = item.markState { PigRecordingMark(state: mark).padding(PigSpacing.s).accessibilityHidden(true) }
            }
            .background(clash ? Color.pigWarning.opacity(RecordingsMetrics.clashTint) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([RecordingsPad.title(item.title), RecordingsHome.chip(item, now: now),
                             item.isWaitingForChannel ? PendingGames.words : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("recordings.comingUp.item")
    }
}

/// A ScrollView exactly as tall as its content, up to `cap` (R7: a card hugs its content and scrolls inside only past its
/// cap).
struct PadHugScroll<Content: View>: View {
    let cap: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: max(1, min(height, cap)))
    }
}

/// R6: the recording card (A2, centred): the art, what it is, the progress bar, and Watch · Watched · Download · Delete,
/// one width, words only (while it is being made: Watch from start · Watch from live · Delete). Watch on one part-watched
/// asks Resume / Start again (the page does, once the card has gone). Delete is in the normal text colour (red is for live
/// and Recording only).
struct RecordingPadCard: View {
    let model: BrowseModel
    let item: Recording
    let progress: RecordingProgress
    let teams: [RecordTeam]?
    let league: String?
    let watch: () -> Void
    let watchFromStart: () -> Void
    let watchFromLive: () -> Void
    let delete: () -> Void
    /// 1.17.0 (Q4): Remove download acts at once with Undo (the page closes the card first, so the toast is on screen).
    let removeDownload: (RecordingDownload) -> Void

    private var downloads: RecordingDownloads { .shared }
    /// 1.17.0 (Codex R2 high): Delete of one still recording asks "Stop and delete …?" first.
    @State private var askingStop = false

    var body: some View {
        let status = RecordingsTV.status(item, progress: progress, league: league, now: Date())
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            art
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.s) {
                    if item.status == "recording" { PigRecordingMark(state: .recording).accessibilityHidden(true) }
                    Text([status.0, status.1].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: PigPadType.label, weight: .semibold)).pigFigures()
                        .foregroundStyle(item.status == "recording" ? Color.pigLiveText : Color.pigSecondary)
                }
                .accessibilityIdentifier("recording.card.status")
                Text(item.title).font(.system(size: PigPadType.heading, weight: .bold)).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(RecordingsHome.meta(item, progress: progress)).font(.system(size: PigPadType.table)).pigFigures()
                    .foregroundStyle(Color.pigSecondary).lineLimit(1)
                PigProgressBar(fraction: progress.barFraction, height: 6)
                    .padding(.top, PigSpacing.xs)
            }
            buttons
            messages
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.card")
    }

    /// Also fix: a game shows both teams, each its logo (its league's coloured disc and three letters while the logo loads
    /// or when there is none) over its name: never two grey one-letter discs.
    @ViewBuilder
    private var art: some View {
        if let teams, teams.count == 2 {
            ZStack {
                Color.pigRaised
                HStack(alignment: .center, spacing: PigSpacing.l) {
                    team(teams[0])
                    Text("v").font(.system(size: PigPadType.heading, weight: .heavy)).foregroundStyle(Color.pigSecondary)
                    team(teams[1])
                }
                .padding(.horizontal, PigSpacing.l)
            }
            .accessibilityIdentifier("recording.card.teams")
        } else {
            RecordingArt(item: item, teams: nil, client: model.client, badge: RecordingsMetrics.cardBadge)
        }
    }

    private func team(_ team: RecordTeam) -> some View {
        VStack(spacing: PigSpacing.s) {
            SportBadge(name: team.name, logo: team.logo, league: league ?? "", client: model.client, size: 96,
                       monogram: RecordingsTV.monogram(team.name))
            Text(team.name).font(.system(size: PigPadType.table, weight: .semibold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var buttons: some View {
        PigOneWidthRow(spacing: PigSpacing.s) {
            if item.playLabel != nil {
                Button(action: watch) { PigOneWidthLabel(RecordingActions.watch) }
                    .pigPrimaryButton()
                    .accessibilityLabel("Watch \(item.title)")
                    .accessibilityIdentifier("recording.card.watch")
                Button { Task { await model.toggleWatched(item) } } label: {
                    PigOneWidthLabel(RecordingActions.watchedTitle(watched: progress.watched))
                }
                .pigSecondaryButton()
                .accessibilityLabel(RecordingActions.watchedLabel(watched: progress.watched))
                .accessibilityIdentifier("recording.card.watched")
                if RecordingDownloadRules.canDownload(item) { downloadButton }
            } else if item.canWatchFromStart {
                Button(action: watchFromStart) { PigOneWidthLabel(RecordingActions.watchFromStart) }
                    .pigPrimaryButton()
                    .accessibilityIdentifier("recording.card.watchFromStart")
                Button(action: watchFromLive) { PigOneWidthLabel(RecordingLiveEdge.title) }
                    .pigSecondaryButton()
                    .accessibilityIdentifier("recording.card.watchFromLive")
            }
            Button { if item.status == "recording" { askingStop = true } else { delete() } } label: { PigOneWidthLabel("Delete") }
                .pigSecondaryButton()
                .disabled(model.mutationBusy)
                .accessibilityLabel("Delete \(item.title)")
                .accessibilityIdentifier("recording.card.delete")
                .confirmationDialog(RecordedRules.stopAndDeleteTitle(.init(id: "r:\(item.id)", kind: .single, parts: [item])),
                                    isPresented: $askingStop, titleVisibility: .visible) {
                    Button(RecordedRules.stopAndDelete, role: .destructive, action: delete)
                        .accessibilityIdentifier("recording.card.stopAndDelete")
                } message: {
                    Text(RecordedRules.stopAndDeleteMessage(.init(id: "r:\(item.id)", kind: .single, parts: [item])))
                }
        }
        .lineLimit(1)
        .padding(.top, PigSpacing.xs)
    }

    @ViewBuilder
    private var downloadButton: some View {
        let download = downloads.item(item, client: model.client)
        let title = RecordingsPad.downloadTitle(download?.state, progress: RecordingDownloadsText.progress(download))
        Button {
            switch download?.state {
            case nil, .failed: downloads.download(item, client: model.client)
            case .preparing, .downloading: if let download { downloads.remove(download) }
            // 1.17.0 (Q4): no "Remove the download?" question: removed at once, with Undo.
            case .done: if let download { removeDownload(download) }
            }
        } label: { PigOneWidthLabel(download?.state == .done ? RecordedRules.removeDownload : title) }
        .pigSecondaryButton()
        .disabled(download == nil && downloads.manifestUnreadable)
        .accessibilityLabel(download?.state == .downloading || download?.state == .preparing ? "Stop downloading"
                            : download?.state == .done ? RecordedRules.removeDownload : title)
        .accessibilityIdentifier("recording.card.download")
    }

    @ViewBuilder
    private var messages: some View {
        if let download = downloads.item(item, client: model.client), download.state == .failed {
            Text(RecordingDownloadRules.status(download)).font(.system(size: PigPadType.meta)).foregroundStyle(Color.pigSecondary)
                .accessibilityIdentifier("recording.download.problem")
        }
        if let error = model.actionError {
            Text(error).font(.system(size: PigPadType.meta)).foregroundStyle(Color.pigSecondary)
        }
    }
}

/// R4: "All N recordings ›": every recording as the page's rows, two columns, in a card that scrolls inside.
struct RecordingsPadAllList: View {
    let items: [Recording]
    let progress: (Recording) -> RecordingProgress
    let teams: (Recording) -> [RecordTeam]?
    let league: (Recording) -> String?
    let client: APIClient
    let open: (Recording) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            Text("All recordings").font(.system(size: PigPadType.heading, weight: .bold)).accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: CGFloat(RecordingsPadLayout.columnGap)), GridItem(.flexible())],
                          spacing: CGFloat(PadMetrics.gap)) {
                    ForEach(items) { item in
                        RecordingsPadRow(item: item, progress: progress(item), teams: teams(item), league: league(item),
                                         client: client, showsBar: progress(item).fraction != nil) { open(item) }
                            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                    }
                }
            }
        }
        .accessibilityIdentifier("recordings.allPage")
    }
}
#endif
