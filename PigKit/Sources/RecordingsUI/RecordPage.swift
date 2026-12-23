import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

// MARK: The page

package struct RecordPage: View {
    /// Not observed (audit R05): the page draws the action state and the logos.
    package let model: BrowseModel
    private let actions: ActionState
    /// The schedules, so Change recording follows its schedule while open (it starts recording, or ends).
    private let store: RecordingsStore
    package let presenter: AppPresenter
    /// The request as opened; `request` is it for the chosen airing (`RecordPlan.forAiring`).
    package let opened: RecordRequest
    package let close: () -> Void
    private var request: RecordRequest { RecordPlan.forAiring(opened, airingIndex) }

    /// #358: the main page, or one of the two pages its rows open (inside the same sheet, with Back).
    package enum Screen: Hashable { case main, channel, extra }

    @State private var screen: Screen = .main
    @State private var what: RecordPlan.What = .this
    /// What the person changed in Extra time, per field (nil: untouched, never sent).
    @State private var draft: RecordPlan.PadDraft
    /// Settings' padding as this opening read it (`BrowseModel.loadRecordDefaults`); nil until then: the steppers that
    /// depend on it wait (never a copy from an earlier page).
    @State private var defaults: RecordPlan.PadDefaults?
    @State private var airingIndex = 0
    @State private var error: String?
    @State private var busy = false
    /// The primary button is at work (`busy` is on while a recording stops too).
    @State private var saving = false
    /// B2: the recording in progress whose Stop is being confirmed.
    @State private var stopping: ScheduledRecording?
    /// #452 (Codex R2, high): the presenter's presentation this card is (`AppPresenter.generation` as it first drew).
    @State private var shownAs: Int
    private enum Focus: Hashable { case primary, cancel, channelRow, extraRow, channel(Int), before, after }
    @FocusState private var focus: Focus?
    /// 1.11.1 (item 13): non-nil in the iPad's pop-up host (a card over the blurred page, not a form sheet).
    @Environment(\.pigPopUpCard) private var hosted

    package init(model: BrowseModel, presenter: AppPresenter, request: RecordRequest, close: @escaping () -> Void) {
        self.model = model
        self.actions = model.actions
        self.store = model.recordingStore
        self.presenter = presenter
        self.opened = request
        self.close = close
        _draft = State(initialValue: .opening(request))
        _error = State(initialValue: request.error)
        _airingIndex = State(initialValue: RecordPlan.openingAiring(request))
        _shownAs = State(initialValue: presenter.generation)
        #if DEBUG
        // T3 screenshots: PIGTV_UI_TEST_RECORD_PAGE=channel | extra opens the page on the Channel or Extra time page.
        switch ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORD_PAGE"] {
        case "channel", "quality": _screen = State(initialValue: .channel)
        case "extra": _screen = State(initialValue: .extra)
        default: break
        }
        #endif
    }

    private var airing: RecordRequest.Airing? {
        request.airings.indices.contains(airingIndex) ? request.airings[airingIndex] : request.airings.first
    }
    private var changing: Bool { request.schedule != nil }
    /// Change recording's schedule as it is now (nil: gone, or not Change recording).
    private var live: ScheduledRecording? { request.schedule.flatMap { RecordPlan.live($0, in: model.schedules) } }
    private var gone: Bool { changing && live == nil }
    private var primaryOff: Bool { busy }
    /// The primary button's words; nil: not drawn (the Apple TV, something set to record with nothing changed). While it
    /// saves it stays, whatever the list says meanwhile.
    private var primaryWords: String? {
        if look == .tv, changing {
            return RecordPlan.savingTitle(changed: saving || live.flatMap { draft.change($0) } != nil, gone: gone)
        }
        return RecordPlan.primaryTitle(what, request: request, leagueLabel: leagueLabel)
    }
    /// Where focus arrives: the primary button, else the row that can be changed, never Cancel recording.
    private var arrival: Focus { primaryWords == nil ? .extraRow : .primary }
    private var leagueLabel: String? { request.league.flatMap { model.sportFront.labels[$0] } }
    /// #345: "Don't record it" (a game set to record once listed): nothing to pad.
    private var stopsWaiting: Bool { what == .this && request.listing?.offer != nil && request.listing?.offer != .record }
    private var usual: RecordPlan.Usual { RecordPlan.usual(what, request: request, settings: defaults) }
    /// The schedule as the list has it now (Set to record), else as it opened.
    private var scheduleNow: ScheduledRecording? { live ?? request.schedule }
    private var shownBefore: Int? { RecordPlan.PadDraft.shown(draft.before, schedule: scheduleNow?.startEarly, usual: usual.before) }
    private var shownAfter: Int? { RecordPlan.PadDraft.shown(draft.after, schedule: scheduleNow?.finishLate, usual: usual.after) }
    /// Start early cannot change once it records, nor anything once the schedule has gone.
    private var startLocked: Bool { changing && (live.map { !RecordPlan.canChangeStartEarly($0) } ?? true) }
    private var started: Bool { changing && live?.status == "recording" }
    /// The iPhone's layout. By the device, not the size class: inside the iPad's card the width can be compact too.
    private var compact: Bool {
        #if os(tvOS)
        false
        #else
        PigPopUpShape.device == .sheet
        #endif
    }
    /// 1.12.1 (I1): the design drawn: the Apple TV's, its iPad translation, or the iPhone's sheet.
    private var look: RecordPopUpLook {
        #if os(tvOS)
        .tv
        #else
        compact ? .phone : .pad
        #endif
    }
    /// The rows' group: filled with no border in the Apple TV design (the TV and iPad), outlined on the iPhone.
    private var groupFill: Color { look.groupBorder ? Metrics.groupFill : Color.pigRaised }

    package var body: some View {
        let now = Date()
        page(now: now)
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        // Back (Menu) on the Channel or Extra time page returns to the main page; on the main page it closes the sheet.
        .onExitCommand(perform: screen == .main ? nil : { show(.main) })
        #endif
        #if os(tvOS)
        // 1.5.0 (R5, Q2 A): a centred card over the page it came from, dimmed and blurred, not a full-screen page.
        // 1.12.0 (item 1): through the one pop-up background (S16), never one of its own.
        .pigPopUpBackground()
        #endif
        .modifier(SheetSize(screen: screen, compact: compact, hosted: hosted != nil))
        .interactiveDismissDisabled(busy)
        // 1.11.1 (item 13): the iPad's pop-up stays up while it saves, as its sheet did.
        .pigPopUpDismissDisabled(busy)
        .defaultFocus($focus, arrival)
        .accessibilityIdentifier("record.page")
        .stopRecordingQuestion($stopping, stop: stop)
        // Codex 5a round 1: once it records, Start early shows (and keeps) the schedule's own value, never an edit that
        // the server would refuse; the list is refreshed while Change recording is open.
        // Codex sign-off of #347: a card listing cancellations waits for a newer scheduled-list read; while open, every
        // accepted read is published to it, even one with the same rows.
        .onAppear { if opened.serverCancelling != nil { store.readWaiters += 1 } }
        .onDisappear { if opened.serverCancelling != nil { store.readWaiters = max(0, store.readWaiters - 1) } }
        // Another airing chosen: nothing changed on it yet (its own schedule's padding, else the usual), and "This game".
        .onChange(of: airingIndex) {
            draft = .opening(request)
            what = .this
        }
        // Codex review of 366 and sign-off of 368 (high): Settings' padding, read each time the page opens; the steppers
        // wait for it (a failed read leaves them off, and Record still works with the padding untouched, so the server
        // applies its own).
        .task { defaults = await model.loadRecordDefaults() }
        .task(id: changing) {
            guard changing, !model.isFixture else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                await model.loadRecordingsIfStale(maxAge: 19, quietly: true) // #239: shared with any other page
            }
        }
    }

    /// Opens a page of the sheet and puts focus where it belongs: on a page, its chosen row; back on the main page, the
    /// row that opened it (the web's window does the same).
    private func show(_ next: Screen) {
        let from = screen
        screen = next
        let target: Focus?
        switch next {
        case .main: target = from == .channel ? .channelRow : from == .extra ? .extraRow : arrival
        case .channel:
            if look.qualityRow {
                // 1.12.0 (item 12): the ticked feed's row (a folded twin focuses the row it is in).
                let rows = RecordPlan.qualityRows(request)
                target = .channel(FeedQualityLabel.tickedRow(rows, chosen: airingIndex).map { rows[$0].copy } ?? airingIndex)
            } else {
                target = .channel(airingIndex)
            }
        case .extra: target = startLocked ? .after : .before
        }
        Task { @MainActor in focus = target }
    }

    /// The television's cover, the iPad's card or the iPhone's sheet (both in the pop-up host).
    @ViewBuilder
    private func page(now: Date) -> some View {
        #if os(iOS)
        if PigPopUpShape.device == .sheet {
            PigPopUpSheet(close: { if !busy { close() } }) { card(now: now) }
        } else if hosted != nil {
            // 1.11.1 (items 13-14): a card over the blurred page, as every iPad pop-up, not a form sheet with a page
            // background of its own: the medium card's width, hugging its page up to the screen's room. A tap outside
            // closes it unless it is saving.
            GeometryReader { proxy in
                PadCard(width: .medium, chrome: false, close: { if !busy { close() } }) {
                    PadHugScroll(cap: CGFloat(PadCardMetrics.maxHeight(screen: Double(proxy.size.height)))) {
                        card(now: now).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(width: CGFloat(PadCardWidth.medium.fitted(screen: Double(proxy.size.width))))
                    .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
                }
            }
            .ignoresSafeArea(.container)
        } else {
            sheetPage(now: now)
        }
        #else
        sheetPage(now: now)
        #endif
    }

    private func sheetPage(now: Date) -> some View {
        ZStack {
            #if !os(tvOS)
            PigPageBackground().ignoresSafeArea()
            #endif
            GeometryReader { geometry in
                ScrollView {
                    VStack {
                        card(now: now)
                            .frame(maxWidth: Metrics.cardWidth)
                            .padding(Metrics.outer)
                    }
                    .frame(maxWidth: .infinity, minHeight: Metrics.centred ? geometry.size.height : nil,
                           alignment: Metrics.centred ? .center : .top)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func card(now: Date) -> some View {
        VStack(alignment: .leading, spacing: look == .phone ? PigSpacing.m : Metrics.gap) {
            switch screen {
            case .main: mainPage(now: now)
            case .channel:
                // 1.12.0 (item 12): the Quality ✓ list; 1.12.1 (I1, S17): the iPad's too. The iPhone keeps its Channel page.
                if look.qualityRow { qualityPage(now: now) } else { channelPage(now: now) }
            case .extra: extraPage
            }
        }
        .pigPopUpPadding(Metrics.padding)
        // #340: flat, as the rest of the app: no drop shadow. On iPhone and iPad the sheet itself is the surface (Mark's
        // designs); the television's cover draws the card.
        .background(Metrics.cardFill, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(changing ? "Change recording of \(request.title)" : "Record \(request.title)")
    }

    // MARK: Main page

    @ViewBuilder
    private func mainPage(now: Date) -> some View {
        #if os(iOS)
        if look == .phone { sheetHeading(now: now) } else { header(now: now) }
        #else
        header(now: now)
        #endif
        if changing {
            stateLine
        } else {
            // 1.12.0 (item 12): a game's pop-up on the TV has no pills (header, Quality, Extra time, Record); 1.12.1 (I1):
            // the iPad's neither.
            let whats = RecordPlan.shownWhats(request, gamePills: look.gamePlanPills)
            if whats.count > 1 { whatSwitch(whats) }
        }
        #if os(iOS)
        if look == .phone { sheetRows } else { rows }
        #else
        rows
        #endif
        if let note = cardNote(now: now) {
            Text(note).font(Metrics.note).foregroundStyle(Color.pigSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        errorText
        #if os(iOS)
        if look == .phone { sheetButtons } else { buttons }
        #else
        buttons
        #endif
    }

    #if os(iOS)
    // MARK: The iPhone's sheet (iPhone design spec, section 6; `7-popups/B1`)

    /// The game's or the programme's name, when it is, and its badges or its channel's logo.
    private func sheetHeading(now: Date) -> some View {
        SportSheetHeading(title: request.title, detail: metaLine(now: now) ?? "", league: request.league, fill: sheetFill) {
            if request.teams.count == 2 {
                ForEach(Array(request.teams.enumerated()), id: \.offset) { _, team in
                    SportBadge(name: team.name, logo: team.logo, league: request.league ?? "", client: model.client,
                               size: SportSheetHeadingMetrics.badge)
                }
            } else if let airing {
                ChannelLogoTile(logo: model.logo(for: airing.channel), client: model.client, name: airing.channel.name,
                                size: Metrics.logo)
            }
        }
    }

    /// The two teams' colours, from the game's card on Sport; the competition's when it has none.
    private var sheetFill: SportCardTint.Fill {
        guard request.teams.count == 2, let game = request.listing?.game ?? model.sportFront.front?.game(request.gameId) else {
            return .league
        }
        return SportCardTint.look(game, followedSides: []).fill
    }

    /// Quality and Extra time, a row each.
    @ViewBuilder
    private var sheetRows: some View {
        let showsQuality = what == .this && airing != nil
        if showsQuality || !stopsWaiting {
            VStack(spacing: PigSheetRowMetrics.gap) {
                if showsQuality, let shown = airing {
                    let text = FeedQualityLabel.lines(measured: shown.measured, server: shown.quality, channelName: shown.channel.name)
                    sheetRow("Quality", value: text.title == FeedQualityLabel.unknown ? text.detail : text.title, id: "quality", opens: RecordPlan.qualityChoosable(opened, changing: changing),
                             label: "Quality, \(text.title), \(text.detail)") { show(.channel) }
                }
                if !stopsWaiting {
                    let words = RecordPlan.extraWords(before: shownBefore, after: shownAfter, usual: usual)
                    sheetRow("Extra time", value: words, id: "extra", opens: !gone, label: "Extra time, \(words)") { show(.extra) }
                }
            }
        }
    }

    /// Its name, its value at the right, and › when it opens a page; otherwise plain words.
    @ViewBuilder
    private func sheetRow(_ name: String, value: String, id: String, opens: Bool, label: String,
                          action: @escaping () -> Void) -> some View {
        let words = HStack(spacing: PigSpacing.s) {
            Text(name)
            Spacer(minLength: PigSpacing.m)
            Text(value).fontWeight(.regular).foregroundStyle(Color.pigSecondary).pigFigures()
            if opens {
                Image(systemName: "chevron.right").font(Metrics.chevron).foregroundStyle(Color.pigSecondary)
                    .accessibilityHidden(true)
            }
        }
        Button(action: action) { words }
            .buttonStyle(PigSheetRowStyle())
            .allowsHitTesting(opens)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(opens ? .isButton : .isStaticText)
            .accessibilityRemoveTraits(opens ? .isStaticText : .isButton)
            .accessibilityAction { if opens { action() } }
            .accessibilityIdentifier("record.row.\(id)")
    }

    /// The action at the foot. A new one: Record. Set to record: Cancel recording (Stop recording), and Save under it once
    /// something has changed. There is no Done or Cancel: a swipe down or a tap outside closes it.
    @ViewBuilder
    private var sheetButtons: some View {
        VStack(spacing: PigSheetRowMetrics.gap) {
            if changing {
                if let live {
                    let onAir = live.status == "recording"
                    Button { stopOrCancel(live) } label: {
                        // N7: red only while it is on air; cancelling a booking is an ordinary action.
                        Text(onAir ? "Stop recording" : "Cancel recording")
                            .foregroundStyle(onAir ? Color.pigDanger : Color.pigText)
                    }
                    .buttonStyle(PigSheetActionStyle(main: false))
                    .disabled(busy)
                    .accessibilityIdentifier("record.cancelRecording")
                    if saving || draft.change(live) != nil { sheetMain(RecordPlan.saveTitle) }
                }
            } else if cancelling {
                Button {} label: { Text(PageWords.cancelling) }
                    .buttonStyle(PigSheetActionStyle(main: false))
                    .disabled(true)
                    .accessibilityLabel(PageWords.cancellingLabel)
                    .accessibilityIdentifier("record.cancelling")
            } else {
                sheetMain(RecordPlan.primaryTitle(what, request: request, leagueLabel: leagueLabel))
            }
        }
        .padding(.top, PigSpacing.xs)
    }

    private func sheetMain(_ words: String) -> some View {
        Button { Task { await primary() } } label: { Text(words).pigMinimumScale(0.8, size: PigSheetRowMetrics.words) }
            .buttonStyle(PigSheetActionStyle())
            .disabled(primaryOff)
            .overlay { if busy { ProgressView() } }
            .accessibilityIdentifier("record.schedule")
    }
    #endif

    /// The one note under the rows, if any (#341).
    private func cardNote(now: Date) -> String? {
        if changing { return gone ? RecordPlan.goneText : nil }
        if let listing = request.listing { return RecordPlan.listingNote(listing) }
        return RecordPlan.streamNote(airing, now: now)
    }

    @ViewBuilder
    private var errorText: some View {
        if let error {
            Text(error).font(Metrics.note.weight(.semibold)).foregroundStyle(Color.pigWarningText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("record.error")
        }
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .center, spacing: Metrics.headerGap) {
            if request.teams.count == 2 {
                HStack(spacing: compact ? -PigSpacing.s : PigSpacing.s) {
                    ForEach(Array(request.teams.enumerated()), id: \.offset) { _, team in
                        SportBadge(name: team.name, logo: team.logo, league: request.league ?? "", client: model.client,
                                   size: Metrics.badge)
                    }
                }
                .accessibilityHidden(true)
            } else if let airing {
                ChannelLogoTile(logo: model.logo(for: airing.channel), client: model.client, name: airing.channel.name,
                                size: Metrics.logo)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                // Mark's iPhone design: no kicker line; the league leads the date line.
                if look.kicker {
                    Text(kicker).font(Metrics.kicker).tracking(Self.kickerTracking).foregroundStyle(Metrics.kickerColour).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(request.title).font(Metrics.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let when = metaLine(now: now) {
                    Text(when).font(Metrics.meta).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(2)
                        .accessibilityIdentifier("record.when")
                }
            }
        }
    }

    private var kicker: String { Self.kicker(league: leagueLabel ?? request.league) }

    /// Round 53, F6 A: the TV kicker is the word "Record" in sentence case, rose, untracked (the league is on the date
    /// line). 1.12.1 (I1): the iPad's too (it was "RECORD · LEAGUE", tracked, grey). The iPhone draws no kicker.
    package static func kicker(league: String?) -> String { "Record" }
    package static let kickerTracking: CGFloat = 0

    /// F6 A: the chosen option's name is rose on its 14% rose tint (TV; 1.12.1 I1: the iPad's Quality list too).
    package static func optionNameColor(chosen: Bool) -> Color {
        chosen ? Color.pigAccentText : Color.primary
    }

    /// F6 A: the league leads the date line ("NRL · Today · 7:50 am – 9:50 am") on every device: the kicker is "Record"
    /// (TV, and the iPad since 1.12.1) or absent (Mark's iPhone design).
    package static func metaLine(_ when: String, league: String?) -> String {
        guard let league, !league.isEmpty else { return when }
        return "\(league) · \(when)"
    }

    private func metaLine(now: Date) -> String? {
        RecordPlan.when(request, airing: airing, live: live, now: now).map { Self.metaLine($0, league: leagueLabel ?? request.league) }
    }

    /// Set to record: its state where What is (Recording now, Waiting to record, Ended).
    private var stateLine: some View {
        HStack(spacing: PigSpacing.s) {
            Circle().fill(gone ? Color.pigSecondary : Color.pigAccent).frame(width: Metrics.dot, height: Metrics.dot)
                .accessibilityHidden(true)
            Text(RecordPlan.stateWords(live ?? request.schedule, gone: gone))
                .font(Metrics.state).foregroundStyle(gone ? Color.pigSecondary : Color.pigAccentText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("record.state")
    }

    // MARK: What

    /// What as a switch: one choice per segment (#358, Mark's design A). 1.5.0 (R5) on the TV: three pills in the filter
    /// pills' look (chosen: the rose tint; focus: the rose fill), the team's short name in its pill.
    @ViewBuilder
    private func whatSwitch(_ whats: [RecordPlan.What]) -> some View {
        if look.pills {
            // 1.12.0 (item 2): one width, never cut. Codex R1 #14: a show's three always one row, the words shrinking to
            // fit their share (never 2 + 1); only four choices go 2 × 2 when they do not fit. Follow-up: past the smallest
            // size they wrap (`RecordPillLabel`), never "…". 1.12.1 (I1): the iPad's pills, at touch sizes.
            RecordPillRows(spacing: Metrics.pillSpacing) {
                ForEach(whats, id: \.self) { option in
                    let words = Self.pillWords(RecordPlan.title(option, request: request, leagueLabel: leagueLabel))
                    Button { what = option } label: {
                        RecordPillLabel(words: words, size: Metrics.pillSize, floor: Metrics.pillFloor)
                    }
                    #if os(tvOS)
                    .buttonStyle(PigRootPillStyle(selected: what == option, wraps: true))
                    #else
                    .buttonStyle(RecordPadPillStyle(selected: what == option))
                    #endif
                    .accessibilityLabel(words)
                    .accessibilityIdentifier("record.what.\(whatID(option))")
                }
            }
            .frame(maxWidth: .infinity)
            #if os(tvOS)
            .focusSection()
            #endif
            .accessibilityElement(children: .contain)
            .accessibilityLabel("What to record")
        } else {
            segmentSwitch(whats)
        }
    }

    /// A show pill's words. A show's three are fixed and short, so the UI tests drive the never-cut rule with longer
    /// ones (`PIGTV_UI_TEST_RECORD_LONG_PILLS=1`, DEBUG only; RecordPageUITests).
    package static func pillWords(_ words: String) -> String {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_RECORD_LONG_PILLS"] == "1" {
            return RecordPopUpRules.longFixturePillWords(words)
        }
        #endif
        return words
    }

    private func segmentSwitch(_ whats: [RecordPlan.What]) -> some View {
        HStack(spacing: PigSpacing.xs) {
            ForEach(whats, id: \.self) { option in
                let words = RecordPlan.title(option, request: request, leagueLabel: leagueLabel, short: compact)
                let on = what == option
                Button { what = option } label: {
                    Text(words).font(on ? Metrics.segmentOn : Metrics.segment)
                        .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(on ? Metrics.segmentOnText : Color.pigText)
                        .padding(.horizontal, PigSpacing.xs).padding(.vertical, Metrics.segmentPad)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(on ? Metrics.segmentOnFill : Color.clear,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .contentShape(Rectangle())
                }
                #if os(tvOS)
                .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.compact, lift: .control))
                #else
                .buttonStyle(PigPressStyle())
                #endif
                .accessibilityLabel(words)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("record.what.\(whatID(option))")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(PigSpacing.xs)
        .background(Metrics.segmentTrack, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to record")
    }

    private func whatID(_ what: RecordPlan.What) -> String {
        switch what {
        case .this: "this"
        case .everyNewEpisode: "newEpisodes"
        case .everyEpisode: "episodes"
        case .everyTeam: "team"
        case .everyLeague: "league"
        }
    }

    // MARK: The two rows

    /// Channel (only for this one: a rule records each on its own channel; none for a game the guide does not list yet)
    /// and Extra time (not for "Don't record it").
    @ViewBuilder
    private var rows: some View {
        let showsChannel = what == .this && airing != nil
        if showsChannel || !stopsWaiting {
            VStack(spacing: 0) {
                if showsChannel, let shown = airing, look.qualityRow {
                    // 1.12.0 (item 12, S17, Q6 A): Quality, not Channel: the feed's quality over its channel's name, ›
                    // opening the ✓ list inside the card; a single feed shows its quality and takes no focus. 1.12.1
                    // (I1): the iPad's too.
                    let text = FeedQualityLabel.lines(measured: shown.measured, server: shown.quality, channelName: shown.channel.name)
                    row("Quality", id: "quality", opens: RecordPlan.qualityChoosable(opened, changing: changing), focus: .channelRow,
                        label: "Quality, \(text.title), \(text.detail)") {
                        // Look review: an unknown quality is left out of the row (the list, where it is a choice, still says it).
                        if text.title == FeedQualityLabel.unknown {
                            Text(text.detail).font(Metrics.rowValue).lineLimit(1)
                        } else {
                            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                                Text(text.title).font(Metrics.rowValue).lineLimit(1)
                                Text(text.detail).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                            }
                        }
                    } action: { show(.channel) }
                } else if showsChannel, let shown = airing {
                    row("Channel", id: "channel", opens: RecordPlan.channelChoosable(opened, changing: changing), focus: .channelRow,
                        label: "Channel, \(shown.channel.name)\(shown.chip.map { ", \($0.spoken)" } ?? "")") {
                        Text(shown.channel.name).font(Metrics.rowValue).lineLimit(1)
                        if let chip = shown.chip { QualityBadge(chip: chip, font: Metrics.badgeFont) }
                    } action: { show(.channel) }
                }
                if showsChannel && !stopsWaiting { divider }
                if !stopsWaiting {
                    let words = RecordPlan.extraWords(before: shownBefore, after: shownAfter, usual: usual)
                    row("Extra time", id: "extra", opens: !gone, focus: .extraRow, label: "Extra time, \(words)") {
                        Text(words).font(Metrics.rowValue).lineLimit(1).pigFigures()
                    } action: { show(.extra) }
                }
            }
            .background(groupFill, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .overlay {
                if look.groupBorder {
                    RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
                }
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.pigBorder).frame(height: 1).padding(.leading, Metrics.rowInsets.leading)
            .accessibilityHidden(true)
    }

    /// A row of the main page: its name, its value, and › when it opens a page; otherwise plain words.
    @ViewBuilder
    private func row<Value: View>(_ name: String, id: String, opens: Bool, focus target: Focus, label: String,
                                  @ViewBuilder value: () -> Value, action: @escaping () -> Void) -> some View {
        let content = HStack(spacing: Metrics.rowGap) {
            Text(name).font(Metrics.rowName).foregroundStyle(Color.pigSecondary)
                .frame(width: Metrics.rowNameWidth, alignment: .leading)
            HStack(spacing: PigSpacing.s) { value() }
            Spacer(minLength: 0)
            if opens && Metrics.chevrons {
                Image(systemName: "chevron.right").font(Metrics.chevron).foregroundStyle(Color.pigSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(Metrics.rowInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        if opens {
            Button(action: action) { content.contentShape(Rectangle()) }
                #if os(tvOS)
                .buttonStyle(PigSurfaceButtonStyle(drawSurface: false, cornerRadius: PigRadius.card, lift: .row))
                #else
                .buttonStyle(PigPressStyle())
                .pigTouchTarget()
                #endif
                .focused($focus, equals: target)
                .accessibilityLabel(label)
                .accessibilityIdentifier("record.row.\(id)")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityIdentifier("record.row.\(id)")
        }
    }

    // MARK: Channel page

    private func subHeader(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            #if os(tvOS)
            // Menu is Back on the television; the line says where it goes.
            Label(request.title, systemImage: "chevron.left").font(Metrics.back).foregroundStyle(Color.pigSecondary)
                .lineLimit(1)
                .accessibilityHidden(true)
            #else
            Button { show(.main) } label: {
                Label("Back", systemImage: "chevron.left").font(Metrics.back).foregroundStyle(Color.pigAccentText)
            }
            .buttonStyle(PigPressStyle())
            .pigTouchTarget(alignment: .leading)
            .accessibilityIdentifier("record.back")
            #endif
            Text(title).font(Metrics.pageTitle).accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func channelPage(now: Date) -> some View {
        subHeader("Channel")
        let groups = RecordPlan.channelGroups(request)
        let timed = RecordPlan.channelsTimed(request)
        VStack(alignment: .leading, spacing: Metrics.channelGap) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                channelRow(group, index: index, last: index == groups.count - 1, timed: timed, now: now)
            }
        }
        .background(Metrics.listFill, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay {
            if look.groupBorder {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
    }

    /// One channel name: a tick on the chosen one, BEST on the first, its quality (D-65: a name carried in several
    /// qualities has a chip per quality to choose from); its day and times only when the airings differ in time.
    /// Choosing returns to the main page.
    @ViewBuilder
    private func channelRow(_ group: ChannelNameGroup<Int>, index: Int, last: Bool, timed: Bool, now: Date) -> some View {
        let on = group.indices.contains(airingIndex)
        // The row's words and its action follow the copy chosen in it, else its best; other airings stay their chips.
        let copy = RecordPlan.rowCopy(group, chosen: airingIndex)
        let option = request.airings[copy]
        let detail = RecordPlan.channelDetail(option, timed: timed, now: now)
        let name = group.choosesQuality ? group.name : option.channel.name
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            Button { choose(copy) } label: {
                HStack(spacing: Metrics.rowGap) {
                    Image(systemName: "checkmark").font(Metrics.tick).foregroundStyle(Color.pigAccentText)
                        .opacity(on ? 1 : 0)
                        .frame(width: Metrics.tickWidth)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                        Text(name).font(Metrics.channelName).lineLimit(1).foregroundStyle(Self.optionNameColor(chosen: on))
                        if let detail {
                            Text(detail).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if index == 0 {
                        Text("Best").font(Metrics.best).foregroundStyle(Color.pigSecondary)
                    }
                    if !group.choosesQuality, let chip = option.chip { QualityBadge(chip: chip, font: Metrics.badgeFont) }
                }
                .padding(Metrics.rowInsets)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            #if os(tvOS)
            .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row,
                                               restingFill: on ? Color.pigSelection : Color.pigRaised))
            #else
            .buttonStyle(PigPressStyle())
            .pigTouchTarget()
            #endif
            .focused($focus, equals: .channel(copy))
            .accessibilityLabel([name, detail, index == 0 ? "best" : nil, group.choosesQuality ? nil : option.chip?.spoken]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("record.on.\(index)")
            if group.choosesQuality { qualityChips(group, index: index, name: name) }
        }
        if !last && look.listDividers { divider }
    }

    /// D-65 (#266): a channel name carried in several qualities: a chip per quality (best first) that chooses that copy.
    private func qualityChips(_ group: ChannelNameGroup<Int>, index: Int, name: String) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: PigSpacing.s) {
                ForEach(Array(group.choices.enumerated()), id: \.element.id) { chipIndex, choice in
                    let picked = choice.indices.contains(airingIndex)
                    let starts = group.startsDifferently(choice)
                        ? request.airings[choice.copy].programme.start.formatted(date: .omitted, time: .shortened) : nil
                    Button { choose(choice.copy) } label: {
                        HStack(spacing: PigSpacing.xs) {
                            if let chip = choice.chip {
                                QualityBadge(chip: chip, font: Metrics.badgeFont)
                            } else {
                                Text("Other").font(Metrics.badgeFont).foregroundStyle(Color.pigSecondary)
                            }
                            // A copy airing at another time than the row's shows its start.
                            if let starts {
                                Text(starts).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures()
                            }
                        }
                        .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                        .background(picked ? Color.pigSelection : .clear,
                                    in: RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .control))
                    .accessibilityLabel("\(name), \(choice.chip?.spoken ?? "other quality")" + (starts.map { ", starts \($0)" } ?? ""))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityIdentifier("record.on.\(index).\(chipIndex)")
                }
            }
            .padding(.leading, Metrics.rowInsets.leading + Metrics.tickWidth + Metrics.rowGap)
            .padding(.vertical, PigSpacing.xxs)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        #if os(tvOS)
        .focusSection()
        #endif
    }

    // MARK: Quality page (1.12.0, item 12, S17 and Q6 A; 1.12.1 I1: the iPad's too)

    /// The ✓ list inside the card, the same list as the player's Quality list: a rose "Record" kicker (Menu is Back; the
    /// iPad's touch Back button instead), "Quality", then one row per feed, best first: the quality over the channel's
    /// name (no numbers), its start only when it differs from the best feed's, ✓ on the chosen (the best to start with).
    /// Choosing returns to the main page.
    @ViewBuilder
    private func qualityPage(now: Date) -> some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            Text("Record").font(Metrics.kicker).foregroundStyle(Metrics.kickerColour).lineLimit(1)
                .accessibilityHidden(true)
            Text("Quality").font(Metrics.pageTitle).accessibilityAddTraits(.isHeader)
        }
        #else
        subHeader("Quality")
        #endif
        let rows = RecordPlan.qualityRows(request)
        let ticked = FeedQualityLabel.tickedRow(rows, chosen: airingIndex)
        VStack(alignment: .leading, spacing: Metrics.feedGap) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                feedRow(row, index: index, on: index == ticked, now: now)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quality")
    }

    private func feedRow(_ row: FeedQualityLabel.Row, index: Int, on: Bool, now: Date) -> some View {
        let starts = row.startsDifferently && request.airings.indices.contains(row.copy)
            ? FeedQualityLabel.startsText(feedStart(request.airings[row.copy], now: now)) : nil
        return Button { choose(row.copy) } label: {
            HStack(spacing: Metrics.rowGap) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(row.title).font(Metrics.channelName).lineLimit(1).foregroundStyle(Self.optionNameColor(chosen: on))
                    Text(row.channel).font(Metrics.note).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let starts {
                    Text(starts).font(Metrics.note).foregroundStyle(Color.pigSecondary).pigFigures().lineLimit(1)
                }
                Image(systemName: "checkmark").font(Metrics.tick).foregroundStyle(Color.pigAccentText)
                    .opacity(on ? 1 : 0)
                    .frame(width: Metrics.tickWidth)
                    .accessibilityHidden(true)
            }
            .padding(Metrics.rowInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row,
                                           restingFill: on ? Color.pigSelection : Color.pigRaised))
        #if os(iOS)
        .pigTouchTarget()
        #endif
        .focused($focus, equals: .channel(row.copy))
        .accessibilityLabel([row.title, row.channel, starts].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("record.feed.\(index)")
    }

    /// A feed's start as the list says it: the time, with its day when it airs on another day than the best feed.
    private func feedStart(_ airing: RecordRequest.Airing, now: Date) -> String {
        let start = airing.programme.start
        let time = start.formatted(date: .omitted, time: .shortened)
        guard let best = request.airings.first, !Calendar.current.isDate(start, inSameDayAs: best.programme.start) else {
            return time
        }
        return "\(DetailText.day(start, now: now)) \(time)"
    }

    private func choose(_ copy: Int) {
        airingIndex = copy
        error = nil
        show(.main)
    }

    // MARK: Extra time page

    @ViewBuilder
    private var extraPage: some View {
        subHeader("Extra time")
        VStack(spacing: Metrics.stepperGap) {
            stepper("Start early", id: "before", value: $draft.before, base: shownBefore, usual: usual.before,
                    limit: RecordPlan.maxStartEarly, locked: startLocked, lockedWords: started ? "Started" : nil, target: .before)
            stepper("Finish late", id: "after", value: $draft.after, base: shownAfter, usual: usual.after,
                    limit: RecordPlan.maxFinishLate, locked: gone, lockedWords: nil, target: .after)
        }
        errorText
    }

    /// Start early or Finish late: − value +, one minute per press (held: repeats), within the server's range, no words
    /// besides (Mark's design). On the television the row is one focusable item: left and right change it, select
    /// does nothing. Locked (Start early once it records, both once it has gone): the value alone ("Started"), dimmed.
    @ViewBuilder
    /// `value`: the person's edit (nil: untouched); `base`: the value shown (the edit, the schedule's now, or the usual);
    /// `usual`: what a new recording's edit clears back to.
    private func stepper(_ name: String, id: String, value: Binding<Int?>, base: Int?, usual: Int?, limit: Int, locked: Bool,
                         lockedWords: String?, target: Focus) -> some View {
        let words = lockedWords ?? base.map(RecordPlan.minutes) ?? "—"
        let less = !locked && RecordPlan.canStep(base, by: -1, limit: limit)
        let more = !locked && RecordPlan.canStep(base, by: 1, limit: limit)
        let step = { (delta: Int) in
            guard !locked, RecordPlan.canStep(base, by: delta, limit: limit) else { return }
            value.wrappedValue = RecordPlan.stepped(base, by: delta, usual: usual, limit: limit, keepsValue: changing)
        }
        let valueText = Text(words).font(Metrics.stepperValue).pigFigures().lineLimit(1)
            .frame(minWidth: Metrics.stepperValueWidth)
            .accessibilityIdentifier("record.\(id).value")
        #if os(tvOS)
        let content = HStack(spacing: Metrics.rowGap) {
            Text(name).font(Metrics.channelName)
            Spacer(minLength: 0)
            if !locked { sign("minus", on: less) }
            valueText
            if !locked { sign("plus", on: more) }
        }
        .padding(Metrics.rowInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        if locked {
            content
                .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .opacity(0.45)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(words)")
                .accessibilityIdentifier("record.\(id)")
        } else {
            Button {} label: { content }
                .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row, restingFill: Color.pigRaised))
                .focused($focus, equals: target)
                .onMoveCommand { direction in
                    switch direction {
                    case .left: step(-1)
                    case .right: step(1)
                    default: break
                    }
                }
                .accessibilityLabel("\(name), \(words)")
                .accessibilityIdentifier("record.\(id)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(1)
                    case .decrement: step(-1)
                    @unknown default: break
                    }
                }
        }
        #else
        HStack(spacing: PigSpacing.m) {
            Text(name).font(Metrics.channelName)
            Spacer(minLength: 0)
            if !locked {
                stepButton("minus", on: less, label: "\(name): one minute less", id: "record.\(id).less") { step(-1) }
            }
            valueText
            if !locked {
                stepButton("plus", on: more, label: "\(name): one minute more", id: "record.\(id).more") { step(1) }
            }
        }
        .padding(Metrics.rowInsets)
        // 1.12.1 (I1): filled with no border on the iPad (the TV's look); outlined on the iPhone.
        .background(look.groupBorder ? Color.pigSurface : Color.pigRaised,
                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .overlay {
            if look.groupBorder {
                RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous).strokeBorder(Color.pigBorder, lineWidth: 1)
            }
        }
        .opacity(locked ? 0.45 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("record.\(id)")
        #endif
    }

    #if os(tvOS)
    /// − or + drawn in its disc on the television's stepper row (the row takes the presses).
    private func sign(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol).font(Metrics.sign).foregroundStyle(Color.pigAccentText)
            .frame(width: Metrics.signDisc, height: Metrics.signDisc)
            .background(Color.pigCanvas, in: Circle())
            .opacity(on ? 1 : 0.35)
            .accessibilityHidden(true)
    }
    #else
    private func stepButton(_ symbol: String, on: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Metrics.sign).foregroundStyle(Color.pigAccentText)
                .frame(width: Metrics.signDisc, height: Metrics.signDisc)
                .background(Color.pigRaised, in: Circle())
        }
        .buttonStyle(PigPressStyle())
        .buttonRepeatBehavior(.enabled)
        .pigTouchTarget()
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
    #endif

    // MARK: Buttons

    /// Record and Cancel (Set to record: Done, on the television Save changes, and Cancel recording). Television: centred,
    /// Record first; iPad: side by side, Cancel first; iPhone: stacked full width, the second a plain line under it (Mark's designs).
    @ViewBuilder
    private var buttons: some View {
        #if os(tvOS)
        // 1.5.0 (R5): one centred Record (no Cancel: Back); set to record, Cancel recording, and Save changes beside it of
        // one width once something has changed.
        HStack(spacing: PigSpacing.l) {
            PigOneWidthRow(spacing: PigSpacing.l) {
                primaryButton(stretched: true)
                secondaryButton(stretched: true)
            }
            if busy { ProgressView() }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
        #else
        if compact {
            VStack(spacing: PigSpacing.s) {
                primaryButton(stretched: true)
                secondaryButton(stretched: true)
                if busy { ProgressView() }
            }
        } else {
            // 1.12.1 (I1): the TV's buttons on the iPad: one centred Record (no Cancel: a tap outside or Escape closes the
            // card); set to record, Done and Cancel recording of one width side by side; busy, the spinner beside them.
            HStack(spacing: PigSpacing.m) {
                PigOneWidthRow(spacing: PigSpacing.m) {
                    primaryButton(stretched: true)
                    secondaryButton(stretched: true)
                }
                if busy { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        #endif
    }

    /// Mark, 19 Nov 2026: an earlier recording of this (the game, or this channel's overlapping airing) is being
    /// cancelled: Record waits until its outcome is known.
    /// The chosen airing waits (C-R #353: other airings, another day of a Test, stay recordable).
    /// 1.12.0 (item 1, fix 3): not for this device's own cancel still held by its open Undo: Record stays on, and the
    /// press commits that cancel first (`BrowseModel.record`).
    private var cancelling: Bool { airing.map { model.cancellingEarlier(request, airing: $0, exceptHeld: true) } ?? false }

    @ViewBuilder
    private func primaryButton(stretched: Bool) -> some View {
        if cancelling {
            Button {} label: {
                if look.buttonSymbols {
                    Label(PageWords.cancelling, systemImage: "hourglass").lineLimit(1).frame(maxWidth: stretched ? .infinity : nil)
                } else {
                    PigOneWidthLabel(PageWords.cancelling)
                }
            }
            .pigSecondaryButton()
            .disabled(true)
            #if os(tvOS)
            .opacity(0.45)
            #endif
            .accessibilityLabel(PageWords.cancellingLabel)
            .accessibilityIdentifier("record.cancelling")
        } else if let words = primaryWords {
            Button { Task { await primary() } } label: {
                // 1.12.1 (I1): words only on the iPad, as on the TV; the iPhone keeps its symbol.
                if look.buttonSymbols {
                    Label(words, systemImage: changing ? "checkmark.circle" : "record.circle")
                        .lineLimit(1)
                        .frame(maxWidth: stretched ? .infinity : nil)
                } else {
                    PigOneWidthLabel(words)
                }
            }
            .pigPrimaryButton()
            .disabled(primaryOff)
            #if os(tvOS)
            // The tvOS primary style draws no disabled look of its own; the iOS glass button dims itself.
            .opacity(primaryOff ? 0.45 : 1)
            #endif
            .focused($focus, equals: .primary)
            .accessibilityIdentifier("record.schedule")
        }
    }

    @ViewBuilder
    private func secondaryButton(stretched: Bool) -> some View {
        if changing {
            let onAir = live?.status == "recording"
            let button = Button {
                if let live { stopOrCancel(live) }
            } label: {
                Text(onAir ? "Stop recording" : "Cancel recording")
                    .lineLimit(1)
                    .frame(maxWidth: stretched ? .infinity : nil)
            }
            // N7: red only while it is on air; cancelling a booking is an ordinary action.
            .foregroundStyle(onAir ? Color.pigDanger : Color.pigText)
            .disabled(busy || gone)
            .opacity(gone ? 0.45 : 1)
            .focused($focus, equals: .cancel)
            .accessibilityIdentifier("record.cancelRecording")
            switch look {
            case .phone: button.buttonStyle(PigPressStyle()).pigTouchTarget()
            case .pad: button.pigSecondaryButton() // 1.12.1 (I1): Done's one-width partner, as on the TV
            case .tv: button
            }
        } else if look.cancelButton {
            // N5 (D-85): no Cancel button on the television; Menu closes the page. 1.12.1 (I1): none on the iPad either
            // (a tap outside the card or Escape closes it); the iPhone keeps its line under Record.
            Button { close() } label: {
                Text("Cancel").lineLimit(1).frame(maxWidth: stretched ? .infinity : nil)
            }
            .disabled(busy)
            .focused($focus, equals: .cancel)
            .accessibilityIdentifier("record.close")
            .buttonStyle(PigPressStyle()).foregroundStyle(Color.pigAccentText).pigTouchTarget()
        }
    }

    /// Set to record's second action: Stop asks first, Cancel goes at once with Undo.
    private func stopOrCancel(_ live: ScheduledRecording) {
        guard model.stillBinds(live, request) else { error = PageWords.bindingChangedText; return }
        if live.status == "recording" { stopping = live } else { cancel(live) }
    }

    private func primary() async {
        busy = true
        saving = true
        error = nil
        defer { busy = false; saving = false }
        if changing {
            // Done: the change, when there is one; else (or once the schedule has gone) it only closes.
            guard let schedule = live, let change = draft.change(schedule) else {
                close()
                return
            }
            guard model.stillBinds(schedule, request) else { error = PageWords.bindingChangedText; return }
            if await model.changeSchedule(schedule, change) { closeAfterSave() } else { error = model.actionError ?? "The recording could not be changed." }
            return
        }
        if let rule = RecordPlan.rule(what, request: request, before: draft.before, after: draft.after) {
            if await model.addRule(rule) { closeAfterSave() } else { error = model.actionError ?? "The rule could not be added." }
            return
        }
        if let listing = request.listing {
            // #345 (#234): the game's `game` rule, added or removed; the cards say so at once.
            switch listing.offer {
            case .record:
                guard let rule = await model.addGameRule(listing.game, before: draft.before, after: draft.after) else {
                    error = model.actionError ?? PageWords.recordWhenListedFailed
                    return
                }
                listing.answered(rule)
            case .cancel(let id):
                guard await model.deleteRule(id: id, game: listing.game.id) else { error = model.actionError ?? "It couldn't be changed. Try again."; return }
                listing.answered(nil)
            }
            closeAfterSave()
            return
        }
        guard let airing else { return }
        // Codex review and sign-off of #347: the scheduled list read fresh, the page's per-airing check, then the write.
        if await model.record(request, airing: airing, before: draft.before, after: draft.after) {
            closeAfterSave()
        } else {
            error = model.actionError ?? "The recording could not be scheduled."
        }
    }

    /// #452 (Codex R2, high): a save has answered: the card closes only while it is still the presentation on screen.
    /// Its `close` is the presenter's unscoped dismiss, so an answer that came after this card had gone and another had
    /// opened (a Record card from another row) closed that newer card.
    private func closeAfterSave() {
        guard presenter.isShowing(shownAs) else { return }
        close()
    }

    /// At once, with Undo (D-44 point 9): the page closes, the schedule leaves the lists and the guide at once, and the
    /// cancel is sent when the Undo runs out, waiting for any change still in flight (`BrowseModel.cancelWithUndo`).
    private func cancel(_ schedule: ScheduledRecording) {
        let model = self.model
        let presenter = self.presenter
        close()
        model.cancelWithUndo(schedule, presenter: presenter)
    }

    /// B2: Stop recording, answered: the page stays, busy, until the server has stopped it, and says why when it has not
    /// (Codex round 2, medium: it closed first, so a stop that failed looked like one that worked).
    private func stop(_ schedule: ScheduledRecording) {
        busy = true
        Task {
            let failure = await model.cancelCommitted(schedule)
            busy = false
            if let failure { error = failure } else { closeAfterSave() }
        }
    }

    /// iPhone (#358, Mark's iPhone design): a half-height sheet for the main and Extra time pages, the full height for the
    /// Channel page, on the page background. The television's cover is the whole screen. 1.11.1 (items 13-14): the
    /// iPad's is a card in the pop-up host (`hosted`): no sheet, so nothing to size and no background of its own.
    /// 1.12.1 (I1): no form-sheet size on the iPad at all (the card hugs its content).
    private struct SheetSize: ViewModifier {
        let screen: Screen
        let compact: Bool
        let hosted: Bool
        func body(content: Content) -> some View {
            #if os(tvOS)
            content
            #else
            if hosted {
                content
            } else {
                sized(content).presentationBackground { PigPageBackground() }
            }
            #endif
        }

        #if !os(tvOS)
        @ViewBuilder
        private func sized(_ content: Content) -> some View {
            if compact {
                content
                    .presentationDetents(Set<PresentationDetent>([screen == .channel ? .large : .medium]))
                    .presentationDragIndicator(.visible)
            } else {
                content
            }
        }
        #endif
    }

    private enum Metrics {
        #if os(tvOS)
        static let centred = true
        static let cardFill = Color.pigSurface
        static let cardWidth: CGFloat = 1120
        static let outer: CGFloat = 36
        static let padding = EdgeInsets(top: 56, leading: 72, bottom: 52, trailing: 72)
        static let gap: CGFloat = 32
        static let headerGap: CGFloat = 30
        static let badge: CGFloat = 96
        static let logo = DetailMetrics.smallLogo
        static let kicker: Font = .system(size: PigType.kicker, weight: .bold)
        static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let meta: Font = .system(size: PigType.cardTitle)
        static let state: Font = .system(size: PigType.sectionTitle, weight: .bold)
        static let dot: CGFloat = 24
        static let segment: Font = .system(size: PigType.cardTitle, weight: .semibold)
        static let segmentOn: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let segmentPad: CGFloat = 18
        static let segmentTrack = Color.pigCanvas
        /// D-85 (relayed 10 Dec): the chosen segment is the rose selection tint, not solid white.
        static let segmentOnFill = Color.pigSelection
        static let segmentOnText = Color.pigAccentText
        static let groupFill = Color.pigRaised
        static let groupBorder = false
        static let listFill = Color.clear
        static let listDividers = false
        static let rowInsets = EdgeInsets(top: 24, leading: 32, bottom: 24, trailing: 32)
        static let rowGap: CGFloat = 24
        static let rowName: Font = .system(size: PigType.cardTitle)
        static let rowNameWidth: CGFloat = 200
        static let rowValue: Font = .system(size: PigType.cardTitle, weight: .semibold)
        static let chevron: Font = .system(size: PigType.cardTitle, weight: .semibold)
        /// 1.5.0 (R5): the rows opened their pages with no chevron. 1.12.0 (item 12, Q6 A): a row that opens its list
        /// inside the card shows › (Quality, Extra time).
        static let chevrons = true
        static let kickerColour = Color.pigAccentText
        static let back: Font = .system(size: PigType.secondary, weight: .semibold)
        static let pageTitle: Font = .system(size: PigType.pageTitle, weight: .heavy)
        static let channelGap: CGFloat = 12
        static let feedGap: CGFloat = 12
        static let pillSpacing: CGFloat = PigSpacing.m
        static let pillSize: CGFloat = PigRootHeaderMetrics.pillSize
        static let pillFloor: CGFloat = PigType.minimum
        static let channelName: Font = .system(size: PigType.sectionTitle, weight: .semibold)
        static let tick: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let tickWidth: CGFloat = 32
        static let best: Font = .system(size: PigType.caption, weight: .bold)
        static let stepperGap: CGFloat = 18
        static let stepperValue: Font = .system(size: PigType.display, weight: .heavy)
        static let stepperValueWidth: CGFloat = 150
        static let sign: Font = .system(size: PigType.cardTitle, weight: .bold)
        static let signDisc: CGFloat = 64
        static let note: Font = .system(size: PigType.caption)
        static let badgeFont: Font = .system(size: PigType.caption, weight: .heavy)
        #else
        static let centred = false
        static let cardFill = Color.clear
        static let cardWidth: CGFloat = 600
        static let outer: CGFloat = 16
        static let padding = EdgeInsets(top: 24, leading: 20, bottom: 24, trailing: 20)
        static let gap: CGFloat = 16
        static let headerGap: CGFloat = 12
        static let badge: CGFloat = 44
        static let logo = DetailMetrics.smallLogo
        static let kicker: Font = .caption.weight(.bold)
        static let title: Font = .title3.weight(.heavy)
        static let meta: Font = .subheadline
        static let state: Font = .headline
        static let dot: CGFloat = 12
        static let segment: Font = .subheadline.weight(.medium)
        static let segmentOn: Font = .subheadline.weight(.bold)
        static let segmentPad: CGFloat = 9
        static let segmentTrack = Color.pigRaised
        static let segmentOnFill = Color.pigSurface
        static let segmentOnText = Color.pigText
        static let groupFill = Color.pigSurface
        static let groupBorder = true
        static let listFill = Color.pigSurface
        static let listDividers = true
        static let rowInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        static let rowGap: CGFloat = 12
        static let rowName: Font = .body
        static let rowNameWidth: CGFloat = 92
        static let rowValue: Font = .body.weight(.semibold)
        static let chevron: Font = .footnote.weight(.semibold)
        static let chevrons = true
        /// 1.12.1 (I1): the iPad's kicker is the TV's rose "Record" (the iPhone draws none).
        static let kickerColour = Color.pigAccentText
        static let back: Font = .body.weight(.semibold)
        static let pageTitle: Font = .title2.weight(.heavy)
        static let channelGap: CGFloat = 0
        /// 1.12.1 (I1): the iPad's Quality list: filled rows a little apart, no dividers (the TV's look at touch sizes).
        static let feedGap: CGFloat = PigSpacing.s
        /// The iPad's pills: body-size words, a 44 pt touch target (`RecordPadPillStyle`).
        static let pillSpacing: CGFloat = PigSpacing.s
        static let pillSize: CGFloat = PigType.body
        static let pillFloor: CGFloat = PigType.touchMinimum
        static let channelName: Font = .body.weight(.semibold)
        static let tick: Font = .body.weight(.bold)
        static let tickWidth: CGFloat = 20
        static let best: Font = .caption2.weight(.bold)
        static let stepperGap: CGFloat = 12
        static let stepperValue: Font = .title3.weight(.heavy)
        static let stepperValueWidth: CGFloat = 80
        static let sign: Font = .body.weight(.bold)
        static let signDisc: CGFloat = 40
        static let note: Font = .footnote
        static let badgeFont: Font = .caption2.weight(.heavy)
        #endif
    }
}

/// 1.12.0 (item 2; record-popup-compare item 5): the plan pills, each as wide as the widest, never cut. Up to three sit
/// in one row, each at most its share of the card, their words shrinking to fit (Codex R1 #14); four sit in one row when
/// the widest fits its share, else 2 × 2 (`RecordPopUpRules.pillsPerRow`, `pillWidth`), each row centred.
/// 1.12.0 (Codex R1 #14 follow-up, spec item 2 "never cut"): a show pill's words, in this order: one line at the pill's
/// size; else one line shrunk to fit its share (no smaller than `RecordPopUpRules.pillMinimumSize`, the 23 pt floor
/// kept); else wrapped onto two lines (or more), never cut short with "…". Before, a label past the smallest size was
/// truncated. The pill (`PigRootPillStyle(wraps:)`) and the row (`RecordPillRows`) grow to the wrapped height.
/// 1.12.1 (I1): the iPad's pills too, at its touch size (`size`, never under `floor`).
private struct RecordPillLabel: View {
    let words: String
    /// The pill's words' size (the TV's 26 pt, the iPad's body size) and the smallest the brand allows there.
    let size: CGFloat
    let floor: CGFloat

    /// The smallest size the words shrink to before they wrap.
    private var minimumSize: CGFloat {
        CGFloat(RecordPopUpRules.pillMinimumSize(size: Double(size), floor: Double(floor)))
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(words).lineLimit(1).multilineTextAlignment(.center)
            // Fits when the words at their smallest size do (the hidden copy, bold: the widest weight); drawn at the
            // pill's size, shrunk to the width it is given (its own ideal width is nil, so only the copy decides).
            ZStack {
                Text(words).lineLimit(1).font(.system(size: minimumSize, weight: .bold)).hidden()
                Text(words).lineLimit(1).multilineTextAlignment(.center)
                    .pigMinimumScale(CGFloat(RecordPopUpRules.pillMinimumScale), size: size)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
            }
            Text(words).lineLimit(nil).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RecordPillRows: Layout {
    var spacing: CGFloat

    /// Each pill's size and how many sit in a row, for a width offered (nil: unbounded).
    private func measure(_ subviews: Subviews, width: CGFloat?) -> (cell: CGSize, perRow: Int) {
        var widest = CGSize.zero
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            widest.width = max(widest.width, size.width)
            widest.height = max(widest.height, size.height)
        }
        let offered = width.flatMap { $0.isFinite ? Double($0) : nil }
        let perRow = RecordPopUpRules.pillsPerRow(widest: Double(widest.width), width: offered,
                                                  count: subviews.count, spacing: Double(spacing))
        // Codex R1 #14: one width, at most its share (a show's three stay one row; their words shrink to fit).
        widest.width = CGFloat(RecordPopUpRules.pillWidth(widest: Double(widest.width), width: offered, perRow: perRow,
                                                          spacing: Double(spacing)))
        // Codex R1 #14 follow-up: the height at that width, so words that wrap there (never cut) make every pill as tall.
        let atWidth = ProposedViewSize(width: widest.width, height: nil)
        widest.height = subviews.map { $0.sizeThatFits(atWidth).height }.max() ?? widest.height
        return (widest, perRow)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let (cell, perRow) = measure(subviews, width: proposal.width)
        let columns = min(perRow, subviews.count)
        let rows = (subviews.count + perRow - 1) / perRow
        return CGSize(width: cell.width * CGFloat(columns) + spacing * CGFloat(columns - 1),
                      height: cell.height * CGFloat(rows) + spacing * CGFloat(rows - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let (cell, perRow) = measure(subviews, width: bounds.width)
        for (index, view) in subviews.enumerated() {
            let row = index / perRow, column = index % perRow
            let inRow = min(perRow, subviews.count - row * perRow)
            let rowWidth = cell.width * CGFloat(inRow) + spacing * CGFloat(inRow - 1)
            let x = bounds.midX - rowWidth / 2 + CGFloat(column) * (cell.width + spacing)
            let y = bounds.minY + CGFloat(row) * (cell.height + spacing)
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(cell))
        }
    }
}

#if os(iOS)
/// 1.12.1 (I1, spec item 4): the iPad's plan pill, the TV's filter pill at touch size: the chosen one on the rose
/// selection tint with rose bold words, the others on the resting translucent fill; press feedback only (no focus fill);
/// at least 44 pt high. The words are drawn once in bold, hidden, so the chosen pill never grows and pushes the others.
struct RecordPadPillStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var enabled

    static let minHeight: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            configuration.label
                .font(.system(size: PigType.body, weight: .bold))
                .opacity(0)
                .accessibilityHidden(true)
            configuration.label
                .font(.system(size: PigType.body, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? Color.pigAccentText : Color.pigText)
        }
        .padding(.horizontal, PigSpacing.m).padding(.vertical, PigSpacing.s)
        .frame(minHeight: Self.minHeight)
        .background(PigRootPillStyle.fill(selected: selected, focused: false), in: Capsule())
        .contentShape(Capsule())
        .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
