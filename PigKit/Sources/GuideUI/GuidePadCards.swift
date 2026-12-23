import SwiftUI
import GuideCore
import PigBase
import PigState
import RecordingsCore
import RecordingsUI
import SportCore
import SportUI

// 1.9.0 (iPad parity, part 2; SPEC-1.9.0 G1, G2): the iPad's programme card and channel card, centred over the dimmed page
// (A2, `PadCard`). The programme card is the one programme details pop-up on the iPad (the Guide, Search and the channel
// card open it); the channel card replaces the channel page and its schedule there. Cards never stack: each opens through
// the app's presentation layer (`AppPresentation.programmeCard`, `.channelCard`), so one replaces the other, and Record
// replaces the programme card with the record card (1.5.0).

#if os(iOS)
/// G1: a programme's card: artwork, the channel and series line, the episode title, the status line, the story, then
/// Watch live · Record · Channel and "Next on <channel>".
struct GuidePadProgrammeCard: View {
    let model: BrowseModel
    let presenter: AppPresenter
    let channel: GuideChannel
    let programme: GuideProgramme
    let watch: (GuideChannel) -> Void
    /// Channel: replaces this card with the channel's.
    let openChannel: (GuideChannel) -> Void
    /// "Next on <channel>": replaces this card with that programme's.
    let openProgramme: (GuideChannel, GuideProgramme) -> Void

    /// The loaded guide's copy of the channel (it extends and refreshes), else the one the card opened with.
    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            card(now: context.date)
        }
        .onAppear { model.actionError = nil; model.actionMessage = nil }
    }

    private func card(now: Date) -> some View {
        let live = programme.isLive(at: now)
        let status = model.activeSchedule(channel: channel, programme: programme)
        let mark: PigRecordingState? = status?.markState
        let content = GuidePanelContent.make(channel: channel.name, number: model.number(for: channel), programme: programme,
                                             mark: mark)
        return VStack(alignment: .leading, spacing: PigSpacing.m) {
            HStack(alignment: .top, spacing: PigSpacing.l) {
                GuidePadArtwork(image: programme.image, logo: model.logo(for: channel), name: content.channel,
                                client: model.client, airing: "\(channel.id) \(programme.startTime)")
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    if !content.line.isEmpty {
                        Text(content.line).font(.system(size: CGFloat(GuideProgrammeCardMetrics.lineSize)))
                            .foregroundStyle(Color.pigSecondary).lineLimit(1)
                    }
                    Text(content.title).font(.system(size: CGFloat(GuideProgrammeCardMetrics.titleSize), weight: .heavy))
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: PigSpacing.xs) {
                        if live {
                            PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue,
                                         font: .system(size: CGFloat(GuideProgrammeCardMetrics.lineSize), weight: .semibold))
                        }
                        Text(GuideProgrammeCardText.status(programme, now: now)).pigFigures()
                            .foregroundStyle(Color.pigSecondary)
                    }
                    .font(.system(size: CGFloat(GuideProgrammeCardMetrics.lineSize)))
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("card.programme.status")
                }
                .padding(.trailing, mark == nil ? 0 : PigSpacing.l)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if let story = content.description {
                Text(story).font(.system(size: CGFloat(GuidePadLayout.titleSize))).foregroundStyle(Color.pigSecondary)
                    .lineLimit(2...4).fixedSize(horizontal: false, vertical: true)
            }
            buttons(now: now, live: live)
            if let error = model.actionError {
                Text(error).font(.system(size: CGFloat(GuideProgrammeCardMetrics.lineSize))).foregroundStyle(Color.pigSecondary)
            }
            if let next = GuideProgrammeCardText.next(after: programme, in: programmes) {
                Button { openProgramme(channel, next) } label: {
                    HStack(spacing: PigSpacing.s) {
                        Text("Next on \(channel.name)").fontWeight(.semibold).foregroundStyle(Color.pigSecondary)
                            .lineLimit(1)
                        Text(GuideDayStrip.time(next.start, calendar: .current)).pigFigures().foregroundStyle(Color.pigSecondary)
                        Text(next.title).fontWeight(.bold).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
                    }
                    .font(.system(size: CGFloat(GuidePadLayout.titleSize)))
                    .frame(minHeight: CGFloat(PadMetrics.minTarget))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("card.programme.next")
            }
        }
        .padding(CGFloat(PadCardMetrics.padding))
        .frame(width: CGFloat(GuideProgrammeCardMetrics.width), alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let mark { PigRecordingMark(state: mark).padding(PigSpacing.l) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.card.programme")
    }

    /// Watch live (or Watch, which plays once the programme has started), Record (the 1.5.0 record card), Channel: one
    /// width, words only.
    private func buttons(now: Date, live: Bool) -> some View {
        PigOneWidthRow(spacing: PigSpacing.m) {
            if let title = GuideProgrammeCardText.watchTitle(programme, now: now) {
                let button = Button { watch(channel) } label: { PigOneWidthLabel(title) }
                    .disabled(!live)
                    .accessibilityIdentifier("card.watch")
                if live { button.pigPrimaryButton() } else { button.pigSecondaryButton() }
            }
            switch model.programmeRecordAction(channel: channel, programme: programme, now: now) {
            case .change:
                Button { record() } label: { PigOneWidthLabel(ProgrammeActions.recordOptions) }
                    .pigSecondaryButton()
                    .disabled(model.mutationBusy)
                    .accessibilityIdentifier("card.record")
            case .record:
                let button = Button { record() } label: { PigOneWidthLabel(ProgrammeActions.record) }
                    .disabled(model.mutationBusy)
                    .accessibilityIdentifier("card.record")
                if live { button.pigSecondaryButton() } else { button.pigPrimaryButton() }
            case .cancelling:
                Button {} label: { PigOneWidthLabel(PageWords.cancelling) }
                    .pigSecondaryButton()
                    .disabled(true)
                    .accessibilityLabel(PageWords.cancellingLabel)
                    .accessibilityIdentifier("card.cancelling")
            case .nothing:
                EmptyView()
            }
            Button { openChannel(channel) } label: { PigOneWidthLabel("Channel") }
                .pigSecondaryButton()
                .accessibilityIdentifier("card.channel")
        }
    }

    /// The record card replaces this one (the presenter closes it first).
    private func record() {
        presenter.present(.record(model.recordRequest(channel: channel, programme: programme)))
    }
}

/// G2: a channel's card, a fixed height: the logo, the name and Watch live · Favourite, the programme on now (tinted, with
/// its progress), then "Later today" and the next days in one column that scrolls inside the card.
struct GuidePadChannelCard: View {
    let model: BrowseModel
    let channel: GuideChannel
    /// The card's height (about 70 % of the screen: `GuideChannelCardMetrics`).
    let height: Double
    let watch: (GuideChannel) -> Void
    /// A row: replaces this card with the programme's.
    let openProgramme: (GuideChannel, GuideProgramme) -> Void

    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            card(now: context.date)
        }
    }

    private func card(now: Date) -> some View {
        let schedule = GuideChannelCardSchedule.make(programmes, now: now)
        return VStack(alignment: .leading, spacing: PigSpacing.l) {
            header
            if let current = schedule.onNow { onNow(current, now: now) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(schedule.sections, id: \.title) { section in
                        Text(section.title).font(.system(size: CGFloat(GuidePadLayout.lineSize), weight: .bold))
                            .foregroundStyle(Color.pigSecondary)
                            .padding(.top, CGFloat(PadMetrics.labelAbove) / 2).padding(.bottom, PigSpacing.xs)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("card.channel.day")
                        ForEach(section.programmes, id: \.startTime) { programme in row(programme) }
                    }
                    if schedule.sections.isEmpty && schedule.onNow == nil {
                        Text("No programme information for this channel.")
                            .font(.system(size: CGFloat(GuidePadLayout.titleSize))).foregroundStyle(Color.pigSecondary)
                    }
                }
            }
            .scrollIndicators(.visible)
            .accessibilityIdentifier("card.channel.list")
        }
        .padding(CGFloat(PadCardMetrics.padding))
        .frame(width: CGFloat(GuideChannelCardMetrics.width), height: CGFloat(height), alignment: .topLeading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.card.channel")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: PigSpacing.l) {
            ChannelLogoTile(logo: model.logo(for: channel), client: model.client, name: channel.name,
                            size: CGSize(width: 96, height: 56))
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                Text(channel.name).font(.system(size: CGFloat(GuideProgrammeCardMetrics.titleSize), weight: .heavy))
                    .lineLimit(1).truncationMode(.tail)
                PigOneWidthRow(spacing: PigSpacing.m) {
                    Button { watch(channel) } label: { PigOneWidthLabel(ProgrammeActions.watchLive) }
                        .pigPrimaryButton()
                        .accessibilityIdentifier("card.watch")
                    FavouriteButton(model: model, channel: model.asChannel(channel), addTitle: "Favourite")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func onNow(_ programme: GuideProgramme, now: Date) -> some View {
        let length = programme.end.timeIntervalSince(programme.start)
        let progress = length > 0 ? min(1, max(0, now.timeIntervalSince(programme.start) / length)) : 0
        return Button { openProgramme(channel, programme) } label: {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                HStack(spacing: PigSpacing.xs) {
                    PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue,
                                 font: .system(size: CGFloat(GuidePadLayout.lineSize), weight: .semibold))
                    Text(GuideProgrammeCardText.status(programme, now: now)).pigFigures().foregroundStyle(Color.pigSecondary)
                }
                .font(.system(size: CGFloat(GuidePadLayout.lineSize)))
                .lineLimit(1)
                Text(programme.title).font(.system(size: CGFloat(GuideChannelCardMetrics.onNowTitle), weight: .heavy)).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(Color.pigText)
                ProgressView(value: progress).tint(Color.pigAccent).accessibilityHidden(true)
            }
            .padding(PigSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pigAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card.channel.onNow")
    }

    private func row(_ programme: GuideProgramme) -> some View {
        let set = model.marks.scheduledKeys.contains(ScheduledRecording.key(channel: channel.name, start: programme.startTime))
        return Button { openProgramme(channel, programme) } label: {
            HStack(spacing: PigSpacing.m) {
                Text(GuideDayStrip.time(programme.start, calendar: .current))
                    .font(.system(size: CGFloat(GuidePadLayout.lineSize))).pigFigures().foregroundStyle(Color.pigSecondary)
                    .frame(width: 72, alignment: .leading)
                Text(programme.title).font(.system(size: CGFloat(GuidePadLayout.titleSize), weight: .bold))
                    .foregroundStyle(Color.pigText).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if set { PigRecordingMark(state: .willRecord).accessibilityHidden(true) }
            }
            .frame(height: CGFloat(GuideChannelCardMetrics.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(set ? PigRecordingState.willRecord.words : "")
        .accessibilityIdentifier("card.channel.row")
    }
}

/// C10's artwork rules at the programme card's size (200 × 112): 16:9 art fills; a poster sits whole over a blurred,
/// darkened copy of itself; no art, or art that cannot be loaded: the channel's logo on its tile.
struct GuidePadArtwork: View {
    let image: String?
    let logo: String?
    let name: String
    let client: APIClient?
    var airing: String = ""
    /// The iPhone's sheet draws it smaller.
    var size = CGSize(width: GuideProgrammeCardMetrics.art.width, height: GuideProgrammeCardMetrics.art.height)
    @State private var failed: String?

    var body: some View {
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
        .clipShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
        .accessibilityHidden(true)
        .onChange(of: airing) { failed = nil }
    }
}

/// The cards' presentation over the dimmed page (A2): centred, a tap outside closes. The channel card's height comes from
/// the screen's.
package struct GuidePadCardHost: View {
    package let presentation: AppPresentation
    package let app: AppModel
    package let browse: BrowseModel

    package var body: some View {
        if PigPopUpShape.device == .sheet { sheet } else { card }
    }

    /// The iPhone's: up from the bottom edge.
    @ViewBuilder
    private var sheet: some View {
        let presenter = app.presenter
        switch presentation {
        case .programmeCard(let channel, let programme, let origin):
            GuidePhoneProgrammeSheet(model: browse, presenter: presenter, channel: channel, programme: programme,
                                     watch: { watch($0, origin: origin) },
                                     openChannel: { presenter.present(.channelCard($0, origin: origin)) },
                                     openProgramme: { presenter.present(.programmeCard($0, $1, origin: origin)) })
        case .channelCard(let channel, let origin):
            GuidePhoneChannelSheet(model: browse, channel: channel, close: { presenter.dismiss() },
                                   watch: { watch($0, origin: origin) },
                                   openProgramme: { presenter.present(.programmeCard($0, $1, origin: origin)) })
        default:
            EmptyView()
        }
    }

    private var card: some View {
        let presenter = app.presenter
        return GeometryReader { proxy in
            PadCard(width: .medium, chrome: false, close: { presenter.dismiss() }) {
                switch presentation {
                case .programmeCard(let channel, let programme, let origin):
                    GuidePadProgrammeCard(model: browse, presenter: presenter, channel: channel, programme: programme,
                                          watch: { watch($0, origin: origin) },
                                          openChannel: { presenter.present(.channelCard($0, origin: origin)) },
                                          openProgramme: { presenter.present(.programmeCard($0, $1, origin: origin)) })
                case .channelCard(let channel, let origin):
                    GuidePadChannelCard(model: browse, channel: channel,
                                        height: GuideChannelCardMetrics.height(screen: proxy.size.height),
                                        watch: { watch($0, origin: origin) },
                                        openProgramme: { presenter.present(.programmeCard($0, $1, origin: origin)) })
                default:
                    EmptyView()
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Watch: the card closes, then the player opens (it cannot present over a cover).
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
