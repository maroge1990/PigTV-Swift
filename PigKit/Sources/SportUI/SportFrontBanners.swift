import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore

// What pressing a game, or its recording, does on every device (`SportGamePress`).

@MainActor
extension SportGamePress {
    /// 1.5.0 (R3): Watched / Unwatched and Delete on the banner's own recording, by its id only (Codex round 1, high:
    /// never another copy of the game), from the list as it is, else a fresh one; nothing when it has gone or is being
    /// removed. Delete acts at once with the 10 s Undo, as on Recordings; one still recording is only deleted once Stop and
    /// delete was answered (`confirmedLive`): `asksFirst` puts the question (audit B2; Codex, high).
    @discardableResult
    package static func recordingAction(_ action: SportFrontBannerRules.Action, gameId: String, recordingId: Int?,
                                app: AppModel, watched: Bool? = nil, confirmedLive: Bool = false,
                                asksFirst: (@MainActor (Recording) -> Void)? = nil) -> Task<Void, Never>? {
        guard let browse = app.browse, let recordingId else { return nil }
        return Task {
            var recording = browse.recordings.first { $0.id == recordingId }
            if recording == nil, let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge) {
                recording = fresh.first { $0.id == recordingId }
            }
            guard app.browse === browse, let recording, !browse.isBeingRemoved(recording) else { return }
            switch action {
            case .toggleWatched:
                await browse.toggleWatched(recording, to: watched)
                await browse.sportFront.loadAfterWrite() // the banner's Watched / Unwatched is the server's
            case .delete where recording.status == "recording" && !confirmedLive: asksFirst?(recording)
            case .delete: browse.deleteWithUndo(recording, presenter: app.presenter)
            default: break
            }
        }
    }

    /// Watch: the one recording it resolves to (`SportFrontBannerRules.play`), chosen from a fresh recordings list
    /// (none: nothing is played from a stale list), dropped when the session changed meanwhile. Partly watched: the R4
    /// card first.
    @discardableResult
    /// `exact` (1.14.0 Catch up, Codex R2): only the recording pressed, never another copy of the game.
    /// `asksLive` (item 11, the Sport hub's Catch up card): one still being recorded asks Watch from start or Watch from
    /// live (`SportHomeRules.catchUpLiveChoice`) rather than playing from its start.
    package static func playRecording(_ action: SportFrontBannerRules.Action, gameId: String, recordingId: Int?, exact: Bool = false,
                              asksLive: Bool = false, app: AppModel) -> Task<Void, Never>? {
        guard let browse = app.browse else { return nil }
        return Task {
            guard let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge) else { return tellUnread(app, browse) }
            // Codex round 1 (medium): never one whose Delete is waiting on its Undo (or done).
            guard app.browse === browse,
                  // Codex validate of round 1 (medium): the pressed copy went into Undo meanwhile: no other copy.
                  !(recordingId.map { browse.recordingRemovalKeys.contains(PendingRemoval.key(.recording, $0)) } ?? false),
                  let play = SportFrontBannerRules.play(action, gameId: gameId, recordingId: recordingId,
                                                        in: SportHomeRules.playable(fresh, recordingId: recordingId, exact: exact)
                                                            .filter { !browse.isBeingRemoved($0) })
            else { return }
            // Codex round 2 (medium): Watch decides from where this login is now (after a closing player's last save).
            var resolved = play
            if action == .watch {
                switch play {
                case .finished(let recording, _), .ask(let recording, _):
                    let start = await browse.watchStart(recording)
                    guard app.browse === browse, !browse.isBeingRemoved(recording) else { return }
                    switch start {
                    case .fromStart: resolved = .finished(recording, fromBeginning: true)
                    case .ask(let position): resolved = .ask(recording, position: position)
                    }
                default: break
                }
            }
            switch resolved {
            case .finished(let recording, let fromBeginning):
                app.presenter.present(.playRecording(recording, fromBeginning: fromBeginning))
            case .ask(let recording, let position):
                #if os(tvOS)
                app.presenter.present(.watchAsk(recording, position: position))
                #else
                // The touch apps follow later (PARITY): the player asks, as before.
                _ = position
                app.presenter.present(.playRecording(recording))
                #endif
            case .recording(let recording):
                #if os(tvOS)
                let asks = asksLive
                #else
                let asks = asksLive && PadIdiom.isPad
                #endif
                if SportHomeRules.catchUpLiveChoice(recording, asks: asks) != nil {
                    app.presenter.present(.watchLiveAsk(recording))
                } else {
                    app.presenter.present(.recordingPlayer(recording, noLive: true))
                }
            }
        }
    }

    /// Item 11, Codex R1 (medium): the Watch card's choice for one still recording, checked against a fresh list first:
    /// one that has finished meanwhile is no longer offered from live (the player would start it at its beginning with
    /// no word): it plays as a finished recording does (Watch: the R4 card when partly watched).
    /// Fix check (mediums): the list is one asked for this choice (`choiceMaxAge`), and the answer acts only while the
    /// card that asked is still the one up (Back meanwhile, or a newer screen, wins); a finished one opens the ordinary
    /// player at once (it asks Resume or Start again itself), with no second lookup.
    @discardableResult
    package static func playLiveChoice(_ recording: Recording, fromLive: Bool, app: AppModel) -> Task<Void, Never>? {
        guard let browse = app.browse else { return nil }
        let card = app.presenter.presented?.id
        return Task {
            let fresh = await browse.freshRecordings(maxAge: SportHomeRules.choiceMaxAge)
            guard app.browse === browse, !browse.isBeingRemoved(recording), card != nil,
                  app.presenter.presented?.id == card else { return }
            let now = fresh?.first { $0.id == recording.id }
            switch SportHomeRules.liveChoicePlay(fromLive: fromLive, fresh: now) {
            case .recordingPlayer(let live):
                app.presenter.present(.recordingPlayer(now ?? recording, fromLive: live))
            case .finished:
                app.presenter.present(.playRecording(now ?? recording))
            case .gone:
                app.presenter.dismiss()
            }
        }
    }
}
