import SwiftUI
import PigBase
import PigState
import PlayerCore
import RecordingsCore
import SportCore
import SportUI

// D-44 batch 5 (Apple 120, R5-Scheduled-*): Scheduled, pushed from the Recordings tab's Coming up. Two columns on the
// Apple TV and the iPad: Coming up (each schedule with its day and time, the rule that made it, Cancel, and a clash's
// "Record this one instead", #12), then the recording rules (on/off and Remove) and what needs attention (missed and
// failed, each with Delete). The iPhone shows Coming up, then two tiles that open the rules and Needs attention.

private enum ScheduledMetrics {
    /// S7 (D-85): a clash's warning tint (in place of the amber outline).
    static let clashTint: Double = 0.14
    #if os(tvOS)
    static let pagePadding: CGFloat = 40
    static let columnGap: CGFloat = 40
    static let sideWidth: CGFloat = 640
    static let dayWidth: CGFloat = 150
    static let heading: Font = .system(size: PigType.display, weight: .heavy)
    static let section: Font = .system(size: PigType.body, weight: .bold)
    static let day: Font = .system(size: PigType.secondary, weight: .bold)
    static let time: Font = .system(size: PigType.caption)
    static let title: Font = .system(size: PigType.body, weight: .bold)
    static let detail: Font = .system(size: PigType.caption)
    static let chip: Font = .system(size: PigType.caption, weight: .bold)
    static let rowPadding = EdgeInsets(top: 16, leading: 22, bottom: 16, trailing: 22)
    #else
    static let pagePadding: CGFloat = 20
    static let columnGap: CGFloat = 24
    static let sideWidth: CGFloat = 420
    static let dayWidth: CGFloat = 82
    static var heading: Font { PigPageHeaderMetrics.title } // #226: the tabs' title style
    static let section: Font = .caption.weight(.bold)
    static let day: Font = .subheadline.weight(.bold)
    static let time: Font = .footnote
    static let title: Font = .callout.weight(.bold)
    static let detail: Font = .footnote
    static let chip: Font = .caption2.weight(.bold)
    static let rowPadding = EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
    #endif
}

/// A failed library recording or a failed/missed schedule, for Needs attention.
nonisolated enum AttentionItem: Identifiable {
    case schedule(ScheduledRecording)
    case recording(Recording)
    var id: String {
        switch self {
        case .schedule(let item): "schedule-\(item.id)"
        case .recording(let item): "recording-\(item.id)"
        }
    }
}

/// What Scheduled lists, as pure functions (RecordingsHomeTests).
nonisolated enum ScheduledRows {
    /// Coming up: every active schedule (recording now, scheduled, waiting) and (1.4.2) every game waiting for its
    /// channel (`PendingGames.rows`), soonest first.
    static func upcoming(_ schedules: [ScheduledRecording], hidden: Set<String> = [],
                         pending: [ScheduledRecording] = []) -> [ScheduledRecording] {
        (schedules.filter { $0.isActive && !hidden.contains(RecordingsHome.key($0)) } + pending)
            .sorted { ($0.program_start, $0.id) < ($1.program_start, $1.id) }
    }

    /// Needs attention: missed and failed schedules, then failed recordings not already counted as their schedule.
    static func attention(recordings: [Recording], schedules: [ScheduledRecording], hidden: Set<String> = []) -> [AttentionItem] {
        let items = RecordingsRows.problemSchedules(schedules).map(AttentionItem.schedule)
            + RecordingsRows.failedRecordings(recordings, schedules: schedules).map(AttentionItem.recording)
        return items.filter { item in
            switch item {
            case .schedule(let value): !hidden.contains(RecordingsHome.key(value))
            case .recording(let value): !hidden.contains(RecordingsHome.key(value))
            }
        }
    }

    /// The chip naming the rule a schedule came from: "Series", "Every Collingwood game"; "From a rule" when the rule is
    /// not loaded; nil for a one-off.
    static func ruleChip(_ item: ScheduledRecording, rules: [RecordingRule]) -> String? {
        guard let id = item.rule_id else { return nil }
        guard let rule = rules.first(where: { $0.id == id }) else { return "From a rule" }
        switch rule.kind {
        case "series": return "Series"
        case "game": return nil // 1.4.2: one game ("Arsenal v AFC Bournemouth"), never "Every … game"
        default: return "Every \(rule.match) game"
        }
    }

    /// "4 on · 1 off", the iPhone's rules tile.
    static func rulesSummary(_ rules: [RecordingRule]) -> String {
        let on = rules.filter(\.isOn).count, off = rules.count - on
        if rules.isEmpty { return "None yet" }
        return off == 0 ? "\(on) on" : "\(on) on · \(off) off"
    }

    /// "1 missed · 1 failed", the iPhone's Needs attention tile.
    static func attentionSummary(_ items: [AttentionItem]) -> String {
        let missed = items.filter { if case .schedule(let s) = $0 { s.status == "missed" } else { false } }.count
        let failed = items.count - missed
        var parts: [String] = []
        if missed > 0 { parts.append("\(missed) missed") }
        if failed > 0 { parts.append("\(failed) failed") }
        return parts.isEmpty ? "Nothing" : parts.joined(separator: " · ")
    }
}

struct ScheduledPage: View {
    let model: BrowseModel
    /// The app's presentation layer: its Undo toast (Apple 122).
    let presenter: AppPresenter
    /// #280: the empty Coming up's one action, Open the TV Guide.
    var openGuide: () -> Void = {}
    private let store: RecordingsStore
    private let actions: ActionState
    /// 1.11.0 (iPad R7): drawn inside the centred Scheduled card: its title in the card, no page scroll or bar of its own
    /// (the card hugs it and scrolls inside past its cap).
    var card = false
    /// Codex r1 (high): in the card, an action that starts the 10 s Undo closes the card first, so its toast (drawn at the
    /// app's root, under a full-screen cover) is on screen before the removal commits.
    var closeForUndo: () -> Void = {}
    /// R7: the card's width; under 860 pt (the 11-inch upright) its columns stack, so Coming up's names have room.
    @State private var cardWidth: CGFloat = 0
    /// #12 (D-42): the losing schedule whose "Record this one instead" is being confirmed.
    @State private var choosing: ScheduledRecording?
    /// B2: the recording in progress whose Stop is being confirmed.
    @State private var stopping: ScheduledRecording?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(model: BrowseModel, presenter: AppPresenter, openGuide: @escaping () -> Void = {}, card: Bool = false,
         closeForUndo: @escaping () -> Void = {}) {
        self.model = model
        self.presenter = presenter
        self.openGuide = openGuide
        self.card = card
        self.closeForUndo = closeForUndo
        self.store = model.recordingStore
        self.actions = model.actions
    }

    /// #280: what Coming up shows, from the schedules' answer (never "Nothing scheduled" before it has come).
    private var state: PageState {
        model.recordingsState(isEmpty: upcoming.isEmpty, failure: PageWords.scheduledFailed)
    }

    private var hidden: Set<String> { store.pendingRemovals }
    private var upcoming: [ScheduledRecording] {
        ScheduledRows.upcoming(model.schedules, hidden: hidden,
                               pending: PendingGames.rows(store.rules, schedules: model.schedules, hidden: hidden, now: Date()))
    }
    private var attention: [AttentionItem] {
        ScheduledRows.attention(recordings: model.recordings, schedules: model.schedules, hidden: hidden)
    }
    private var rules: [RecordingRule] { ScheduledRows.rules(store.rules, hidden: hidden) }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        if card {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scheduled.card")
                .task { await model.reloadRules() }
                .modifier(ScheduledChoice(model: model, choosing: $choosing))
                .stopRecordingQuestion($stopping, stop: stop)
        } else {
            page
        }
    }

    private func stop(_ item: ScheduledRecording) {
        Task { await model.cancelCommitted(item) }
    }

    private var page: some View {
        ScrollView {
            content
            .padding(.horizontal, ScheduledMetrics.pagePadding)
            .padding(.bottom, PigSpacing.l)
        }
        #if os(iOS)
        .refreshable { await model.loadRecordings(); await model.reloadRules() }
        .navigationTitle("Scheduled")
        .navigationBarTitleDisplayMode(.large)
        #endif
        .pigPageBackdrop()
        .accessibilityIdentifier("scheduled.page")
        .task { await model.reloadRules() }
        .modifier(ScheduledChoice(model: model, choosing: $choosing))
        .stopRecordingQuestion($stopping, stop: stop)
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                #if os(tvOS)
                Text("Scheduled").font(ScheduledMetrics.heading).accessibilityAddTraits(.isHeader)
                #else
                if card {
                    Text("Scheduled").font(.system(size: PigPadType.heading, weight: .bold)).accessibilityAddTraits(.isHeader)
                }
                #endif
                status
                if case .failed(let failure) = state {
                    // #280: the schedules' answer never came: the page is the error (its lists all come from it).
                    PigErrorState(failure: failure, retry: { await model.loadRecordings() }, identifier: "scheduled.error.page",
                                  schedule: store.schedule)
                        .pigStateFillsPage()
                } else if compact {
                    VStack(alignment: .leading, spacing: PigSpacing.s) {
                        comingUp
                        if state == .loading {
                            PigLoadingPage(identifier: "scheduled.tiles.loading") {
                                HStack(spacing: PigSpacing.s) {
                                    PigPlaceholderBlock(height: 58)
                                    PigPlaceholderBlock(height: 58)
                                }
                            }
                        } else {
                            HStack(spacing: PigSpacing.s) {
                                ScheduledTile(title: "Recording rules", detail: "\(ScheduledRows.rulesSummary(rules)) ›",
                                              warning: false, route: .rules)
                                ScheduledTile(title: "Needs attention", detail: "\(ScheduledRows.attentionSummary(attention)) ›",
                                              warning: !attention.isEmpty, route: .attention)
                            }
                        }
                    }
                } else if card && cardWidth > 0 && cardWidth < 860 {
                    VStack(alignment: .leading, spacing: PigSpacing.xl) {
                        comingUp
                        rulesSection
                        attentionSection
                    }
                } else {
                    HStack(alignment: .top, spacing: ScheduledMetrics.columnGap) {
                        comingUp.frame(maxWidth: .infinity, alignment: .leading).tvFocusSection()
                        VStack(alignment: .leading, spacing: PigSpacing.xl) {
                            rulesSection
                            attentionSection
                        }
                        .frame(width: ScheduledMetrics.sideWidth, alignment: .leading)
                        .tvFocusSection()
                    }
                }
            }
    }

    @ViewBuilder
    private var status: some View {
        if state.isStale {
            PigStaleNotice(since: state.staleSince, retry: { await model.loadRecordings() }, identifier: "scheduled.stale")
        }
        if let error = actions.actionError {
            // Codex r2: red only for live and Recording on the iPad; the TV and iPhone keep their style.
            Text(error).font(ScheduledMetrics.detail).foregroundStyle(PadIdiom.isPad ? Color.pigText : Color.pigDanger)
                .accessibilityIdentifier("scheduled.error")
        } else if let message = actions.actionMessage {
            Text(message).font(ScheduledMetrics.detail).foregroundStyle(.secondary)
        }
    }

    // MARK: Coming up

    private var comingUp: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            ScheduledSectionTitle(text: upcoming.isEmpty ? "Coming up" : "Coming up · \(upcoming.count)")
            switch state {
            case .loading:
                ScheduledRowsPlaceholder(rows: 4, compact: compact)
            case .empty, .emptyStale:
                // #280 (E1): the one action is Open the TV Guide; it takes the TV's focus only when nothing else is there.
                PigEmptyState(title: PageWords.nothingScheduledTitle, text: PageWords.nothingScheduledText,
                              action: PigStateAction(label: PageWords.openGuide, run: openGuide), identifier: "scheduled.empty")
            default:
                EmptyView()
            }
            ForEach(upcoming) { item in
                ScheduleRow(item: item, all: model.schedules, rule: ScheduledRows.ruleChip(item, rules: rules),
                            compact: compact, busy: actions.mutationBusy,
                            cancel: {
                                if item.status == "recording" { stopping = item; return }
                                // 1.4.2 (item 9): a game waiting for its channel is its rule: Cancel removes it, with Undo.
                                if let rule = PendingGames.rule(of: item, in: rules) {
                                    model.removeRuleWithUndo(rule, presenter: presenter)
                                } else {
                                    model.cancelWithUndo(item, presenter: presenter)
                                }
                                closeForUndo()
                            }, choose: { choosing = item })
            }
        }
    }

    // MARK: Rules

    private var rulesSection: some View {
        ScheduledRulesList(model: model, rules: rules, remove: {
            model.removeRuleWithUndo($0, presenter: presenter)
            closeForUndo()
        })
    }

    // MARK: Needs attention

    private var attentionSection: some View {
        ScheduledAttentionList(items: attention, busy: actions.mutationBusy, loading: state == .loading,
                               delete: {
                                   ScheduledRows.delete($0, model: model, presenter: presenter)
                                   closeForUndo()
                               })
    }
}

/// "Record this one instead" (#12) still asks first: it makes another recording wait. So does stopping a recording in
/// progress (B2). Every other action on the page acts at once with the 10 s Undo (Apple 122).
private struct ScheduledChoice: ViewModifier {
    let model: BrowseModel
    @Binding var choosing: ScheduledRecording?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(Text(choosing.map { "Record \($0.title) instead?" } ?? ""), isPresented: Binding(
                get: { choosing != nil }, set: { if !$0 { choosing = nil } }
            ), titleVisibility: .visible, presenting: choosing) { item in
                Button("Record this one") { Task { await model.choose(item) } }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text(item.chooseMessage(in: model.schedules))
            }
    }
}

extension ScheduledRows {
    /// The rules without the ones waiting on their Undo.
    nonisolated static func rules(_ rules: [RecordingRule], hidden: Set<String>) -> [RecordingRule] {
        rules.filter { !hidden.contains(RecordingsHome.key($0)) }
    }

    /// Needs attention's Delete: at once, with Undo (a failed or missed schedule, or a failed recording).
    @MainActor static func delete(_ item: AttentionItem, model: BrowseModel, presenter: AppPresenter) {
        switch item {
        case .schedule(let value): model.deleteScheduleWithUndo(value, presenter: presenter)
        case .recording(let value): model.recordingsData.deleteFailedWithUndo(value, presenter: presenter)
        }
    }
}

// MARK: Rows

/// One schedule: its day and time, title with the rule's chip, channel and state, Cancel (Stop while it records), and a
/// clash's reason and "Record this one instead".
private struct ScheduleRow: View {
    let item: ScheduledRecording
    let all: [ScheduledRecording]
    let rule: String?
    let compact: Bool
    let busy: Bool
    let cancel: () -> Void
    let choose: () -> Void

    private var when: String { RecordingsHome.when(item.start, now: Date()) }
    private var state: String { item.status == "recording" ? "Recording now" : item.statusLabel }
    private var clash: Bool { RecordingsHome.clashes(item) }

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .center, spacing: PigSpacing.m) {
                if !compact {
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(RecordingsHome.day(item.start, now: Date())).font(ScheduledMetrics.day)
                        Text(item.start.formatted(date: .omitted, time: .shortened)).font(ScheduledMetrics.time)
                            .foregroundStyle(.secondary)
                    }
                    .pigFigures()
                    .frame(width: ScheduledMetrics.dayWidth, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    if compact {
                        Text(when).font(ScheduledMetrics.chip).pigFigures().foregroundStyle(.secondary)
                    }
                    HStack(spacing: PigSpacing.s) {
                        Text(PadIdiom.isPad ? RecordingsPad.title(item.title) : item.title).font(ScheduledMetrics.title).lineLimit(1)
                        if let rule, !compact { RuleChip(text: rule) }
                    }
                    Text((item.isWaitingForChannel ? [state] : [item.channel_name ?? "Channel unavailable", compact ? rule : state])
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(ScheduledMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: cancel) {
                    if compact { Image(systemName: "xmark") } else { Text(item.status == "recording" ? "Stop" : "Cancel") }
                }
                .disabled(busy || !(item.canCancel || item.isWaitingForChannel))
                .accessibilityLabel(item.status == "recording" ? "Stop recording \(item.title)" : "Cancel \(item.title)")
                .accessibilityIdentifier("scheduled.cancel.\(item.id)")
            }
            .accessibilityElement(children: .contain)
            if let beaten = item.beatenText(in: all) {
                // Server 0410 (#12, D-42): it lost its clash and waits; choosing it makes the winner wait instead. The
                // button sits at the row's trailing edge, under Cancel, so Down from Cancel reaches it on the TV.
                if compact {
                    clashLine(beaten, id: "recordings.beaten.\(item.id)")
                    if item.canChoose { chooseButton.frame(maxWidth: .infinity) }
                } else {
                    HStack(spacing: PigSpacing.m) {
                        clashLine(beaten, id: "recordings.beaten.\(item.id)").frame(maxWidth: .infinity, alignment: .leading)
                        if item.canChoose { chooseButton }
                    }
                }
            } else if let text = item.clashText(in: all) {
                clashLine(text, id: "recordings.clash.\(item.id)")
            }
        }
        .padding(ScheduledMetrics.rowPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        // S7 (D-85): a clash is the warning tint over the row and its clash words, never an outline. The tint is the
        // nearer background, above the opaque surface (Codex review of 465, finding 9: it was under it, unseen).
        .background(clash ? Color.pigWarning.opacity(ScheduledMetrics.clashTint) : .clear,
                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    private var chooseButton: some View {
        Button("Record this one instead", action: choose)
            .pigPrimaryButton()
            .disabled(busy)
            .accessibilityIdentifier("recordings.choose.\(item.id)")
    }

    private func clashLine(_ text: String, id: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(ScheduledMetrics.detail.weight(.semibold)).foregroundStyle(Color.pigWarningText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, compact ? 0 : ScheduledMetrics.dayWidth + PigSpacing.m)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier(id)
    }
}

/// "Series", "Every Collingwood game".
private struct RuleChip: View {
    let text: String
    var body: some View {
        Text(text).font(ScheduledMetrics.chip).foregroundStyle(.secondary).lineLimit(1)
            .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xxs)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.inner))
    }
}

/// The recording rules: name, what it has scheduled (and who set it), an on/off switch and Remove.
struct ScheduledRulesList: View {
    let model: BrowseModel
    let rules: [RecordingRule]
    let remove: (RecordingRule) -> Void
    private let actions: ActionState
    private let store: RecordingsStore

    init(model: BrowseModel, rules: [RecordingRule], remove: @escaping (RecordingRule) -> Void) {
        self.model = model
        self.rules = rules
        self.remove = remove
        self.actions = model.actions
        self.store = model.recordingStore
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            ScheduledSectionTitle(text: rules.isEmpty ? "Recording rules" : "Recording rules · \(rules.count)")
            if let error = store.rulesError {
                // #280: plain words and the one retry wording.
                Text(error).font(ScheduledMetrics.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("rules.error")
                Button(PageWords.tryAgain) { Task { await model.reloadRules() } }
                    .pigSecondaryButton()
                    .accessibilityIdentifier("rules.retry")
            } else if !store.rulesLoaded {
                ScheduledRowsPlaceholder(rows: 2, compact: true)
            }
            if rules.isEmpty && store.rulesError == nil && store.rulesLoaded {
                Text("No rules yet. Choose Record every episode on a programme, or Record every game on a Sport card.")
                    .font(ScheduledMetrics.detail).foregroundStyle(.secondary)
            }
            ForEach(rules) { rule in
                HStack(spacing: PigSpacing.m) {
                    // #405: the rule's name and its switch are one control (the app's switch, not the system's green
                    // Toggle): on the TV the row part takes the focus and Select flips it; on touch a tap does.
                    ruleSwitch(rule)
                    Button("Remove") { remove(rule) }
                        .accessibilityLabel("Remove the rule \(rule.summary)")
                        .accessibilityIdentifier("rules.remove.\(rule.id)")
                }
                // A3 (build 48): one change at a time.
                .disabled(actions.mutationBusy)
                .padding(ScheduledMetrics.rowPadding)
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            }
        }
        .tvFocusSection()
    }

    /// A rule's name, what it has scheduled (and who set it), and its switch: one control that flips the rule.
    @ViewBuilder
    private func ruleSwitch(_ rule: RecordingRule) -> some View {
        let detail = [rule.detail, rule.setBy].compactMap { $0 }.joined(separator: " · ")
        let text = VStack(alignment: .leading, spacing: PigSpacing.xxs) {
            // 1.11.0 (iPad): a long rule name wraps to a second line.
            Text(PadIdiom.isPad ? RecordingsPad.title(rule.summary) : rule.summary).font(ScheduledMetrics.title)
                .lineLimit(PadIdiom.isPad ? 2 : 1)
                .fixedSize(horizontal: false, vertical: PadIdiom.isPad)
            Text(detail)
                .font(ScheduledMetrics.detail).foregroundStyle(.secondary).lineLimit(1)
        }
        let flip: () -> Void = { Task { await model.setRule(rule, enabled: !rule.isOn) } }
        #if os(tvOS)
        Button(action: flip) {
            HStack(spacing: PigSpacing.m) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                PigSwitch(on: rule.isOn)
            }
            .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.compact, lift: .row))
        .pigSwitchAccessibility([rule.summary, detail].filter { !$0.isEmpty }.joined(separator: ", "), on: rule.isOn)
        .accessibilityIdentifier("rules.toggle.\(rule.id)")
        #else
        PigTouchSwitchRow(on: rule.isOn, action: flip) { text }
            .pigSwitchAccessibility([rule.summary, detail].filter { !$0.isEmpty }.joined(separator: ", "), on: rule.isOn)
            .accessibilityIdentifier("rules.toggle.\(rule.id)")
        #endif
    }
}

/// Needs attention: missed (amber) and failed (red) schedules and recordings, each with Delete.
struct ScheduledAttentionList: View {
    let items: [AttentionItem]
    let busy: Bool
    /// #280: the answer has not come: its shape, never "Nothing needs attention."
    var loading = false
    let delete: (AttentionItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            ScheduledSectionTitle(text: items.isEmpty ? "Needs attention" : "Needs attention · \(items.count)")
            if loading {
                ScheduledRowsPlaceholder(rows: 1, compact: true)
            } else if items.isEmpty {
                Text("Nothing needs attention.").font(ScheduledMetrics.detail).foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                let (kind, title, detail) = Self.text(item)
                HStack(spacing: PigSpacing.m) {
                    // 1.11.0 (iPad): red is for live and Recording only; Failed is in the text colour.
                    let tint = kind == "Missed" ? Color.pigWarningText : PadIdiom.isPad ? Color.pigText : Color.pigDanger
                    Text(kind).font(ScheduledMetrics.chip)
                        .foregroundStyle(tint)
                        .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                        .background((kind == "Missed" ? Color.pigWarning : PadIdiom.isPad ? Color.pigRaised : Color.pigDanger)
                                        .opacity(kind == "Missed" || !PadIdiom.isPad ? 0.16 : 1),
                                    in: RoundedRectangle(cornerRadius: PigRadius.inner))
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(title).font(ScheduledMetrics.title).lineLimit(1)
                        Text(detail).font(ScheduledMetrics.detail).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { delete(item) } label: { Text("Delete").foregroundStyle(PadIdiom.isPad ? Color.pigText : Color.pigDanger) }
                        .disabled(busy)
                        .accessibilityLabel("Delete \(title)")
                        .accessibilityIdentifier("scheduled.delete.\(item.id)")
                }
                .padding(ScheduledMetrics.rowPadding)
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            }
        }
        .tvFocusSection()
    }

    /// The badge, title and line: "ABC TV · Sun 2 Nov · <the server's reason>".
    static func text(_ item: AttentionItem) -> (String, String, String) {
        switch item {
        case .schedule(let value):
            let parts = [value.channel_name ?? "Channel unavailable",
                         value.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), value.error]
            return (value.status == "missed" ? "Missed" : "Failed", value.title, parts.compactMap { $0 }.joined(separator: " · "))
        case .recording(let value):
            let parts = [value.channel_name ?? "Channel unavailable",
                         value.started?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), value.native_error]
            return ("Failed", value.title, parts.compactMap { $0 }.joined(separator: " · "))
        }
    }
}

private struct ScheduledSectionTitle: View {
    let text: String
    var body: some View {
        #if os(tvOS)
        Text(text).font(ScheduledMetrics.section).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
        #else
        // 1.11.0 (iPad): sentence case, as every iPad label.
        if PadIdiom.isPad {
            Text(text).font(.system(size: PigPadType.label, weight: .bold)).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(text.uppercased()).font(ScheduledMetrics.section).tracking(1.2).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
        }
        #endif
    }
}

/// The iPhone's tiles under Coming up: the rules and Needs attention, each its own page.
private struct ScheduledTile: View {
    let title: String
    let detail: String
    let warning: Bool
    let route: RecordingsRoute

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Color.pigText)
                Text(detail).font(.caption).foregroundStyle(warning ? Color.pigWarningText : Color.pigSecondary)
            }
            .padding(PigSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(warning ? Color.pigWarning.opacity(ScheduledMetrics.clashTint) : .clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        }
        .pigPressable()
        .accessibilityIdentifier("scheduled.tile.\(title)")
    }
}

/// The iPhone's rules page and Needs attention page (Scheduled's tiles).
struct ScheduledSubpage: View {
    let model: BrowseModel
    let presenter: AppPresenter
    let route: RecordingsRoute
    private let store: RecordingsStore
    private let actions: ActionState

    init(model: BrowseModel, presenter: AppPresenter, route: RecordingsRoute) {
        self.model = model
        self.presenter = presenter
        self.route = route
        self.store = model.recordingStore
        self.actions = model.actions
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PigSpacing.m) {
                if let error = actions.actionError {
                    Text(error).font(ScheduledMetrics.detail).foregroundStyle(PadIdiom.isPad ? Color.pigText : Color.pigDanger)
                }
                if route == .rules {
                    ScheduledRulesList(model: model, rules: ScheduledRows.rules(store.rules, hidden: store.pendingRemovals),
                                       remove: { model.removeRuleWithUndo($0, presenter: presenter) })
                } else {
                    ScheduledAttentionList(items: ScheduledRows.attention(recordings: model.recordings, schedules: model.schedules,
                                                                          hidden: store.pendingRemovals),
                                           busy: actions.mutationBusy, loading: !store.loaded,
                                           delete: { ScheduledRows.delete($0, model: model, presenter: presenter) })
                }
            }
            .padding(.horizontal, ScheduledMetrics.pagePadding).padding(.bottom, PigSpacing.l)
        }
        #if os(iOS)
        .navigationTitle(route == .rules ? "Recording rules" : "Needs attention")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .pigPageBackdrop()
    }
}
