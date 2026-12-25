import SwiftUI
import GuideCore
import PigBase
import SportCore

/// Programme details' recording action (`BrowseModel.programmeRecordAction`).
package enum ProgrammeRecordAction: Equatable { case change, record, cancelling, nothing }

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
    package func activeSchedule(channel: GuideChannel, programme: GuideProgramme, gameId: String? = nil) -> ScheduledRecording? {
        let start = Int64(programme.startTime)
        // A row whose cancellation the server has confirmed (tombstoned) is gone, though the list it is still in has not
        // been read again yet: it is never bound (Change recording would edit what no longer exists).
        let matches = schedules.filter {
            $0.isActive && Int64($0.program_start) == start && Self.sameChannel($0, channel)
                && recordingStore.tombstones[PendingRemoval.key(.cancelSchedule, $0.id)] == nil
                && !(gameId != nil && $0.game != nil && $0.game != gameId)
                && ((gameId != nil && $0.game == gameId) || !isAheadOfTheGuide($0, channel: channel, programme: programme))
        }
        if let gameId, let named = matches.first(where: { $0.game == gameId }) { return named }
        if let identified = matches.first(where: { Self.identifiesChannel($0, channel) }) { return identified }
        guard matches.count == 1, let byName = matches.first, guideChannelsComplete else { return nil }
        let namesake = guide.contains { other in
            other.id != channel.id && other.name == channel.name && byName.source_id.map { $0 == other.sourceId } != false
        }
        return namesake ? nil : byName
    }

    /// A booking the server has moved with its programme, read before the guide that moved it (Codex round 1, high): this
    /// slot still shows another programme, and the booking's own is still listed where it was. It is never this
    /// programme's, or cancelling on this one's page would cancel the other.
    private func isAheadOfTheGuide(_ schedule: ScheduledRecording, channel: GuideChannel, programme: GuideProgramme) -> Bool {
        func plain(_ title: String) -> String { title.trimmingCharacters(in: .whitespaces).lowercased() }
        let title = plain(schedule.title)
        // #392: a programme of today, opened while the Guide shows a later day, is compared with today's list and its age.
        let kept = guideData.keptToday(of: channel, at: programme)
        let loadedAt = kept == nil ? guideLoadedAt : guideData.todayLoadedAt
        // Another episode under the same title (Codex round 2, high): only when this guide can be older than the booking's
        // time, or a show that is on every hour could never be changed from the Guide.
        if title == plain(programme.title) {
            // A card opened before the guide was read again shows the episode that was here (Codex, round 2's check, high).
            // By the channel's own identity: a playlist put in another order gives it another id.
            let current = kept ?? guideRow(for: channel)?.programmes
            if let now = current?
                .first(where: { Int64($0.startTime) == Int64(programme.startTime) }), !Self.sameEpisode(now, programme) { return true }
            // The first list has nothing to compare with: read well after the guide, any of its bookings may have moved since.
            // At a launch the two come together, and that guide is as new as the list.
            guard fromCache || recordingStore.movedStarts[schedule.id].map({ $0 > loadedAt ?? .distantPast }) == true
                    || loadedAt.map({ recordingStore.firstListed[schedule.id] ?? $0 > $0.addingTimeInterval(120) }) == true else { return false }
        }
        // Today's as well as the shown day's: the booking may have come from either.
        let listed = (kept ?? []) + (channel.programmes.isEmpty ? programmes(of: channel) : channel.programmes)
        return listed.contains {
            plain($0.title) == title && Int64($0.startTime) != Int64(programme.startTime)
                && abs($0.startTime - programme.startTime) <= Self.followsWithin
        }
    }

    /// Two listings of one start and title are the same episode unless something both carry says otherwise (a Search row and a
    /// Sport event have no description): what the guide names it with, else its description.
    private static func sameEpisode(_ a: GuideProgramme, _ b: GuideProgramme) -> Bool {
        let named = [(a.episode, b.episode), (a.subtitle, b.subtitle)].filter { $0 != nil && $1 != nil }
        if !named.isEmpty { return named.allSatisfy { $0 == $1 } }
        guard let first = a.description, let second = b.description else { return true }
        return first == second
    }

    /// How far the server lets a booking made by hand follow its programme (D-97), ms.
    private static let followsWithin: Double = 6 * 3_600_000

    /// The schedule names its channel by the server's identity (stable id where both have one, else its item), not only
    /// by the display name (`sameChannel`'s last resort).
    nonisolated package static func identifiesChannel(_ schedule: ScheduledRecording, _ channel: GuideChannel) -> Bool {
        guard let source = schedule.source_id, source == channel.sourceId else { return false }
        if let stable = schedule.channel_stable_id, !stable.isEmpty, let mine = channel.stableId, !mine.isEmpty {
            return stable == mine
        }
        guard let item = schedule.channel_item_id, !item.isEmpty else { return false }
        return item == channel.rawID
    }

    /// Every guide channel is loaded: no page in flight or to come (`guideHasMore` is also the cursor of a paging that
    /// stopped on a failure: the list is not whole then either).
    package var guideChannelsComplete: Bool { !guide.isEmpty && !guideHasMore && !guidePagingActive }

    /// A record page's bound schedule is still the one its airings bind to now (Codex sign-off of #347, high): checked
    /// again before Save changes or Cancel recording, so a binding made on a partial or since-changed guide is never acted on.
    /// A booking made by hand can move with the guide while the page is open (Mark, 24 Dec 2026): it is then no longer at
    /// its airing's start, and is still the one the page opened with by its id (`movedHere`).
    package func stillBinds(_ schedule: ScheduledRecording, _ request: RecordRequest) -> Bool {
        request.airings.contains { activeSchedule(channel: $0.channel, programme: $0.programme, gameId: request.gameId)?.id == schedule.id }
            || movedHere(schedule, request)
            || openedAsBooking(schedule, request)
    }

    /// #681: the page was opened from this booking: it is still the one while the list has it, active, on the channel it
    /// opened with (by the server's identity).
    private func openedAsBooking(_ schedule: ScheduledRecording, _ request: RecordRequest) -> Bool {
        guard request.fromBooking, let opened = request.schedule, opened.id == schedule.id,
              schedules.contains(where: { $0.id == schedule.id && $0.isActive }),
              recordingStore.tombstones[PendingRemoval.key(.cancelSchedule, schedule.id)] == nil else { return false }
        return request.airings.contains { Self.identifiesChannel(schedule, $0.channel) }
    }

    /// The page's own booking, whose start alone has changed since it opened: the same id, on the channel it was bound to by
    /// the server's identity (never by a name), for no other game, and not one whose cancellation is confirmed.
    private func movedHere(_ schedule: ScheduledRecording, _ request: RecordRequest) -> Bool {
        guard let opened = request.schedule, opened.id == schedule.id, opened.program_start != schedule.program_start,
              schedules.contains(where: { $0.id == schedule.id && $0.isActive }),
              recordingStore.tombstones[PendingRemoval.key(.cancelSchedule, schedule.id)] == nil,
              !(request.gameId != nil && schedule.game != nil && schedule.game != request.gameId) else { return false }
        return request.airings.contains { Self.identifiesChannel(opened, $0.channel) && Self.identifiesChannel(schedule, $0.channel) }
    }

    /// The active schedule a sport record request binds to (Change recording): never one whose cancellation is in
    /// progress (`cancellationInProgress`; its page shows Cancelling… instead, Mark, 19 Nov 2026).
    package func bindableSchedule(channel: GuideChannel, programme: GuideProgramme, gameId: String? = nil) -> ScheduledRecording? {
        activeSchedule(channel: channel, programme: programme, gameId: gameId).flatMap { cancellationInProgress($0) ? nil : $0 }
    }

    /// Programme details' recording action: Change recording of its schedule, Record while it has not ended, nothing
    /// after; Cancelling… (disabled) instead of either while an earlier recording of it is being cancelled, by the
    /// record page's own check (`cancellingEarlier`): its Undo open, sent with no answer yet, or listed "cancelling" by
    /// the server (Mark, 19 Nov 2026, D-72; Codex check of 320: the details page still offered Record or Change
    /// recording then).
    /// 1.12.0 (Codex R1 #2; item 1, fix 3): not this device's own cancel held by its open Undo (`exceptHeld`): Record,
    /// as the record pop-up it opens offers (its press commits that cancel first, `BrowseModel.record`).
    package func programmeRecordAction(channel: GuideChannel, programme: GuideProgramme, now: Date) -> ProgrammeRecordAction {
        let scheduled = changeableSchedule(channel: channel, programme: programme) != nil
        guard scheduled || programme.end > now else { return .nothing }
        if cancellingEarlier(gameId: nil, channel: channel, start: programme.startTime, end: programme.endTime,
                             exceptHeld: true) { return .cancelling }
        return scheduled ? .change : .record
    }

    /// 1.12.0 (Codex R1 #2; item 1, fix 3): the active schedule a programme offers Change recording of (`activeSchedule`),
    /// never one whose cancel this device holds by its open Undo (`heldHere`): that programme offers Record instead.
    package func changeableSchedule(channel: GuideChannel, programme: GuideProgramme) -> ScheduledRecording? {
        activeSchedule(channel: channel, programme: programme).flatMap { heldHere($0) ? nil : $0 }
    }

    /// C-L: the recording this programme's schedule is making, when it can be watched from its start.
    package func recordingInProgress(channel: GuideChannel, programme: GuideProgramme) -> Recording? {
        guard let schedule = activeSchedule(channel: channel, programme: programme), schedule.status == "recording" else { return nil }
        return recordings.first { item in
            item.canWatchFromStart && (schedule.recording_id.map { $0 == item.id }
                ?? (item.channel_name == channel.name && item.title == programme.title))
        }
    }
}
