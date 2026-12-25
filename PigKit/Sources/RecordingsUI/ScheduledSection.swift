import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

// 1.18.0 (BRIEF-1.18.0, Mocks 20-22): Recordings › Scheduled and Recurring on the Apple TV and the iPad, the strip's two
// sections of the Recordings page (RecordedPage). Scheduled lists the bookings under date headings (Today, Tomorrow,
// "Saturday 6 March") in start order: Start, the art (team badges, else the competition's logo, else the programme's
// art; never invented art), the Programme (title, followed star, competition, today's state words), Channel and Scheduled
// by. No Manage buttons: a press opens the booking's centred pop-up with its one action (Skip this game, Cancel
// recording, Stop recording; a clash it loses keeps "Record this one instead"), which acts at once with the 10 s Undo;
// Stop on a recording in progress asks first, then stops at once (Mark, SPEC Q4, 18 Dec).
// Recurring lists the rules (Sports teams, TV series): Recording rule, Coverage and Next recording; a press opens "Stop
// recording Arsenal games" / "Stop recording this series", at once with Undo. What each says is `ScheduledRules`.

enum ScheduledSectionMetrics {
    #if os(tvOS)
    static let startWidth: CGFloat = 170
    static let artWidth: CGFloat = 132
    static let artHeight: CGFloat = 64
    static let badge: CGFloat = 52
    static let channelWidth: CGFloat = 280
    static let byWidth: CGFloat = 340
    static let rowHeight: CGFloat = 104
    static let coverageWidth: CGFloat = 460
    static let nextWidth: CGFloat = 360
    static let rowPadding = EdgeInsets(top: 14, leading: 24, bottom: 14, trailing: 24)
    #else
    static let startWidth: CGFloat = 84
    static let artWidth: CGFloat = 72
    static let artHeight: CGFloat = 40
    static let badge: CGFloat = 30
    static let channelWidth: CGFloat = 150
    static let byWidth: CGFloat = 180
    static let rowHeight: CGFloat = 64
    static let coverageWidth: CGFloat = 220
    static let nextWidth: CGFloat = 170
    static let rowPadding = EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
    #endif
    static let columnGap: CGFloat = PigSpacing.m
}

/// What a booking's row and pop-up show of it, from the booking and the Sport data loaded.
struct BookingLook {
    var sides: [RecordTeam] = []
    var followedSides: Set<Int> = []
    var gameFollowed = false
    var competition: String?
    var competitionLogo: String?
    var league: String?
    var image: String?
    var followed: Bool { gameFollowed || !followedSides.isEmpty }
    /// Team badges only when the Sport data has a logo for a side (else the competition's logo, else the programme's art).
    var showsBadges: Bool { sides.count == 2 && sides.contains { $0.logo != nil } }

    /// A booking as the Sport data shows it (the Scheduled rows, and #416: a missed one's card).
    /// `known`: every team with a logo (`RecordingTeams.known`), worked out once for all the rows.
    static func make(_ item: ScheduledRecording, front: SportFront?, labels: [String: String], known: [RecordTeam]) -> BookingLook {
        let games = front?.games ?? []
        let follows = front?.follows.map(\.name) ?? []
        let game = item.game.flatMap { id in games.first { $0.id == id } }
        var look = BookingLook()
        look.league = game?.league
        look.competition = game.map { SportLabels.label($0.league, in: labels) }
        look.competitionLogo = game?.cachedCompetitionLogo
        look.image = item.image
        look.gameFollowed = game?.followed == true
        if let teams = RecordingTeams.match(title: item.title, games: games, gameId: item.game, known: known), teams.count == 2 {
            look.sides = teams
            look.followedSides = Set(teams.indices.filter { index in
                follows.contains { RecordingTeams.same(teams[index].name, $0) || RecordingTeams.same($0, teams[index].name) }
            })
        }
        return look
    }

    /// The pop-up's header.
    func header(title: String) -> RecordedLook {
        var header = RecordedLook(title: title)
        header.sides = sides.map { RecordingSides.Side(name: $0.name, logo: $0.logo) }
        header.followedSides = followedSides
        header.followed = followed
        header.league = league
        header.logo = competitionLogo
        header.competition = competition
        header.isSport = !sides.isEmpty || league != nil
        return header
    }
}

/// The booking pop-up asked (Mock 21).
struct BookingRequest: Identifiable {
    let id = UUID()
    let item: ScheduledRecording
    let actions: [ScheduledRules.Action]
    let titles: [ScheduledRules.Action: String]
    let look: RecordedLook
    let meta: String
    /// What "Record this one instead" can cost, under its button (Mark, 24 Dec 2026); nil when it is not offered.
    var loss: String?
    /// Mark (SPEC Q4, 18 Dec): Stop on a recording in progress asks first: the card turns into the question.
    var confirming = false
}

/// The rule pop-up asked (Mock 22).
struct RuleRequest: Identifiable {
    let id = UUID()
    let rule: RecordingRule
    let look: RecordedLook
    let meta: String
}

// MARK: Scheduled (Mock 20)

struct RecordingsScheduledSection: View {
    let model: BrowseModel
    let presenter: AppPresenter
    @ObservedObject var sport: SportFrontModel
    /// The bookings, as the strip counts them (RecordedPage).
    let bookings: [ScheduledRecording]
    /// The iPhone's rows: two lines and the time, no columns.
    var phone = false
    @State private var request: BookingRequest?
    @State private var after = PigPopUpDeferredChoice<@MainActor () -> Void>()
    /// "Record this one instead" (#12): still asks, as today.
    @State private var choosing: ScheduledRecording?
    /// The row whose action was chosen: focus leaves it for the next row (then the previous) once it has gone.
    @State private var removing: String?
    @State private var afterToast: FocusAfterToast.Saved?
    #if os(tvOS)
    @FocusState private var focus: String?
    #endif

    /// #619: each booking's teams, kept between draws.
    @State private var matches = RecordedMatches<ScheduledRecording, BookingLook>()

    private var store: RecordingsStore { model.recordingStore }
    private var state: PageState {
        model.scheduledState(isEmpty: bookings.isEmpty)
    }

    var body: some View {
        let days = ScheduledRules.days(bookings, now: Date())
        let _ = matches.keep(bookings)
        Group {
            switch state {
            case .loading:
                ScheduledRowsPlaceholder(rows: 4)
            case .failed(let failure):
                PigErrorState(failure: failure, retry: { await model.loadRecordings() }, identifier: "scheduled.error.page",
                              schedule: store.schedule)
                    .pigStateFillsPage()
            case .empty, .emptyStale:
                // Item 4: words only (a game waiting for its channel that could not be checked says so, as today).
                ScheduledSectionEmpty(text: store.rulesError == nil ? ScheduledRules.nothingScheduled
                                      : PendingGames.emptyWords(rulesFailed: true), identifier: "scheduled.empty")
            case .content, .stale:
                list(days)
            }
        }
        .onChange(of: bookings.map(\.id)) { old, new in moveFocus(old: old, new: new) }
        .onChange(of: presenter.lastUndoEnd) { _, end in refocus(after: end) }
        .pigPopUp(item: $request, afterClose: runAfter) { asked in
            BookingOptionsCard(request: asked, client: model.client, pick: { picked($0, asked) }, close: { request = nil })
                .pigPopUpPresentation(width: .narrow)
        }
        // The page's own pop-up, as the booking's (it was the system's dialog).
        .pigPopUp(item: $choosing) { item in
            ChooseInsteadCard(title: "Record \(item.title) instead?", message: item.chooseMessage(in: model.schedules), choose: {
                // At once, not after the close: an outside play drops what waits for it, and this was confirmed.
                Task { await model.chooseWhenFree(item) }
                choosing = nil
            }, close: { choosing = nil })
                .pigPopUpPresentation(width: .narrow)
        }
        .closesForOutsidePlay {
            request = nil
            choosing = nil
        }
        .task { await model.reloadRules() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scheduled.section")
    }

    private func list(_ days: [ScheduledRules.Day]) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                if !phone {
                    ScheduledColumnHeads(titles: ["Start", "", "Programme", "Channel", "Scheduled by"],
                                         widths: [ScheduledSectionMetrics.startWidth, ScheduledSectionMetrics.artWidth, nil,
                                                  ScheduledSectionMetrics.channelWidth, ScheduledSectionMetrics.byWidth])
                }
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: PigSpacing.s) {
                        Text(day.title).font(.system(size: RecordedText.heading, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("scheduled.day.\(day.id)")
                        ForEach(day.items) { item in row(item) }
                    }
                }
            }
            .padding(.vertical, PigSpacing.s)
            .padding(.bottom, PigSpacing.l)
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .recordingsUnderHeader(phone: phone)
        #if os(iOS)
        .refreshable { await model.loadRecordings(); await model.reloadRules() }
        #endif
    }

    // MARK: A row

    private func bookingLook(_ item: ScheduledRecording) -> BookingLook {
        let front = sport.front, labels = sport.labels
        matches.use(front: front, labels: labels)
        let known = matches.known
        return matches.value(item) { BookingLook.make($0, front: front, labels: labels, known: known) }
    }

    private func row(_ item: ScheduledRecording) -> some View {
        let look = bookingLook(item)
        let rules = store.rules
        let clash = ScheduledRules.clashes(item)
        let status = ScheduledRules.statusLine(item, all: model.schedules)
        let by = ScheduledRules.scheduledBy(item, rules: rules)
        let start = ScheduledRules.startTime(item.start)
        let channel = item.isWaitingForChannel ? nil : item.channel_name
        let id = "s:\(item.id)"
        return Button { press(item, look: look) } label: {
            Group {
                #if os(iOS)
                if phone {
                    phoneLabel(item, look: look, status: status, by: by, channel: channel, clash: clash)
                } else {
                    label(item, look: look, status: status, by: by, channel: channel, clash: clash)
                }
                #else
                label(item, look: look, status: status, by: by, channel: channel, clash: clash)
                #endif
            }
            // S7 (D-85): a clash is the warning tint and its words; a followed team's game the selection tint (S4).
            .background(clash ? Color.pigWarning.opacity(RecordingsMetrics.clashTint) : look.followed ? Color.pigSelection : .clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
            .opacity(item.isCancelling ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: Color.pigSurface))
        #if os(tvOS)
        .focused($focus, equals: id)
        #endif
        .accessibilityLabel([item.title, look.followed ? "Following" : nil, look.competition, start, channel, by, status,
                             PigScheduleMark.words(status: item.status)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint(ScheduledRules.actions(item, rules: rules).first.map { ScheduledRules.actionTitle($0, item, rules: rules) } ?? "")
        .accessibilityIdentifier("scheduled.row.\(item.id)")
    }

    /// The row in columns (Apple TV, iPad).
    private func label(_ item: ScheduledRecording, look: BookingLook, status: String?, by: String, channel: String?,
                       clash: Bool) -> some View {
        HStack(alignment: .center, spacing: ScheduledSectionMetrics.columnGap) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    // "Will record" is the rose ring, recording the filled mark (red stays live-only).
                    if let mark = PigScheduleMark.state(status: item.status) {
                        PigRecordingMark(state: mark).accessibilityHidden(true)
                    }
                    Text(ScheduledRules.startTime(item.start)).fontWeight(.semibold).pigFigures().lineLimit(1)
                }
                if clash {
                    Text("Clash").fontWeight(.semibold).foregroundStyle(Color.pigWarningText).lineLimit(1)
                }
            }
            .font(.system(size: RecordedText.row))
            .frame(width: ScheduledSectionMetrics.startWidth, alignment: .leading)
            BookingArt(look: look, client: model.client)
                .frame(width: ScheduledSectionMetrics.artWidth, height: ScheduledSectionMetrics.artHeight)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(item.title).font(.system(size: RecordedText.row, weight: .bold)).lineLimit(1)
                    SportFollowStar(followed: look.followed)
                }
                if let competition = look.competition {
                    Text(competition).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                if let status {
                    Text(status).font(.system(size: RecordedText.meta, weight: clash ? .semibold : .regular))
                        .foregroundStyle(clash ? Color.pigWarningText : Color.pigSecondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(item.isBeaten ? "recordings.beaten.\(item.id)" : "scheduled.status.\(item.id)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(channel ?? "").font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).lineLimit(2)
                .frame(width: ScheduledSectionMetrics.channelWidth, alignment: .leading)
            Text(by).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).lineLimit(2)
                .frame(width: ScheduledSectionMetrics.byWidth, alignment: .leading)
                .accessibilityIdentifier("scheduled.by.\(item.id)")
        }
        .padding(ScheduledSectionMetrics.rowPadding)
        .frame(maxWidth: .infinity, minHeight: ScheduledSectionMetrics.rowHeight, alignment: .leading)
    }

    #if os(iOS)
    /// The iPhone's: what records, its competition and channel, who scheduled it; the time at the right.
    private func phoneLabel(_ item: ScheduledRecording, look: BookingLook, status: String?, by: String, channel: String?,
                            clash: Bool) -> some View {
        let place = [look.competition, channel].compactMap { $0 }.joined(separator: " · ")
        var lines: [RecordedPhoneRow<BookingArt>.Line] = []
        if !place.isEmpty { lines.append(.init(id: "scheduled.place.\(item.id)", words: place)) }
        if !by.isEmpty { lines.append(.init(id: "scheduled.by.\(item.id)", words: by)) }
        if let status {
            lines.append(.init(id: item.isBeaten ? "recordings.beaten.\(item.id)" : "scheduled.status.\(item.id)", words: status,
                               warning: clash))
        }
        return RecordedPhoneRow(title: item.title, followed: look.followed, lines: lines,
                                trailing: ScheduledRules.startTime(item.start), trailingNote: clash ? "Clash" : nil,
                                mark: PigScheduleMark.state(status: item.status), artWidth: ScheduledSectionMetrics.artWidth) {
            BookingArt(look: look, client: model.client)
        }
    }
    #endif

    // MARK: The pop-up (Mock 21)

    private func makeRequest(for item: ScheduledRecording, look: BookingLook) -> BookingRequest? {
        let rules = store.rules
        let actions = ScheduledRules.actions(item, rules: rules)
        guard !actions.isEmpty else { return nil } // being cancelled: nothing to do
        var titles: [ScheduledRules.Action: String] = [:]
        for action in actions { titles[action] = ScheduledRules.actionTitle(action, item, rules: rules) }
        let header = look.header(title: item.title)
        let meta = [RecordingsHome.when(item.start, now: Date()), item.isWaitingForChannel ? nil : item.channel_name,
                    ScheduledRules.scheduledBy(item, rules: rules)].compactMap { $0 }.joined(separator: " · ")
        return BookingRequest(item: item, actions: actions, titles: titles, look: header, meta: meta,
                              loss: actions.contains(.chooseInstead) ? item.chooseLossText(in: model.schedules) : nil)
    }

    private func press(_ item: ScheduledRecording, look: BookingLook) {
        request = makeRequest(for: item, look: look)
    }

    private func picked(_ action: ScheduledRules.Action, _ asked: BookingRequest) {
        // The booking as it is now: one that started recording (or went) since the pop-up opened is asked again.
        guard let current = bookings.first(where: { $0.id == asked.item.id }) else {
            request = nil
            return
        }
        guard ScheduledRules.actions(current, rules: store.rules) == asked.actions,
              ScheduledRules.isAsShown(asked.item, loss: asked.loss, now: current, in: model.schedules) else {
            request = makeRequest(for: current, look: bookingLook(current))
            return
        }
        let model = model, presenter = presenter, rules = store.rules
        switch ScheduledRules.outcome(action, current, confirming: asked.confirming) {
        case .ask:
            // Mark (SPEC Q4, 18 Dec): a recording in progress asks first (it cannot be put back); the card turns into
            // the question.
            var confirm = asked
            confirm.confirming = true
            request = confirm
            return
        case .stopNow:
            // Answered: stops at once, with no Undo. Codex validation (medium): started now, not when the pop-up has
            // closed (playback elsewhere closing every cover would drop it), and never dropped while another change is
            // sent (`cancelCommitted` waits for it).
            removing = "s:\(current.id)"
            Task { await model.cancelCommitted(current) }
        case .withUndo(let words):
            removing = "s:\(current.id)"
            after.choose {
                // A game waiting for its channel is its rule (as today): Cancel removes the rule, with Undo.
                if let rule = PendingGames.rule(of: current, in: rules) {
                    _ = model.removeRuleWithUndo(rule, message: words, presenter: presenter)
                } else {
                    model.cancelWithUndo(current, message: words, presenter: presenter)
                }
            }
        case .change:
            // #681: after this pop-up has closed (pop-ups never stack), the record page as Change recording.
            let row = "s:\(current.id)"
            after.choose {
                // The booking as the list has it once the pop-up has gone.
                guard let latest = model.schedules.first(where: { $0.id == current.id }),
                      let request = model.changeRequest(for: latest) else { return }
                // Cancel recording or Stop on that page removes this row: focus leaves for its neighbour, as from here.
                removing = row
                presenter.present(.record(request))
            }
        case .chooseInstead:
            after.choose { choosing = current }
        }
        request = nil
    }

    private func runAfter() {
        guard let action = after.take() else { return }
        action()
    }

    /// Mac gate (1.18.1): the toast's end puts focus back (`FocusAfterToast`): its Undo's item, else the neighbour.
    private func refocus(after end: AppPresenter.UndoEnd?) {
        #if os(tvOS)
        guard let end, let saved = afterToast, saved.toast == end.id else { return }
        afterToast = nil
        guard let target = FocusAfterToast.target(saved, toast: end.id, undone: end.undone, hadFocus: end.hadFocus,
                                                  shown: bookings.map { "s:\($0.id)" }) else { return }
        Task { focus = target }
        #endif
    }

    /// Focus after a removal: the next row, else the previous (TV).
    private func moveFocus(old: [Int], new: [Int]) {
        #if os(tvOS)
        let order = old.map { "s:\($0)" }
        let removed = Set(order).subtracting(new.map { "s:\($0)" })
        guard !removed.isEmpty else { return }
        let from = focus ?? removing
        removing = nil
        guard let from, removed.contains(from) else { return }
        let target = ScheduledRules.focusAfterRemoval(order: order, removed: removed, focused: from)
        // Codex check of 661: saved with no neighbour too (Undo brings it back); the first removal under a toast keeps it.
        if let toast = presenter.pendingUndo?.id, afterToast?.toast != toast {
            afterToast = .init(toast: toast, removed: from, target: target, order: order)
        }
        if let target { Task { focus = target } }
        #else
        removing = nil
        #endif
    }
}

/// A booking's art: the two teams' badges, else the competition's logo, else the programme's art; nothing else (never
/// invented art).
struct BookingArt: View {
    let look: BookingLook
    let client: APIClient

    var body: some View {
        Group {
            if look.showsBadges {
                HStack(spacing: PigSpacing.xs) {
                    ForEach(0..<2, id: \.self) { index in
                        SportBadge(name: look.sides[index].name, logo: look.sides[index].logo, league: look.league ?? "",
                                   client: client, size: ScheduledSectionMetrics.badge,
                                   monogram: RecordingsTV.monogram(look.sides[index].name))
                    }
                }
            } else if let logo = look.competitionLogo {
                SportCompetitionLogo(logo: logo, client: client, height: ScheduledSectionMetrics.artHeight,
                                     maxWidth: ScheduledSectionMetrics.artWidth)
            } else if let image = look.image {
                ChannelArtwork(logo: image, client: client, fill: true)
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// The booking's pop-up (Mock 21): its header, then its one action (focused), Change recording (#681), and a clash's
/// "Record this one instead" with what it can cost.
/// No confirmation and no explanation line; Back or a tap outside closes it.
struct BookingOptionsCard: View {
    let request: BookingRequest
    let client: APIClient
    let pick: (ScheduledRules.Action) -> Void
    let close: () -> Void
    @FocusState private var focused: ScheduledRules.Action?
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            if request.confirming {
                question
            } else {
                options
            }
        }
        .recordedPopUp()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, request.confirming ? .stop : request.actions.first)
        .onAppear { focused = request.confirming ? .stop : request.actions.first }
        .onChange(of: request.confirming) { _, now in if now { focused = .stop } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scheduled.options")
    }

    /// Mark (SPEC Q4): "Stop recording X?" with Stop recording / Keep recording (as the 1.17.0 Stop and delete asks).
    private var question: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(ScheduledRules.stopQuestion(request.item)).font(.system(size: RecordedText.title, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(ScheduledRules.stopMessage).font(.system(size: RecordedText.meta))
                    .foregroundStyle(Color.pigSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("scheduled.stop.question")
            Button { pick(.stop) } label: {
                Text(ScheduledRules.stopConfirm).foregroundStyle(Color.pigDangerText).lineLimit(1)
            }
            .buttonStyle(RecordedRowStyle())
            .focused($focused, equals: .stop)
            .accessibilityIdentifier("scheduled.stop.confirm")
            Button(action: close) {
                Text(ScheduledRules.stopKeep).foregroundStyle(Color.pigText).lineLimit(1)
            }
            .buttonStyle(RecordedRowStyle())
            .accessibilityIdentifier("scheduled.stop.keep")
        }
    }

    private var options: some View {
            VStack(spacing: PigSpacing.s) {
                ForEach(request.actions) { action in
                    Button { pick(action) } label: {
                        Text(request.titles[action] ?? "")
                            .foregroundStyle(action == .stop ? Color.pigDangerText : Color.pigText).lineLimit(1)
                    }
                    .buttonStyle(RecordedRowStyle())
                    .focused($focused, equals: action)
                    .accessibilityHint(action == .chooseInstead ? request.loss ?? "" : "")
                    .accessibilityIdentifier("scheduled.option.\(action.rawValue)")
                }
                if let loss = request.loss {
                    Text(loss).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("scheduled.option.loss")
                }
            }
    }
}

/// A clash's "Record this one instead" asks first (it makes another recording wait): the question and its one answer. Back
/// or a tap outside leaves things as they are.
private struct ChooseInsteadCard: View {
    let title: String
    let message: String
    let choose: () -> Void
    let close: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(title).font(.system(size: RecordedText.title, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(message).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button(action: choose) { Text("Record this one").foregroundStyle(Color.pigText).lineLimit(1) }
                .buttonStyle(RecordedRowStyle())
                .focused($focused)
                .accessibilityIdentifier("scheduled.choose.confirm")
        }
        .recordedPopUp()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, true)
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scheduled.choose")
    }
}

// MARK: Recurring (Mock 22)

struct RecordingsRecurringSection: View {
    let model: BrowseModel
    let presenter: AppPresenter
    @ObservedObject var sport: SportFrontModel
    var phone = false
    @State private var request: RuleRequest?
    @State private var after = PigPopUpDeferredChoice<@MainActor () -> Void>()
    @State private var removing: String?
    @State private var afterToast: FocusAfterToast.Saved?
    #if os(tvOS)
    @FocusState private var focus: String?
    #endif

    private var store: RecordingsStore { model.recordingStore }
    private var groups: [ScheduledRules.RuleGroup] {
        ScheduledRules.recurring(store.rules, hidden: store.pendingRemovals)
    }

    var body: some View {
        let groups = groups
        Group {
            if let error = store.rulesError, groups.isEmpty {
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    Text(error).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("rules.error")
                    Button(PageWords.tryAgain) { Task { await model.reloadRules() } }
                        .pigSecondaryButton()
                        .accessibilityIdentifier("rules.retry")
                }
                .padding(.vertical, PigSpacing.l)
            } else if !store.rulesLoaded && groups.isEmpty {
                ScheduledRowsPlaceholder(rows: 3)
            } else if groups.isEmpty {
                ScheduledSectionEmpty(text: ScheduledRules.noRecurring, identifier: "recurring.empty")
            } else {
                list(groups)
            }
        }
        .onChange(of: groups.flatMap { $0.rules.map(\.id) }) { old, new in moveFocus(old: old, new: new) }
        .onChange(of: presenter.lastUndoEnd) { _, end in refocus(after: end) }
        .pigPopUp(item: $request, afterClose: runAfter) { asked in
            RuleOptionsCard(request: asked, client: model.client, stop: { stopPicked(asked) }, close: { request = nil })
                .pigPopUpPresentation(width: .narrow)
        }
        .closesForOutsidePlay { request = nil }
        .task { await model.reloadRules() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recurring.section")
    }

    private func list(_ groups: [ScheduledRules.RuleGroup]) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: PigSpacing.section) {
                ForEach(groups) { entry in
                    VStack(alignment: .leading, spacing: PigSpacing.s) {
                        Text(entry.group.title).font(.system(size: RecordedText.heading, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("recurring.group.\(entry.group.rawValue)")
                        if !phone {
                            ScheduledColumnHeads(titles: ["Recording rule", "Coverage", "Next recording"],
                                                 widths: [nil, ScheduledSectionMetrics.coverageWidth, ScheduledSectionMetrics.nextWidth],
                                                 leading: ScheduledSectionMetrics.badge + ScheduledSectionMetrics.columnGap)
                        }
                        ForEach(entry.rules) { rule in row(rule) }
                    }
                }
            }
            .padding(.vertical, PigSpacing.s)
            .padding(.bottom, PigSpacing.l)
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .recordingsUnderHeader(phone: phone)
        #if os(iOS)
        .refreshable { await model.loadRecordings(); await model.reloadRules() }
        #endif
    }

    private func teamLook(_ rule: RecordingRule) -> (logo: String?, followed: Bool) {
        guard rule.kind == "team" || rule.kind == "sport" else { return (nil, false) }
        let follows = sport.front?.follows ?? []
        let follow = follows.first { RecordingTeams.same($0.name, rule.match) && RecordingTeams.same(rule.match, $0.name) }
            ?? follows.first { $0.name.caseInsensitiveCompare(rule.match) == .orderedSame }
        let known = RecordingTeams.known(games: sport.front?.games ?? [], follows: follows)
        return (follow?.cachedLogo ?? RecordingTeams.logo(for: rule.match, in: known), follow != nil)
    }

    private func row(_ rule: RecordingRule) -> some View {
        let next = ScheduledRules.next(rule, schedules: model.schedules, hidden: store.pendingRemovals)
        let nextWords = ScheduledRules.nextWords(rule, next: next, now: Date())
        // #450 (1.20.1): the dot while its booking records; the team's next game (no booking of the rule's own) ringed
        // when booked by any schedule, plain while not booked yet.
        // #450 (Codex R1, medium): booked as the scheduled list held here says, once one has been read (the rules'
        // `booked` is as old as the rules, which a cancel does not reload).
        // #450 (Codex R2, medium): through `heldSchedules`, which the row observes (`schedulesRead`): a first read whose
        // list is unchanged (empty) takes a stale ring away at once, not at an unrelated redraw.
        let nextMark = ScheduledRules.nextMark(rule, next: next, schedules: store.heldSchedules,
                                               hidden: store.pendingRemovals.union(store.uncertainRemovals.keys))
        let hasNext = ScheduledRules.hasNext(rule, next: next)
        let coverage = ScheduledRules.coverage(rule)
        let detail = ScheduledRules.ruleDetail(rule)
        let team = teamLook(rule)
        let id = "r:\(rule.id)"
        return Button { press(rule, coverage: coverage, next: nextWords, team: team) } label: {
            RuleRowLabel(rule: rule, team: team, detail: detail, coverage: coverage, nextWords: nextWords, nextMark: nextMark, hasNext: hasNext,
                         client: model.client, phone: phone)
            .background(team.followed ? Color.pigSelection : .clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: Color.pigSurface))
        #if os(tvOS)
        .focused($focus, equals: id)
        #endif
        .accessibilityLabel([rule.match, team.followed ? "Following" : nil, detail, coverage, "Next recording: \(nextWords)",
                             next == nil ? nextMark?.words : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(ScheduledRules.stopTitle(rule))
        .accessibilityIdentifier("recurring.row.\(rule.id)")
    }

    private func press(_ rule: RecordingRule, coverage: String, next: String, team: (logo: String?, followed: Bool)) {
        var look = RecordedLook(title: rule.match)
        look.followed = team.followed
        look.isSport = rule.kind != "series"
        look.logo = nil
        request = RuleRequest(rule: rule, look: look, meta: [ScheduledRules.ruleDetail(rule), coverage, next]
            .compactMap { $0 }.joined(separator: " · "))
    }

    private func stopPicked(_ asked: RuleRequest) {
        // The rule as listed now: one that went (or was turned off) meanwhile is left alone.
        guard let current = groups.flatMap(\.rules).first(where: { $0.id == asked.rule.id }) else {
            request = nil
            return
        }
        let model = model, presenter = presenter
        let words = ScheduledRules.stoppedWords(current)
        removing = "r:\(current.id)"
        // The same change as Settings › Sport's Record all games off (the rule deleted once the Undo runs out): the team's
        // pop-up shows it off at once, and Undo puts both back. Recordings and one-off bookings stay (C-M).
        after.choose { _ = model.removeRuleWithUndo(current, message: words, presenter: presenter) }
        request = nil
    }

    private func runAfter() {
        guard let action = after.take() else { return }
        action()
    }

    /// Mac gate (1.18.1): the toast's end puts focus back (`FocusAfterToast`): its Undo's item, else the neighbour.
    private func refocus(after end: AppPresenter.UndoEnd?) {
        #if os(tvOS)
        guard let end, let saved = afterToast, saved.toast == end.id else { return }
        afterToast = nil
        guard let target = FocusAfterToast.target(saved, toast: end.id, undone: end.undone, hadFocus: end.hadFocus,
                                                  shown: groups.flatMap { $0.rules.map { "r:\($0.id)" } }) else { return }
        Task { focus = target }
        #endif
    }

    private func moveFocus(old: [Int], new: [Int]) {
        #if os(tvOS)
        let order = old.map { "r:\($0)" }
        let removed = Set(order).subtracting(new.map { "r:\($0)" })
        guard !removed.isEmpty else { return }
        let from = focus ?? removing
        removing = nil
        guard let from, removed.contains(from) else { return }
        let target = ScheduledRules.focusAfterRemoval(order: order, removed: removed, focused: from)
        // Codex check of 661: saved with no neighbour too (Undo brings it back); the first removal under a toast keeps it.
        if let toast = presenter.pendingUndo?.id, afterToast?.toast != toast {
            afterToast = .init(toast: toast, removed: from, target: target, order: order)
        }
        if let target { Task { focus = target } }
        #else
        removing = nil
        #endif
    }
}

/// A rule's row: in columns; on the iPhone its coverage and its next recording under its name.
private struct RuleRowLabel: View {
    let rule: RecordingRule
    let team: (logo: String?, followed: Bool)
    let detail: String?
    let coverage: String
    let nextWords: String
    let nextMark: PigRecordingState?
    let hasNext: Bool
    let client: APIClient
    let phone: Bool

    var body: some View {
        #if os(iOS)
        if phone { onPhone } else { columns }
        #else
        columns
        #endif
    }

    @ViewBuilder
    private var badge: some View {
        if rule.kind == "team" || rule.kind == "sport" {
            SportBadge(name: rule.match, logo: team.logo, league: "", client: client,
                       size: ScheduledSectionMetrics.badge, monogram: RecordingsTV.monogram(rule.match))
        } else {
            Color.clear
        }
    }

    #if os(iOS)
    private var onPhone: some View {
        HStack(alignment: .center, spacing: PigSpacing.m) {
            badge
                .frame(width: ScheduledSectionMetrics.badge, height: ScheduledSectionMetrics.badge)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(rule.match).font(.system(size: RecordedPhoneMetrics.rowTitle, weight: .bold)).lineLimit(1)
                    SportFollowStar(followed: team.followed)
                }
                Text([detail, coverage].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Color.pigSecondary).lineLimit(2)
                    .accessibilityIdentifier("recurring.coverage.\(rule.id)")
                HStack(spacing: PigSpacing.xs) {
                    if let nextMark { PigRecordingMark(state: nextMark, size: 12).accessibilityHidden(true) }
                    Text(nextWords).foregroundStyle(hasNext ? Color.pigText : Color.pigSecondary).pigFigures().lineLimit(1)
                }
                .accessibilityIdentifier("recurring.next.\(rule.id)")
            }
            .font(.system(size: RecordedPhoneMetrics.rowDetail))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(RecordedPhoneMetrics.rowPadding)
        .frame(maxWidth: .infinity, minHeight: ScheduledSectionMetrics.rowHeight, alignment: .leading)
    }
    #endif

    private var columns: some View {
        HStack(alignment: .center, spacing: ScheduledSectionMetrics.columnGap) {
            badge
                .frame(width: ScheduledSectionMetrics.badge, height: ScheduledSectionMetrics.badge)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                HStack(spacing: PigSpacing.xs) {
                    Text(rule.match).font(.system(size: RecordedText.row, weight: .bold)).lineLimit(1)
                    SportFollowStar(followed: team.followed)
                }
                if let detail {
                    Text(detail).font(.system(size: RecordedText.meta)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(coverage).font(.system(size: RecordedText.meta)).lineLimit(2)
                .frame(width: ScheduledSectionMetrics.coverageWidth, alignment: .leading)
                .accessibilityIdentifier("recurring.coverage.\(rule.id)")
            HStack(spacing: PigSpacing.xs) {
                if let nextMark { PigRecordingMark(state: nextMark).accessibilityHidden(true) }
                Text(nextWords).font(.system(size: RecordedText.meta)).foregroundStyle(hasNext ? Color.pigText : Color.pigSecondary)
                    .pigFigures().lineLimit(1)
            }
            .frame(width: ScheduledSectionMetrics.nextWidth, alignment: .leading)
            .accessibilityIdentifier("recurring.next.\(rule.id)")
        }
        .padding(ScheduledSectionMetrics.rowPadding)
        .frame(maxWidth: .infinity, minHeight: ScheduledSectionMetrics.rowHeight, alignment: .leading)
    }
}

/// The rule's pop-up (Mock 22): its header, then its one action, "Stop recording Arsenal games" (focused). No Keep button
/// (Back or a tap outside closes it) and no confirmation.
struct RuleOptionsCard: View {
    let request: RuleRequest
    let client: APIClient
    let stop: () -> Void
    let close: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.pigPopUpCover) private var cover

    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.m) {
            RecordedHeader(look: request.look, meta: request.meta, client: client)
            Button(action: stop) {
                Text(ScheduledRules.stopTitle(request.rule)).foregroundStyle(Color.pigDangerText).lineLimit(1)
            }
            .buttonStyle(RecordedRowStyle())
            .focused($focused)
            .accessibilityIdentifier("recurring.option.stop")
        }
        .recordedPopUp()
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($focused, true)
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recurring.options")
    }
}

// MARK: Pieces

/// A section's column headings, in the rows' widths (nil: the flexible column).
struct ScheduledColumnHeads: View {
    let titles: [String]
    let widths: [CGFloat?]
    var leading: CGFloat = 0

    var body: some View {
        HStack(spacing: ScheduledSectionMetrics.columnGap) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                let width = widths.indices.contains(index) ? widths[index] : nil
                if let width {
                    Text(title).frame(width: width, alignment: .leading)
                } else {
                    Text(title).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.system(size: RecordedText.meta, weight: .semibold))
        .foregroundStyle(Color.pigSecondary)
        .lineLimit(1)
        .padding(.leading, ScheduledSectionMetrics.rowPadding.leading + leading)
        .padding(.trailing, ScheduledSectionMetrics.rowPadding.trailing)
        .accessibilityHidden(true)
    }
}

/// Item 4: an empty section, words only (no hint, no button).
struct ScheduledSectionEmpty: View {
    let text: String
    let identifier: String

    var body: some View {
        Text(text).font(.system(size: RecordedText.title)).foregroundStyle(Color.pigSecondary)
            .padding(.vertical, PigSpacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(tvOS)
            .focusable() // the remote can rest here, so the strip above stays reachable
            #endif
            .accessibilityIdentifier(identifier)
    }
}
