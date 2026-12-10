import SwiftUI

// Build 28 (Mark: "the programme information page is not really in line with
// the theming elsewhere"): Programme, Channel and Channel schedule screens in
// the app's language (DetailComponents.swift): a hero card over the channel's
// blurred logo colours, a row of the app's focusable buttons, guideCell rows.

// MARK: Programme

struct ProgrammeDetails: View {
    /// Not observed (audit R05): the page draws the recordings and schedules,
    /// the action state and the EPG logo fallback.
    let model: BrowseModel
    private let store: RecordingsStore
    private let actions: ActionState
    private let library: LibraryStore
    /// The app's presentation layer: the record page, Watch from start, Undo (#49).
    let presenter: AppPresenter
    let channel: GuideChannel
    let programme: GuideProgramme
    let watch: () -> Void
    /// Opens the channel's page; nil hides the button (e.g. when already on it).
    var openSchedule: (() -> Void)? = nil
    /// "Also on <channel> tonight": opens another programme's page; nil hides the list.
    var openProgramme: ((GuideProgramme) -> Void)? = nil
    /// D-44 (#49): pushed on the TV Guide's NavigationStack (the tab it came from); nil when presented.
    var pushedFrom: String? = nil

    init(model: BrowseModel, presenter: AppPresenter, channel: GuideChannel, programme: GuideProgramme,
         watch: @escaping () -> Void, openSchedule: (() -> Void)? = nil,
         openProgramme: ((GuideProgramme) -> Void)? = nil, pushedFrom: String? = nil) {
        self.model = model
        self.store = model.recordingStore
        self.actions = model.actions
        self.library = model.library
        self.presenter = presenter
        self.channel = channel
        self.programme = programme
        self.watch = watch
        self.openSchedule = openSchedule
        self.openProgramme = openProgramme
        self.pushedFrom = pushedFrom
    }
    /// C-M: a series rule was added from this page (its message is shown).
    @State private var ruleAdded = false
    private enum Control: Hashable { case watch, record }
    @FocusState private var focus: Control?
    /// N5 (Codex review of 465, finding 1): the action that opened the Record page; focus returns to it when the page
    /// closes (Menu: the TV draws no Cancel).
    @State private var returnFocus: Control?

    private var schedule: ScheduledRecording? { model.activeSchedule(channel: channel, programme: programme) }

    /// C-L: the recording this programme's schedule is making, when it can be
    /// watched from its start.
    private var recordingInProgress: Recording? { model.recordingInProgress(channel: channel, programme: programme) }

    private var recorded: Recording? {
        model.recordings.first { item in
            item.status == "completed" && item.title == programme.title && item.channel_name == channel.name
                && (item.started.map { $0 >= programme.start.addingTimeInterval(-900) && $0 < programme.end } ?? false)
        }
    }

    var body: some View {
        DetailPage(pushedFrom: pushedFrom) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date
                let live = programme.isLive(at: now)
                let column = VStack(alignment: .leading, spacing: DetailMetrics.spacing) {
                    ProgrammeHero(logo: model.logo(for: channel), client: model.client, channelName: channel.name,
                                  channelLine: channelLine, kicker: eyebrow(now: now, live: live),
                                  kickerColour: programme.end <= now ? .pigSecondary : .pigAccentText,
                                  title: programme.title, meta: meta(now: now),
                                  progress: live ? now.timeIntervalSince(programme.start) / programme.end.timeIntervalSince(programme.start) : nil,
                                  remaining: live ? "\(DetailText.duration(programme.end.timeIntervalSince(now).rounded(.up))) left" : nil,
                                  description: programme.description, tags: ProgrammeTags(programme, now: now), status: status) {
                        // One rose primary: Watch while it is on, else Record.
                        if live {
                            Button("Watch live", systemImage: "play.fill", action: watch)
                                .pigPrimaryButton()
                                .focused($focus, equals: .watch)
                        }
                        if let recordingInProgress {
                            // C-L: missed the start? It is being recorded: play it from there.
                            Button("Watch from start", systemImage: "backward.end.fill") {
                                presenter.present(.recordingPlayer(recordingInProgress))
                            }
                            .accessibilityIdentifier("details.watchFromStart")
                        }
                        switch model.programmeRecordAction(channel: channel, programme: programme, now: now) {
                        case .change:
                            // Apple 114 (R5-Programme-*): Change recording opens the record page on this schedule; Cancel
                            // recording (with Undo) is there.
                            let button = Button("Change recording", systemImage: "record.circle.fill") {
                                returnFocus = .record
                                presenter.present(.record(model.recordRequest(channel: channel, programme: programme)))
                            }
                            .disabled(model.mutationBusy)
                            .focused($focus, equals: .record)
                            .accessibilityIdentifier("details.changeRecording")
                            if live { button } else { button.pigPrimaryButton() }
                        case .record:
                            recordButton(primary: !live)
                        case .cancelling:
                            cancellingButton
                        case .nothing:
                            EmptyView()
                        }
                        if programme.end > now && !ruleAdded {
                            // C-M: every airing of this title on this channel.
                            Button("Record series", systemImage: "repeat.circle") {
                                Task {
                                    ruleAdded = await model.addRule(RuleBody(kind: "series", match: programme.title, sourceId: channel.sourceId,
                                                                             channelId: channel.rawID, channelName: channel.name))
                                }
                            }
                            .disabled(model.mutationBusy)
                            .accessibilityIdentifier("details.recordSeries")
                        }
                        #if !os(tvOS)
                        if let openSchedule {
                            Button("Channel schedule", systemImage: "list.bullet.rectangle", action: openSchedule)
                        }
                        #endif
                        FavouriteButton(model: model, channel: model.asChannel(channel))
                    
                    }
                    .defaultFocus($focus, live ? .watch : .record)
                    if programme.end <= now {
                        Text("This programme has ended. Catch-up playback is not available.")
                            .font(DetailType.meta).foregroundStyle(.secondary)
                    }
                    if let message = model.actionMessage, ruleAdded {
                        Text(message).font(DetailType.meta).foregroundStyle(.secondary)
                    }
                    if let error = model.actionError {
                        Text(error).font(DetailType.meta).foregroundStyle(.secondary)
                    }
                    #if !os(tvOS)
                    alsoOn(now: now)
                    #endif
                }
                #if os(tvOS)
                // Round 53 (R53TvProgramme): "Later on <channel>" beside the hero, ending on "Full schedule ›" (the
                // channel page; README 4: no Channel schedule button). Codex review of 478 (finding A): sibling columns,
                // not an overlay, so the taller one sets the scroll height and the remote reaches Full schedule under a
                // short hero.
                // Codex validation of 479 (finding A): the column's focus section spans the row's full height (the
                // hero's, when that is taller), so Right from the hero's last action always lands in it, even when Later
                // on is only its heading and Full schedule.
                HStack(alignment: .top, spacing: DetailMetrics.tvColumnGap) {
                    column.frame(width: DetailMetrics.tvHeroWidth, alignment: .topLeading)
                    laterOn(now: now)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .focusSection()
                }
                .fixedSize(horizontal: false, vertical: true)
                #else
                column
                #endif
            }
        }
        .interactiveDismissDisabled(model.mutationBusy)
        .onAppear { model.actionError = nil; model.actionMessage = nil }
        .onChange(of: presenter.presented == nil) { _, closed in
            guard closed, let back = returnFocus else { return }
            returnFocus = nil
            Task { @MainActor in focus = back }
        }
        #if DEBUG
        .task {
            if ["record", "record-change"].contains(ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"] ?? "") {
                returnFocus = .record
                presenter.present(.record(model.recordRequest(channel: channel, programme: programme)))
            }
        }
        #endif
    }

    @ViewBuilder
    private func recordButton(primary: Bool) -> some View {
        let button = Button("Record", systemImage: "record.circle") {
            returnFocus = .record
            presenter.present(.record(model.recordRequest(channel: channel, programme: programme)))
        }
            .disabled(model.mutationBusy)
            .focused($focus, equals: .record)
            .accessibilityIdentifier("details.record")
        if primary { button.pigPrimaryButton() } else { button.pigSecondaryButton() }
    }

    /// Mark, 19 Nov 2026 (D-72), Codex check of 320: an earlier recording of this is being cancelled (here or on the
    /// server): neither Record nor Change recording, but Cancelling…, disabled, as on the record page.
    private var cancellingButton: some View {
        Button {} label: { Label(PageWords.cancelling, systemImage: "hourglass").lineLimit(1) }
            .pigSecondaryButton()
            .disabled(true)
            #if os(tvOS)
            .opacity(0.45)
            #endif
            .accessibilityLabel(PageWords.cancellingLabel)
            .accessibilityIdentifier("details.cancelling")
    }

    private var channelLine: String {
        [channel.name, model.number(for: channel).map { String($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    private var status: AnyView? {
        schedule != nil || recorded != nil ? AnyView(statusPill) : nil
    }

    @ViewBuilder
    private var statusPill: some View {
        if let schedule {
            RecordingStatusMark(state: schedule.markState, words: schedule.statusWord)
        } else if recorded != nil {
            RecordingStatusMark(state: .recorded, words: "Recorded")
        }
    }

    /// "Also on ABC TV tonight": the next programmes on the channel that evening, each opening its own page.
    @ViewBuilder
    private func alsoOn(now: Date) -> some View {
        let next = AlsoOn.programmes(after: programme, in: model.guideChannel(id: channel.id)?.programmes ?? channel.programmes)
        if let openProgramme, !next.isEmpty {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                Text(AlsoOn.heading(channel: channel.name, programme: programme, now: now))
                    .font(DetailType.section.weight(.heavy)).padding(.top, PigSpacing.s)
                    .accessibilityAddTraits(.isHeader)
                // #243 (Apple 170): the channel page's row (time over length, title, description), one row style for both
                ForEach(next, id: \.startTime) { other in
                    ScheduleRow(programme: other, now: now,
                                scheduled: model.marks.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: other.startTime)),
                                action: { openProgramme(other) })
                }
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
    }

    #if os(tvOS)
    /// Round 53: six rows of 84 (time and length over the title, the ring when set to record), then "Full schedule ›".
    private func laterOn(now: Date) -> some View {
        let next = Array(ProgrammeLaterOn.programmes(after: programme,
                                                     in: model.guideChannel(id: channel.id)?.programmes ?? channel.programmes))
        return VStack(alignment: .leading, spacing: PigSpacing.m) {
            Text("Later on \(channel.name)").font(.system(size: PigType.sectionTitle, weight: .bold)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(next, id: \.startTime) { other in
                    let set = model.marks.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: other.startTime))
                    Button { openProgramme?(other) } label: {
                        VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                            HStack(spacing: PigSpacing.s) {
                                Text(GuideDayStrip.time(other.start, calendar: .current)).fontWeight(.semibold)
                                Text(other.durationText).foregroundStyle(Color.pigSecondary)
                            }
                            .font(.system(size: PigType.cardTitle)).pigFigures()
                            Text(other.title).font(.system(size: PigType.secondary)).lineLimit(1)
                        }
                        .padding(.horizontal, PigSpacing.l)
                        .frame(maxWidth: .infinity, minHeight: RecordingsTVMetrics.comingUpRowHeight, alignment: .leading)
                        .overlay(alignment: .topTrailing) {
                            if set { PigRecordingMark(state: .willRecord).padding(PigSpacing.m).accessibilityHidden(true) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: .clear))
                    .disabled(openProgramme == nil)
                    .accessibilityValue(set ? PigRecordingState.willRecord.words : "")
                    .accessibilityIdentifier("details.later.row")
                    Rectangle().fill(Color.pigBorder).frame(height: 1)
                }
                if let openSchedule {
                    RecordingsTVAllRow(title: "Full schedule", height: RecordingsTVMetrics.comingUpRowHeight,
                                       identifier: "details.fullSchedule", action: openSchedule)
                }
            }
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
        .frame(width: RecordingsTVMetrics.comingUpWidth, alignment: .leading)
        // The rows keep their 84: the column sizes to its rows, not to the hero beside it.
        .fixedSize(horizontal: false, vertical: true)
        .focusSection()
    }
    #endif

    private func eyebrow(now: Date, live: Bool) -> String {
        #if os(tvOS)
        // Round 53: "Today · 7:30 pm · set to record" (sentence case, the schedule's words last).
        return ProgrammeLaterOn.kicker(programme, now: now, live: live, scheduled: schedule != nil)
        #else
        if live { return "On now" }
        if programme.end <= now { return "Ended" }
        if programme.start.timeIntervalSince(now) <= 3600 { return "Starts \(Countdown.text(to: programme.start, now: now))" }
        return DetailText.day(programme.start, now: now)
        #endif
    }

    /// "Mon 3 Nov · 10:20 pm – 11:20 pm · 1 h"; round 53 on the TV: "Ends 9:45 pm · 2 h 15 min".
    private func meta(now: Date) -> String {
        #if os(tvOS)
        return ProgrammeLaterOn.meta(programme)
        #endif
        return [programme.start.formatted(PigHeaderDate.format), programme.timeRange, programme.durationText].joined(separator: " · ")
    }
}

// MARK: Channel page

/// Upcoming programmes grouped by day ("Today", "Tomorrow", …).
nonisolated enum ScheduleDays {
    struct Day: Equatable, Sendable {
        let title: String
        let programmes: [GuideProgramme]
    }

    /// Programmes not yet finished, one per start time, in order, grouped by
    /// the day they start (the one on now is under Today).
    static func group(_ programmes: [GuideProgramme], now: Date, calendar: Calendar = .current) -> [Day] {
        var days: [Day] = []
        for programme in GuideNavigation.ordered(programmes) where programme.end > now {
            let title = DetailText.day(max(programme.start, now), now: now, calendar: calendar)
            if days.last?.title == title {
                days[days.count - 1] = Day(title: title, programmes: days[days.count - 1].programmes + [programme])
            } else {
                days.append(Day(title: title, programmes: [programme]))
            }
        }
        return days
    }

    /// D-44 (Apple 109): the channel page's days: everything after the programme on now (that one is in the hero).
    static func upcoming(_ programmes: [GuideProgramme], now: Date, calendar: Calendar = .current) -> [Day] {
        group(programmes.filter { !$0.isLive(at: now) }, now: now, calendar: calendar)
    }
}

/// D-44 (Apple 109, R5-Channel-*): one channel page, the old Channel schedule and "Channel and favourites" merged. A
/// hero (logo, name · number, ON NOW with REC as a word while it records, the title, times, what is left, progress,
/// Watch live, Watch from start, the favourite) with UP NEXT beside it, then the days. Pushed on the TV Guide's
/// NavigationStack; each programme opens its own page there.
struct ChannelPageView: View {
    /// Not observed (audit R05): the page marks scheduled programmes and the favourite.
    let model: BrowseModel
    private let marks: ScheduleMarks
    private let store: RecordingsStore
    let presenter: AppPresenter
    let channel: GuideChannel
    let watch: () -> Void
    /// Opens a programme's page; nil (presented, not pushed) leaves the rows as a list to read.
    var openProgramme: ((GuideProgramme) -> Void)? = nil
    var pushedFrom: String? = nil
    @FocusState private var watchFocused: Bool

    init(model: BrowseModel, presenter: AppPresenter, channel: GuideChannel, watch: @escaping () -> Void,
         openProgramme: ((GuideProgramme) -> Void)? = nil, pushedFrom: String? = nil) {
        self.model = model
        self.marks = model.marks
        self.store = model.recordingStore
        self.presenter = presenter
        self.channel = channel
        self.watch = watch
        self.openProgramme = openProgramme
        self.pushedFrom = pushedFrom
    }

    /// The loaded guide's copy (it extends and refreshes), else the one the page opened with.
    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        DetailPage(pushedFrom: pushedFrom) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date
                let row = OnNowRow.make(programmes: programmes, now: now)
                VStack(alignment: .leading, spacing: DetailMetrics.spacing) {
                    hero(row: row, now: now)
                    let days = ScheduleDays.upcoming(programmes, now: now)
                    if days.isEmpty && row.current == nil {
                        Text("No programme information for this channel.").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
                    }
                    ForEach(days, id: \.title) { day in
                        VStack(alignment: .leading, spacing: PigSpacing.s) {
                            PigSectionHeader(title: day.title)
                            ForEach(day.programmes, id: \.startTime) { programme in
                                ScheduleRow(programme: programme, now: now,
                                            scheduled: marks.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: programme.startTime)),
                                            action: openProgramme.map { open in { open(programme) } })
                            }
                        }
                        #if os(tvOS)
                        .focusSection()
                        #endif
                    }
                }
            }
        }
    }

    private var recordingNow: Bool { marks.recordingChannels.contains(channel.name) }

    /// #243 (Apple 170): the shared ProgrammeHero, with Up next beside it.
    private func hero(row: OnNowRow, now: Date) -> some View {
        let current = row.current
        return ProgrammeHero(
            logo: model.logo(for: channel), client: model.client, channelName: channel.name,
            channelLine: [channel.name, model.number(for: channel).map { String($0) }].compactMap { $0 }.joined(separator: " · "),
            kicker: "On now", kickerColour: .pigAccentText,
            recording: recordingNow, title: current?.title,
            meta: current.map { [$0.start.formatted(PigHeaderDate.format), $0.timeRange, $0.durationText].joined(separator: " · ") } ?? "",
            progress: current == nil ? nil : row.progress,
            remaining: current.map { "\(DetailText.duration($0.end.timeIntervalSince(now).rounded(.up))) left" },
            description: current?.description, tags: current.map { ProgrammeTags($0, now: now) },
            beside: row.next.map { AnyView(upNext($0, now: now)) }
        ) {
            Button("Watch live", systemImage: "play.fill", action: watch)
                .pigPrimaryButton()
                .focused($watchFocused)
                .accessibilityIdentifier("channel.watch")
            if let current, let recording = model.recordingInProgress(channel: channel, programme: current) {
                Button("Watch from start", systemImage: "backward.end.fill") { presenter.present(.recordingPlayer(recording)) }
            }
            FavouriteButton(model: model, channel: model.asChannel(channel))
        }
        .defaultFocus($watchFocused, true)
    }

    private func upNext(_ next: GuideProgramme, now: Date) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text("UP NEXT").font(DetailType.eyebrow).tracking(1.4).foregroundStyle(Color.pigSecondary)
                .accessibilityAddTraits(.isHeader)
            Text("\(Countdown.text(to: next.start, now: now)) · \(next.start.formatted(date: .omitted, time: .shortened))")
                .font(DetailType.rowDetail.weight(.bold)).foregroundStyle(Color.pigAccentText).pigFigures()
            Text(next.title).font(DetailType.rowTitle.weight(.heavy)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text("\(next.timeRange) · \(next.durationText)").font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary)
                .pigFigures()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ScheduleRow: View {
    let programme: GuideProgramme
    let now: Date
    let scheduled: Bool
    /// nil: a row to read, not a button.
    let action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { content(chevron: true) }
                .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
                .accessibilityLabel(label)
        } else {
            content(chevron: false)
                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }

    private var label: String {
        "\(programme.start.formatted(date: .omitted, time: .shortened)), \(programme.title)\(scheduled ? ", recording scheduled" : "")"
    }

    private func content(chevron: Bool) -> some View {
        HStack(alignment: .center, spacing: PigSpacing.l) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(programme.start.formatted(date: .omitted, time: .shortened))
                    .font(DetailType.rowTitle).pigFigures().lineLimit(1).fixedSize()
                Text(programme.durationText).font(DetailType.rowDetail).pigFigures().foregroundStyle(Color.pigSecondary).lineLimit(1)
            }
            .frame(minWidth: DetailMetrics.timeColumn, alignment: .leading)
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.s) {
                    Text(programme.title).font(DetailType.rowTitle).lineLimit(1)
                    if scheduled { PigRecordingMark(state: .willRecord) }
                }
                if let description = programme.description, !description.isEmpty {
                    Text(description).font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(DetailType.rowDetail).foregroundStyle(Color.pigSecondary)
                    .accessibilityHidden(true)
            }
        }
        #if os(tvOS)
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.m)
        #else
        .padding(PigSpacing.l)
        #endif
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}


/// Round 53 (R53TvProgramme): the TV programme page's words and its "Later on" list. Pure (ProgrammeLaterOnTests).
nonisolated enum ProgrammeLaterOn {
    /// Six rows under "Later on <channel>".
    static let count = 6

    /// The programmes after this one on the channel, the next six, one per start (a guide can list a slot twice).
    static func programmes(after programme: GuideProgramme, in programmes: [GuideProgramme]) -> ArraySlice<GuideProgramme> {
        var seen = Set<Double>()
        return programmes.filter { $0.startTime >= programme.endTime }.sorted { $0.startTime < $1.startTime }
            .filter { seen.insert($0.startTime).inserted }.prefix(count)
    }

    /// "Today · 7:30 pm · set to record", "On now", "Ended".
    static func kicker(_ programme: GuideProgramme, now: Date, live: Bool, scheduled: Bool, calendar: Calendar = .current) -> String {
        let lead: [String]
        if live { lead = ["On now"] }
        else if programme.end <= now { lead = ["Ended"] }
        else { lead = [DetailText.day(programme.start, now: now), GuideDayStrip.time(programme.start, calendar: calendar)] }
        return (lead + (scheduled && programme.end > now ? ["set to record"] : [])).joined(separator: " · ")
    }

    /// "Ends 9:45 pm · 2 h 15 min".
    static func meta(_ programme: GuideProgramme, calendar: Calendar = .current) -> String {
        "Ends \(GuideDayStrip.time(programme.end, calendar: calendar)) · \(programme.durationText)"
    }
}
