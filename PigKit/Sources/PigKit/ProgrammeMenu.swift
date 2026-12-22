import SwiftUI

// D-44 (Apple 107): the one long-press menu (R5-Menu-TV, -iPad, -iPhone). A card beside the focused programme on the
// Apple TV and the iPad; the system context menu, with a preview, on the iPhone. RECORD first (this programme, every
// new episode or every game, More options…), then Watch from start, Programme details, Channel schedule and the
// channel's favourite. Its items are pure (`ProgrammeMenu.items`, tested in ProgrammeMenuTests); the screen that opens
// it (the Guide now, Sport cards next) supplies what each one does (`ProgrammeMenuActions`).

/// One menu item.
nonisolated package enum ProgrammeMenuItem: Equatable, Identifiable, Sendable {
    /// `game`: a Sport card's ("Record this game").
    case recordThis(game: Bool = false)
    /// D-44 batch 5 (Apple 114): already scheduled or recording: the record page as "Change recording" (its times, and
    /// Cancel recording with Undo). Replaces batch 4's "Cancel this recording".
    case changeRecording(status: String)
    /// "Record every new episode" (a series rule) or, for sport, "Record every game".
    case recordEvery(title: String)
    case moreOptions
    /// #257 (Mark, 8 Nov): a live event carried by several channels: choose which to watch, before the player opens.
    case watchOn(channels: Int)
    case watchFromStart
    case details
    case schedule
    case favourite(channel: String, isFavourite: Bool)
    /// Mark, 19 Nov 2026: an earlier recording of this is being cancelled: the RECORD section is this, disabled.
    case cancelling

    package var id: String {
        switch self {
        case .cancelling: "cancelling"
        case .recordThis: "recordThis"
        case .changeRecording: "changeRecording"
        case .recordEvery: "recordEvery"
        case .moreOptions: "moreOptions"
        case .watchOn: "watchOn"
        case .watchFromStart: "watchFromStart"
        case .details: "details"
        case .schedule: "schedule"
        case .favourite: "favourite"
        }
    }

    package var title: String {
        switch self {
        case .cancelling: PageWords.cancelling
        case .recordThis(let game): game ? "Record this game" : "Record this programme"
        case .changeRecording: "Change recording"
        case .recordEvery(let title): title
        case .moreOptions: "More options…"
        case .watchOn(let channels): "Watch on… (\(channels) channels)"
        case .watchFromStart: "Watch from start"
        case .details: "Programme details"
        case .schedule: "Channel schedule"
        case .favourite(let channel, let isFavourite): isFavourite ? "Remove \(channel) from favourites" : "Add \(channel) to favourites"
        }
    }

    /// The second line of a RECORD item (#341: only a scheduled recording's state; the others say it in their title).
    package var detail: String? {
        switch self {
        case .changeRecording(let status): status
        default: nil
        }
    }

    /// Whether choosing it does anything: Cancelling… (an earlier recording of this being cancelled) is shown disabled,
    /// in every menu that draws these items (ProgrammeMenuCard, the iPhone's On Now menu).
    package var isAvailable: Bool { self != .cancelling }
    /// VoiceOver's label for it.
    package var accessibilityTitle: String { self == .cancelling ? PageWords.cancellingLabel : title }

    package var isRecordSection: Bool {
        switch self {
        case .recordThis, .changeRecording, .recordEvery, .moreOptions, .cancelling: true
        default: false
        }
    }

    package var systemImage: String {
        switch self {
        case .cancelling: "hourglass"
        case .recordThis: "record.circle"
        case .changeRecording: "record.circle.fill"
        case .recordEvery: "repeat.circle"
        case .moreOptions: "slider.horizontal.3"
        case .watchOn: "play.rectangle.on.rectangle"
        case .watchFromStart: "backward.end.fill"
        case .details: "info.circle"
        case .schedule: "list.bullet.rectangle"
        case .favourite(_, let isFavourite): isFavourite ? "heart.slash" : "heart"
        }
    }
}

/// What the menu is about.
nonisolated package struct ProgrammeMenuSubject: Equatable, Sendable {
    package let channelName: String
    /// nil for the channel tile (its menu has no RECORD section).
    package let programme: GuideProgramme?
    /// The active schedule's state, when this programme is scheduled ("Recording scheduled", "Recording now").
    package var recordingStatus: String? = nil
    /// Sport (Apple 115): the team "Record every <team> game" follows, instead of a series rule; nil: no team rule.
    package var everyGameTeam: String? = nil
    /// A Sport card's menu: "Record this game".
    package var isGame = false
    package var canWatchFromStart = false
    package var isFavourite = false
    /// #257: how many channels carry this live event (0 or 1: no Watch on…).
    package var watchOnChannels = 0
    /// Mark, 19 Nov 2026: an earlier recording of this is being cancelled (`BrowseModel.cancellingEarlier`).
    package var cancelling = false

    /// "ABC TV · 10:20 pm – 11:20 pm" under the menu's title.
    package var subtitle: String { [channelName, programme?.timeRange].compactMap { $0 }.joined(separator: " · ") }
    package var title: String { programme?.title ?? channelName }

    package init(
        channelName: String,
        programme: GuideProgramme?,
        recordingStatus: String? = nil,
        everyGameTeam: String? = nil,
        isGame: Bool = false,
        canWatchFromStart: Bool = false,
        isFavourite: Bool = false,
        watchOnChannels: Int = 0,
        cancelling: Bool = false
    ) {
        self.channelName = channelName
        self.programme = programme
        self.recordingStatus = recordingStatus
        self.everyGameTeam = everyGameTeam
        self.isGame = isGame
        self.canWatchFromStart = canWatchFromStart
        self.isFavourite = isFavourite
        self.watchOnChannels = watchOnChannels
        self.cancelling = cancelling
    }
}

nonisolated package enum ProgrammeMenu {
    package static func items(_ subject: ProgrammeMenuSubject, now: Date) -> [ProgrammeMenuItem] {
        var items: [ProgrammeMenuItem] = []
        if let programme = subject.programme, programme.end > now, subject.cancelling {
            items.append(.cancelling)
        } else if let programme = subject.programme, programme.end > now {
            if let status = subject.recordingStatus {
                items.append(.changeRecording(status: status))
            } else {
                items.append(.recordThis(game: subject.isGame))
            }
            if subject.isGame {
                if let team = subject.everyGameTeam {
                    items.append(.recordEvery(title: "Record every \(team) game"))
                }
            } else {
                items.append(.recordEvery(title: "Record every new episode"))
            }
            items.append(.moreOptions)
        }
        if subject.watchOnChannels > 1 { items.append(.watchOn(channels: subject.watchOnChannels)) }
        if subject.canWatchFromStart { items.append(.watchFromStart) }
        if subject.programme != nil { items.append(.details) }
        items.append(.schedule)
        items.append(.favourite(channel: subject.channelName, isFavourite: subject.isFavourite))
        return items
    }
}

/// What each item does, supplied by the screen that opens the menu: whether the card stays (with the error to show in
/// it, if any) or closes, then runs the item's next step.
struct ProgrammeMenuActions {
    var run: (ProgrammeMenuItem) async -> ProgrammeMenuOutcome
}

/// 1.12.0 (Codex V1, R2 #11): what an item did. The card closes itself (`ProgrammeMenuOverlay`: on the TV the shared
/// close plays first), then `then` runs. Before, the screen let the card go at once, so on the TV it only faded out.
enum ProgrammeMenuOutcome {
    /// It did not work, or did nothing: the card stays, showing `error` if any.
    case stays(error: String?)
    /// It worked: the card closes, then the next step (a page, a pop-up) runs.
    case closes(then: @MainActor () -> Void)
}

/// The card (Apple TV, iPad): the programme's title and channel, RECORD with its three items, a divider, then the rest.
/// Back (Menu) closes it; focus starts on its first item.
struct ProgrammeMenuCard: View {
    let subject: ProgrammeMenuSubject
    let items: [ProgrammeMenuItem]
    let choose: (ProgrammeMenuItem) -> Void
    let close: () -> Void
    var busy: ProgrammeMenuItem? = nil
    var error: String? = nil
    @FocusState private var focus: String?

    var body: some View {
        fitted
        .padding(EdgeInsets(top: PigSpacing.l, leading: PigSpacing.m, bottom: PigSpacing.m, trailing: PigSpacing.m))
        .frame(width: Self.width, alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .shadow(color: Color.pigShadow.opacity(0.7), radius: 50, y: 40)
        #if os(tvOS)
        .focusSection()
        .defaultFocus($focus, items.first?.id)
        .onExitCommand(perform: close)
        #endif
        .onAppear { focus = items.first?.id }
    }

    /// #255: on a short screen (iPhone landscape) the card is capped by its overlay and its rows scroll; they ran off the
    /// bottom of the screen. When they fit, nothing changes.
    @ViewBuilder
    private var fitted: some View {
        #if os(tvOS)
        content
        #else
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.visible).accessibilityIdentifier("menu.scroll")
        }
        #endif
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(subject.title).font(Self.titleFont).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                #if os(tvOS)
                // #279: at 23 pt on the television the channel and times can need a second line.
                Text(subject.subtitle).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .pigFigures().lineLimit(2).fixedSize(horizontal: false, vertical: true)
                #else
                Text(subject.subtitle).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .pigFigures().lineLimit(1)
                #endif
            }
            .padding(.horizontal, PigSpacing.s).padding(.bottom, PigSpacing.s)
            .accessibilityElement(children: .combine)
            let record = items.filter(\.isRecordSection)
            if !record.isEmpty {
                Text("Record").font(Self.sectionFont).foregroundStyle(Color.pigSecondary)
                    .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                    .accessibilityAddTraits(.isHeader)
                ForEach(record) { item in row(item) }
                Rectangle().fill(Color.pigBorder).frame(height: 1).padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.s)
                    .accessibilityHidden(true)
            }
            ForEach(items.filter { !$0.isRecordSection }) { item in row(item) }
            if let error {
                Text(error).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, PigSpacing.s).padding(.top, PigSpacing.xs)
            }
        }
    }

    private func row(_ item: ProgrammeMenuItem) -> some View {
        Button { choose(item) } label: {
            HStack(spacing: PigSpacing.m) {
                if item.isRecordSection {
                    // D-85 (rules 14, 41): the rose ring (will record) on "Record this"; the other rows keep its place.
                    if let mark = Self.recordMark(item.id) {
                        PigRecordingMark(state: mark, size: Self.dot).accessibilityHidden(true)
                    } else {
                        Color.clear.frame(width: Self.dot, height: Self.dot).accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(item.title).font(item.isRecordSection ? Self.itemFont : Self.moreFont)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let detail = item.detail {
                        Text(detail).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary).pigFigures()
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if busy == item { ProgressView() }
            }
            .padding(.horizontal, PigSpacing.m).padding(.vertical, item.isRecordSection ? PigSpacing.m : PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigMenuRowStyle())
        .focused($focus, equals: item.id)
        .disabled(busy != nil || !item.isAvailable)
        .opacity(item.isAvailable ? 1 : 0.45)
        .accessibilityLabel(item.accessibilityTitle)
        .accessibilityIdentifier("menu.\(item.id)")
    }

    /// The mark before a record row: the rose ring on "Record this", none on the others.
    nonisolated static func recordMark(_ id: String) -> PigRecordingState? { id == "recordThis" ? .willRecord : nil }

    #if os(tvOS)
    static let width: CGFloat = 520
    static let dot: CGFloat = 14
    static let titleFont: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let subtitleFont: Font = .system(size: PigType.caption)
    static let sectionFont: Font = .system(size: PigType.caption, weight: .bold)
    static let itemFont: Font = .system(size: PigType.body, weight: .bold)
    static let moreFont: Font = .system(size: PigType.secondary, weight: .semibold)
    #else
    static let width: CGFloat = 360
    static let dot: CGFloat = 10
    static let titleFont: Font = .title3.weight(.heavy)
    static let subtitleFont: Font = .footnote
    static let sectionFont: Font = .caption2.weight(.bold)
    static let itemFont: Font = .body.weight(.bold)
    static let moreFont: Font = .body.weight(.semibold)
    #endif
}

/// The card's place beside the focused programme: on its right when the programme is in the left half of the screen,
/// else on its left, vertically centred on it and kept on screen. Pure; tested.
nonisolated enum ProgrammeMenuPlacement {
    static let margin: CGFloat = 24

    static func origin(card: CGSize, beside anchor: CGRect, in bounds: CGSize, gap: CGFloat = 20, margin: CGFloat = margin) -> CGPoint {
        var x = anchor.midX < bounds.width / 2 ? anchor.maxX + gap : anchor.minX - gap - card.width
        x = min(max(margin, x), max(margin, bounds.width - margin - card.width))
        var y = anchor.midY - card.height / 2
        y = min(max(margin, y), max(margin, bounds.height - margin - card.height))
        return CGPoint(x: x, y: y)
    }
}

/// The menu over a screen: the screen dimmed, the card beside `anchor` (window coordinates). Tapping outside closes it
/// on touch; Menu closes it on the TV.
/// 1.12.0 (Codex R2 #11): on the Apple TV the menu is a pop-up like the rest: the S16 backdrop (the page's capture
/// blurred 6 pt under the 15 % media-canvas scrim, solid under Reduce Transparency: `pigPopUpOverlayBackground`) and
/// the fade and grow (`PigPopUpMotion`, the card about its own centre from 94 %), still anchored beside its programme
/// with its focus as before. Before, it drew a 70 % canvas scrim of its own and faded in and out with the standard
/// motion. The iPad keeps its scrim (it has no page capture).
/// Codex V1: every close (Menu, an item that worked, an outside play) plays the shared close, then the Guide lets it go,
/// then the item's next step runs (`dismiss(then:)`). Before, an item that worked or an outside play let it go at once
/// and it only faded out.
struct ProgrammeMenuOverlay: View {
    let subject: ProgrammeMenuSubject
    let anchor: CGRect
    let now: Date
    let actions: ProgrammeMenuActions
    let close: () -> Void
    @State private var size = CGSize(width: ProgrammeMenuCard.width, height: 400)
    @State private var busy: ProgrammeMenuItem?
    @State private var error: String?
    #if os(tvOS)
    /// The menu's motion and its capture of the page, as a pop-up cover's.
    @State private var cover = PigPopUpCoverState()
    /// Codex V2: the close under way and the item's step queued behind it (an outside play drops the step).
    @State private var closer = ProgrammeMenuClose()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            let local = anchor.offsetBy(dx: -frame.minX, dy: -frame.minY)
            let origin = ProgrammeMenuPlacement.origin(card: size, beside: local, in: geometry.size)
            ZStack(alignment: .topLeading) {
                #if os(tvOS)
                Color.clear
                if cover.capture != nil {
                    // The capture is drawn at the start values (no blur yet): now it opens, so the blur grows from none.
                    Color.clear.onAppear { cover.appeared() }
                }
                #else
                Color.pigCanvas.opacity(0.7)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                #endif
                ProgrammeMenuCard(subject: subject, items: ProgrammeMenu.items(subject, now: now), choose: choose,
                                  close: { dismiss() }, busy: busy, error: error)
                    #if os(tvOS)
                    .pigPopUpCard(width: .narrow)
                    .environment(\.pigPopUpCover, cover)
                    .animation(PigMotion.popUp(PigPopUpMotion.fadeCurve(into: cover.stage, reduceMotion: reduceMotion))) {
                        $0.opacity(PigPopUpMotion.cardOpacity(cover.stage, reduceMotion: reduceMotion))
                    }
                    #endif
                    // #255: never taller than the screen less the placement's margins (its rows scroll instead).
                    .frame(maxHeight: max(200, geometry.size.height - 2 * ProgrammeMenuPlacement.margin))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .ignoresSafeArea()
        #if os(tvOS)
        .pigPopUpOverlayBackground(cover)
        .onAppear { begin() }
        // Codex V1: an outside play closes it with the same close (the Guide leaves it to the menu on the TV).
        // Codex V2: and drops an item's next step queued behind a close already playing (the outside play is next).
        .closesForOutsidePlay { closer.dropPending(); dismiss() }
        // It comes and goes by its own motion: every close (Menu, an item that worked, an outside play) has played
        // before the Guide lets it go, so nothing is left to fade. Before, an item that worked faded it out only.
        .transition(.identity)
        #else
        .transition(.opacity)
        #endif
    }

    #if os(tvOS)
    /// Its first frame is drawn at the start values (nothing shows): the page is captured. It opens once the capture is
    /// drawn (above), or at once with none (the backdrop is the plain dim).
    private func begin() {
        cover.capture = PigPopUpCapture.screen()
        if cover.capture == nil { cover.appeared() }
    }
    #endif

    /// Every close (Menu, an item that worked, an outside play): on the TV the shared close plays (the fade, the card
    /// shrinking to 97 % about its centre, still beside its programme), then the Guide lets the menu go, then `then` runs
    /// (the item's next step). The iPad lets it go at once, then `then`, as before. A close already playing wins.
    /// Codex V2: the step waits in `closer`, which an outside play during the close empties.
    private func dismiss(then: (@MainActor () -> Void)? = nil) {
        #if os(tvOS)
        guard cover.stage != .after, closer.begin(then: then) else { return }
        cover.stage = .after
        let seconds = PigPopUpMotion.closeSeconds(reduceMotion: reduceMotion)
        let close = self.close
        let closer = self.closer
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            close()
            closer.finish()?()
        }
        #else
        close()
        then?()
        #endif
    }

    private func choose(_ item: ProgrammeMenuItem) {
        #if os(tvOS)
        guard cover.stage != .after else { return } // closing: no other item
        #endif
        busy = item
        error = nil
        Task {
            let outcome = await actions.run(item)
            busy = nil
            switch outcome {
            case .stays(let failure): error = failure
            case .closes(let then): dismiss(then: then)
            }
        }
    }
}

extension ScheduledRecording {
    /// The menu's and the pages' word for an active schedule.
    nonisolated var statusWord: String {
        switch status {
        case "recording": "Recording now"
        case "waiting": "Waiting to record"
        default: "Recording scheduled"
        }
    }

    /// D-85 (N9): the rose mark that shows an active schedule: a ring until it records, filled while it does; nil while
    /// it waits (that is plain warning words).
    nonisolated var markState: PigRecordingState? { Self.markState(status: status) }

    nonisolated static func markState(status: String?) -> PigRecordingState? {
        // Codex review of 465: the shared status mapping (waiting: words only).
        status == nil ? .willRecord : PigScheduleMark.state(status: status)
    }
}

/// Programme details' recording action (`BrowseModel.programmeRecordAction`).
enum ProgrammeRecordAction: Equatable { case change, record, cancelling, nothing }

extension BrowseModel {
    /// The active schedule recording this programme, if any: at its start, on this channel by the server's identity
    /// (`sameChannel`, the rule a cancellation in progress is matched by). Codex check of 320 (high): by name and start
    /// it could be another channel's of the same name, and Change recording or Cancel then changed that one. A row
    /// matched by name only (no item or stable id: an older server) is bound only when nothing else could be meant: it is
    /// the only such row, the guide's whole channel list has loaded (Codex sign-off of #347, high: while it still pages, a
    /// channel of the same name on a later page is not known yet), and no other guide channel has that name.
    /// `gameId` (Codex review of #347, high): the sport request's game. A row that names another game is never this
    /// one's (the guide may have put game B in the slot game A's schedule was made for); a row naming this game comes
    /// first; a row naming none binds by the guarded channel-and-start rule.
    func activeSchedule(channel: GuideChannel, programme: GuideProgramme, gameId: String? = nil) -> ScheduledRecording? {
        let start = Int64(programme.startTime)
        // A row whose cancellation the server has confirmed (tombstoned) is gone, though the list it is still in has not
        // been read again yet: it is never bound (Change recording would edit what no longer exists).
        let matches = schedules.filter {
            $0.isActive && Int64($0.program_start) == start && Self.sameChannel($0, channel)
                && recordingStore.tombstones[PendingRemoval.key(.cancelSchedule, $0.id)] == nil
                && !(gameId != nil && $0.game != nil && $0.game != gameId)
        }
        if let gameId, let named = matches.first(where: { $0.game == gameId }) { return named }
        if let identified = matches.first(where: { Self.identifiesChannel($0, channel) }) { return identified }
        guard matches.count == 1, let byName = matches.first, guideChannelsComplete else { return nil }
        let namesake = guide.contains { other in
            other.id != channel.id && other.name == channel.name && byName.source_id.map { $0 == other.sourceId } != false
        }
        return namesake ? nil : byName
    }

    /// The schedule names its channel by the server's identity (stable id where both have one, else its item), not only
    /// by the display name (`sameChannel`'s last resort).
    nonisolated static func identifiesChannel(_ schedule: ScheduledRecording, _ channel: GuideChannel) -> Bool {
        guard let source = schedule.source_id, source == channel.sourceId else { return false }
        if let stable = schedule.channel_stable_id, !stable.isEmpty, let mine = channel.stableId, !mine.isEmpty {
            return stable == mine
        }
        guard let item = schedule.channel_item_id, !item.isEmpty else { return false }
        return item == channel.rawID
    }

    /// Every guide channel is loaded: no page in flight or to come (`guideHasMore` is also the cursor of a paging that
    /// stopped on a failure: the list is not whole then either).
    var guideChannelsComplete: Bool { !guide.isEmpty && !guideHasMore && !guidePagingActive }

    /// A record page's bound schedule is still the one its airings bind to now (Codex sign-off of #347, high): checked
    /// again before Save changes or Cancel recording, so a binding made on a partial or since-changed guide is never acted on.
    func stillBinds(_ schedule: ScheduledRecording, _ request: RecordRequest) -> Bool {
        request.airings.contains { activeSchedule(channel: $0.channel, programme: $0.programme, gameId: request.gameId)?.id == schedule.id }
    }

    /// The active schedule a sport record request binds to (Change recording): never one whose cancellation is in
    /// progress (`cancellationInProgress`; its page shows Cancelling… instead, Mark, 19 Nov 2026).
    func bindableSchedule(channel: GuideChannel, programme: GuideProgramme, gameId: String? = nil) -> ScheduledRecording? {
        activeSchedule(channel: channel, programme: programme, gameId: gameId).flatMap { cancellationInProgress($0) ? nil : $0 }
    }

    /// Programme details' recording action: Change recording of its schedule, Record while it has not ended, nothing
    /// after; Cancelling… (disabled) instead of either while an earlier recording of it is being cancelled, by the
    /// record page's own check (`cancellingEarlier`): its Undo open, sent with no answer yet, or listed "cancelling" by
    /// the server (Mark, 19 Nov 2026, D-72; Codex check of 320: the details page still offered Record or Change
    /// recording then).
    /// 1.12.0 (Codex R1 #2; item 1, fix 3): not this device's own cancel held by its open Undo (`exceptHeld`): Record,
    /// as the record pop-up it opens offers (its press commits that cancel first, `BrowseModel.record`).
    func programmeRecordAction(channel: GuideChannel, programme: GuideProgramme, now: Date) -> ProgrammeRecordAction {
        let scheduled = changeableSchedule(channel: channel, programme: programme) != nil
        guard scheduled || programme.end > now else { return .nothing }
        if cancellingEarlier(gameId: nil, channel: channel, start: programme.startTime, end: programme.endTime,
                             exceptHeld: true) { return .cancelling }
        return scheduled ? .change : .record
    }

    /// 1.12.0 (Codex R1 #2; item 1, fix 3): the active schedule a programme offers Change recording of (`activeSchedule`),
    /// never one whose cancel this device holds by its open Undo (`heldHere`): that programme offers Record instead.
    func changeableSchedule(channel: GuideChannel, programme: GuideProgramme) -> ScheduledRecording? {
        activeSchedule(channel: channel, programme: programme).flatMap { heldHere($0) ? nil : $0 }
    }

    /// C-L: the recording this programme's schedule is making, when it can be watched from its start.
    func recordingInProgress(channel: GuideChannel, programme: GuideProgramme) -> Recording? {
        guard let schedule = activeSchedule(channel: channel, programme: programme), schedule.status == "recording" else { return nil }
        return recordings.first { item in
            item.canWatchFromStart && (schedule.recording_id.map { $0 == item.id }
                ?? (item.channel_name == channel.name && item.title == programme.title))
        }
    }
}
