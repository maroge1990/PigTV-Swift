import SwiftUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore

// sport-followed-redesign (Mark, 8 Dec 2026): the small parts of the iPhone's follow cards (`SportFollowCards`: the box's
// press style, logo, corner mark and result chip), and what a follow's button or tile does when pressed (every device's
// Sport pages play and record through `SportGamePress`). What they say is pure (`SportFrontBannerRules`).

#if os(iOS)
/// A follow card's box or session: the press dim, its own surface kept.
struct SportBannerCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous))
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
    }
}

/// An event's logo (an opponent's badge, a circuit map): nothing while it loads, without one, or when it fails (never a
/// monogram).
struct SportBannerLogo: View {
    let logo: String?
    let client: APIClient?
    let size: CGFloat
    @State private var decoded: DecodedLogo?

    var body: some View {
        ZStack {
            if let decoded { Image(uiImage: decoded.image).resizable().scaledToFit() }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: logo) {
            decoded = nil
            guard let logo, let client, let key = client.artworkKey(logo) else { return }
            let result = await ChannelArtwork.decodedLogo(key: key, logo: logo, client: client)
            guard !Task.isCancelled else { return }
            decoded = result
        }
    }
}

/// A box's corner mark, the shared rose recording mark on its dark disc (rules 13, 14, 41; D-85), so neither the box's
/// surface nor a chosen box's rose tint shows through: a dot (recorded, not watched), a half (partly watched) or a ring
/// (set to record).
struct SportBannerDotView: View {
    let dot: SportFrontBannerRules.Dot

    var body: some View {
        switch dot {
        case .none:
            EmptyView()
        case .unwatched:
            PigRecordingMark(state: .recorded, disc: true, discSize: PigRecordingMarkMetrics.tileDisc,
                             markSize: PigRecordingMarkMetrics.tileMark)
                .accessibilityLabel("Recorded, not watched")
        case .partial:
            PigRecordingMark(state: .partlyWatched, disc: true, discSize: PigRecordingMarkMetrics.tileDisc,
                             markSize: PigRecordingMarkMetrics.tileMark)
        case .scheduled:
            PigRecordingMark(state: .willRecord, disc: true, discSize: PigRecordingMarkMetrics.tileDisc,
                             markSize: PigRecordingMarkMetrics.tileMark)
        }
    }
}

/// A result or LIVE chip at a box's bottom-left.
struct SportBannerChip: View {
    let text: String
    private static let font: Font = .caption.weight(.heavy)

    var body: some View {
        let tone = SportFrontBannerRules.chipTone(text)
        if tone == .live {
            // S1 / N2: "Live" beside the red dot, in the live-text role; never a red badge.
            HStack(spacing: PigSpacing.xxs) {
                SportLiveDot()
                Text(text).font(Self.font).foregroundStyle(Color.pigLiveText)
            }
        } else {
            chip(tone)
        }
    }

    private func chip(_ tone: SportFrontBannerRules.ChipTone) -> some View {
        Text(text).font(Self.font).pigFigures()
            .foregroundStyle(tone == .plain || tone == .draw ? Color.pigText : Color.pigOnStatus)
            .padding(.horizontal, PigSpacing.xs)
            .background(fill(tone), in: RoundedRectangle(cornerRadius: PigRadius.inner, style: .continuous))
    }

    private func fill(_ tone: SportFrontBannerRules.ChipTone) -> Color {
        switch tone {
        case .win: Color.pigSuccess
        case .loss, .live: Color.pigDanger
        case .draw: Color.pigBorder
        case .plain: Color.pigRaised
        }
    }
}

#endif

@MainActor
extension SportGamePress {
    /// A banner's button or tile pressed (the iPhone's follow card): decided again from the answer (C-R's card for
    /// Watch live and Record).
    package static func banner(_ action: SportFrontBannerRules.Action, id: String, recordingId: Int?, team: String, front: SportFront,
                       banners: SportBanners? = nil, app: AppModel, presenter: SportPresenter?, flow: SportRecordFlow,
                       watched: Bool? = nil) {
        switch action {
        case .watchLive:
            if let game = front.game(id) { select(game, app: app, presenter: presenter) }
        case .record:
            // 1.4.2 (item 13): with no C-R card, the banner event's own game (record when it's listed), never nothing.
            guard let game = SportFrontBannerRules.recordGame(id, front: front, banners: banners, now: Date()) else { return }
            // A16 (TestFlight 504): a game to come with no channel yet (a next round among them, which the cards' own
            // rule leaves alone) opens Record as "record when it's listed", never nothing.
            if SportFrontBannerRules.recordsWhenListed(game, now: Date()) {
                app.recordWhenListed(game, team: team, presenter: presenter)
            } else if let event = SportFrontText.event(game),
                      SportCardRules.select(game, now: Date(), recordings: []) == .record || SportFrontText.isNextRound(game) {
                // Codex round 1 (medium): a next-round card may carry a listing; the cards' rule leaves it alone, but the
                // banner offers Record for it, so its airing is recorded (never nothing)
                flow.record(event, game: game, team: team)
            } else {
                select(game, app: app, presenter: presenter)
            }
        case .watch, .resume, .fromStart:
            playRecording(action, gameId: id, recordingId: recordingId, app: app)
        case .notYet:
            // Codex round 2 (high): said where the viewer is (the Sport pages' notice), never in a message nobody shows
            if let presenter { presenter.notice = SportFrontBannerRules.notYetWords }
            else { app.error = SportFrontBannerRules.notYetWords }
        case .toggleWatched, .delete:
            recordingAction(action, gameId: id, recordingId: recordingId, app: app, watched: watched)
        }
    }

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
            // Codex round 1 (medium): never one whose Delete is waiting on its Undo (or done).
            guard let fresh = await browse.freshRecordings(maxAge: recordingsMaxAge), app.browse === browse,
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
