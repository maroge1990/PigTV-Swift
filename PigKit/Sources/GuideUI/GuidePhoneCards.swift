import SwiftUI
import GuideCore
import PigBase
import PigState
import RecordingsCore
import RecordingsUI
import SportCore
import SportUI

// The iPhone's programme and channel pop-ups (iPhone design spec, section 6): the iPad's cards (`GuidePadCards`: the same
// words, order and actions) as sheets from the bottom, the main action at the foot.

#if os(iOS)
/// A programme: its artwork beside its name, when it is on, the story, what is next and its channel; Watch live and Record at
/// the foot. A programme still to come has Record alone.
struct GuidePhoneProgrammeSheet: View {
    let model: BrowseModel
    let presenter: AppPresenter
    let channel: GuideChannel
    let programme: GuideProgramme
    let watch: (GuideChannel) -> Void
    let openChannel: (GuideChannel) -> Void
    let openProgramme: (GuideChannel, GuideProgramme) -> Void

    /// The loaded guide's copy of the channel (it extends and refreshes), else the one the sheet opened with.
    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }
    /// The programme as that guide has it now: a new time shows, and is what Record asks for. nil: it has gone.
    private var airing: GuideProgramme? { GuideAiring.current(programme, in: programmes) }

    var body: some View {
        PigPopUpSheet(close: { presenter.dismiss() }) {
            TimelineView(.periodic(from: .now, by: 30)) { context in card(now: context.date) }
                .padding(PigSheetMetrics.padding)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("guide.card.programme")
        }
        .onAppear { model.actionError = nil; model.actionMessage = nil }
    }

    private func card(now: Date) -> some View {
        let found = airing
        let programme = found ?? self.programme
        let live = found != nil && programme.isLive(at: now)
        let mark = model.activeSchedule(channel: channel, programme: programme)?.markState
        let content = GuidePanelContent.make(channel: channel.name, number: model.number(for: channel), programme: programme, mark: mark)
        return VStack(alignment: .leading, spacing: PigSheetRowMetrics.gap) {
            SportSheetHeading(title: content.title, detail: content.line) {
                GuidePadArtwork(image: programme.image, logo: model.logo(for: channel), name: content.channel, client: model.client,
                                airing: "\(channel.id) \(programme.startTime)", size: GuidePhoneCardMetrics.art)
            }
            HStack(spacing: PigSpacing.xs) {
                if live {
                    PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue,
                                 font: .system(size: SportSheetHeadingMetrics.detail, weight: .semibold))
                }
                Text(found == nil ? GuidePhoneWords.gone : GuideProgrammeCardText.status(programme, now: now)).pigFigures().foregroundStyle(Color.pigSecondary)
                Spacer(minLength: 0)
                if let mark { PigRecordingMark(state: mark) }
            }
            .font(.system(size: SportSheetHeadingMetrics.detail)).lineLimit(1)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("card.programme.status")
            if let story = content.description {
                Text(story).font(.system(size: GuidePhoneCardMetrics.story)).foregroundStyle(Color.pigSecondary)
                    .lineLimit(6).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, PigSpacing.xs)
            }
            if let next = GuideProgrammeCardText.next(after: programme, in: programmes) {
                row("Next", "\(GuideDayStrip.time(next.start, calendar: .current))  \(next.title)") { openProgramme(channel, next) }
                    .accessibilityIdentifier("card.programme.next")
            }
            row("Channel", channel.name) { openChannel(channel) }
                .accessibilityIdentifier("card.channel")
            if let error = model.actionError {
                Text(error).font(.system(size: SportSheetHeadingMetrics.detail)).foregroundStyle(Color.pigSecondary)
            }
            actions(programme, now: now, live: live, gone: found == nil).padding(.top, PigSpacing.xs)
        }
    }

    private func row(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: PigSpacing.m) {
                Text(title).layoutPriority(1)
                Spacer(minLength: 0)
                Text(value).fontWeight(.regular).foregroundStyle(Color.pigSecondary).pigFigures().truncationMode(.tail)
                Image(systemName: "chevron.right").foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            }
        }
        .buttonStyle(PigSheetRowStyle())
    }

    private func actions(_ programme: GuideProgramme, now: Date, live: Bool, gone: Bool) -> some View {
        VStack(spacing: PigSheetRowMetrics.gap) {
            if live {
                Button(ProgrammeActions.watchLive) { watch(channel) }
                    .buttonStyle(PigSheetActionStyle())
                    .accessibilityIdentifier("card.watch")
            }
            switch model.programmeRecordAction(channel: channel, programme: programme, now: now) {
            case .change:
                Button(ProgrammeActions.recordOptions, action: record)
                    .buttonStyle(PigSheetActionStyle(main: !live))
                    .disabled(model.mutationBusy)
                    .accessibilityIdentifier("card.record")
            case .record where gone:
                EmptyView()
            case .record:
                Button(ProgrammeActions.record, action: record)
                    .buttonStyle(PigSheetActionStyle(main: !live))
                    .disabled(model.mutationBusy)
                    .accessibilityIdentifier("card.record")
            case .cancelling:
                Button(PageWords.cancelling) {}
                    .buttonStyle(PigSheetActionStyle(main: false))
                    .disabled(true)
                    .accessibilityLabel(PageWords.cancellingLabel)
                    .accessibilityIdentifier("card.cancelling")
            case .nothing:
                EmptyView()
            }
        }
    }

    /// The Record sheet replaces this one (the presenter closes it first).
    private func record() {
        // Gone since the button was drawn: only a recording already set for it can still be changed.
        guard let programme = airing ?? (model.activeSchedule(channel: channel, programme: self.programme) == nil ? nil : self.programme) else { return }
        presenter.present(.record(model.recordRequest(channel: channel, programme: programme)))
    }
}

/// A channel's whole day and the days after: its programmes scroll between its name and Watch live · Favourite.
struct GuidePhoneChannelSheet: View {
    let model: BrowseModel
    let channel: GuideChannel
    let close: () -> Void
    let watch: (GuideChannel) -> Void
    let openProgramme: (GuideChannel, GuideProgramme) -> Void
    @State private var changing = false
    @State private var failed = false

    private var programmes: [GuideProgramme] { model.guideChannel(id: channel.id)?.programmes ?? channel.programmes }

    var body: some View {
        PigPopUpSheet(fit: .tall, close: close) {
            VStack(alignment: .leading, spacing: 0) {
                SportSheetHeading(title: channel.name, detail: "", followed: favourite) {
                    ChannelLogoTile(logo: model.logo(for: channel), client: model.client, name: channel.name,
                                    size: GuidePhoneRowMetrics.logo)
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in list(now: context.date) }
                HStack(spacing: PigSheetRowMetrics.gap) {
                    Button(failed ? "Try again" : (favourite ? "In favourites" : "Favourite"), action: changeFavourite)
                        .buttonStyle(PigSheetActionStyle(main: false))
                        .disabled(changing)
                        .accessibilityValue(favourite ? "In favourites" : "Not in favourites")
                        .accessibilityIdentifier("details.favourite")
                    Button(ProgrammeActions.watchLive) { watch(channel) }
                        .buttonStyle(PigSheetActionStyle())
                        .accessibilityIdentifier("card.watch")
                }
                .padding(.top, PigSpacing.m)
            }
            .padding(PigSheetMetrics.padding)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("guide.card.channel")
        }
    }

    private var favourite: Bool { model.isFavourite(channel) }

    private func changeFavourite() {
        let add = !favourite
        changing = true
        Task {
            failed = !(await model.setFavourite(model.asChannel(channel), add))
            changing = false
        }
    }

    private func list(now: Date) -> some View {
        let schedule = GuideChannelCardSchedule.make(programmes, now: now)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let current = schedule.onNow { row(current, onNow: true).accessibilityIdentifier("card.channel.onNow") }
                ForEach(schedule.sections, id: \.title) { section in
                    Text(section.title).font(.system(size: SportSheetHeadingMetrics.detail, weight: .bold))
                        .foregroundStyle(Color.pigSecondary)
                        .padding(.top, PigSpacing.l).padding(.bottom, PigSpacing.xs)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("card.channel.day")
                    ForEach(section.programmes, id: \.startTime) { row($0, onNow: false).accessibilityIdentifier("card.channel.row") }
                }
                if schedule.sections.isEmpty && schedule.onNow == nil {
                    Text("No programme information for this channel.")
                        .font(.system(size: GuidePhoneCardMetrics.story)).foregroundStyle(Color.pigSecondary)
                        .padding(.top, PigSpacing.m)
                }
            }
        }
        .scrollIndicators(.hidden)
        .pigSheetPullsToClose(close: close)
        .accessibilityIdentifier("card.channel.list")
    }

    private func row(_ programme: GuideProgramme, onNow: Bool) -> some View {
        let status = model.scheduleStatuses[ScheduledRecording.key(channel: channel.name, start: programme.startTime)]
        return Button { openProgramme(channel, programme) } label: {
            HStack(spacing: PigSpacing.m) {
                Group {
                    if onNow {
                        PigLiveLabel(text: ProgrammeTags.Badge.live.rawValue,
                                     font: .system(size: SportSheetHeadingMetrics.detail, weight: .semibold))
                    } else {
                        Text(GuideDayStrip.time(programme.start, calendar: .current))
                            .font(.system(size: SportSheetHeadingMetrics.detail)).pigFigures().foregroundStyle(Color.pigSecondary)
                    }
                }
                .frame(width: GuidePhoneCardMetrics.time, alignment: .leading)
                Text(programme.title).font(.system(size: GuidePhoneCardMetrics.programme, weight: onNow ? .bold : .semibold))
                    .foregroundStyle(Color.pigText).lineLimit(1)
                Spacer(minLength: 0)
                if let mark = PigScheduleMark.state(status: status) { PigRecordingMark(state: mark).accessibilityHidden(true) }
            }
            .padding(.horizontal, onNow ? PigSpacing.m : 0)
            .frame(minHeight: GuidePhoneCardMetrics.row)
            .background(onNow ? Color.pigRaised : .clear, in: RoundedRectangle(cornerRadius: PigSheetRowMetrics.corner, style: .continuous))
            .contentShape(Rectangle())
        }
        .pigPressable()
        .accessibilityValue(PigScheduleMark.words(status: status) ?? "")
    }
}
#endif

nonisolated enum GuidePhoneCardMetrics {
    static let art = CGSize(width: 107, height: 60)
    static let story: CGFloat = 15
    static let programme: CGFloat = 16
    static let time: CGFloat = 72
    static let row: CGFloat = 48
}
