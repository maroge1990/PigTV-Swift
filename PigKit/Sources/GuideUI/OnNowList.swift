import SwiftUI
import GuideCore
import PigBase
import PigState
import RecordingsCore
import RecordingsUI
import SportCore
import SportUI

#if os(iOS)
/// The upright iPhone's Guide (iPhone design spec, section 3; `3-guide/A1`): a card for each channel, its logo, what is on
/// now with how far through it is, and what is next. A tap watches it, a hold opens the programme's details (Record is
/// there), and the logo opens the channel's whole day.
struct OnNowList: View {
    let rows: [GuideChannel]
    let model: BrowseModel
    let clock: Date
    let play: (GuideChannel) -> Void
    /// The channel, and the programme its card showed at the hold (nil: it has none).
    let details: (GuideChannel, GuideProgramme?) -> Void
    let openChannel: (GuideChannel) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: GuidePhoneRowMetrics.gap) {
                ForEach(rows) { channel in
                    OnNowRowView(channel: channel, row: OnNowRow.make(programmes: channel.programmes, now: clock), model: model,
                                 play: { play(channel) }, details: { details(channel, $0) }, openChannel: { openChannel(channel) })
                }
            }
            .padding(.horizontal, GuidePhoneRowMetrics.margin)
            .padding(.bottom, PigSpacing.l)
        }
        .accessibilityIdentifier("guide.onNow")
    }
}

private struct OnNowRowView: View {
    private typealias M = GuidePhoneRowMetrics

    let channel: GuideChannel
    let row: OnNowRow
    let model: BrowseModel
    let play: () -> Void
    let details: (GuideProgramme?) -> Void
    let openChannel: () -> Void

    var body: some View {
        let favourite = model.isFavourite(channel)
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        HStack(spacing: 0) {
            Button(action: openChannel) {
                ChannelLogoTile(logo: model.logo(for: channel), client: model.client, name: channel.name,
                                size: M.logo)
                    .padding(.horizontal, M.padding)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .pigPressable()
            .accessibilityLabel("Schedule for \(channel.name)")
            .accessibilityIdentifier("guide.onNow.channel.\(channel.id)")
            Button(action: play) {
                words(favourite: favourite)
                    .padding(.trailing, M.padding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .pigPressable()
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel([model.number(for: channel).map { String($0) }, channel.name].compactMap { $0 }.joined(separator: " "))
            .accessibilityValue(spoken(favourite: favourite))
            .accessibilityHint("Plays the channel")
            .accessibilityAction(.default, play)
            .accessibilityIdentifier("guide.onNow.row.\(channel.id)")
        }
        .frame(height: M.height)
        .background(favourite ? Color.pigAccent.opacity(0.1) : .clear, in: shape)
        .background(Color.pigSurface, in: shape)
        .pigOnHold("Details") { details(row.current) }
    }

    private func words(favourite: Bool) -> some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            HStack(spacing: PigSpacing.xs) {
                Text(channel.name).lineLimit(1).foregroundStyle(Color.pigSecondary)
                if favourite { Text("★").foregroundStyle(Color.pigAccentText) }
                if let quality = model.guideQuality(of: channel) { GuideQualityBadge(quality: quality) }
                if model.isFlaky(channel) { GuideStatusMarkView(mark: .unreliable) }
                Spacer(minLength: 0)
                if let mark { PigRecordingMark(state: mark) }
            }
            .font(.system(size: M.name))
            Text(row.current?.title ?? "No programme information")
                .font(.system(size: M.title, weight: .bold)).foregroundStyle(Color.pigText).lineLimit(1)
            if row.current != nil {
                Capsule().fill(Color.pigText.opacity(0.14))
                    .overlay(alignment: .leading) {
                        GeometryReader { Capsule().fill(Color.pigAccent).frame(width: $0.size.width * row.progress) }
                    }
                    .frame(height: M.progress)
            }
            if let next = row.next {
                HStack(spacing: PigSpacing.s) {
                    Text(time(next)).pigFigures().fixedSize()
                    Text(next.title).lineLimit(1)
                }
                .font(.system(size: M.name)).foregroundStyle(Color.pigSecondary)
            }
        }
    }

    /// The programme on now is set to record, or recording.
    private var schedule: String? {
        row.current.flatMap { model.scheduleStatuses[ScheduledRecording.key(channel: channel.name, start: $0.startTime)] }
    }

    private var mark: PigRecordingState? { PigScheduleMark.state(status: schedule) }

    private func time(_ programme: GuideProgramme) -> String { GuideDayStrip.time(programme.start, calendar: .current) }

    private func spoken(favourite: Bool) -> String {
        [favourite ? "Favourite" : nil, row.current.map { "Now: \($0.title)" }, PigScheduleMark.words(status: schedule),
         row.next.map { "Next: \($0.title), \(time($0))" }].compactMap { $0 }.joined(separator: ", ")
    }
}
#endif
