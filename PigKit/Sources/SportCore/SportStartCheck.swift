import Foundation
import PigBase

/// PigTV#652: "Remind me" and "Watch when it starts" keep the game as it was when they were set, hours earlier. At the
/// start (and on the reminder's Watch) it is looked up again and this says what holds now.
nonisolated package enum SportStartCheck {
    package enum Found: Equatable, Sendable {
        /// On now, on this channel (the one asked for, else the best that airs it). Also when nothing newer is known.
        case now(SportEvent, SportEventChannel)
        /// It starts later: wait for this airing.
        case later(SportEvent, SportEventChannel)
        /// Over, cancelled or postponed.
        case off
    }

    /// The contract's limit: a wait moves on at most three times.
    package static let maxMoves = 3
    /// A start this close is now.
    package static let slack: TimeInterval = 5

    /// `front` and `events`: the server's answers just read (C-R, C-I); nil when one could not be read. `gameID`: the C-R
    /// card's id, which a moved game keeps; a C-I event's id changes with its start, so a game known only by its event is
    /// found by its id, else by its league and title. One that neither answer has is taken as it was.
    package static func check(_ event: SportEvent, on channel: SportEventChannel, gameID: String?, front: SportFront?,
                              events: [SportEvent]?, now: Date) -> Found {
        if let gameID, let game = front?.game(gameID) {
            if game.terminal { return .off }
            if let fresh = SportFrontText.event(game) { return place(fresh, asked: channel, now: now) }
            // No channel lists it now: moved, it is waited for at its new time (and looked up again then).
            let start = Date(timeIntervalSince1970: game.start / 1000)
            guard start.timeIntervalSince(now) > slack else { return .now(event, channel) }
            let moved = SportEvent(id: event.id, title: event.title, league: event.league, startTime: game.start,
                                   endTime: max(game.end ?? 0, game.start + max(60_000, event.endTime - event.startTime)),
                                   channels: [untimed(channel)], kind: event.kind, serverEventID: nil)
            return .later(moved, untimed(channel))
        }
        let same = (events ?? []).filter {
            !$0.isReplay && ($0.id == event.serverEventID || ($0.league == event.league && $0.title == event.title)) && $0.end > now
        }
        let found = same.first { $0.id == event.serverEventID } ?? same.min { $0.startTime < $1.startTime }
        guard let found, !found.channels.isEmpty else { return .now(event, channel) }
        return place(found, asked: channel, now: now)
    }

    private static func place(_ event: SportEvent, asked: SportEventChannel, now: Date) -> Found {
        let open = event.channels.filter { event.end(on: $0) > now }
        func begun(_ channel: SportEventChannel) -> Bool { event.start(on: channel).timeIntervalSince(now) <= slack }
        if let kept = open.first(where: { $0.identityKey == asked.identityKey || $0.id == asked.id }) {
            return begun(kept) ? .now(event, kept) : .later(event, kept)
        }
        if let best = open.first(where: begun) { return .now(event, best) }
        guard let next = open.min(by: { event.start(on: $0) < event.start(on: $1) }) else { return .off }
        return .later(event, next)
    }

    /// A channel without the old airing's times: the moved event's own count.
    private static func untimed(_ channel: SportEventChannel) -> SportEventChannel {
        var channel = channel
        channel.startTime = nil
        channel.endTime = nil
        channel.guideEndTime = nil
        return channel
    }

    /// What is playing (`SportEventChannel.id`) is the game, on any of the channels airing it now.
    package static func isWatching(_ playing: String?, event: SportEvent, on channel: SportEventChannel, now: Date) -> Bool {
        guard let playing else { return false }
        return playing == channel.id
            || event.channels.contains { $0.id == playing && event.start(on: $0).timeIntervalSince(now) <= slack && event.end(on: $0) > now }
    }
}
