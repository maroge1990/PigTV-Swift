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

    /// The C-R card a wait goes by: its id, which a moved game keeps, and its start when last read (nil: not known).
    package struct Card: Equatable, Sendable {
        package let id: String
        package var start: Double?

        package init(id: String, start: Double?) {
            self.id = id
            self.start = start
        }

        /// The same card in a newer answer.
        package func read(in front: SportFront?) -> Card { Card(id: id, start: front?.game(id)?.start ?? start) }
    }

    /// The contract's limit: a wait moves on at most three times.
    package static let maxMoves = 3
    /// A start this close is now.
    package static let slack: TimeInterval = 5
    /// A card whose start has gone back by more than this has been moved, whatever the guide still lists.
    package static let movedBy: TimeInterval = 600

    /// `front` and `events`: the server's answers just read (C-R, C-I); nil when one could not be read. A C-I event's
    /// id changes with its start, so a game known only by its event is found by its id, else by its league and title. One
    /// that neither answer has is taken as it was.
    package static func check(_ event: SportEvent, on channel: SportEventChannel, card: Card?, front: SportFront?,
                              events: [SportEvent]?, now: Date) -> Found {
        if let card, let front, let game = front.game(card.id) {
            if game.terminal { return .off }
            let ahead = game.start / 1000 - now.timeIntervalSince1970 > slack
            // Put back, though the guide may still list the old time (a rain delay): waited for at its new one, and looked up
            // again then. Never judged by the broadcast's own start, which may be well before play.
            // With the guide moved too, its new listing decides (below).
            let fresh = SportFrontText.event(game)
            let relisted = fresh.map { fresh in
                fresh.channels.contains { same($0, channel) && fresh.start(on: $0).timeIntervalSince(now) > slack }
            } ?? false
            if ahead, !relisted, game.status == "scheduled" || game.status == "unknown", let start = card.start,
               game.start - start > movedBy * 1000 {
                return .later(moved(event, to: game, on: channel), untimed(channel))
            }
            if let fresh {
                // The server's clock a little behind this one: it leaves out a channel that starts now while another is on.
                if !fresh.channels.contains(where: { same($0, channel) }), event.airing(on: channel).start > front.now { return .now(event, channel) }
                return place(fresh, asked: channel, now: now)
            }
            // No channel lists it now.
            if ahead { return .later(moved(event, to: game, on: channel), untimed(channel)) }
            // The guide has it on now, yet the server gives no channel to watch: it knows the game is off, though the card
            // may say only `unknown` (ESPN is read every 15 minutes when nothing in the competition is due).
            let at = now.timeIntervalSince1970 * 1000
            return game.events.contains { $0.start <= at && at < $0.end } ? .off : .now(event, channel)
        }
        let listed = (events ?? []).filter {
            !$0.isReplay && ($0.id == event.serverEventID || ($0.league == event.league && $0.title == event.title)) && $0.end > now
        }
        let found = listed.first { $0.id == event.serverEventID } ?? listed.min { $0.startTime < $1.startTime }
        guard let found, !found.channels.isEmpty else { return .now(event, channel) }
        return place(found, asked: channel, now: now)
    }

    private static func place(_ event: SportEvent, asked: SportEventChannel, now: Date) -> Found {
        let open = event.channels.filter { event.end(on: $0) > now }
        func begun(_ channel: SportEventChannel) -> Bool { event.start(on: channel).timeIntervalSince(now) <= slack }
        if let kept = open.first(where: { same($0, asked) }) {
            return begun(kept) ? .now(event, kept) : .later(event, kept)
        }
        if let best = open.first(where: begun) { return .now(event, best) }
        guard let next = open.min(by: { event.start(on: $0) < event.start(on: $1) }) else { return .off }
        return .later(event, next)
    }

    private static func same(_ a: SportEventChannel, _ b: SportEventChannel) -> Bool { a.identityKey == b.identityKey || a.id == b.id }

    private static func moved(_ event: SportEvent, to game: SportsGame, on channel: SportEventChannel) -> SportEvent {
        SportEvent(id: event.id, title: event.title, league: event.league, startTime: game.start,
                   endTime: max(game.end ?? 0, game.start + max(60_000, event.endTime - event.startTime)),
                   channels: [untimed(channel)], kind: event.kind, serverEventID: nil)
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
