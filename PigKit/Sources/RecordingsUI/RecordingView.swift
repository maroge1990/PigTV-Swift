import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

// D-44 batch 5 (Apple 121, R5-View-*): View recording, pushed on the Recordings tab's stack (and hosted by the app's
// presentation layer). Full-width art (a game's two teams' badges, else the programme's artwork or the channel's logo),
// the state as a pill, then an info bar: the eyebrow (day · time · channel), the title, where it was left, the actions
// (1.5.0, R2: Watch · Watched · Delete on the TV; Watch from start while it records; no Find breaks) and the facts the feeds give (length and size,
// channel, a partial recording). No score: a recording never shows one (#192).

private enum ViewMetrics {
    #if os(tvOS)
    static let artShare: CGFloat = 0.6
    static let badge: CGFloat = 300
    static let padding = EdgeInsets(top: 36, leading: 96, bottom: 48, trailing: 96)
    static let factsWidth: CGFloat = 560
    static let eyebrow: Font = .system(size: PigType.caption, weight: .bold)
    static let title: Font = .system(size: PigType.hero, weight: .heavy)
    static let detail: Font = .system(size: PigType.secondary)
    static let fact: Font = .system(size: PigType.secondary)
    static let pill: Font = .system(size: PigType.secondary, weight: .bold)
    static let barWidth: CGFloat = 640
    static let pillTop: CGFloat = 40
    #else
    static let artShare: CGFloat = 0.55
    static let badge: CGFloat = 200
    static let padding = EdgeInsets(top: 22, leading: 28, bottom: 24, trailing: 28)
    static let factsWidth: CGFloat = 320
    static let eyebrow: Font = .caption.weight(.bold)
    static let title: Font = .title.weight(.heavy)
    static let detail: Font = .footnote
    static let fact: Font = .subheadline
    static let pill: Font = .footnote.weight(.bold)
    static let barWidth: CGFloat = .infinity
    static let pillTop: CGFloat = 56
    #endif
    static let phoneArtHeight: CGFloat = 300
    /// Round 53: the TV banner, y 60–400 from x 80.
    static let tvBannerHeight: CGFloat = 340
    static let tvEdge: CGFloat = 80
    static let tvTop: CGFloat = 60
    static let phoneBadge: CGFloat = 120
}

/// A game's art in the TV banner: the two teams in the art's own frame, at the banner's trailing end. They stand clear of
/// the wash that fades the art into the card and of the title (they were under both, the first one hardly readable in
/// light). All of it is measured from the trailing edge, so it holds at any banner width.
nonisolated enum RecordingBannerTeams {
    static let artWidth: CGFloat = 900
    static let badge: CGFloat = 200
    /// The wash across the art: whole at its leading edge, gone before the first badge.
    static let washFrom: CGFloat = 0.02
    static let washTo: CGFloat = 0.17
    /// What the title and its line leave free at the end of the words' column.
    static let wordsInset: CGFloat = 720
}

/// What View recording says, as pure functions (RecordingsHomeTests).
nonisolated enum RecordingFacts {
    /// "Sat 1 Nov · 11:30 pm · Optus Sport 1" (N2: no capitals).
    static func eyebrow(_ item: Recording) -> String {
        var parts: [String] = []
        if let started = item.started {
            parts.append(started.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            parts.append(started.formatted(date: .omitted, time: .shortened))
        }
        if let channel = item.channel_name { parts.append(channel) }
        return parts.joined(separator: " · ")
    }

    /// Round 53 (R53TvRecording): the TV banner's kicker in sentence case: "Recording · Wed 9 Dec · 11:00 am" (or
    /// "Recorded · …"); the channel is on the meta line.
    static func tvKicker(_ item: Recording, calendar: Calendar = .current) -> String {
        let lead = item.status == "recording" ? RecordingsHome.recordingWord : "Recorded"
        guard let started = item.started else { return lead }
        let time = started.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .current,
                                                      calendar: calendar, timeZone: calendar.timeZone))
            .replacingOccurrences(of: "\u{202F}", with: " ")
        return [lead, GuideDayStrip.date(started, calendar: calendar), time].joined(separator: " · ")
    }

    /// "1:12:40 of 2:05:00" where it was left; nil when it was not.
    static func position(_ item: Recording, progress: RecordingProgress) -> String? {
        guard let fraction = progress.fraction, let duration = item.duration_sec, duration > 0 else { return nil }
        return "\(RecordingResume.clock(duration * fraction)) of \(RecordingResume.clock(duration))"
    }

    /// The facts: Length ("2 h 30 min · 4.8 GB"), Channel, and a partial recording's note.
    static func facts(_ item: Recording) -> [(String, String)] {
        var out: [(String, String)] = []
        var length: [String] = []
        if let duration = item.duration_sec, duration > 0 { length.append(DetailText.duration(duration)) }
        if let bytes = item.file_size_bytes, bytes >= 0, bytes < Double(Int64.max) {
            length.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        }
        if !length.isEmpty { out.append(("Length", length.joined(separator: " · "))) }
        out.append(("Channel", item.channel_name ?? "Channel unavailable"))
        if item.is_partial == 1 { out.append(("Partial", "The beginning may be missing")) }
        return out
    }

    /// The state pill: "Recorded", "Recording now", "Preparing", "Failed".
    static func state(_ item: Recording) -> String {
        switch item.status {
        case "recording": "Recording now"
        case "completed": item.isPreparingForPlayback ? "Preparing" : "Recorded"
        case "failed": "Failed"
        default: item.status.capitalized
        }
    }
}

package struct RecordingView: View {
    /// Not observed (audit R05): the stores this page draws from are below.
    package let model: BrowseModel
    /// The app's presentation layer: its Undo toast (Apple 122).
    package let presenter: AppPresenter
    private let store: RecordingsStore
    private let actions: ActionState
    package let original: Recording
    @State private var playing: RecordingPlay?
    /// 1.5.0 (R4): the Watch card on a recording partly watched.
    @State private var asking: WatchAsk?
    /// The Watch press waiting on the server's position; a newer press, or leaving the page, drops it.
    @State private var watchPress: UUID?
    /// 1.17.0 (Codex R2 high): Delete of one still recording asks "Stop and delete …?" first.
    @State private var askingStop = false
    /// 1.17.0 (Codex R2 high): a recording still being made asks before Delete (its capture stops and is erased).
    private var deleteAsksFirst: Bool { item.status == "recording" }
    @Environment(\.dismiss) private var dismiss
    @FocusState private var playFocused: Bool
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    package init(model: BrowseModel, presenter: AppPresenter, original: Recording) {
        self.model = model
        self.presenter = presenter
        self.original = original
        self.store = model.recordingStore
        self.actions = model.actions
    }

    private var item: Recording { model.recordings.first { $0.id == original.id } ?? original }
    private var progress: RecordingProgress { model.progress(for: item) }
    /// A18: its linked game first, else the title's sides with the logos the Sport data knows (RecordingTeams.match).
    private var teams: [RecordTeam]? {
        let front = model.sportFront.front
        let games = front?.games ?? []
        return RecordingTeams.match(item, games: games, known: RecordingTeams.known(games: games, follows: front?.follows ?? []))
    }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    package var body: some View {
        Group {
            #if os(tvOS)
            tvBanner
            #else
            if compact { phone } else { wide }
            #endif
        }
        .background(PigPageBackground())
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.view")
        .recordingPlayerCover($playing, model: model)
        .watchAskPopUp($asking) { recording, resumeAt in playing = RecordingPlay.chosen(recording, resumeAt: resumeAt) }
        .onDisappear { watchPress = nil }
    }

    // MARK: Layouts

    #if os(tvOS)
    /// Round 53 (R53TvRecording): the banner (y 60–400): the kicker with the rose mark, the title, the line, the actions
    /// over the art at the trailing end; the facts under it.
    private var tvBanner: some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous)
        let game = teams?.count == 2
        let inset = game ? RecordingBannerTeams.wordsInset : 0
        return VStack(alignment: .leading, spacing: PigSpacing.l) {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                HStack(spacing: PigSpacing.s) {
                    Text(RecordingFacts.tvKicker(item)).font(.system(size: PigType.secondary, weight: .semibold)).pigFigures()
                    if item.status == "recording" { PigRecordingMark(state: .recording).accessibilityHidden(true) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(RecordingFacts.state(item))
                .accessibilityValue(RecordingFacts.tvKicker(item))
                .accessibilityIdentifier("recording.state")
                Text(item.title).font(ViewMetrics.title).lineLimit(1).pigMinimumScale(0.7, size: PigType.hero)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, inset)
                Text(RecordingsHome.meta(item, progress: progress)).font(.system(size: PigType.body)).pigFigures().lineLimit(1)
                    .padding(.trailing, inset)
                // 1.6.2 (item 28): always there, so Watched / Unwatched never moves the banner.
                PigProgressBar(fraction: progress.barFraction, height: 6).frame(width: 640)
                if item.isPreparingForPlayback {
                    Text("Preparing for playback…").font(ViewMetrics.detail).foregroundStyle(Color.pigSecondary)
                }
                actionRow
                messages
            }
            .padding(.horizontal, PigSpacing.xl).padding(.vertical, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: ViewMetrics.tvBannerHeight, alignment: .leading)
            .background {
                ZStack(alignment: .trailing) {
                    Color.pigSurface
                    if game {
                        art(badge: RecordingBannerTeams.badge).frame(width: RecordingBannerTeams.artWidth)
                        LinearGradient(stops: [.init(color: Color.pigSurface, location: RecordingBannerTeams.washFrom),
                                               .init(color: Color.pigSurface.opacity(0), location: RecordingBannerTeams.washTo)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: RecordingBannerTeams.artWidth)
                    } else {
                        art(badge: ViewMetrics.badge).frame(width: 900)
                        LinearGradient(stops: [.init(color: Color.pigSurface, location: 0.45),
                                               .init(color: Color.pigSurface.opacity(0), location: 0.85)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                }
                .clipShape(shape)
                .accessibilityHidden(true)
            }
            facts
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ViewMetrics.tvEdge).padding(.top, ViewMetrics.tvTop)
    }
    #endif

    /// Apple TV and iPad: the art over the top of the page, the info bar under it.
    private var wide: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                art(badge: ViewMetrics.badge)
                    .frame(height: geometry.size.height * ViewMetrics.artShare)
                    .overlay(alignment: .topTrailing) { statePill.padding(.top, ViewMetrics.pillTop).padding(.trailing, ViewMetrics.padding.trailing) }
                HStack(alignment: .center, spacing: PigSpacing.empty) {
                    VStack(alignment: .leading, spacing: PigSpacing.s) {
                        header
                        actionRow
                        messages
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    facts.frame(width: ViewMetrics.factsWidth, alignment: .leading)
                }
                .padding(ViewMetrics.padding)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        // The art runs edge to edge; the info bar keeps its own margins (the TV's title-safe 96 pt).
        #if os(tvOS)
        .ignoresSafeArea()
        #else
        .ignoresSafeArea(edges: .top)
        #endif
    }

    /// iPhone: the art, then one column.
    private var phone: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                art(badge: ViewMetrics.phoneBadge)
                    .frame(height: ViewMetrics.phoneArtHeight)
                    .overlay(alignment: .bottomTrailing) { statePill.padding(PigSpacing.s) }
                VStack(alignment: .leading, spacing: PigSpacing.s) {
                    header
                    primary.frame(maxWidth: .infinity)
                    HStack(spacing: PigSpacing.s) { secondary }
                    messages
                    facts.padding(.top, PigSpacing.xs)
                }
                .padding(.horizontal, PigSpacing.m)
            }
            .padding(.bottom, PigSpacing.l)
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Parts

    private func art(badge: CGFloat) -> some View {
        RecordingArt(item: item, teams: teams, client: model.client, badge: badge)
            .frame(maxWidth: .infinity)
            .clipped()
    }

    private var statePill: some View {
        // D-85 (rules 13, 41): while it records, the rose filled mark and the words in the accent text colour.
        HStack(spacing: PigSpacing.xs) {
            if item.status == "recording" { PigRecordingMark(state: .recording).accessibilityHidden(true) }
            Text(RecordingFacts.state(item))
        }
            .font(ViewMetrics.pill)
            .foregroundStyle(item.status == "recording" ? Color.pigAccentText : Color.pigSecondary)
            .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
            .pigTranslucentBackground(Capsule())
            .accessibilityIdentifier("recording.state")
    }

    @ViewBuilder
    private var header: some View {
        let eyebrow = RecordingFacts.eyebrow(item)
        if !eyebrow.isEmpty {
            Text(eyebrow).font(ViewMetrics.eyebrow).foregroundStyle(.secondary)
                .pigFigures().lineLimit(2)
        }
        Text(item.title).font(ViewMetrics.title).lineLimit(2).pigMinimumScale(0.7, size: PigType.hero)
            .accessibilityAddTraits(.isHeader)
        // 1.6.2 (item 28): the bar and its line are always there (the words unseen when there is no position), so
        // Watched / Unwatched never changes the header's height.
        let position: String? = progress.fraction.flatMap { fraction in
            RecordingFacts.position(item, progress: progress).map { position in
                compact ? "\(DetailText.duration((item.duration_sec ?? 0) * (1 - fraction))) left" : position
            }
        }
        HStack(spacing: PigSpacing.m) {
            PigProgressBar(fraction: progress.barFraction, height: 8).frame(maxWidth: ViewMetrics.barWidth)
            Text(position ?? " ")
                .font(ViewMetrics.detail).pigFigures().foregroundStyle(.secondary)
                .fixedSize()
                .opacity(position == nil ? 0 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(progress.watched ? "Watched" : "\(Int((progress.barFraction * 100).rounded())) percent watched")
        if item.isPreparingForPlayback {
            Text("Preparing for playback…").font(ViewMetrics.detail).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        #if os(tvOS)
        tvActions
            .padding(.top, PigSpacing.m)
            .defaultFocus($playFocused, true)
            .tvFocusSection()
        #else
        HStack(spacing: PigSpacing.m) {
            primary
            secondary
        }
        .padding(.top, PigSpacing.m)
        .defaultFocus($playFocused, true)
        .tvFocusSection()
        #endif
    }

    #if os(tvOS)
    /// 1.5.0 (R2): Watch · Watched · Delete, one width, words only (no Find breaks); while it is being made Watch from
    /// start · Watch from live · Delete.
    private var tvActions: some View {
        PigOneWidthRow(spacing: PigSpacing.m) {
            if item.playLabel != nil {
                Button(action: watch) { PigOneWidthLabel(RecordingActions.watch) }
                    .pigPrimaryButton()
                    .focused($playFocused)
                    .accessibilityLabel("Watch \(item.title)")
                    .accessibilityIdentifier("recording.play")
                Button { Task { await model.toggleWatched(item) } } label: {
                    PigOneWidthLabel(RecordingActions.watchedTitle(watched: progress.watched))
                }
                .pigSecondaryButton()
                .accessibilityLabel(RecordingActions.watchedLabel(watched: progress.watched))
                .accessibilityIdentifier("recording.watched")
            } else if item.canWatchFromStart {
                Button { playing = RecordingPlay(recording: item, fromStart: true) } label: {
                    PigOneWidthLabel(RecordingActions.watchFromStart)
                }
                .pigPrimaryButton()
                .focused($playFocused)
                .accessibilityIdentifier("recording.watchFromStart")
                Button { playing = RecordingPlay(recording: item, fromLive: true) } label: { PigOneWidthLabel(RecordingLiveEdge.title) }
                    .pigSecondaryButton()
                    .accessibilityIdentifier("recording.playFromLive")
            }
            // Apple 122 (D-44 point 9): at once, with the 10 s Undo; the page closes.
            // 1.17.0 (Codex R2 high): one still recording asks first (its capture stops and is erased).
            Button(action: delete) { PigOneWidthLabel("Delete", colour: Color.pigDangerText) }
            .pigSecondaryButton()
            .disabled(model.mutationBusy)
            .accessibilityLabel("Delete \(item.title)")
            .accessibilityIdentifier("recording.delete")
            .stopAndDeleteQuestion(item, isPresented: $askingStop, delete: deleteNow)
        }
    }

    /// R2, R4: partly watched asks first (the card), else from the start at once.
    private func watch() {
        let press = UUID()
        watchPress = press
        let deletes = model.deletesBegun(for: item.id)
        Task {
            let start = await model.watchStart(item)
            // Codex validate of round 2 (medium): nothing opens for one deleted (or left) meanwhile.
            guard watchPress == press, model.deletesBegun(for: item.id) == deletes, !model.isBeingRemoved(item),
                  model.recordings.contains(where: { $0.id == item.id }) else { return }
            watchPress = nil
            switch start {
            case .fromStart: playing = RecordingPlay(recording: item, fromBeginning: true)
            case .ask(let position): asking = WatchAsk(recording: item, position: position)
            }
        }
    }
    #endif

    @ViewBuilder
    private var primary: some View {
        if item.playLabel != nil {
            Button { playing = RecordingPlay(recording: item) } label: {
                Text(progress.fraction == nil ? "Play" : "Resume").frame(maxWidth: compact ? .infinity : nil)
            }
            .pigPrimaryButton()
            .focused($playFocused)
            .accessibilityIdentifier("recording.play")
        } else if item.canWatchFromStart {
            Button { playing = RecordingPlay(recording: item, fromStart: true) } label: {
                Text("Watch from start").frame(maxWidth: compact ? .infinity : nil)
            }
            .pigPrimaryButton()
            .focused($playFocused)
            .accessibilityIdentifier("recording.watchFromStart")
            // #17: the same recording, joined near its live edge, with everything before it to rewind into.
            Button { playing = RecordingPlay(recording: item, fromLive: true) } label: {
                Text(RecordingLiveEdge.title).frame(maxWidth: compact ? .infinity : nil)
            }
            .accessibilityIdentifier("recording.playFromLive")
        }
    }

    @ViewBuilder
    private var secondary: some View {
        #if os(iOS)
        RecordingDownloadButton(recording: item, client: model.client, fills: compact)
        #endif
        // 1.5.0 (R2): no Find breaks on any platform (`detectAds` stays for Settings' ad detection, off by default).
        // Apple 122 (D-44 point 9): at once, with the 10 s Undo; the page closes. One still recording asks first (B2).
        Button(role: .destructive, action: delete) {
            Text("Delete").foregroundStyle(Color.pigDanger).frame(maxWidth: compact ? .infinity : nil)
        }
        .disabled(model.mutationBusy)
        .accessibilityLabel("Delete \(item.title)")
        .accessibilityIdentifier("recording.delete")
        .stopAndDeleteQuestion(item, isPresented: $askingStop, delete: deleteNow)
    }

    private func delete() {
        if deleteAsksFirst { askingStop = true } else { deleteNow() }
    }

    private func deleteNow() {
        model.deleteWithUndo(item, presenter: presenter)
        dismiss()
    }

    @ViewBuilder
    private var messages: some View {
        #if os(iOS)
        if let download = RecordingDownloads.shared.item(item, client: model.client), download.state == .failed {
            Text(RecordingDownloadRules.status(download)).font(ViewMetrics.detail).foregroundStyle(Color.pigDanger)
                .accessibilityIdentifier("recording.download.problem")
        }
        #endif
        if let error = model.actionError {
            Text(error).font(ViewMetrics.detail).foregroundStyle(Color.pigDanger)
        } else if let message = model.actionMessage {
            Text(message).font(ViewMetrics.detail).foregroundStyle(.secondary)
        }
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
            ForEach(RecordingFacts.facts(item), id: \.0) { fact in
                GridRow {
                    Text(fact.0).foregroundStyle(.secondary)
                    Text(fact.1).fontWeight(.semibold).pigFigures()
                }
                .font(ViewMetrics.fact)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("recording.facts")
    }
}
