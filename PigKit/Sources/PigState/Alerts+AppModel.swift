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
        guard let browse, !sessionEnding, let tap = AlertCenter.shared.admit(tap), tap.destination != .nowhere else { return }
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

    /// The server keeps Remind me by the front page's game, so an event that page does not have is kept by the app alone.
    package func tellServer(reminder event: SportEvent, on: Bool) {
        guard let game = browse?.sportFront.front?.games.first(where: { SportFrontText.event($0)?.id == event.id })
        else { return }
        let id = game.id
        Task { await AlertCenter.shared.remind(gameID: id, on: on) }
    }

    /// The viewer took Remind me back.
    package func forgetReminder(_ event: SportEvent) {
        cancelPendingWatch()
        tellServer(reminder: event, on: false)
    }
}
