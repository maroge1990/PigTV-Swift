import Foundation
import PigBase
import PigShared
import RecordingsCore
import SportCore

// C-AD: where a tapped alert lands, and Remind me's copy on the server.
extension AppModel {
    /// Reached through `open(_:)`, so it waits for the sign-in and for the app to be in front, as a Top Shelf link does.
    func follow(_ tap: AlertTap) {
        guard let browse, tap.destination != .nowhere else { return }
        cancelHandoff()
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        presenter.dismiss()
        Task { [weak self] in await self?.arrive(tap, in: browse) }
    }

    private func arrive(_ tap: AlertTap, in browse: BrowseModel) async {
        if let currentPlayback { await endPlayback(currentPlayback) }
        guard self.browse === browse else { return }
        switch tap.destination {
        case .game(let id):
            showGame(id)
            guard tap.action == .watch || tap.action == .record else { return }
            if browse.sportFront.front?.game(id) == nil { await browse.sportFront.load() }
            guard self.browse === browse, let game = browse.sportFront.front?.game(id),
                  let event = SportFrontText.event(game) else { return }
            if tap.action == .record { record(event, game: game) }
            else if let onAir = SportFrontText.playable(game, at: Date()) { playSportEvent(onAir) }
            else { watchWhenStarts(event) }
        case .recording(let id):
            requestedTab = "recordings"
            await browse.loadRecordings(quietly: true)
            guard self.browse === browse, let recording = browse.recordings.first(where: { $0.id == id }) else { return }
            presenter.present(tap.action == .play ? .playRecording(recording) : .recording(recording))
        case .tab(let tab):
            requestedTab = tab
        case .nowhere:
            break
        }
    }

    /// The server keeps Remind me by the front page's game, so an event that page does not have is kept by the app alone.
    func tellServer(reminder event: SportEvent, on: Bool) {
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
