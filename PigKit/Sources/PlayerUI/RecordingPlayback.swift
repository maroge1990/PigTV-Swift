import SwiftUI
import AVKit
import Combine
import PigBase
import PigState
import PlayerCore
import RecordingsCore
import SportCore

// Server playback contract: authenticated MP4 under /api/recordings/.
// Capable servers prepare asynchronously; APIClient owns bounded polling.
// tvOS plays recordings in RecordingPlayerView (the custom player's parts,
// A4.3); iOS uses PigTV's own touch chrome over an AVPlayerLayer
// (RecordingTouchPlayer): AVPlayerViewController's controls put a full-screen
// button on an embedded player that blanks the screen when tapped, and cannot
// be hidden, so the one close button, Skip break, the scrubber and Picture in
// Picture are all PigTV's.
@MainActor @Observable
final class RecordingPlayerModel {
    let recording: Recording
    let player = AVPlayer()
    /// The item is installed and the player view can replace the spinner.
    private(set) var ready = false
    /// The player has really begun playing (`timeControlStatus == .playing`
    /// once). Stays true through pauses and stalls; `ready` only means the
    /// item was handed to the player, so the spinner waits for this.
    private(set) var hasPlayed = false {
        didSet {
            guard hasPlayed else { return }
            playedOnce = true
            startChoice = nil // carried out
            liveJoinPending = false
        }
    }
    /// PigTV #614: once it has played, it has been waiting for more of the recording for `bufferingAfter` seconds.
    private(set) var buffering = false
    private(set) var error: String?
    /// PigTV #628: it played to its end; the screen closes, back to the page it came from. Sent as it happens, not drawn: in
    /// Picture in Picture with the app in the background no view is redrawn to see it.
    let ending = CurrentValueSubject<Bool, Never>(false)
    private(set) var finished: Bool {
        get { ending.value }
        set { ending.send(newValue) }
    }
    private(set) var preparing = false
    private(set) var canRetry = false
    private(set) var inBreak: CommercialBreak?
    private(set) var breaks: [CommercialBreak] = []
    /// Seconds to offer "Resume from" before anything plays (nil: no question).
    private(set) var resumePrompt: Double?
    #if os(tvOS)
    private(set) var displayCriteria: AVDisplayCriteria?
    #endif
    var autoSkip = UserDefaults.standard.bool(forKey: "pigtv.recordings.autoSkip") {
        didSet { UserDefaults.standard.set(autoSkip, forKey: "pigtv.recordings.autoSkip") }
    }
    private let client: APIClient
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var markersTask: Task<Void, Never>?
    @ObservationIgnored private var rateObservation: NSKeyValueObservation?
    /// Break markers are a nicety: past this they are simply not offered.
    @ObservationIgnored var markersBudget: Duration = .seconds(3)
    @ObservationIgnored private var lastSkipped: Int?
    @ObservationIgnored private var generation = UUID()
    #if os(iOS)
    @ObservationIgnored private var interruptions: InterruptionWatch?
    #endif
    /// This player in `PlayerAudioSession`.
    private let soundID = UUID()
    @ObservationIgnored private var lastServerSave: Double?
    /// C-L: play a recording that is still being made from its start (its
    /// live HLS playlist), switching to the finished file when that goes.
    private let fromStart: Bool
    /// #17: the same live playlist, joined near its live edge (`RecordingLiveEdge`) with everything before it to rewind
    /// into: the game that started before you sat down.
    private let fromLive: Bool
    /// #345: opened from a finished game's Sport card: Go to live is never offered (the live edge is the coverage after
    /// the game, a spoiler).
    private let noLive: Bool
    /// #345: opened from a finished game's Sport card: from the beginning, with no Resume question (Recordings keeps it).
    private let fromBeginning: Bool
    /// 1.5.0 (R4): the card before the player already asked (Resume at this position): no question here.
    private let resumeAt: Double?
    /// Codex round 1 (medium): the card's position holds until the recording has played; a Retry after that carries on
    /// as any play does (from the position its last save left), never back at the card's.
    @ObservationIgnored private var playedOnce = false
    /// #17 (Apple 150 Codex round 1, medium): true until the recording has played from its live edge, through a slow first
    /// load, the restarts after an initial failure (which would otherwise carry on at 0, the start) and Try again, which
    /// finds the edge anew (#541: the one found before is behind by then).
    @ObservationIgnored private var liveJoinPending: Bool
    /// Playing the in-progress recording's live playlist (not its file).
    private(set) var watchingLive = false
    /// #335: after "Go to live", where the viewer was (offered as "Back to …" for 8 s).
    private(set) var goLiveUndo: RecordingGoLive.Undo?
    @ObservationIgnored private var goLiveUndoTask: Task<Void, Never>?
    /// Where to carry on after a switch (live playlist ended → the file); no
    /// resume question is asked then.
    @ObservationIgnored private var continueAt: Double?
    /// PigTV #541: nothing playing this long after the recording was handed to the player is a failed start, with Try
    /// again. Longer than live's 20 s: the server itself gives a silent recordings folder 20 s before it answers.
    @ObservationIgnored var startTimeout: TimeInterval = 30
    @ObservationIgnored private var startTimer: Task<Void, Never>?
    /// PigTV #614: the same waits as live TV's: "Buffering…", then the recording has stopped, with Try again.
    @ObservationIgnored var bufferingAfter: TimeInterval = 1.5
    @ObservationIgnored var stallTimeout: TimeInterval = 35
    @ObservationIgnored private var stallTimer: Task<Void, Never>?
    /// Where the viewer chose to begin (Resume or Start over, a place carried on from, or a seek made before the first
    /// picture), kept until the recording plays: every Try again goes there and asks nothing. nil: nothing chosen, so a
    /// start finds its own place. Never a position they have watched to.
    @ObservationIgnored private var startChoice: Double?
    /// PigTV #615: where it carries on if it stops now, once it has played.
    @ObservationIgnored private var place = RecordingPlace()
    /// The live playlist's restarts since it last played well: `forgetsRestartsAfter` seconds of playing (PigTV #616: they
    /// were counted for as long as the player was open, so the fourth in a long match stopped it).
    @ObservationIgnored private var liveRestarts = 0
    @ObservationIgnored var forgetsRestartsAfter = 60
    @ObservationIgnored private var playedSeconds = 0
    /// The item's end notifications (it could not be played to its end).
    @ObservationIgnored private var endObservers: [NSObjectProtocol] = []
    static let maxLiveRestarts = 3
    /// iPad offline downloads: the recording's file on this device. It plays without asking the server to prepare it,
    /// with the break markers saved beside it; `offline` (opened from the Offline screen) asks the server nothing at
    /// all, the saved position is this device's.
    private let download: RecordingOfflineMedia?
    /// Positions go to the server unless this is an offline play.
    private var savesToServer: Bool { download?.offline != true }
    /// #378: scrub previews, only for a finished recording played from the server on one that makes them (nil
    /// otherwise: the player shows the time only). Started once playback is ready, stopped with the player.
    let thumbnails: PlayerThumbnailStore?
    /// #378: the server the card's logos and artwork come from (this play's own client).
    var artworkClient: APIClient { client }

    init(recording: Recording, client: APIClient, fromStart: Bool = false, fromLive: Bool = false, noLive: Bool = false,
         fromBeginning: Bool = false, resumeAt: Double? = nil, download: RecordingOfflineMedia? = nil) {
        self.fromBeginning = fromBeginning
        self.resumeAt = resumeAt.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.download = download
        self.recording = recording
        self.client = client
        self.fromStart = fromStart
        self.fromLive = fromLive && !noLive
        self.noLive = noLive
        self.liveJoinPending = fromLive && !noLive
        // Codex round 2: only the players that show previews ask for them (the request can start the server making them):
        // the Apple TV's and, from 1.10.0 (SPEC-1.10.0, Scrubbing), the iPad's. The iPhone shows none.
        #if os(tvOS)
        let showsPreviews = true
        #else
        let showsPreviews = UIDevice.current.userInterfaceIdiom == .pad
        #endif
        self.thumbnails = showsPreviews && recording.status == "completed" && download == nil && client.recordingThumbnailsEnabled
            ? PlayerThumbnailStore(client: client, recordingID: recording.id) : nil
        player.allowsExternalPlayback = false
    }

    /// A1: scoped to this server and account (nil: nothing local is read or saved).
    private var resumeKey: String? { client.localResumeKey(recording.id) }
    private func saveLocal(_ seconds: Double) {
        guard let resumeKey else { return }
        UserDefaults.standard.set(seconds, forKey: resumeKey)
        // A downloaded recording's position is kept apart from this key until the server takes it (`RecordingResume
        // .source(…pending:)`): an offline play's always, and a signed-in one's too, whose sends can fail while it plays
        // from the file with no connection (Codex round 5 of #374). A send the server takes clears it.
        if download != nil { RecordingResume.setPending(seconds, resumeKey: resumeKey) }
    }

    /// A position to the server. Once it takes one, an offline position read before it was sent is settled (this play's
    /// position is newer); one saved offline since is kept (Codex final check of 419, M6).
    @discardableResult
    private func sendPosition(_ seconds: Double) -> Task<Void, Never> {
        // The revision is this send's own, taken now (Codex round 6 of #374): never one a later save made.
        let revision = resumeKey.flatMap { RecordingResume.beginSend(seconds, resumeKey: $0, keep: download != nil) }
        return enqueue { [client, id = recording.id, resumeKey] in
            guard await client.sendRecordingPosition(id: id, seconds: seconds), let resumeKey, let revision else { return }
            RecordingResume.clearPending(resumeKey, revision: revision)
        }
    }

    /// This recording's position sends, one at a time in the order they were made, across players (Codex sign-off of the
    /// #374 fixes, round 7): the offline position goes first, and a closed player's last position lands before the next
    /// player's, so the newest always lands last (the server keeps the last). Playback never waits for them.
    @discardableResult
    private func enqueue(_ send: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        PositionSends.enqueue(resumeKey ?? "recording-\(recording.id)", send)
    }

    #if DEBUG
    func showReviewStatus(_ state: String) {
        started = true
        if state == "recording-error" { error = "The recording couldn’t be loaded. Try again, or close the player."; canRetry = true }
        if state == "recording-preparing" { preparing = true }
        if state == "recording-resume" { resumePrompt = 3909; ready = true }
    }

    /// `breaks` false (#58, PIGTV_UI_TEST_NO_BREAKS): none found; `seek`: start there (seconds, PIGTV_UI_TEST_SEEK).
    func playReviewMedia(_ url: URL, live: Bool = false, breaks: Bool = true, seek: Double? = nil) {
        started = true
        watchingLive = live
        // As a real start does (PiP is only "supported" under the playback category).
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        self.breaks = !breaks ? [] : (try? JSONDecoder().decode(RecordingMarkers.self, from: Data(#"{"status":"completed","markers":[{"id":1,"startMs":10000,"endMs":20000,"type":"ad"}]}"#.utf8)))?.markers ?? []
        autoSkip = false
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 100), queue: .main) { @Sendable [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        ready = true
        hasPlayed = true
        if let seek { player.seek(to: CMTime(seconds: seek, preferredTimescale: 600)) }
        player.play()
    }
    #endif

    /// PigTV #627: after a phone call or Siri that stopped it.
    private func playAfterInterruption() {
        let generation = generation
        Task {
            try? await PlayerAudioSession.shared.use(by: soundID)
            guard !stopped else { await PlayerAudioSession.shared.letGo(by: soundID); return }
            guard self.generation == generation, error == nil else { return }
            play()
        }
    }

    func start() {
        guard !started, !stopped else { return }
        started = true
        #if os(iOS)
        if interruptions == nil { interruptions = InterruptionWatch(player) { [weak self] in self?.playAfterInterruption() } }
        #endif
        error = nil
        canRetry = false
        let generation = UUID()
        self.generation = generation
        resumePrompt = nil
        let client = client, id = recording.id
        // 1.5.0 (R4): Resume chosen on the card: carry on there, as a switch does (no question, no lookup), until it plays.
        if let resumeAt, continueAt == nil, !playedOnce { continueAt = resumeAt }
        // #345 (Codex sign-off): only a start that can use the saved position asks for it (never from the start, the live
        // edge, or the beginning: a Sport card's routes), and never one that already knows where to carry on.
        let asksPosition = continueAt == nil
            && RecordingResume.asksPosition(fromStart: fromStart, fromLive: fromLive, fromBeginning: fromBeginning)
        // An offline play of a download asks this device only (no request to the server).
        // Asked once this recording's queued position sends have landed (Codex round 8 of #374: a closed player's last one).
        let sendsKey = resumeKey ?? "recording-\(id)"
        // A downloaded recording plays from the file whatever the connection: its server position gets a few seconds at
        // most (Codex round 9 of #374), else this device's (and any position waiting for the server) is used.
        let lookupBudget: Duration? = download != nil ? .seconds(3) : nil
        let positionTask = asksPosition && savesToServer ? Task {
            await RecordingResume.within(lookupBudget) {
                await PositionSends.settled(sendsKey)
                return await client.recordingPosition(id: id)
            }
        } : nil
        let download = download
        let watchLive = (fromStart || fromLive) && download == nil
        startupTask = Task { [self] in
            // Only while this is the start under way: one that `clearPlayer` ended must not clear its replacement's.
            defer { if self.generation == generation { preparing = false; startupTask = nil } }
            do {
                if let download { breaks = RecordingDownloadRules.adBreaks(download.markers) } else { loadMarkers(generation: generation) }
                if watchLive {
                    // C-L: the live playlist while it is being recorded; once it
                    // has finished, the file below (from the start, or where
                    // the live playlist left off).
                    if case .watch(let watch) = try await client.recordingWatch(id: recording.id) {
                        try Task.checkCancellation()
                        guard !stopped else { return }
                        try await installLive(watch, generation: generation)
                        return
                    }
                    continueAt = continueAt ?? 0
                }
                let url: URL
                if let download {
                    url = download.file // downloaded: nothing to prepare or fetch
                } else {
                    PigTVSignpost.event("RecordingPlaybackRequest")
                    let playback = try await client.recordingPlayback(id: recording.id, preparing: { self.preparing = true })
                    try Task.checkCancellation()
                    guard !stopped else { return }
                    url = try client.playbackURL(playback.url)
                }
                try await PlayerAudioSession.shared.use(by: soundID)
                try Task.checkCancellation()
                guard !stopped else { return }
                let item = AVPlayerItem(url: url)
                PigTVSignpost.event("RecordingItemCreated")
                #if os(tvOS)
                // The custom player's bare layer does not switch the TV to
                // HDR/frame rate itself (AVPlayerViewController did). Applied
                // whenever the asset answers; playback never waits for it
                // (build 27: that wait delayed every start by up to 3 s).
                Task { [weak self] in
                    let criteria = try? await item.asset.load(.preferredDisplayCriteria)
                    guard let self, let criteria, !self.stopped, self.generation == generation else { return }
                    self.displayCriteria = criteria
                }
                #endif
                // Swift 6: KVO may arrive on any queue; the handler is
                // nonisolated (@Sendable) and hops to the main actor.
                statusObservation = item.observe(\.status, options: [.new]) { @Sendable [weak self] item, _ in
                    if item.status == .readyToPlay { PigTVSignpost.event("RecordingReadyToPlay") }
                    guard item.status == .failed else { return }
                    Task { @MainActor [weak self] in
                        guard let self, !self.stopped, self.generation == generation else { return }
                        self.fileFailed()
                    }
                }
                // PigTV #614: the server went away, or the file broke off, once some of it had arrived: the item itself does
                // not fail then.
                onEnd(AVPlayerItem.failedToPlayToEndTimeNotification, of: item, generation: generation) { $0.fileFailed() }
                onEnd(AVPlayerItem.didPlayToEndTimeNotification, of: item, generation: generation) { $0.playedToEnd() }
                player.replaceCurrentItem(with: item)
                PigTVSignpost.eventWhenPlaying("RecordingPlaying", player)
                // Where to resume: the server's position or (when that request
                // failed) this device's key; the viewer chooses before anything plays.
                if let at = continueAt {
                    // Carrying on from the live playlist (or "from start"): no question.
                    continueAt = nil
                    startChoice = at
                    await beginPlayback(resumeAt: at > 1 ? at : nil, generation: generation)
                    return
                }
                guard asksPosition else { // nothing to resume from (see `asksPosition`)
                    await beginPlayback(resumeAt: nil, generation: generation)
                    return
                }
                let server = await positionTask?.value
                try Task.checkCancellation()
                guard !stopped, error == nil else { return }
                let local = resumeKey.map { UserDefaults.standard.double(forKey: $0) } ?? 0
                let pending = savesToServer ? resumeKey.flatMap { RecordingResume.pending($0) } : nil
                let known = RecordingResume.source(server: server, local: local, pending: pending?.position)
                if let pending, let resumeKey {
                    // It goes only once the server has taken this very revision (a later offline save keeps it).
                    enqueue {
                        await RecordingResume.replay(pending, resumeKey: resumeKey) { await client.sendRecordingPosition(id: id, seconds: $0) }
                    }
                }
                // PigTV #628: one that played to its end begins again, also where only this device knows (offline).
                let watched = known.watched || RecordingResume.atEnd(position: known.position, of: recording.duration_sec)
                if let at = RecordingResume.prompt(position: known.position, watched: watched, fromBeginning: fromBeginning) {
                    resumePrompt = at
                    ready = true
                    return
                }
                await beginPlayback(resumeAt: nil, generation: generation)
            } catch {
                guard !stopped, !Task.isCancelled else { return }
                self.error = error as? PigTVError == .http(404)
                    ? "This recording is no longer available, or this server does not support recording playback."
                    : UserMessage.text(for: error, otherwise: "This recording couldn’t be loaded. Try again in a moment.")
                canRetry = true
            }
        }
    }

    /// C-L: the in-progress recording's live playlist. The display mode comes
    /// from the answer (never awaited from the asset, build 27); a failure, or
    /// the playlist going away when the recording is finished, asks the server
    /// again and carries on at the same position (`liveEnded`).
    private func installLive(_ watch: RecordingWatch, generation: UUID) async throws {
        let url = try client.playbackURL(watch.url)
        try await PlayerAudioSession.shared.use(by: soundID)
        try Task.checkCancellation()
        guard !stopped, self.generation == generation else { return }
        let item = AVPlayerItem(url: url)
        #if os(tvOS)
        displayCriteria = watch.displayMode?.criteria()
        #endif
        statusObservation = item.observe(\.status, options: [.new]) { @Sendable [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in self?.liveEnded(generation: generation) }
        }
        onEnd(AVPlayerItem.failedToPlayToEndTimeNotification, of: item, generation: generation) {
            $0.liveEnded(generation: generation)
        }
        onEnd(AVPlayerItem.didPlayToEndTimeNotification, of: item, generation: generation) { $0.livePlayedToEnd(generation: generation) }
        watchingLive = true
        player.replaceCurrentItem(with: item)
        PigTVSignpost.eventWhenPlaying("RecordingPlaying", player)
        let at = continueAt
        continueAt = nil
        startChoice = at
        armStartTimer(generation: generation) // one wait for the live point, the seek to it and the first picture
        if liveJoinPending {
            // #17: once the playlist is loaded, near its end (where the live player holds), never before its start. One
            // that never says where its end is is an error with Retry, never a silent start from the beginning.
            guard let edge = await liveEdge(of: item, generation: generation) else {
                // A failed item is liveEnded's (it asks again, the join still pending).
                guard !stopped, self.generation == generation, watchingLive, error == nil, item.status != .failed else { return }
                player.pause()
                error = "The live point of this recording could not be reached. Try again in a moment."
                canRetry = true
                return
            }
            await beginPlayback(resumeAt: edge, generation: generation)
            return
        }
        await beginPlayback(resumeAt: (at ?? 0) > 1 ? at : nil, generation: generation)
    }

    /// Runs `action` when `item` posts `name`, while it is the one playing.
    private func onEnd(_ name: Notification.Name, of item: AVPlayerItem, generation: UUID,
                       _ action: @escaping @MainActor (RecordingPlayerModel) -> Void) {
        endObservers.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.stopped, self.generation == generation else { return }
                action(self)
            }
        })
    }

    /// #17: where "Play from live" joins `item`: its seekable range's live target, once it is ready (15 s at most; nil if
    /// it never says, or the item fails or is replaced meanwhile).
    private func liveEdge(of item: AVPlayerItem, generation: UUID) async -> Double? {
        for _ in 0..<150 {
            guard !stopped, self.generation == generation, item.status != .failed else { return nil }
            if item.status == .readyToPlay, let edge = RecordingLiveEdge.target(item.seekableTimeRanges.map {
                let range = $0.timeRangeValue
                return (range.start.seconds, range.end.seconds)
            }) { return edge }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    /// What AVPlayer's failure handlers call; also the seam RealPlaybackTests
    /// drives (a fixture cannot make AVPlayer fail on cue).
    func handleLiveStreamEnded() { liveEnded(generation: generation) }

    /// The live playlist stopped (finished and removed, or failed): start again
    /// at the same position, which plays the file once the server says it has
    /// finished. A few times at most, then an error with Retry.
    private func liveEnded(generation: UUID) {
        guard watchingLive, !stopped, error == nil, self.generation == generation else { return }
        let place = place // cleared with the player
        let final = clearPlayer()
        let position = place.stopped(at: final ?? startChoice)
        // #17: a live join that has not happened yet is tried again at the edge, not carried on at the start.
        startChoice = liveJoinPending ? nil : position
        watchingLive = false
        liveRestarts += 1
        guard liveRestarts <= Self.maxLiveRestarts else {
            if let final, savesToServer { sendPosition(final) }
            error = Self.stoppedText
            canRetry = true
            return
        }
        continueAt = startChoice
        started = false
        start()
    }

    /// The viewer's answer to the resume question.
    func chooseResume(_ resume: Bool) {
        guard let at = resumePrompt, !stopped else { return }
        resumePrompt = nil
        startChoice = resume ? at : 0
        let generation = generation
        Task { await beginPlayback(resumeAt: resume ? at : nil, generation: generation) }
    }

    /// Seeks (when resuming), watches the clock and the play state, and plays.
    private func beginPlayback(resumeAt: Double?, generation: UUID) async {
        guard !stopped, self.generation == generation, player.currentItem != nil else { return }
        // Before the seek: that waits for the media too. The live playlist's wait is already running.
        if startTimer == nil { armStartTimer(generation: generation) }
        if let resumeAt { await player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600)) }
        guard !stopped, self.generation == generation, error == nil else { return }
        // Delivered on the main queue (queue: .main), so the main
        // actor can be assumed rather than hopped to.
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 10), queue: .main) { @Sendable [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.stopped, self.generation == generation else { return }
                self.tick(time.seconds)
            }
        }
        rateObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { @Sendable [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, !self.stopped, self.generation == generation else { return }
                if status == .playing { self.hasPlayed = true }
                else if status == .paused, self.hasPlayed { self.savePositionNow() }
                self.pauseRevision &+= 1
                self.updateStartTimer(generation: generation)
                self.updateStallTimer(generation: generation)
            }
        }
        ready = true
        player.play()
        thumbnails?.start()
        // K18: the item's audio and subtitle choices, once it plays (nothing is awaited before play()).
        Task { [weak self] in
            guard let self, !self.stopped, self.generation == generation else { return }
            await self.loadTracks()
        }
    }

    private func armStartTimer(generation: UUID) {
        startTimer?.cancel()
        let limit = startTimeout
        startTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(limit))
            guard !Task.isCancelled, let self, !self.stopped, self.generation == generation else { return }
            self.startTimer = nil
            self.startRanOutOfTime()
        }
    }

    /// The start's wait follows the player: over once it plays, not running while the viewer has paused it, and begun
    /// again when they play on. Read now, not when the change was seen (the report hops to the main actor).
    private func updateStartTimer(generation: UUID) {
        if hasPlayed || error != nil || player.timeControlStatus == .paused {
            startTimer?.cancel()
            startTimer = nil
        } else if startTimer == nil {
            armStartTimer(generation: generation)
        }
    }

    /// PigTV #614: once it has played, a wait for more of the recording says "Buffering…", then ends as a stop. A viewer's
    /// pause is not a wait. One still being made only says so: more comes when its channel is back. Read now, as the start's.
    private func updateStallTimer(generation: UUID) {
        guard hasPlayed, error == nil, player.timeControlStatus == .waitingToPlayAtSpecifiedRate else {
            stallTimer?.cancel()
            stallTimer = nil
            buffering = false
            return
        }
        guard stallTimer == nil else { return }
        let (hint, limit) = (bufferingAfter, stallTimeout)
        stallTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hint))
            guard !Task.isCancelled, let self, self.generation == generation else { return }
            self.buffering = true
            guard !self.watchingLive else { return }
            try? await Task.sleep(for: .seconds(max(0, limit - hint)))
            guard !Task.isCancelled, !self.stopped, self.generation == generation else { return }
            self.stallTimer = nil
            // Played on, or paused, and not reported yet.
            guard self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            self.stoppedPlaying()
        }
    }

    /// Nothing played in time and the player reported no error: this start is over (its seek, its item and its late
    /// failures with it, so nothing of it can act beneath the error or hold up Try again). Say so and offer Try again.
    private func startRanOutOfTime() {
        guard !hasPlayed, error == nil, player.timeControlStatus != .playing else { return }
        // Paused outside the app's own controls (`endStartWait` has those), and not reported yet: playing on begins the wait
        // again. Only once it was asked to play (`rateObservation`, not `ready`, which the resume question sets before its
        // seek): until then it is still starting.
        if rateObservation != nil, paused { return }
        clearPlayer()
        error = "This recording couldn’t start playing. Try again in a moment."
        canRetry = true
    }

    /// The recording's file failed: before its first picture it did not start, after it it stopped.
    func fileFailed() {
        guard !stopped, error == nil else { return }
        if hasPlayed { stoppedPlaying(); return }
        player.pause()
        error = "This recording couldn’t start playing. Try again in a moment."
        canRetry = true
    }

    /// PigTV #628: a finished recording that plays to its end closes the player. Its place, the end, is saved as it pauses
    /// there and again as the screen goes (`stop`), before the page is told. One that ended short of its length broke off.
    private func playedToEnd() {
        guard error == nil, let item = player.currentItem else { return }
        if RecordingResume.reachedEnd(clock: item.currentTime().seconds, duration: item.duration.seconds) { finished = true }
        else { fileFailed() }
    }

    /// PigTV #628: watched while it was being made, up to the end of what it has: over only if the server says it has
    /// finished, or that nothing more is being recorded (its file is still being made then). While it is still being made the player stays, as it does when the viewer has gone back meanwhile.
    private func livePlayedToEnd(generation: UUID) {
        let client = client, id = recording.id
        Task { [weak self] in
            switch try? await client.recordingWatch(id: id, timeout: 10) {
            case .finished?: break
            case .watch(let watch)? where watch.recording == false: break
            default: return
            }
            guard let self, !self.stopped, self.generation == generation, self.error == nil, let item = self.player.currentItem,
                  RecordingResume.reachedEnd(clock: item.currentTime().seconds, duration: item.duration.seconds) else { return }
            self.finished = true
        }
    }

    /// PigTV #615: a recording that had played stopped: this play of it is over, and Try again carries on at the same place
    /// with no question, whichever way it was opened.
    private func stoppedPlaying() {
        let place = place // cleared with the player
        let final = clearPlayer()
        startChoice = place.stopped(at: final)
        if let final, savesToServer { sendPosition(final) }
        error = Self.stoppedText
        canRetry = true
    }

    static let stoppedText = "The recording stopped playing. Try again in a moment."

    /// Where a seek of the viewer's goes: before the first picture, where the recording is to begin from then on; after it,
    /// where it carries on if it stops before getting there.
    private func aimStart(at seconds: Double) {
        guard seconds.isFinite else { return }
        guard !hasPlayed else { place.sought(seconds); return }
        startChoice = max(0, seconds)
        liveJoinPending = false
    }

    /// Saves the current time (local key and the server). Never 0.
    private func savePositionNow() {
        guard let seconds = player.currentItem?.currentTime().seconds, RecordingResume.shouldSave(seconds) else { return }
        saveLocal(seconds)
        lastServerSave = seconds
        guard savesToServer else { return }
        sendPosition(seconds)
    }

    /// Markers load beside the playback request and never delay it: a hung
    /// request costs `markersBudget`, then there are simply no breaks. An
    /// answer after a cancel, back or retry (new `generation`) is dropped.
    private func loadMarkers(generation: UUID) {
        markersTask?.cancel()
        let client = client, id = recording.id, budget = markersBudget
        markersTask = Task { [weak self] in
            let markers: RecordingMarkers? = await withTaskGroup(of: RecordingMarkers?.self) { group in
                group.addTask { try? await client.request("recordings/\(id)/markers") }
                group.addTask { try? await Task.sleep(for: budget); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            guard let self, !Task.isCancelled, !self.stopped, self.generation == generation, let markers else { return }
            self.breaks = markers.markers.filter { $0.valid && $0.type == "ad" }.sorted { $0.startMs < $1.startMs }
        }
    }

    func retry() {
        guard canRetry, !stopped, startupTask == nil else { return }
        liveRestarts = 0
        watchingLive = false
        let final = clearPlayer()
        if let final, savesToServer {
            sendPosition(final)
        }
        // #541, #615: where the viewer chose to begin, or where it stopped once it had played: never the server's answer
        // (which may say watched, and start it again), and no second Resume question.
        if let place = startChoice ?? final { continueAt = place }
        started = false
        lastSkipped = nil
        start()
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        if player.timeControlStatus == .playing {
            place.played(at: seconds)
            playedSeconds += 1 // the clock's own step (`beginPlayback`)
            if playedSeconds >= forgetsRestartsAfter { liveRestarts = 0 }
        }
        // Before the first picture the clock only says where a seek went, not what was watched (#541).
        if hasPlayed, Int(seconds) % 5 == 0 { saveLocal(seconds) }
        if hasPlayed, savesToServer, RecordingResume.dueForPeriodicSave(now: seconds, lastSaved: lastServerSave) {
            lastServerSave = seconds
            sendPosition(seconds)
        }
        let milliseconds = seconds * 1000
        let current = breaks.first { $0.startMs <= milliseconds && milliseconds < $0.endMs }
        if current?.id != inBreak?.id { inBreak = current }
        // #378 (Codex round 1): auto-skip only in ordinary playback, never while the transport scans or scrubs or one of its
        // seeks is landing (the observer also fires on those jumps, and would pull the picture off the knob).
        if autoSkip, let current, lastSkipped != current.id, Self.autoSkipAllowed(rate: player.rate, transportActive: transportActive,
                                                                                  pendingSeeks: transportSeeks) {
            skipBreak(current)
        }
    }

    func skipBreak(_ marker: CommercialBreak? = nil) {
        guard let marker = marker ?? inBreak else { return }
        lastSkipped = marker.id
        aimStart(at: marker.endMs / 1000)
        player.seek(to: CMTime(seconds: marker.endMs / 1000, preferredTimescale: 600))
        inBreak = nil
    }

    // MARK: Transport (tvOS recording player)

    /// Position and seekable end.
    func timeline() -> RecordingTimeline? {
        guard let item = player.currentItem else { return nil }
        let current = CMTimeGetSeconds(item.currentTime())
        let end = item.seekableTimeRanges.last.map { CMTimeGetSeconds(CMTimeRangeGetEnd($0.timeRangeValue)) }
            ?? CMTimeGetSeconds(item.duration)
        return RecordingTimeline(current: current, end: end)
    }

    func seek(toFraction fraction: Double) {
        guard let timeline = timeline() else { return }
        let target = viewersTarget(timeline.end * min(1, max(0, fraction)), in: timeline)
        aimStart(at: target)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(_ seconds: Double) {
        guard let timeline = timeline() else { return }
        let target = viewersTarget(RecordingTimeline.skipTarget(current: timeline.elapsed, by: seconds, end: timeline.end), in: timeline)
        aimStart(at: target)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// PigTV #628: the end closes the player, so going too far while looking for a moment stops short of it. A recording that
    /// is still growing has no end yet.
    private func viewersTarget(_ time: Double, in timeline: RecordingTimeline) -> Double {
        watchingLive && player.currentItem?.duration.isNumeric != true ? time : RecordingTimeline.shortOfTheEnd(time, current: timeline.elapsed, end: timeline.end)
    }

    /// The AVPlayer holds the pause and tells no view: `pauseRevision` moves whenever it may have changed.
    var paused: Bool {
        _ = pauseRevision
        return player.rate == 0
    }
    private var pauseRevision = 0

    /// #378: the transport's bounds: the recording's start to its seekable end; `current` overrides where the play is (a
    /// scan's own position, ahead of the seeks it has asked for).
    func transportBounds(current: Double? = nil) -> PlayerTransport.Bounds? {
        guard let timeline = timeline() else { return nil }
        return PlayerTransport.Bounds(lower: 0, upper: timeline.end, current: current ?? timeline.elapsed)
    }

    /// #378: seeks to `time` inside the recording: exact for a click, a commit or a cancel; within a second for a scan's
    /// step or a scrub's preview. `back`: to where it was before a scrub, so with no margin at the end.
    func seek(toTime time: Double, exact: Bool = true, back: Bool = false) {
        guard let timeline = timeline(), time.isFinite else { return }
        let within = min(max(0, time), timeline.end)
        let target = back ? within : viewersTarget(within, in: timeline)
        aimStart(at: target)
        guard let send = seekQueue.request(target, exact: exact) else { return } // waits for the one in flight
        sendSeek(send)
    }

    /// Codex round 2: one loose seek in flight at a time (`PlayerSeekQueue`); its completion, for this item only, sends
    /// the latest waiting target.
    private func sendSeek(_ send: PlayerSeekQueue.Send) {
        let tolerance = send.exact ? CMTime.zero : CMTime(seconds: 1, preferredTimescale: 600)
        let generation = generation
        player.seek(to: CMTime(seconds: send.time, preferredTimescale: 600), toleranceBefore: tolerance,
                    toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == generation, let next = self.seekQueue.finished(send.id) else { return }
                self.sendSeek(next)
            }
        }
    }

    /// The player's transport is scanning or scrubbing (set by the view): auto-skip waits. Cleared with the item.
    @ObservationIgnored var transportActive = false
    /// The transport's seeks: one in flight, the latest waiting. Cleared with the item.
    @ObservationIgnored private var seekQueue = PlayerSeekQueue()
    private var transportSeeks: Int { (seekQueue.inFlight == nil ? 0 : 1) + (seekQueue.waiting == nil ? 0 : 1) }

    /// Auto-skip acts only in ordinary playback: playing, the transport at rest and none of its seeks landing. Pure.
    nonisolated static func autoSkipAllowed(rate: Float, transportActive: Bool, pendingSeeks: Int) -> Bool {
        rate != 0 && !transportActive && pendingSeeks == 0
    }

    func play() {
        player.play()
        // PigTV #685: its pause ended the start's wait, and one played on from at once may never be reported.
        if rateObservation != nil, !hasPlayed, error == nil, startTimer == nil { armStartTimer(generation: generation) }
        pauseRevision &+= 1
    }

    func pause() {
        player.pause()
        endStartWait()
        pauseRevision &+= 1
    }

    /// PigTV #685: the viewer's pause ends the start's wait itself. Asked whether it is paused as the time runs out, the
    /// player can still answer as it was before. Only once it was asked to play, as `startRanOutOfTime`; playing on begins
    /// the wait again (`play`, `updateStartTimer`).
    private func endStartWait() {
        guard rateObservation != nil else { return }
        startTimer?.cancel()
        startTimer = nil
    }

    // MARK: Go to live (#335)

    /// The live playlist's seekable ranges, in the item's seconds.
    private func seekableRanges() -> [(start: Double, end: Double)] {
        player.currentItem?.seekableTimeRanges.map {
            let range = $0.timeRangeValue
            return (range.start.seconds, range.end.seconds)
        } ?? []
    }

    /// Item 30 (Mark 14 Dec 2026): the Apple TV card holds Go to live's place in its row for the whole play of a file still
    /// being made (its live playlist plays), so the other buttons never move as Go to live comes and goes.
    var holdsGoLive: Bool { watchingLive && !noLive }

    /// "Go to live" is offered: the recording is still being made (its live playlist plays) and the playhead is more
    /// than 30 s short of the live point.
    var canGoLive: Bool {
        guard let item = player.currentItem else { return false }
        return RecordingGoLive.available(watchingLive: watchingLive, current: item.currentTime().seconds,
                                         ranges: seekableRanges(), noLive: noLive)
    }

    /// Jumps to the live point (where "Play from live" joins) and offers the way back for 8 s.
    func goLive(now: Date = Date()) {
        guard let item = player.currentItem else { return }
        let current = item.currentTime().seconds
        guard let target = RecordingGoLive.target(watchingLive: watchingLive, current: current, ranges: seekableRanges(),
                                                  noLive: noLive) else {
            return
        }
        if !hasPlayed { // Go to live before the first picture: the start is a live join from then on
            startChoice = nil
            liveJoinPending = true
        }
        if hasPlayed { aimStart(at: target) }
        let undo = RecordingGoLive.undo(from: current, at: now)
        goLiveUndo = undo
        goLiveUndoTask?.cancel()
        goLiveUndoTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(RecordingGoLive.undoSeconds))
            guard !Task.isCancelled, let self, self.goLiveUndo == undo else { return }
            self.goLiveUndo = nil
        }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// "Back to …": returns to exactly where the viewer was before Go to live, while it is offered.
    func undoGoLive(now: Date = Date()) {
        let position = RecordingGoLive.back(goLiveUndo, at: now)
        clearGoLiveUndo()
        guard let position else { return }
        aimStart(at: position)
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func clearGoLiveUndo() {
        goLiveUndoTask?.cancel()
        goLiveUndoTask = nil
        goLiveUndo = nil
    }

    func togglePause() {
        if paused { play() } else { pause() }
    }

    // MARK: Audio and subtitle tracks (K18, as PlaybackModel's R09)

    private(set) var audioTracks: [PlaybackModel.MediaTrack] = []
    private(set) var subtitleTracks: [PlaybackModel.MediaTrack] = []
    @ObservationIgnored private var audioGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var subtitleGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var trackOptions: [String: AVMediaSelectionOption] = [:]
    /// A choice worth showing: more than one audio option, or any subtitles (else the button stays hidden).
    var hasTrackChoice: Bool { audioTracks.count > 1 || !subtitleTracks.isEmpty }

    /// Reads the current item's audio and subtitle options (called once playback begins; the view may call it again).
    func loadTracks() async {
        guard let item = player.currentItem else { return }
        let asset = item.asset
        let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
        // The item may have been replaced (a retry, the live playlist ending) while these loaded.
        guard player.currentItem === item else { return }
        audioGroup = audio
        subtitleGroup = legible
        rebuildTracks(item: item)
    }

    /// The same ids, names and order as `PlaybackModel.rebuildTracks`.
    private func rebuildTracks(item: AVPlayerItem) {
        let selection = item.currentMediaSelection
        trackOptions.removeAll()
        var audio: [PlaybackModel.MediaTrack] = []
        if let group = audioGroup {
            for (index, option) in group.options.enumerated() {
                let key = PlaybackModel.trackKey("audio", index: index)
                trackOptions[key] = option
                audio.append(PlaybackModel.MediaTrack(id: key, name: option.displayName,
                                                      selected: selection.selectedMediaOption(in: group) == option))
            }
        }
        audioTracks = audio
        var subs: [PlaybackModel.MediaTrack] = []
        if let group = subtitleGroup, !group.options.isEmpty {
            let current = selection.selectedMediaOption(in: group)
            subs.append(PlaybackModel.MediaTrack(id: PlaybackModel.subtitleOffID, name: "Off", selected: current == nil))
            for (index, option) in group.options.enumerated() {
                let key = PlaybackModel.trackKey("sub", index: index)
                trackOptions[key] = option
                subs.append(PlaybackModel.MediaTrack(id: key, name: option.displayName, selected: current == option))
            }
        }
        subtitleTracks = subs
    }

    /// Chooses an audio option, a subtitle option or `PlaybackModel.subtitleOffID`.
    func selectTrack(_ id: String) {
        guard let item = player.currentItem else { return }
        if id == PlaybackModel.subtitleOffID {
            if let group = subtitleGroup { item.select(nil, in: group) }
        } else if let option = trackOptions[id] {
            if let group = audioGroup, group.options.contains(option) { item.select(option, in: group) }
            else if let group = subtitleGroup { item.select(option, in: group) }
        }
        rebuildTracks(item: item)
    }

    private func clearTracks() {
        audioTracks = []
        subtitleTracks = []
        audioGroup = nil
        subtitleGroup = nil
        trackOptions.removeAll()
    }

    /// Ends the start under way and releases the item. Returns the position it was at (never 0 or junk), which is also
    /// saved to the local key; nil when it never played (#541: a seek alone is not something watched).
    @discardableResult
    private func clearPlayer() -> Double? {
        generation = UUID()
        let played = hasPlayed
        startupTask?.cancel()
        startupTask = nil
        preparing = false
        // Codex round 2: a scan cut short by a restart or rollover must not leave auto-skip held for the next item.
        transportActive = false
        seekQueue.reset()
        resumePrompt = nil
        lastServerSave = nil
        place = RecordingPlace()
        playedSeconds = 0
        inBreak = nil
        clearGoLiveUndo()
        ready = false
        hasPlayed = false
        breaks = []
        clearTracks()
        markersTask?.cancel()
        markersTask = nil
        rateObservation = nil
        startTimer?.cancel()
        startTimer = nil
        stallTimer?.cancel()
        stallTimer = nil
        buffering = false
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        statusObservation = nil
        endObservers.forEach { NotificationCenter.default.removeObserver($0) }
        endObservers = []
        var final: Double?
        if played, let time = player.currentItem?.currentTime().seconds, RecordingResume.shouldSave(time) {
            saveLocal(time)
            final = time
        }
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        player.replaceCurrentItem(with: nil)
        return final
    }

    func stop() async {
        stopped = true
        #if os(iOS)
        interruptions?.stop()
        #endif
        thumbnails?.stop()
        let pending = startupTask
        pending?.cancel()
        let final = clearPlayer()
        // Queued before anything is awaited (Codex round 7 of #374): a player opened next queues behind it.
        let send = savesToServer ? final.map { sendPosition($0) } : nil
        await pending?.value
        await send?.value
        await PlayerAudioSession.shared.letGo(by: soundID)
    }
}

/// Makes the screen's model once, when it is first asked for. `@State` alone would make a model, with its AVPlayer, every
/// time the page under the player redraws.
@MainActor
private final class RecordingPlayerModelMaker {
    private let make: () -> RecordingPlayerModel
    private(set) lazy var model = make()
    init(_ make: @escaping () -> RecordingPlayerModel) { self.make = make }
}

package struct RecordingPlayerScreen: View {
    @State private var maker: RecordingPlayerModelMaker
    private var model: RecordingPlayerModel { maker.model }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pigRecordingPlayerCover) private var cover
    /// Runs after the player has stopped and saved its position (the caller
    /// refreshes its recordings list so tiles show the new progress).
    private let onClose: (() -> Void)?

    /// `fromStart` (C-L): a recording still in progress, played from its start; `fromLive` (#17): near its live edge;
    /// `noLive` (#345): never Go to live (a finished game's recording opened from its Sport card).
    package init(recording: Recording, client: APIClient, fromStart: Bool = false, fromLive: Bool = false, noLive: Bool = false,
         fromBeginning: Bool = false, resumeAt: Double? = nil, download: RecordingOfflineMedia? = nil,
         onClose: (() -> Void)? = nil) {
        _maker = State(initialValue: RecordingPlayerModelMaker {
            RecordingPlayerModel(recording: recording, client: client, fromStart: fromStart, fromLive: fromLive,
                                 noLive: noLive, fromBeginning: fromBeginning, resumeAt: resumeAt, download: download)
        })
        self.onClose = onClose
    }

    package var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let error = model.error {
                PlayerStateCard(title: "\(model.recording.title) can’t play", message: error, hasActions: model.canRetry,
                                close: { dismiss() }) {
                    if model.canRetry {
                        Button { model.retry() } label: { PigOneWidthLabel(PageWords.tryAgain) }.pigPrimaryButton()
                    }
                }
            } else if let position = model.resumePrompt {
                RecordingResumeCard(title: model.recording.title, position: position, choose: { model.chooseResume($0) },
                                    close: { dismiss() })
            } else if model.ready {
                #if os(tvOS)
                RecordingPlayerView(model: model) { dismiss() }
                #else
                RecordingTouchPlayer(model: model, close: { dismiss() })
                #endif
            } else {
                VStack(spacing: PigSpacing.l) {
                    ProgressView(model.preparing ? "Preparing recording…" : "Loading recording…")
                    if TuningCardContent.showsClose { Button(PageWords.closePlayer) { dismiss() } }
                }.foregroundStyle(.white)
                #if os(tvOS)
                .modifier(HoldsFocus())
                #endif
            }
        }
        .overlay {
            // The player is installed but no picture yet (`ready` alone used
            // to hide the spinner while the screen was still black).
            if model.ready, model.error == nil, !model.hasPlayed, model.resumePrompt == nil {
                ProgressView("Loading recording…").foregroundStyle(.white).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            if model.buffering { BufferingPill().allowsHitTesting(false) }
        }
        .environment(\.colorScheme, .dark)
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        #endif
        .onAppear {
            cover(true) // #301: the pages beneath rest while this plays
            #if DEBUG
            if let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"],
               ["recording-player", "recording-player-golive"].contains(screen),
               let path = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_MEDIA"] {
                // #335: recording-player-golive plays the movie as a recording still being made (its live playlist), so
                // Go to live is offered from its start.
                let environment = ProcessInfo.processInfo.environment
                model.playReviewMedia(URL(fileURLWithPath: path), live: screen == "recording-player-golive",
                                      breaks: environment["PIGTV_UI_TEST_NO_BREAKS"] != "1",
                                      seek: environment["PIGTV_UI_TEST_SEEK"].flatMap(Double.init))
            } else if let screen = ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SCREEN"],
                      ["recording-loading", "recording-preparing", "recording-error", "recording-resume"].contains(screen) {
                model.showReviewStatus(screen)
            } else { model.start() }
            #else
            model.start()
            #endif
        }
        .onReceive(model.ending) { if $0 { dismiss() } }
        .onDisappear { cover(false); Task { await model.stop(); onClose?() } }
        .environment(\.pigCoveredByPlayer, false) // inside the player, whileVisible work keeps running
        .forcesLandscapeOnPhone()
        #if os(tvOS)
        // While playing, the player handles Back itself (hide chrome first).
        .onExitCommand(perform: model.ready && model.error == nil && model.resumePrompt == nil ? nil : { dismiss() })
        #endif
    }
}

/// Where to carry on: the time it stopped at is on the card, as on the Recordings pop-up's Resume (the button alone said it
/// before 1.28.0, "Resume from 1:05:09").
struct RecordingResumeCard: View {
    let title: String
    let position: Double
    /// true: from `position`; false: from the start.
    let choose: (Bool) -> Void
    let close: () -> Void
    @FocusState private var resumeFocused: Bool

    var body: some View {
        PlayerStateCard(title: title, message: "Stopped at \(RecordingResume.clock(position))", close: close) {
            Button { choose(true) } label: { PigOneWidthLabel(RecordingActions.resume) }
                .pigPrimaryButton()
                .focused($resumeFocused)
                .accessibilityLabel("Resume from \(RecordingResume.clock(position))")
            Button { choose(false) } label: { PigOneWidthLabel(RecordingActions.startAgain) }
                .pigSecondaryButton()
        }
        .tvFocusSection()
        .defaultFocus($resumeFocused, true)
        .onAppear { resumeFocused = true }
    }
}

// MARK: Sport recording card (#378, SPEC §2)

/// What the loaded Sport data says, for a recording's sport info card on the Apple TV: the games, the teams known by
/// name, whether scores are hidden. Read when the card draws (the app root hands over a reader, `pigRecordingSport`).
nonisolated package struct RecordingSportContext: Sendable {
    package var games: [SportsGame] = []
    package var known: [RecordTeam] = []
    /// The household hides scores; unknown counts as hidden (fail closed).
    package var hidesScores = true

    package init(games: [SportsGame] = [], known: [RecordTeam] = [], hidesScores: Bool = true) {
        self.games = games
        self.known = known
        self.hidesScores = hidesScores
    }
}

private struct PigRecordingSportKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> RecordingSportContext = { RecordingSportContext() }
}

extension EnvironmentValues {
    /// #378: reads the Sport data for the recording player's sport card (set at the app root, `AppRootCover`).
    package var pigRecordingSport: @MainActor () -> RecordingSportContext {
        get { self[PigRecordingSportKey.self] }
        set { self[PigRecordingSportKey.self] = newValue }
    }
}

/// A recording's sport card (SPEC §2, Fable review 3): the two teams (with the logos the Sport data knows), the league,
/// the score slot ("v" unless the household shows scores and the game is over: then the final score and "Full time"),
/// and the grey line "League · Round · Recorded Sat 6 Dec · Channel". Nil for a recording that is not a game of two
/// sides: the general card. Pure (tests `RecordingSportCardTests`).
nonisolated struct RecordingSportCard: Equatable, Sendable {
    let home: RecordTeam
    let away: RecordTeam
    let league: String
    /// The final score ("2 – 1"); nil draws "v".
    let score: String?
    /// "Full time" under a shown final score.
    let caption: String?
    let grey: String

    static func make(_ recording: Recording, context: RecordingSportContext,
                     calendar: Calendar = .current) -> RecordingSportCard? {
        guard let teams = RecordingTeams.match(recording, games: context.games, known: context.known), teams.count == 2 else {
            return nil
        }
        let game = RecordingsTV.game(for: recording, in: context.games)
        // Codex round 1: the score only from the game the recording is linked to (#345 `gameId`). A match by team names
        // can be another meeting of the same sides (another round), so it gives the league and the logos, never a score.
        let linked = recording.gameId.flatMap { id in context.games.first { $0.id == id } }
        let score = PlayerRecordingScore.shown(hidden: context.hidesScores, final: linked?.status == "done",
                                               scores: linked.flatMap { Self.scores(of: $0, title: recording.title) })
        var recorded: String?
        if let date = recording.started {
            // "Sat 6 Dec" (SPEC §2): built from its parts, as the locale's pattern adds a comma.
            func part(_ style: Date.FormatStyle) -> String {
                var style = style
                style.calendar = calendar
                style.timeZone = calendar.timeZone
                style.locale = calendar.locale ?? .current
                return date.formatted(style)
            }
            let weekday = part(Date.FormatStyle().weekday(.abbreviated))
            let month = part(Date.FormatStyle().month(.abbreviated))
            recorded = "Recorded \(weekday) \(calendar.component(.day, from: date)) \(month)"
        }
        let league = game?.league ?? ""
        let grey = [league, game?.session, recorded, recording.channel_name]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return RecordingSportCard(home: teams[0], away: teams[1], league: league, score: score,
                                  caption: score == nil ? nil : PlayerRecordingScore.fullTime, grey: grey)
    }

    /// Codex round 2: the game's scores follow its competitors' order, the card's teams the title's; each score goes with
    /// its own side, paired against the title's own two sides (never the names the card took from the game), and when
    /// either side matches no competitor or both, none is shown.
    static func scores(of game: SportsGame, title: String) -> [String]? {
        guard let scores = game.scores, scores.count == 2, game.competitors.count == 2,
              let (a, b) = RecordingTeams.sides(title) else { return nil }
        let names = game.competitors.map(\.name)
        let first = names.indices.filter { RecordingTeams.same(names[$0], a) }
        let second = names.indices.filter { RecordingTeams.same(names[$0], b) }
        guard first.count == 1, second.count == 1, first[0] != second[0] else { return nil }
        return [scores[first[0]], scores[second[0]]]
    }
}
