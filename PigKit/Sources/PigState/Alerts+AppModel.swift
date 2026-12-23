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

    private func arrivalStands(_ generation: Int, _ browse: BrowseModel) -> Bool {
        handoffGeneration == generation && !Task.isCancelled && !sessionEnding && self.browse === browse
    }

    private func arrive(_ tap: AlertTap, in browse: BrowseModel, _ generation: Int) async {
        // What a button names is looked up first: a player that is up is closed only for something there is to show.
        var recording: Recording?
        if case .recording(let id) = tap.destination {
            await browse.loadRecordings(quietly: true)
            guard arrivalStands(generation, browse) else { return }
            recording = browse.recordings.first { $0.id == id }
            if recording == nil, tap.action == .play { return }
        }
        // So is a game to be watched or recorded: a player that is up stays for one that can't be found.
        if case .game(let id) = tap.destination, tap.action == .watch || tap.action == .record, currentPlayback != nil {
            if browse.sportFront.front?.game(id) == nil { await browse.sportFront.load() }
            guard arrivalStands(generation, browse),
                  let event = browse.sportFront.front?.game(id).flatMap(SportFrontText.event), let best = event.best,
                  SportRows.channelAction(event, on: best, now: Date()) != .ended else { return }
        }
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        presenter.dismiss()
        if let currentPlayback { await endPlayback(currentPlayback) }
        guard arrivalStands(generation, browse), currentPlayback == nil else { return }
        do { try await Task.sleep(for: Self.coverCloseDelay) } catch { return }
        guard arrivalStands(generation, browse), currentPlayback == nil else { return }
        switch tap.destination {
        case .game(let id):
            revealGame(id, in: browse)
            guard tap.action == .watch || tap.action == .record else { break }
            if browse.sportFront.front?.game(id) == nil { await browse.sportFront.load() }
            guard arrivalStands(generation, browse), currentPlayback == nil,
                  let game = browse.sportFront.front?.game(id), let event = SportFrontText.event(game) else { return }
            if tap.action == .record { record(event, game: game) }
            else if let onAir = SportFrontText.playable(game, at: Date()) { playSportEvent(onAir) }
            else { watchWhenStarts(event) }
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

    /// Remind me, kept by the server by the front card's id (`card`, else found by the event). Says so when the server
    /// sends alerts and did not keep it.
    package func tellServer(reminder event: SportEvent, on: Bool, card: String? = nil) {
        let found = browse?.sportFront.front?.games.first { SportFrontText.event($0)?.id == event.id }
        let id = card ?? found?.id
        Task { [weak self] in
            if let id, await AlertCenter.shared.remind(gameID: id, on: on) { return }
            guard id != nil || AlertCenter.shared.serverMaySend else { return }
            self?.error = on ? "Your server didn’t save this reminder, so no alert will be sent for it."
                : "Your server didn’t take this reminder back, so an alert may still come."
        }
    }

    /// The viewer took Remind me back.
    package func forgetReminder(_ event: SportEvent, card: String? = nil) {
        cancelPendingWatch()
        tellServer(reminder: event, on: false, card: card)
    }
}
