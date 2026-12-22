import SwiftUI
import GuideCore
import PigBase
import PigState
import RecordingsCore
import RecordingsUI
import SportCore
import SportUI

// 1.12.0 (item 8, T2 = Q1 B): the Apple TV's programme card, a pop-up in the 1120 Record pop-up family over the page that
// opened it (the Guide's grid, its long-press menu and its Search page, the Search tab), replacing the pushed programme
// page. It opens through the app's presentation layer (`AppPresentation.programmeCard`) and its pop-up slot
// (`pigPopUp`), so Channel and Record replace it (the presenter closes it first: never stacked), and Menu closes it (the
// pop-up's cover, with its close motion) with focus back on what opened it. Rules and sizes: GuideTVCardRules.swift.

#if os(tvOS)
/// The programme card: the art left, the "channel · series" line, the title and the live status right of it, the story
/// under them, Watch live · Record · Channel (one width, words only, centred), then "Next on <channel>".
struct GuideTVProgrammeCard: View {
    typealias Action = GuideTVProgrammeCardText.Action

    let model: BrowseModel
    let channel: GuideChannel
    let programme: GuideProgramme
    /// A button was chosen (the host plays, swaps the card or opens the Record pop-up).
    let choose: (Action) -> Void
    @FocusState private var focused: Action?

    /// The loaded guide's copy of the channel (it extends and refreshes), else the one the card opened with.
    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            card(now: context.date)
        }
        .onAppear { model.actionError = nil; model.actionMessage = nil }
    }

    /// 1.12.0 (Codex R1 #2): Record while the only wait is this device's own cancel held by its open Undo
    /// (`programmeRecordAction`); the Record pop-up it opens commits that cancel first (`BrowseModel.record`).
    private func record(now: Date) -> ProgrammeActions.Record {
        switch model.programmeRecordAction(channel: channel, programme: programme, now: now) {
        case .change: .options
        case .record: .record
        case .cancelling: .cancelling
        case .nothing: .nothing
        }
    }

    private func card(now: Date) -> some View {
        let live = programme.isLive(at: now)
        // 1.12.0 (Codex R1 #2): no mark for a schedule whose cancel this device holds by its open Undo (Record is offered).
        let mark: PigRecordingState? = model.changeableSchedule(channel: channel, programme: programme)?.markState
        let actions = GuideTVProgrammeCardText.actions(live: live, record: record(now: now))
        return VStack(alignment: .leading, spacing: PigSpacing.xl) {
            HStack(alignment: .top, spacing: PigSpacing.xl) {
                GuideTVCardArtwork(image: programme.image, logo: model.logo(for: channel), name: channel.name,
                                   client: model.client, airing: "\(channel.id) \(programme.startTime)")
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(GuideTVProgrammeCardText.line(channel: channel.name, programme: programme))
                        .font(.system(size: PigType.body)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    Text(GuideTVProgrammeCardText.title(programme))
                        .font(.system(size: PigType.pageTitle, weight: .heavy)).foregroundStyle(Color.pigText)
                        .lineLimit(GuideTVCardMetrics.titleLines).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: PigSpacing.s) {
                        if live {
                            PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue,
                                         font: .system(size: PigType.body, weight: .semibold))
                        }
                        Text(GuideProgrammeCardText.status(programme, now: now)).pigFigures()
                            .foregroundStyle(Color.pigSecondary)
                    }
                    .font(.system(size: PigType.body))
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("card.programme.status")
                }
                .padding(.trailing, mark == nil ? 0 : PigSpacing.xl)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if let story = GuideTVProgrammeCardText.story(programme) {
                // Fable: at most 3 lines at 26 pt, stopping about 960 wide.
                Text(story).font(.system(size: PigType.cardTitle)).foregroundStyle(Color.pigSecondary)
                    .lineLimit(GuideTVCardMetrics.storyLines).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: CGFloat(GuideTVCardMetrics.storyWidth), alignment: .leading)
                    .accessibilityIdentifier("card.programme.story")
            }
            buttons(actions)
                .frame(maxWidth: .infinity)
            if let error = model.actionError {
                Text(error).font(.system(size: PigType.body)).foregroundStyle(Color.pigSecondary)
                    .frame(maxWidth: .infinity)
            }
            if let next = GuideProgrammeCardText.next(after: programme, in: programmes) {
                Text(GuideTVProgrammeCardText.next(channel: channel.name, programme: next))
                    .font(.system(size: PigType.caption)).foregroundStyle(Color.pigSecondary).lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("card.programme.next")
            }
        }
        .padding(PigSpacing.section)
        .frame(width: CGFloat(GuideTVCardMetrics.width), alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let mark { PigRecordingMark(state: mark).padding(PigSpacing.xl) }
        }
        .focusSection()
        // Q1: focus lands on the first button.
        .defaultFocus($focused, actions.first)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.card.programme")
    }

    /// Watch live · Record · Channel: one width (the widest's), words only, the first one the primary.
    private func buttons(_ actions: [Action]) -> some View {
        PigOneWidthRow(spacing: PigSpacing.l) {
            ForEach(actions, id: \.self) { action in
                button(action, primary: action == actions.first && action != .cancelling)
            }
        }
    }

    @ViewBuilder
    private func button(_ action: Action, primary: Bool) -> some View {
        let busy = action != .watchLive && action != .channel && model.mutationBusy
        let button = Button { choose(action) } label: { PigOneWidthLabel(action.title) }
            // Cancelling…: an earlier recording of it is being cancelled (as on the record pop-up).
            .disabled(action == .cancelling || busy)
            .opacity(action == .cancelling ? 0.45 : 1)
            .focused($focused, equals: action)
            .accessibilityLabel(action == .cancelling ? PageWords.cancellingLabel : action.title)
            .accessibilityIdentifier(action.identifier)
        if primary { button.pigPrimaryButton() } else { button.pigSecondaryButton() }
    }
}

/// 1.12.0 (item 8, T3 = Q1 B): the channel card, 1120 wide and a fixed height (its list scrolls inside; the cut last row is
/// the only cue): the logo and name with Watch live · Favourite (one width) right of the name, the tinted block on now
/// with its progress, then the rows to come under "Later today", "Tomorrow" and the next days' headings. Focus opens on
/// Watch live, then goes straight down the list; a programme swaps this card for its own.
struct GuideTVChannelCard: View {
    let model: BrowseModel
    let channel: GuideChannel
    let watch: () -> Void
    /// The block on now or a row: replaces this card with the programme's.
    let openProgramme: (GuideProgramme) -> Void
    @FocusState private var watchFocused: Bool

    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            card(now: context.date)
        }
    }

    private func card(now: Date) -> some View {
        let schedule = GuideChannelCardSchedule.make(programmes, now: now)
        return VStack(alignment: .leading, spacing: PigSpacing.xl) {
            header
            if let current = schedule.onNow { onNow(current, now: now) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: PigSpacing.xs) {
                    ForEach(GuideTVChannelCardList.rows(schedule)) { item in
                        switch item {
                        case .heading(let title):
                            Text(title).font(.system(size: PigType.body, weight: .bold)).foregroundStyle(Color.pigSecondary)
                                .padding(.top, PigSpacing.m)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("card.channel.day")
                        case .programme(let programme):
                            row(programme)
                        }
                    }
                    if schedule.sections.isEmpty && schedule.onNow == nil {
                        Text("No programme information for this channel.")
                            .font(.system(size: PigType.body)).foregroundStyle(Color.pigSecondary)
                    }
                }
                .padding(PigSpacing.xs)
            }
            .accessibilityIdentifier("card.channel.list")
        }
        .padding(PigSpacing.section)
        .frame(width: CGFloat(GuideTVCardMetrics.width), height: CGFloat(GuideTVCardMetrics.channelHeight), alignment: .topLeading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .focusSection()
        .defaultFocus($watchFocused, true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.card.channel")
    }

    /// The logo and name, Watch live · Favourite right of the name (Fable: the channel card's buttons sit there).
    private var header: some View {
        HStack(alignment: .center, spacing: PigSpacing.l) {
            ChannelLogoTile(logo: model.logo(for: channel), client: model.client, name: channel.name,
                            size: DetailMetrics.smallLogo)
            Text(channel.name).font(.system(size: PigType.pageTitle, weight: .heavy)).foregroundStyle(Color.pigText)
                .lineLimit(1).truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            PigOneWidthRow(spacing: PigSpacing.l) {
                Button(action: watch) { PigOneWidthLabel(ProgrammeActions.watchLive) }
                    .pigPrimaryButton()
                    .focused($watchFocused)
                    .accessibilityIdentifier("card.watch")
                FavouriteButton(model: model, channel: model.asChannel(channel), addTitle: "Favourite")
            }
            .fixedSize()
        }
    }

    /// The block on now: tinted, its status, title and progress.
    private func onNow(_ programme: GuideProgramme, now: Date) -> some View {
        Button { openProgramme(programme) } label: {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.s) {
                    PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue, font: .system(size: PigType.body, weight: .semibold))
                    Text(GuideProgrammeCardText.status(programme, now: now)).pigFigures().foregroundStyle(Color.pigSecondary)
                }
                .font(.system(size: PigType.body))
                .lineLimit(1)
                Text(programme.title).font(.system(size: PigType.sectionTitle, weight: .heavy)).foregroundStyle(Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                ProgressView(value: GuideTVChannelCardList.progress(programme, now: now)).tint(Color.pigAccent)
                    .accessibilityHidden(true)
            }
            .padding(PigSpacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card, lift: .row, restingFill: Color.pigSelection))
        .accessibilityIdentifier("card.channel.onNow")
    }

    /// A row to come: 64 high, the time in its fixed column, the rose mark top-right when it will record.
    private func row(_ programme: GuideProgramme) -> some View {
        let set = model.marks.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: programme.startTime))
        return Button { openProgramme(programme) } label: {
            HStack(spacing: PigSpacing.m) {
                Text(GuideDayStrip.time(programme.start, calendar: .current))
                    .font(.system(size: PigType.body)).pigFigures().foregroundStyle(Color.pigSecondary)
                    .frame(width: CGFloat(GuideTVCardMetrics.timeColumn), alignment: .leading)
                Text(programme.title).font(.system(size: PigType.cardTitle, weight: .bold))
                    .foregroundStyle(Color.pigText).lineLimit(1).truncationMode(.tail)
                    .padding(.trailing, set ? PigSpacing.xl : 0)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PigSpacing.m)
            .frame(height: CGFloat(GuideTVCardMetrics.row))
            .overlay(alignment: .topTrailing) {
                if set { PigRecordingMark(state: .willRecord).padding(PigSpacing.xs).accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: Color.pigRaised,
                                           ringInside: true))
        .accessibilityValue(set ? PigRecordingState.willRecord.words : "")
        .accessibilityIdentifier("card.channel.row")
    }
}

/// The programme card's art (384 × 216, C10's rules): 16:9 art fills; a poster sits whole over a blurred, darkened copy
/// of itself; no art, or art that cannot be loaded: the channel's logo on its tile.
struct GuideTVCardArtwork: View {
    let image: String?
    let logo: String?
    let name: String
    let client: APIClient?
    var airing: String = ""
    @State private var failed: String?

    var body: some View {
        let size = CGSize(width: GuideTVCardMetrics.art.width, height: GuideTVCardMetrics.art.height)
        ZStack {
            if let image, !image.isEmpty, failed != image {
                ChannelArtwork(logo: image, client: client, fill: true)
                    .blur(radius: 16, opaque: true)
                    .overlay(Color.pigCanvas.opacity(0.35))
                ChannelArtwork(logo: image, client: client, whole: true, failed: { failed = $0 })
                    .id(airing)
            } else {
                ChannelLogoTile(logo: logo, client: client, name: name, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .accessibilityHidden(true)
        .onChange(of: airing) { failed = nil }
    }
}

/// The TV's programme and channel cards as the app's presentation layer draws them (`AppPopUp`): what each choice does.
/// Every next card or pop-up goes through the presenter, which closes this one before it opens the next (never stacked).
package struct GuideTVCardHost: View {
    package let presentation: AppPresentation
    package let app: AppModel
    package let browse: BrowseModel

    package var body: some View {
        let presenter = app.presenter
        switch presentation {
        case .programmeCard(let channel, let programme, let origin):
            GuideTVProgrammeCard(model: browse, channel: channel, programme: programme,
                                 choose: { choose($0, channel: channel, programme: programme, origin: origin) })
        case .channelCard(let channel, let origin):
            GuideTVChannelCard(model: browse, channel: channel,
                               watch: { watch(channel, origin: origin) },
                               openProgramme: { presenter.present(.programmeCard(channel, $0, origin: origin)) })
        default:
            EmptyView()
        }
    }

    private func choose(_ action: GuideTVProgrammeCardText.Action, channel: GuideChannel, programme: GuideProgramme,
                        origin: String) {
        let presenter = app.presenter
        switch GuideTVProgrammeCardText.next(after: action) {
        case .closeThenPlay:
            watch(channel, origin: origin)
        case .channelCard:
            presenter.present(.channelCard(channel, origin: origin))
        case .recordPopUp:
            presenter.present(.record(browse.recordRequest(channel: channel, programme: programme)))
        case .nothing:
            break
        }
    }

    /// Watch: the card closes, then the player opens (it cannot present over a card).
    private func watch(_ channel: GuideChannel, origin: String) {
        app.playAfterClosingPages { app.beginPlayback(browse.asChannel(channel), origin: origin) }
    }

    package init(presentation: AppPresentation, app: AppModel, browse: BrowseModel) {
        self.presentation = presentation
        self.app = app
        self.browse = browse
    }
}
#endif
