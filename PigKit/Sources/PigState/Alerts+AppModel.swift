import Foundation
import PigBase
import PigShared
import RecordingsCore
import SportCore

// C-AD: where a tapped alert lands, and Remind me's copy on the server.
extension AppModel {
    /// Reached through `open(_:)`, so it waits for the sign-in and for the app to be in front, as a Top Shelf link does.
    /// It is a hand-off like a play's: anything newer, the background or the session's end cancels it (`cancelHandoff`).
    func follow(_ tap: AlertTap) {
        guard let browse, !sessionEnding, let client = alertsClient, let account = client.accountID,
              let tap = AlertCenter.shared.admit(tap, account: AlertCenter.scope(server: client.address.url, account: account)),
              tap.destination != .nowhere else { return }
        cancelHandoff()
        handoffGeneration &+= 1
        let generation = handoffGeneration
        pendingHandoff = Task { [weak self] in await self?.arrive(tap, in: browse, generation) }
    }

    /// The game's event while there is still something to watch or record: not over or called off, and some
    /// channel's airing of it not ended.
    private static func eventToActOn(_ game: SportsGame, at now: Date) -> SportEvent? {
        guard !game.terminal, let event = SportFrontText.event(game),
              event.channels.contains(where: { SportRows.channelAction(event, on: $0, now: now) != .ended }) else { return nil }
        return event
    }

    private func arrivalStands(_ generation: Int, _ browse: BrowseModel) -> Bool {
        handoffGeneration == generation && !Task.isCancelled && !sessionEnding && self.browse === browse
    }

    func arrive(_ tap: AlertTap, in browse: BrowseModel, _ generation: Int) async {
        // What a button names is looked up first: a player that is up is closed only for something there is to show.
        var recording: Recording?
        if case .recording(let id) = tap.destination {
            await browse.loadRecordings(quietly: true)
            guard arrivalStands(generation, browse) else { return }
            recording = browse.recordings.first { $0.id == id }
            if recording == nil, tap.action == .play { return }
        }
        // A button that names nothing (several in one alert) leaves it up too.
        if case .tab = tap.destination, tap.action != .open, shownPlayback != nil { return }
        // So is a game to be watched or recorded: a player that is up stays for one that is over or can't be found.
        if case .game(let id) = tap.destination, tap.action == .watch || tap.action == .record, shownPlayback != nil {
            await browse.sportFront.load()
            guard arrivalStands(generation, browse), let game = browse.sportFront.front?.game(id),
                  let event = Self.eventToActOn(game, at: Date()) else { return }
            // One not on yet: what is playing stays until it starts, as "Watch when it starts" does.
            if tap.action == .watch, SportFrontText.playable(game, at: Date()) == nil {
                watchWhenStarts(event, gameID: id)
                return
            }
        }
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        presenter.dismiss()
        // As `playOverCovers` (#613): a play already closed is not waited for; the next play answers for its release,
        // as it does for one that could not be released here.
        if let shownPlayback {
            // A switch made while waiting took the release over: only a play still ours to answer for is kept.
            if await !endPlayback(shownPlayback), currentPlayback == nil { closedBeforeHandoff = shownPlayback }
        } else if let closingPlayback {
            closedBeforeHandoff = closingPlayback
        }
        guard arrivalStands(generation, browse), shownPlayback == nil else { return }
        do { try await Task.sleep(for: Self.coverCloseDelay) } catch { return }
        guard arrivalStands(generation, browse), shownPlayback == nil else { return }
        switch tap.destination {
        case .game(let id):
            revealGame(id, in: browse)
            guard tap.action == .watch || tap.action == .record else { break }
            if browse.sportFront.front?.game(id) == nil { await browse.sportFront.load() }
            guard arrivalStands(generation, browse), shownPlayback == nil,
                  let game = browse.sportFront.front?.game(id), let event = Self.eventToActOn(game, at: Date()) else { return }
            if tap.action == .record { record(event, game: game) }
            else if let onAir = SportFrontText.playable(game, at: Date()) { playSportEvent(onAir) }
            else { watchWhenStarts(event, gameID: id) }
        case .recording:
            requestedTab = "recordings"
            guard let recording else { return }
            presenter.present(tap.action == .play ? .playRecording(recording) : .recording(recording))
        case .tab(let tab):
            requestedTab = tab
        case .nowhere:
            break
        }
    }

    /// The front page's card of an event.
    func cardID(of event: SportEvent) -> String? {
        browse?.sportFront.front?.games.first { SportFrontText.event($0)?.id == event.id }?.id
    }

    /// Remind me, kept by the server by the front card's id (`card`, else found by the event). Says so when the server
    /// sends alerts and did not keep it.
    package func tellServer(reminder event: SportEvent, on: Bool, card: String? = nil) {
        let id = card ?? cardID(of: event)
        Task { [weak self] in
            if let id, await AlertCenter.shared.remind(gameID: id, on: on) { return }
            guard id != nil || AlertCenter.shared.serverMaySend else { return }
            self?.error = on ? "Your server didn’t save this reminder, so no alert will be sent for it."
                : "Your server didn’t take this reminder back, so an alert may still come."
        }
    }
}
