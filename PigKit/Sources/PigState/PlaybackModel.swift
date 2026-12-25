import Foundation
import AVKit
import Observation
import PigBase
import PlayerCore
import SportCore

@MainActor @Observable
final package class PlaybackModel: Identifiable {
    package let id = UUID()
    /// The channel playing. #348: a resolve answer's `fallback` changes it to the channel the server played instead.
    private(set) package var channel: Channel
    private(set) package var programmes: [GuideProgramme]
    /// Codex review of 406: when this play last asked whether Start over applies (`refreshStartOverIfDue`).
    @ObservationIgnored package var startOverRefresh = StartOverRefresh()
    /// #348: the C-I event of the game this play came from (sent with the resolve as `eventId`); nil for any other play.
    @ObservationIgnored package var eventID: String?
    /// #687: the game and channels this play's player was closed with (`AppModel.sportPlay(of:)`), for its closing movement
    /// only; nil for any other play. The next play has its own model, so it never takes them over (#613).
    @ObservationIgnored package var closedWith: PlayContext?
    /// #348: the channel (and its guide) the server played instead (`fallback.to`); AppModel looks it up in the guide.
    /// nil: one is built from the answer's own fields.
    @ObservationIgnored package var fallbackChannel: ((ResolveFallback.Side) -> (Channel, [GuideProgramme])?)?
    /// #348: the short notice for a fallback ("Sportsnet Event has nothing on · Playing Sportsnet One"), shown by the
    /// player for a few seconds; the player clears it.
    package var fallbackNotice: String?
    /// 1.12.0 (item 12, Q7 B): a Sport game's other feeds on air, best first (`SportFeeds.pick`, set by AppModel). Until
    /// the play has shown a picture, a feed that fails to start (its resolve, or its item) gives way quietly to the next:
    /// no error, the tuning card stays; only the last one's failure is shown. Conflicts are never stepped past (a
    /// takeover needs the viewer's choice) and nothing is ever forced. Codex R1 #7: each feed carries its airing of the
    /// game and is tuned only inside it (checked when stepped to and again just before its resolve); the Apple TV's only.
    /// Codex R2 #7: emptied at the first picture; only a feed's own failure moves on (`isFeedFailure`).
    @ObservationIgnored package var stepDown: [StepDownFeed] = []
    package struct StepDownFeed {
        package let channel: Channel
        package let programmes: [GuideProgramme]
        package let start: Date
        package let end: Date
    }
    /// Codex R1 #7: the airing of the feed stepped to, until the play shows a picture (nil once a picture has shown: a
    /// game running long is never cut off). Codex R2 #5: also the automatic choice's own airing and a Quality choice's
    /// (set by AppModel), checked just before the resolve, after the previous stream's release; nil for a channel the
    /// viewer named elsewhere (checked at the press).
    @ObservationIgnored package var feedAiring: (start: Date, end: Date)?
    /// 1.12.0 Codex R2 #2: the feed (`channel.id`) whose resolve answered a conflict. A takeover the viewer confirms
    /// forces that feed alone: a play that has since moved on (its airing ended, the step-down went to the next feed)
    /// resolves the next feed unforced, and the consent is gone.
    @ObservationIgnored private var conflictFeed: String?
    package let player = AVPlayer()
    // Awaited before resolving: used when switching channels so the previous
    // provider stream is released first.
    @ObservationIgnored package var prerequisite: Task<Void, Never>?
    /// 1.12.0 Codex R2 #6: the play a switch replaces (`replacing`). Its stop is the prerequisite; a stream release it could
    /// not confirm stops this play before its resolve.
    @ObservationIgnored private var replaced: PlaybackModel?
    /// PigTV #616: this play's stop has ended without the server confirming its stream's release.
    @ObservationIgnored private var releaseFailed = false
    /// The play replaced had already failed to release its stream when this one was made, however long ago: it is asked again
    /// before that failure is this play's.
    @ObservationIgnored private var asksReleaseAgain = false

    /// 1.12.0 Codex R2 #6: a switch (Quality, a zap, This game): `old` stops, and its stream is released, before this
    /// play resolves. When the server does not confirm that release, nothing is resolved: this play takes over the
    /// unreleased session and shows the release's failure with Try again, which releases it again first (as a recovery's
    /// release does) and only then resolves.
    package func replacing(_ old: PlaybackModel) {
        replaced = old
        asksReleaseAgain = old.releaseFailed
        prerequisite = Task { _ = await old.stop() }
    }

    /// 1.12.0 Codex V1 (R2 #6): takes over the session `old`'s stop could not release. This play then owns it: its Try
    /// again releases it before resolving, and its own stop releases it again and answers for it, so a play replacing
    /// this one (and the one after that) never resolves while it may still exist.
    private func adoptUnreleased(from old: PlaybackModel) {
        guard sessionID == nil, let left = old.sessionID else { return }
        sessionID = left
        old.sessionID = nil
    }

    /// Asks for the release of the session taken over. -> whether nothing is left of it.
    private func releaseAdopted() async -> Bool {
        guard let left = sessionID else { return true }
        do { try await client.release(left) }
        catch PigTVError.http(404) { /* expired session */ }
        catch { return false }
        sessionID = nil
        return true
    }

    private(set) package var ready = false
    /// The player screen can remain visible while the server releases its stream.
    private(set) package var stopping = false
    private(set) package var error: String? {
        didSet {
            #if os(tvOS)
            // #35: a play that ends in an error gives the TV back its default mode, even with no player view up (a
            // channel change whose resolve failed while the previous channel's mode was held).
            if error != nil { TVDisplayModeHold.shared.ended(id) }
            #endif
        }
    }
    // #35 (Apple 401, 399 Codex round 1): a conflict's decision screen shows no picture: the previous channel's mode
    // inherited by a channel change is given back.
    private(set) package var recordingConflict: RecordingConflict? {
        didSet {
            #if os(tvOS)
            if recordingConflict != nil { TVDisplayModeHold.shared.ended(id) }
            #endif
        }
    }
    private(set) package var viewerConflict: String? {
        didSet {
            #if os(tvOS)
            if viewerConflict != nil { TVDisplayModeHold.shared.ended(id) }
            #endif
        }
    }
    private(set) package var reconnecting = false
    private(set) package var canRetry = false
    #if os(tvOS)
    // Display mode for the stream (frame rate, SDR/PQ/HLG), built from the
    // resolve decision's `info` (DisplayMode, build 27). Applied to the window by
    // PlayerLayerView through TVDisplayModeHold (#35, Apple 399): a channel change
    // keeps the mode while the next channel tunes; an exit or an error drops back
    // to the TV's default mode.
    private(set) package var displayCriteria: AVDisplayCriteria?
    /// The mode `displayCriteria` was built from (nil: none, or the asset's own criteria), so an equal mode is not asked
    /// for again.
    private(set) package var displayCriteriaMode: DisplayMode?
    /// #35 (Apple 401): the current item's criteria are still being loaded from its asset.
    @ObservationIgnored private(set) package var criteriaPending = false
    /// The asset's own criteria (tests replace it: none, a failure, never, late).
    @ObservationIgnored package var assetCriteriaLoader: @MainActor (AVPlayerItem) async throws -> AVDisplayCriteria? = { item in
        try await item.asset.load(.preferredDisplayCriteria)
    }
    #endif
    @ObservationIgnored private var eventContext: PlaybackEvent?
    /// D-39: the tab this play was started from, sent with its play-start event ("sport-front", "tv", "guide").
    @ObservationIgnored package var origin: String?
    @ObservationIgnored private var resolveBegan = Date()
    /// #36: when this play's item was ready to play and when a display-mode switch finished (nil until then).
    @ObservationIgnored private var readyAt: Date?
    @ObservationIgnored private var modeSwitchedAt: Date?
    /// The item generation whose display criteria asked the television for a mode switch (Apple 175): only that item's
    /// switch counts, not a previous player handing the display back.
    @ObservationIgnored private var modeRequestedFor: UUID?
    #if os(tvOS)
    @ObservationIgnored private var modeSwitchObserver: NSObjectProtocol?
    #endif
    @ObservationIgnored private var firstPlayReported = false
    /// #36 (Apple 400): the press to the first `.playing`, sent once with this play's first play-start.
    @ObservationIgnored private(set) package var zapClock = ZapClock()
    @ObservationIgnored private var playingSince: Date?
    @ObservationIgnored private var watchedSeconds: Double = 0
    @ObservationIgnored private var stalls = 0
    // A4.2 stream info: the resolve decision's route, kept for the overlay
    // after the play-start event has been sent.
    @ObservationIgnored private(set) package var routeStrategy: String?
    @ObservationIgnored private(set) package var routeVideoMode: String?
    package var stallCount: Int { stalls }
    package var serverIdentity: String? { client.info?.identity }
    /// The play has shown a picture (the tuning card covers the player until then).
    private(set) package var hasPlayed = false
    /// PigTV #616: the player is paused, whoever paused it (the viewer, a call, a stream started again): the Apple TV
    /// player's icon and strip follow it.
    private(set) package var paused = false
    /// Mid-play, the player has been waiting for data for `bufferingAfter` seconds.
    private(set) package var buffering = false
    // #6: nothing on screen for `startTimeout` after the item is installed is a failed start (reported as
    // `start-timeout`); a mid-play wait of `stallTimeout` is a failure that feeds the automatic recovery. Above the
    // 30 s live hold, which can make an ordinary stall last ~30 s (#7).
    @ObservationIgnored package var startTimeout: TimeInterval = 20
    @ObservationIgnored package var bufferingAfter: TimeInterval = 1.5
    @ObservationIgnored package var stallTimeout: TimeInterval = 35
    /// The current item has played (hasPlayed covers the whole play, across recoveries).
    @ObservationIgnored private var itemPlayed = false
    @ObservationIgnored private var startTimer: Task<Void, Never>?
    @ObservationIgnored private var stallTimer: Task<Void, Never>?
    // #5: after a play has shown a picture, up to `recoveryDelays.count` automatic re-resolves in any
    // `recoveryWindow`, the n-th after `recoveryDelays[n]` seconds; one more failure in the window is the error.
    // Only failures count (a stall that plays on is not one), and simultaneous signals are one failure.
    // `clock` is injectable for tests.
    @ObservationIgnored package var clock: () -> Date = Date.init
    @ObservationIgnored package var recoveryWindow: TimeInterval = 600
    @ObservationIgnored package var recoveryDelays: [TimeInterval] = [0, 3, 10]
    @ObservationIgnored private(set) package var recoveries: [Date] = []
    // C-J: the provider serving the current play (nil on an older server).
    @ObservationIgnored private(set) package var provider: ResolveProvider?
    // Build 27 fallbacks: what the current item is playing, and whether its
    // session was resolved with `audioEncode`.
    @ObservationIgnored private var currentURL: URL?
    @ObservationIgnored private var currentStrategy: String?
    @ObservationIgnored private var audioEncodeRequested = false
    @ObservationIgnored private var handlingFailure = false
    @ObservationIgnored private var itemGeneration = UUID()
    @ObservationIgnored private var playbackObservation: NSKeyValueObservation?
    @ObservationIgnored private var failedNotification: NSObjectProtocol?
    @ObservationIgnored private var stallNotification: NSObjectProtocol?
    @ObservationIgnored private var catchUpObserver: Any?
    #if os(iOS)
    @ObservationIgnored private var interruptions: InterruptionWatch?
    #endif
    /// #7 (D-36): this play is still building its hold at `LiveCatchUp.slowRate`.
    @ObservationIgnored private(set) package var catchingUp = false
    package var recordingPrompt: RecordingPrompt?
    private(set) package var coordinationWarning: String?
    /// #37 (C-W): what the player says during a long pause ("the stream stops in 2 minutes"), else nil.
    private(set) package var pauseNotice: String?
    @ObservationIgnored private var pausedAt: Date?
    /// When the paused picture was put where it is: at the pause, or by the viewer's last seek since.
    @ObservationIgnored private var placedAt: Date?
    /// PigTV #616: the live edge then, in the item's seconds.
    @ObservationIgnored private var pausedEdge: Double?
    @ObservationIgnored private var pauseTimer: Task<Void, Never>?
    /// Apple 157 (156 Codex round 1, high): the pause state the server should have, and one sender at a time that
    /// always ends on the latest wish, so a slow "paused" can never land after the "resumed" that followed it.
    @ObservationIgnored private var pauseWanted: (session: String, paused: Bool)?
    @ObservationIgnored private var pauseSent: (session: String, paused: Bool)?
    @ObservationIgnored private var pauseSender: Task<Void, Never>?
    @ObservationIgnored private var conflictTask: Task<Void, Never>?
    /// #239: false while the app is not the active scene (ContentView sets it): the conflict poll then asks the server
    /// nothing until the app is active again, instead of every 5 s from the background.
    @ObservationIgnored package var sceneActive = true
    /// How often the conflict poll asks (tests shorten it).
    @ObservationIgnored package var conflictInterval: Duration = .seconds(5)
    @ObservationIgnored private var seenPrompts = Set<Int>()
    @ObservationIgnored private var pendingDeclines = Set<Int>()
    private let client: APIClient
    @ObservationIgnored private var sessionID: String?
    /// #308: also read by `refreshStartOverIfDue`: an ended play asks for nothing.
    @ObservationIgnored private(set) package var ended = false
    @ObservationIgnored private var resolveTask: Task<Void, Never>?
    @ObservationIgnored private var stopTask: Task<String?, Never>?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// `pressedAt` (#36, Apple 401): the press on ZapClock's clock when it came before the model (a Watch that waited
    /// for a page to close); nil: now, the model is made at the press (AppModel's beginPlayback and switchPlayback).
    package init(channel: Channel, client: APIClient, programmes: [GuideProgramme] = [], pressedAt: TimeInterval? = nil) {
        self.channel = channel
        self.client = client
        self.programmes = programmes
        player.allowsExternalPlayback = false
        zapClock.pressed(at: pressedAt ?? ZapClock.now())
    }

    package func programme(at date: Date = Date()) -> GuideProgramme? {
        GuideNavigation.programme(in: programmes, at: date)
    }
    package func nextProgramme(after date: Date = Date()) -> GuideProgramme? {
        programmes.filter { $0.start > date }.min { $0.start < $1.start }
    }
    package func upcoming(after date: Date = Date(), limit: Int = 3) -> [GuideProgramme] {
        Array(programmes.filter { $0.start > date && $0.end > $0.start }.sorted { $0.start < $1.start }.prefix(limit))
    }

    // True once playback sits more than 20 s behind the live edge (after a
    // pause or rewind), polled from the conflict loop so the UI can offer
    // "Go to live".
    private(set) package var behindLive = false
    package func updateLiveEdge() {
        guard let item = player.currentItem, let range = item.seekableTimeRanges.last?.timeRangeValue else {
            behindLive = false; return
        }
        let edge = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
        let current = CMTimeGetSeconds(item.currentTime())
        let behind = edge.isFinite && current.isFinite && (edge - current) > PlayerSeekWindow.liveMargin
        if behind != behindLive { behindLive = behind }
    }
    /// A live playlist has no end (indefinite duration); a finite source's does (build 57).
    private static func isLive(_ item: AVPlayerItem) -> Bool { item.duration.isIndefinite }

    /// #7 (D-36): back to 1.0 once the play holds `PlayerSeekWindow.liveOffset` behind the live edge, or at once on a
    /// source that ends. Runs on its own timer, so it never depends on the conflict poll (which stops on an old server).
    package func updateCatchUp() {
        guard catchingUp, let item = player.currentItem else { return }
        var behind = Double.nan
        if let range = item.seekableTimeRanges.last?.timeRangeValue {
            behind = CMTimeGetSeconds(CMTimeRangeGetEnd(range)) - CMTimeGetSeconds(item.currentTime())
        }
        guard LiveCatchUp.rate(behind: behind, live: Self.isLive(item)) == 1 else { return }
        catchingUp = false
        player.defaultRate = 1
        if player.rate > 0 { player.rate = 1 }
    }

    package func goToLive() {
        guard let item = player.currentItem, let range = item.seekableTimeRanges.last?.timeRangeValue else { return }
        let start = CMTimeGetSeconds(range.start)
        let end = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
        if start.isFinite, end.isFinite {
            // Build 56: back to the held offset, not the very edge, where a provider's pause would stall at once.
            player.seek(to: CMTime(seconds: PlayerSeekWindow.liveTarget(start: start, end: end, live: Self.isLive(item)), preferredTimescale: 600))
        } else {
            player.seek(to: CMTimeRangeGetEnd(range))
        }
        catchingUp = false // the seek lands on the held offset
        player.defaultRate = 1
        player.rate = 1
        setPaused(false)
        behindLive = false
    }

    // Rewind / fast-forward within the seekable buffer (a live HLS window is
    // typically a few minutes). Clamped to the buffer; seeking to the end
    // returns to the live edge.
    package func skip(_ seconds: Double) {
        // #159: the seek window's own rule (a play still building its hold, build 72, is never moved back).
        guard let window = seekWindow() else { return }
        let target = window.skipTarget(seconds)
        viewerSought()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        behindLive = (window.end - target) > PlayerSeekWindow.liveMargin
    }

    // Fraction through the seekable buffer, for the scrub indicator (nil when
    // there is no meaningful buffer to scrub).
    package func bufferPosition() -> Double? {
        guard let item = player.currentItem, let range = item.seekableTimeRanges.last?.timeRangeValue else { return nil }
        let start = CMTimeGetSeconds(range.start)
        let end = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
        let current = CMTimeGetSeconds(item.currentTime())
        guard start.isFinite, end.isFinite, current.isFinite, end - start > 5 else { return nil }
        return min(1, max(0, (current - start) / (end - start)))
    }

    /// Build 31 (iOS touch scrub bar): the seekable window and position.
    package func seekWindow() -> PlayerSeekWindow? {
        guard let item = player.currentItem, let range = item.seekableTimeRanges.last?.timeRangeValue else { return nil }
        return PlayerSeekWindow(start: CMTimeGetSeconds(range.start), end: CMTimeGetSeconds(CMTimeRangeGetEnd(range)),
                                current: CMTimeGetSeconds(item.currentTime()), live: Self.isLive(item))
    }

    /// Seeks to a point in the seekable window (the scrub bar's release).
    package func seek(toFraction fraction: Double) {
        guard let window = seekWindow() else { return }
        let target = window.scrubTarget(at: fraction) // #159
        viewerSought()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        behindLive = !window.isLive(at: fraction)
    }

    /// #378: the transport's bounds (`PlayerTransport.Bounds.live`); `current` overrides where the play is (a scan's own
    /// position, ahead of the seeks it has asked for).
    package func transportBounds(current: Double? = nil, ceiling: Double? = nil) -> PlayerTransport.Bounds? {
        guard let window = seekWindow() else { return nil }
        return PlayerTransport.Bounds.live(start: window.start, current: current ?? window.current,
                                           liveTarget: PlayerSeekWindow.liveTarget(start: window.start, end: window.end, live: window.live),
                                           ceiling: ceiling.map { min($0, window.end) })
    }

    /// #378: seeks to `time` (the item's seconds) inside the transport's bounds: exact for a click, a commit or a cancel;
    /// within a second for a scan's step or a scrub's preview, so the picture keeps up. `ceiling`: the bound the scan or
    /// scrub began with (`PlayerTransport.Bounds.live`).
    package func seek(toTime time: Double, exact: Bool = true, ceiling: Double? = nil) {
        guard let window = seekWindow(), time.isFinite else { return }
        let upper = max(min(ceiling ?? window.current, window.end), window.current,
                        PlayerSeekWindow.liveTarget(start: window.start, end: window.end, live: window.live))
        let target = min(max(time, window.start), upper)
        behindLive = (window.end - target) > PlayerSeekWindow.liveMargin
        viewerSought()
        guard let send = transportSeekQueue.request(target, exact: exact) else { return } // waits for the one in flight
        sendTransportSeek(send)
    }

    /// Codex round 2: one loose seek in flight at a time (`PlayerSeekQueue`); its completion, for this item only, sends
    /// the latest waiting target.
    @ObservationIgnored private var transportSeekQueue = PlayerSeekQueue()

    private func sendTransportSeek(_ send: PlayerSeekQueue.Send) {
        let tolerance = send.exact ? CMTime.zero : CMTime(seconds: 1, preferredTimescale: 600)
        let item = player.currentItem
        player.seek(to: CMTime(seconds: send.time, preferredTimescale: 600), toleranceBefore: tolerance,
                    toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.player.currentItem === item else { return } // the queue was reset with the item
                if let next = self.transportSeekQueue.finished(send.id) { self.sendTransportSeek(next) }
            }
        }
    }

    // Distance from the live edge, for the scrub readout (R17).
    package func secondsBehindLive() -> Double? {
        guard let item = player.currentItem, let range = item.seekableTimeRanges.last?.timeRangeValue else { return nil }
        let end = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
        let current = CMTimeGetSeconds(item.currentTime())
        guard end.isFinite, current.isFinite else { return nil }
        return max(0, end - current)
    }

    // MARK: Audio and subtitle tracks (R09)

    package struct MediaTrack: Identifiable, Equatable {
        package let id: String
        package let name: String
        package let selected: Bool

        package init(id: String, name: String, selected: Bool) {
            self.id = id
            self.name = name
            self.selected = selected
        }
    }

    private(set) package var audioTracks: [MediaTrack] = []
    private(set) package var subtitleTracks: [MediaTrack] = []
    @ObservationIgnored private var audioGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var subtitleGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var trackOptions: [String: AVMediaSelectionOption] = [:]
    // A choice worth showing exists only when there is more than one audio
    // option or any subtitles; otherwise the button stays hidden (no dead UI).
    package var hasTrackChoice: Bool { audioTracks.count > 1 || !subtitleTracks.isEmpty }
    package static let subtitleOffID = "subtitles.off"
    /// A track's id: its group and its place in the group (#378, Codex round 1: two options with the same display name,
    /// such as two "English" audio tracks, shared one id, so only the last could be chosen).
    nonisolated package static func trackKey(_ group: String, index: Int) -> String { "\(group).\(index)" }

    /// PigTV #616: the viewer's choices in this play, chosen again in each new item (a reconnect starts on the stream's own).
    @ObservationIgnored private var chosenAudio: RememberedTrack?
    @ObservationIgnored private var chosenSubtitle: SubtitleChoice?
    private enum SubtitleChoice: Equatable { case off, track(RememberedTrack) }
    /// The item the choices were last applied to: once each, so a later choice stands.
    @ObservationIgnored private weak var tracksRestored: AVPlayerItem?

    package func loadTracks() async {
        guard let item = player.currentItem else { return }
        let asset = item.asset
        let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
        let subtitles = try? await asset.loadMediaSelectionGroup(for: .legible)
        // The item may have been replaced (a reconnect) while these loaded.
        guard player.currentItem === item else { return }
        audioGroup = audio
        subtitleGroup = subtitles
        if tracksRestored !== item {
            tracksRestored = item
            restoreTracks(item: item)
        }
        rebuildTracks(item: item)
    }

    private func restoreTracks(item: AVPlayerItem) {
        if let audioGroup, let index = chosenAudio?.find(in: audioGroup.options.map(\.displayName)) {
            item.select(audioGroup.options[index], in: audioGroup)
        }
        guard let subtitleGroup, let chosenSubtitle else { return }
        switch chosenSubtitle {
        case .off: item.select(nil, in: subtitleGroup)
        case .track(let track):
            if let index = track.find(in: subtitleGroup.options.map(\.displayName)) {
                item.select(subtitleGroup.options[index], in: subtitleGroup)
            }
        }
    }

    private func clearTracks() {
        if !audioTracks.isEmpty { audioTracks = [] }
        if !subtitleTracks.isEmpty { subtitleTracks = [] }
        audioGroup = nil
        subtitleGroup = nil
        trackOptions.removeAll()
    }

    private func rebuildTracks(item: AVPlayerItem) {
        let selection = item.currentMediaSelection
        trackOptions.removeAll()
        audioTracks = (audioGroup?.options ?? []).enumerated().map { index, option in
            let key = Self.trackKey("audio", index: index)
            trackOptions[key] = option
            return MediaTrack(id: key, name: option.displayName,
                              selected: selection.selectedMediaOption(in: audioGroup!) == option)
        }
        var subs: [MediaTrack] = []
        if let group = subtitleGroup, !group.options.isEmpty {
            let current = selection.selectedMediaOption(in: group)
            subs.append(MediaTrack(id: Self.subtitleOffID, name: "Off", selected: current == nil))
            for (index, option) in group.options.enumerated() {
                let key = PlaybackModel.trackKey("sub", index: index)
                trackOptions[key] = option
                subs.append(MediaTrack(id: key, name: option.displayName, selected: current == option))
            }
        }
        subtitleTracks = subs
    }

    package func selectTrack(_ id: String) {
        guard let item = player.currentItem else { return }
        if id == Self.subtitleOffID {
            if let group = subtitleGroup { item.select(nil, in: group) }
            chosenSubtitle = .off
        } else if let option = trackOptions[id] {
            if let group = audioGroup, let index = group.options.firstIndex(of: option) {
                item.select(option, in: group)
                chosenAudio = RememberedTrack(index: index, name: option.displayName)
            } else if let group = subtitleGroup, let index = group.options.firstIndex(of: option) {
                item.select(option, in: group)
                chosenSubtitle = .track(RememberedTrack(index: index, name: option.displayName))
            }
        }
        rebuildTracks(item: item)
    }

    // `externalMetadata` is added to AVPlayerItem by AVKit (a category), not by
    // AVFoundation. Once the tvOS app stopped using any AVKit player (build 21
    // retired the AVPlayerViewController recording player), AVKit was no longer
    // loaded and setting it crashed with "unrecognized selector" as soon as a
    // channel started (Mark, test block 1.9). It only feeds AVKit's own UI,
    // which the custom player does not use, so set it only where it exists.
    package static func setExternalMetadata(_ items: [AVMetadataItem], on item: AVPlayerItem) {
        guard item.responds(to: NSSelectorFromString("setExternalMetadata:")) else { return }
        item.setValue(items, forKey: "externalMetadata")
    }

    // Title metadata shown by the system player UI and Now Playing.
    private func metadata() -> [AVMetadataItem] {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }
        // Title line: what is on. Subtitle: channel, times and what follows —
        // this is the text the system shows on swipe-up.
        let now = programme()
        let next = nextProgramme()
        var items: [AVMetadataItem] = []
        if let now {
            items.append(item(.commonIdentifierTitle, now.title))
            var subtitle = "\(channel.name) • \(now.start.formatted(date: .omitted, time: .shortened)) – \(now.end.formatted(date: .omitted, time: .shortened))"
            if let next { subtitle += "  •  Next: \(next.title) at \(next.start.formatted(date: .omitted, time: .shortened))" }
            items.append(item(.iTunesMetadataTrackSubTitle, subtitle))
            var description = now.description ?? ""
            if next != nil {
                let upcoming = upcoming(limit: 3).map { "\($0.start.formatted(date: .omitted, time: .shortened)) \($0.title)" }.joined(separator: "\n")
                description += (description.isEmpty ? "" : "\n\n") + "Coming up on \(channel.name):\n" + upcoming
            }
            if !description.isEmpty { items.append(item(.commonIdentifierDescription, description)) }
        } else {
            items.append(item(.commonIdentifierTitle, channel.name))
            if let next {
                items.append(item(.iTunesMetadataTrackSubTitle, "Next: \(next.title) at \(next.start.formatted(date: .omitted, time: .shortened))"))
            }
        }
        return items
    }
    @ObservationIgnored private var metadataProgrammeStart: Double?
    // Re-issue the metadata when the programme changes so swipe-up stays current.
    package func refreshMetadata() {
        let start = programme()?.startTime
        guard start != metadataProgrammeStart, let item = player.currentItem else { return }
        metadataProgrammeStart = start
        Self.setExternalMetadata(metadata(), on: item)
    }

    package func start(force: Bool = false) {
        guard resolveTask == nil, !ended, !ready, viewerConflict == nil, recordingConflict == nil, error == nil else { return }
        error = nil
        canRetry = false
        handlingFailure = false
        recordingConflict = nil
        viewerConflict = nil
        let generation = UUID()
        itemGeneration = generation
        // Never cancel resolve: even a late result may own a session to release.
        resolveTask = Task { [self] in
            defer { resolveTask = nil }
            await prerequisite?.value
            if let old = replaced {
                replaced = nil
                // Codex R2 #6: the stop's own answer (awaited above, so given at once); a release it could not confirm is
                // never followed by a resolve. Codex V1: its session is taken over first, even by a play closed or
                // replaced meanwhile, so that play's own stop releases it again and answers for it.
                if let failure = await old.stop() {
                    adoptUnreleased(from: old)
                    guard !ended else { return }
                    let released = asksReleaseAgain ? await releaseAdopted() : false
                    guard !ended else { return }
                    if !released {
                        reconnecting = false
                        error = failure
                        canRetry = true
                        return
                    }
                }
            }
            guard !ended else { return }
            // 1.12.0 Codex R1 #6: only this feed's own failure (its resolve refused or failed, or an answer with no usable
            // address) steps down; a release that fails, or the audio session, stays on its own path and uses up no feed.
            // Codex R2 #7: and of a resolve's failures only the feed's own (`isFeedFailure`): `resolving` while its resolve
            // is out, `addressing` while its answer's address is read.
            var resolving = false
            var addressing = false
            do {
                // Recovery releases before resolving; stop() waits for this task.
                if let oldSession = sessionID {
                    do { try await client.release(oldSession) }
                    catch PigTVError.http(404) { /* expired session */ }
                    sessionID = nil
                }
                guard !ended else { return }
                // 1.12.0 Codex R1 #7: a feed stepped to is checked again just before its resolve: one whose airing of the
                // game has ended meanwhile gives way to the next still airing it; with none, nothing is tuned.
                if !hasPlayed, let airing = feedAiring, !SportFeeds.airs(start: airing.start, end: airing.end, at: clock()),
                   !stepToNextFeed() {
                    reconnecting = false
                    error = "This game is no longer on."
                    canRetry = false
                    return
                }
                // 1.12.0 Codex R2 #2: consent is bound to the feed that met the conflict, and used once.
                let forcing = force && conflictFeed == channel.id
                conflictFeed = nil
                resolveBegan = Date()
                readyAt = nil
                modeSwitchedAt = nil
                PigTVSignpost.event("LiveResolveRequest")
                // A channel whose copied audio this device could not decode
                // ('fmt?') asks for re-encoded audio straight away.
                let audioEncode = AudioEncodeMemory.contains(channel.identityKey)
                audioEncodeRequested = audioEncode
                resolving = true
                let decision: PlaybackDecision = try await client.request("playback/resolve", method: "POST",
                    body: ResolveBody(sourceId: channel.sourceId, channelId: channel.rawID,
                        capabilities: PlaybackCapabilities.current(), force: forcing,
                        audioEncode: audioEncode ? true : nil, eventId: eventID, stableId: channel.stableId))
                resolving = false
                PigTVSignpost.event("LiveResolveResponse")
                sessionID = decision.sessionId
                provider = decision.provider
                guard !ended else { return }
                if let fallback = decision.fallback { adopt(fallback) }
                // 1.12.0 Codex R1 #6: the feed the server is playing (a fallback's included) is never stepped to again.
                stepDown.removeAll { $0.channel.isSame(as: channel) }
                addressing = true
                let url = try client.playbackURL(decision.url)
                addressing = false
                var context = PlaybackEvent(event: "play-start")
                context.strategy = ["direct", "transcode"].contains(decision.strategy) ? decision.strategy : "unknown"
                context.container = ["hls", "mp4", "fmp4", "mpegts"].contains(decision.container ?? "") ? decision.container : nil
                context.videoMode = ["copy", "encode"].contains(decision.videoMode ?? "") ? decision.videoMode : nil
                context.origin = origin
                context.path = url.path // URL query (including token/provider URL) is never sent.
                context.resolveMs = Date().timeIntervalSince(resolveBegan) * 1000
                eventContext = context
                routeStrategy = context.strategy
                routeVideoMode = context.videoMode
                firstPlayReported = false
                watchedSeconds = 0
                stalls = 0
                try await PlayerAudioSession.shared.use(by: id)
                guard !ended else { return }
                installItem(url: url, strategy: decision.strategy,
                            mode: DisplayMode.make(videoMode: decision.videoMode, info: decision.info),
                            generation: generation)
            } catch {
                guard !ended else { return }
                let recovering = reconnecting
                reconnecting = false
                var retryAfter: TimeInterval?
                if case PigTVError.recordingConflict(let conflict) = error {
                    conflictFeed = channel.id // Codex R2 #2
                    recordingConflict = conflict
                } else if case PigTVError.viewerConflict(let message) = error {
                    conflictFeed = channel.id
                    viewerConflict = message
                } else if hasPlayed, recovering, let wait = Self.retryWait(after: error), let delay = takeRecoverySlot() {
                    // #5: a reconnect's resolve failed for a passing reason (the provider may still be coming back):
                    // try again within the same window; a permanent error is shown at once (#139).
                    reconnecting = true
                    retryAfter = max(delay, wait)
                } else if addressing || (resolving && Self.isFeedFailure(error)), stepToNextFeed() {
                    // 1.12.0 (item 12, Q7 B): this feed would not start: the next one, at once and quietly. Codex R2 #7: a
                    // rate limit, a sign-in or permission refusal, a network or server failure that names no feed keeps
                    // the error below, and uses up no feed.
                    retryAfter = 0
                } else {
                    // Review of 206 (M1): an optional in the sentence drew "Optional(…)" on screen; it is unwrapped there.
                    let plain = "This channel couldn’t start. Try again in a moment."
                    let words = UserMessage.text(for: error, otherwise: plain)
                    self.error = hasPlayed ? "The stream ended. \(words ?? plain)" : words
                    canRetry = true
                }
                if !reconnecting { player.replaceCurrentItem(with: nil) } // no picture is coming (`clearItem`)
                // Keep the session ID if cleanup fails so Retry/stop can retry release.
                if let sessionID {
                    do { try await client.release(sessionID); self.sessionID = nil }
                    catch PigTVError.http(404) { self.sessionID = nil }
                    catch { coordinationWarning = "The server did not confirm releasing the previous stream." }
                }
                // #140: after the cleanup, so a session it could not release is still checked for a takeover.
                if let retryAfter { scheduleRecovery(after: retryAfter, session: sessionID) }
            }
        }
    }

    /// 1.12.0 (item 12, Q7 B): before the first picture, moves the play onto the next feed of `stepDown` (its channel and
    /// guide); false when there is none left, or the play has shown a picture or ended.
    /// Codex R1 #7: the next feed still airing the game (`clock`); feeds skipped on the way have ended.
    private func stepToNextFeed() -> Bool {
        guard !hasPlayed, !ended,
              let index = SportFeeds.nextAiring(stepDown.map { (start: $0.start, end: $0.end) }, now: clock()) else { return false }
        let next = stepDown[index]
        stepDown.removeFirst(index + 1)
        conflictFeed = nil // Codex R2 #2: a takeover confirmed for the feed left behind never forces this one
        channel = next.channel
        programmes = next.programmes
        feedAiring = (start: next.start, end: next.end)
        return true
    }

    /// 1.12.0 Codex R2 #7: whether a failed resolve is the feed's own, the only kind the step-down moves on from: C-B's
    /// sentences about the channel (the provider refused it or did not respond for it, it is not available) and the
    /// server's start deadline for its stream. Not a rate limit (429), a sign-in or permission refusal, a network failure,
    /// a bare server status or a bad answer: those are not about the feed, and would fail every feed in turn.
    package static func isFeedFailure(_ error: Error) -> Bool {
        guard case PigTVError.serverMessage(let text, _) = error else { return false }
        return APIClient.displayableResolveErrorPrefixes.contains { text.hasPrefix($0) }
            || text.hasPrefix("The server could not prepare the stream before its startup deadline")
    }

    /// #348: the server played `fallback.to` instead of the channel asked for (its placeholder): the player takes that
    /// channel's identity (name, logo, guide, favourite, the next resolve) and says so.
    package func adopt(_ fallback: ResolveFallback) {
        let to = fallback.to
        // #646: the channel asked for itself; not one that has its old position now.
        let sameIdentity = to.stableId == nil || channel.stableId == nil || to.stableId == channel.stableId
        guard fallback.toChannelID != channel.id || !sameIdentity else { return }
        let found = fallbackChannel?(to)
        channel = found?.0 ?? Channel(rawID: to.id ?? "", sourceId: to.sourceId ?? 0, name: to.name, logo: nil,
                                      category: nil, now: nil, next: nil, stableId: to.stableId)
        programmes = found?.1 ?? []
        fallbackNotice = fallback.notice
    }

    /// #139: how long to wait before retrying a reconnect whose resolve failed with `error`, or nil when retrying
    /// cannot help (sign-in, permission, a missing channel, a conflict, a bad answer, the audio session).
    /// #153: C-B's fixed sentences for a channel that is gone (missing at the provider or from the playlist, or with no
    /// stream address), as opposed to one that is "not available right now" or whose provider did not respond.
    nonisolated package static func isLastingResolveFailure(_ text: String) -> Bool {
        text.hasPrefix("This channel is not available") && !text.contains("right now")
    }

    nonisolated package static func retryWait(after error: Error) -> TimeInterval? {
        if let error = error as? PigTVError {
            switch error {
            case .http(let status): return status >= 500 || status == 408 ? 0 : nil
            // #147: a shown server sentence is as retryable as its status, except C-B's lasting ones (#153: a provider
            // 404 arrives wrapped in HTTP 500).
            case .serverMessage(let text, let status):
                return !isLastingResolveFailure(text) && (status >= 500 || status == 408) ? 0 : nil
            case .rateLimited(let seconds): return seconds <= 30 ? TimeInterval(seconds) : nil
            default: return nil
            }
        }
        if let error = error as? URLError {
            return [.badURL, .unsupportedURL, .cancelled, .userAuthenticationRequired].contains(error.code) ? nil : 0
        }
        return nil
    }

    // Installs the item and starts playing at once. The display mode never
    // delays this (build 27): it comes from the resolve decision, or, when
    // the server sent no usable frame rate, from the asset whenever that
    // load finishes (a stale result is discarded).
    private func installItem(url: URL, strategy: String, mode: DisplayMode?, assetCriteria: Bool = true, generation: UUID) {
        let item = AVPlayerItem(url: url)
        // #7 (D-36, build 72): no fixed hold from the start (build 56 set 30 s, which froze the picture through a new
        // play's first delivery pause); the play builds it at LiveCatchUp.slowRate with the pitch kept (updateCatchUp).
        item.audioTimePitchAlgorithm = .timeDomain
        PigTVSignpost.event("LiveItemCreated")
        currentURL = url
        currentStrategy = strategy
        // #36 (Apple 175, 174 Codex round 1): this item's phases only; a fallback item measures its own readiness.
        readyAt = nil
        modeSwitchedAt = nil
        modeRequestedFor = nil
        #if os(tvOS)
        displayCriteria = mode?.criteria()
        displayCriteriaMode = displayCriteria == nil ? nil : mode
        criteriaPending = false
        if displayCriteria != nil { requestModeSwitch(for: generation) }
        if mode == nil, assetCriteria {
            // #35 (Apple 401): pending until the load answers; none (or a failure) gives back an inherited mode, and so
            // does the first picture while it is still pending. A late answer for this item still applies.
            criteriaPending = true
            let load = assetCriteriaLoader
            Task { [weak self] in
                let criteria = try? await load(item)
                guard let self, !self.ended, self.itemGeneration == generation else { return }
                self.criteriaPending = false
                guard let criteria else { TVDisplayModeHold.shared.confirmedNone(by: self.id); return }
                self.displayCriteriaMode = nil
                self.displayCriteria = criteria
                self.requestModeSwitch(for: generation)
            }
        } else if displayCriteria == nil {
            TVDisplayModeHold.shared.confirmedNone(by: id) // this item asks for none (the stream-playlist fallback)
        }
        #endif
        Self.setExternalMetadata(metadata(), on: item)
        metadataProgrammeStart = programme()?.startTime
        // Swift 6: every AVFoundation/KVO/notification callback below is
        // explicitly @Sendable (nonisolated), reads only what it was handed,
        // and hops to the main actor with a Task. A closure left to inherit
        // this method's main-actor isolation would trap if AVFoundation ever
        // delivered the change on another queue (dynamic isolation check).
        observation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] item, _ in
            if item.status == .readyToPlay {
                PigTVSignpost.event("LiveReadyToPlay")
                let at = Date()
                Task { @MainActor [weak self] in
                    // a replaced item's late callback never stands for the current one (174 Codex round 1)
                    guard let self, self.itemGeneration == generation else { return }
                    self.noteReady(at: at)
                }
            }
            guard item.status == .failed else { return }
            let failure = item.error as NSError?
            let diagnostic = Self.failureCodes(failure)
            let chain = Self.errorChain(failure)
            let code = failure?.code
            let domain = failure?.domain
            let safeDomain = ["AVFoundationErrorDomain", "NSURLErrorDomain", "NSOSStatusErrorDomain"].contains(domain ?? "") ? domain : "PlayerError"
            let mediaCodes = item.errorLog()?.events.suffix(3).map { String($0.errorStatusCode) }.joined(separator: ", ")
            let route = ["direct", "transcode"].contains(strategy) ? strategy : "unknown"
            let detail = "Route: \(route). \(diagnostic)" + (mediaCodes.map { " Media codes: \($0)." } ?? "")
            Task { @MainActor [weak self] in
                guard let self, self.itemGeneration == generation else { return }
                self.playbackFailed(detail: detail, codeName: safeDomain, code: code, errorCodes: chain)
            }
        }
        failedNotification = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { @Sendable [weak self] notification in
            let chain = Self.errorChain(notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError)
            Task { @MainActor [weak self] in
                guard let self, self.itemGeneration == generation else { return }
                self.playbackFailed(detail: "The player could not finish loading the stream.", errorCodes: chain)
            }
        }
        stallNotification = NotificationCenter.default.addObserver(forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.itemGeneration == generation, !self.ended else { return }
                self.stalls += 1
            }
        }
        playbackObservation = player.observe(\.timeControlStatus, options: [.new]) { @Sendable [weak self] player, _ in
            let status = player.timeControlStatus
            if status == .playing { PigTVSignpost.event("LivePlaying") }
            Task { @MainActor [weak self] in
                guard let self, self.itemGeneration == generation, !self.ended else { return }
                self.timeControlChanged(status)
            }
        }
        itemPlayed = false
        armStartTimer(generation: generation)
        catchingUp = true
        player.defaultRate = LiveCatchUp.slowRate
        catchUpObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 2, preferredTimescale: 1), queue: .main) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.itemGeneration == generation, !self.ended else { return }
                self.updateCatchUp()
            }
        }
        transportSeekQueue.reset()
        #if os(iOS)
        if interruptions == nil { interruptions = InterruptionWatch(player) { [weak self] in self?.playAfterInterruption() } }
        #endif
        player.replaceCurrentItem(with: item)
        ready = true
        player.play()
        if chosenAudio != nil || chosenSubtitle != nil { Task { await loadTracks() } }
        startConflictPolling()
    }

    #if DEBUG
    /// Player fixture only (build 29): plays a local file without a resolve,
    /// so the player's chrome can be checked in the simulator.
    package func applyReviewState(_ state: String) {
        if state == "player-viewer-conflict" {
            viewerConflict = "Another household device is using this stream."
        } else if state == "player-recording-conflict" {
            recordingConflict = RecordingConflict(type: "recording", scheduleId: 90, title: "Coastal stories", channelName: "Documentary", endsAt: Date().addingTimeInterval(1800).timeIntervalSince1970 * 1000)
        } else if state == "player-recording-prompt" {
            recordingPrompt = RecordingPrompt(scheduleId: 90, title: "Coastal stories", channelName: "Documentary", startsAt: Date().timeIntervalSince1970 * 1000, programEnd: Date().addingTimeInterval(1800).timeIntervalSince1970 * 1000)
        } else if state == "player-error" {
            error = "The local review stream is unavailable. Try again, or close the player."
            canRetry = true
        } else if state == "player-starting" {
            // #132: an installed player that has not shown a picture yet (the tuning card covers it).
            ready = true
        } else if state == "player-slow-start" {
            // #349: a slow start: the resolve answers after 3 s (the item is installed) and no picture follows.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.ready = true
            }
        } else if state == "player-played" {
            // #348: the picture has shown (no media needed): the player's own controls and list.
            ready = true
            hasPlayed = true
        } else if state == "player-buffering" {
            ready = true
            hasPlayed = true
            buffering = true
        } else if state == "player-reconnecting" {
            reconnecting = true
            player.pause()
        }
    }

    package func playFixtureMedia(_ url: URL) {
        installItem(url: url, strategy: "direct", mode: nil, assetCriteria: false, generation: itemGeneration)
    }
    #endif

    /// The player's `timeControlStatus` for the current item: playing ends both timers; a wait after the item has
    /// played shows "Buffering…" after `bufferingAfter` and fails the play after `stallTimeout`; a pause is the
    /// viewer's and times nothing.
    package func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        guard !ended else { return }
        setPaused(status == .paused)
        updateWatchTime(playing: status == .playing)
        let item = itemGeneration
        livePauseChanged(paused: status == .paused)
        guard itemGeneration == item else { return } // the stream is starting again: this was the old one's
        switch status {
        case .playing:
            cancelWaitTimers()
            playbackStarted()
        case .waitingToPlayAtSpecifiedRate:
            if !itemPlayed {
                // #131: playing again after a pause before the first picture re-arms the start deadline.
                if startTimer == nil { armStartTimer(generation: itemGeneration) }
                return
            }
            guard stallTimer == nil else { return }
            let generation = itemGeneration
            let (hint, limit) = (bufferingAfter, stallTimeout)
            stallTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(hint))
                guard !Task.isCancelled, let self, self.itemGeneration == generation else { return }
                self.buffering = true
                try? await Task.sleep(for: .seconds(max(0, limit - hint)))
                guard !Task.isCancelled, self.itemGeneration == generation else { return }
                self.stallTimer = nil
                self.buffering = false
                self.playbackFailed(detail: "The stream stopped for \(Int(limit)) seconds.", codeName: "StallTimeout")
            }
        default:
            // A pause is the viewer's: it times nothing, before the first picture (#131) or after it.
            if !itemPlayed {
                startTimer?.cancel()
                startTimer = nil
            }
            stallTimer?.cancel()
            stallTimer = nil
            buffering = false
        }
    }

    /// PigTV #627: after a phone call or Siri that stopped it. A pause as far as the stream goes: one that lasted too long
    /// goes to live, or starts again there (`livePauseChanged`).
    private func playAfterInterruption() {
        let generation = itemGeneration
        Task {
            try? await PlayerAudioSession.shared.use(by: id)
            guard !ended else { await PlayerAudioSession.shared.letGo(by: id); return }
            guard itemGeneration == generation, player.currentItem != nil else { return }
            player.play()
        }
    }

    /// The viewer's Play and Pause: shown at once, before the player's own report.
    package func play() {
        player.play()
        setPaused(false)
    }

    package func pause() {
        player.pause()
        setPaused(true)
    }

    private func setPaused(_ now: Bool) {
        if paused != now { paused = now }
    }

    /// #37 (C-W): a viewer's pause after the first picture tells the server (it keeps the stream up to 30 min) and
    /// warns 2 minutes before the end; the resume tells it too, and goes to live (or starts again) when the paused point
    /// has gone. `now` for tests.
    package func livePauseChanged(paused: Bool, now: Date = Date()) {
        if paused {
            guard itemPlayed, pausedAt == nil else { return }
            pausedAt = now
            place(at: now)
            if let sessionID { wantPause(sessionID, true) }
            pauseTimer?.cancel()
            pauseTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(LivePause.warnSeconds))
                guard !Task.isCancelled, let self else { return }
                self.pauseNotice = LivePause.notice(after: LivePause.warnSeconds)
                try? await Task.sleep(for: .seconds(LivePause.maxSeconds - LivePause.warnSeconds))
                guard !Task.isCancelled else { return }
                self.pauseNotice = LivePause.notice(after: LivePause.maxSeconds)
            }
            return
        }
        guard let at = pausedAt else { return }
        let placed = now.timeIntervalSince(placedAt ?? at)
        pausedAt = nil
        placedAt = nil
        pauseTimer?.cancel()
        pauseTimer = nil
        pauseNotice = nil
        // PigTV #616: from where it is now: the paused picture can have been scrubbed since.
        let behind = pausedEdge.map { $0 - player.currentTime().seconds } ?? 0
        pausedEdge = nil
        switch LivePause.resume(after: now.timeIntervalSince(at), placed: placed,
                                rewound: behind.isFinite ? behind - PlayerSeekWindow.liveOffset : 0) {
        case .inPlace:
            if let sessionID { wantPause(sessionID, false) }
        case .toLive:
            if let sessionID { wantPause(sessionID, false) }
            goToLive()
        case .again:
            // The server has ended the stream: back to live on a new one. As a reconnect, so Picture in Picture stays.
            reconnecting = hasPlayed
            clearItem(reconnecting: true)
            start()
        }
    }

    private func place(at now: Date) {
        placedAt = now
        pausedEdge = seekWindow().flatMap { $0.live ? $0.end : nil }
    }

    /// The viewer moved the picture: while it is paused, its place in the window is counted from now.
    private func viewerSought() {
        if pausedAt != nil { place(at: Date()) }
    }

    /// For tests: whether a pause is being timed.
    package var isLivePaused: Bool { pausedAt != nil }

    /// The server should have this pause state for this session: sent by one sender, in order, ending on the latest.
    private func wantPause(_ session: String, _ paused: Bool) {
        pauseWanted = (session, paused)
        guard pauseSender == nil else { return }
        let client = client
        pauseSender = Task { [weak self] in
            var failures = 0
            while let self, let want = self.pauseWanted,
                  !(self.pauseSent?.session == want.session && self.pauseSent?.paused == want.paused) {
                if await client.setLivePause(want.session, paused: want.paused) {
                    self.pauseSent = want
                    failures = 0
                } else {
                    // Apple 158 (157 Codex round 2, medium): a failed send is not delivered: tried again (1, 2, 4… s, at
                    // most 30 s apart), always with the latest wish, until the server has it or the play ends.
                    failures += 1
                    try? await Task.sleep(for: .seconds(min(30, pow(2, Double(failures - 1)))))
                    if Task.isCancelled || self.ended { break }
                }
            }
            self?.pauseSender = nil
        }
    }

    private func armStartTimer(generation: UUID) {
        let startTimeout = startTimeout
        startTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(startTimeout))
            guard !Task.isCancelled, let self, self.itemGeneration == generation else { return }
            self.startTimedOut()
        }
    }

    private func cancelWaitTimers() {
        startTimer?.cancel()
        startTimer = nil
        stallTimer?.cancel()
        stallTimer = nil
        buffering = false
    }

    /// Nothing played within `startTimeout` and the player reported no error: tell the server (channel health), then
    /// fail the start like any other (Retry, or a recovery when this item was itself a reconnect).
    private func startTimedOut() {
        startTimer = nil
        guard !ended, !handlingFailure, !itemPlayed else { return }
        if let context = eventContext {
            var event = PlaybackEvent(event: "start-timeout")
            event.strategy = context.strategy
            event.path = context.path
            event.waitedSec = startTimeout
            report(event)
        }
        playbackFailed(detail: "Nothing played after \(Int(startTimeout)) seconds.", codeName: "StartTimeout", reportsError: false)
    }

    package func playbackStarted() {
        guard !ended, !handlingFailure else { return }
        #if os(tvOS)
        if criteriaPending { TVDisplayModeHold.shared.confirmedNone(by: id) } // #35: no inherited mode past tuning
        #endif
        itemPlayed = true
        hasPlayed = true
        feedAiring = nil // Codex R1 #7: the feed now plays; a recovery or Try again never judges it by its listing
        // Codex R2 #7: the step-down is for the start alone: a later failure, and Try again after it (which starts the
        // play afresh), stay on this feed.
        stepDown = []
        reconnecting = false
        if !firstPlayReported, var event = eventContext {
            firstPlayReported = true
            event.totalMs = Date().timeIntervalSince(resolveBegan) * 1000
            event.phases = startPhases(frameMs: event.totalMs)
            // #36: the play's first picture, whichever item delivered it (a fallback before any picture included)
            event.zapMs = zapClock.playing(at: ZapClock.now())
            report(event)
        }
    }

    /// #36: this play's phases, from the same clock as resolveMs and totalMs.
    package func startPhases(frameMs: Double?) -> StartPhases {
        let since = { (date: Date?) in date.map { max(0, $0.timeIntervalSince(self.resolveBegan) * 1000) } }
        return StartPhases(resolveMs: eventContext?.resolveMs, readyMs: since(readyAt), modeMs: since(modeSwitchedAt), frameMs: frameMs)
    }

    private func noteReady(at: Date) {
        guard !ended, readyAt == nil else { return }
        readyAt = at
    }

    /// This item's display criteria asked for a mode switch (HDR, frame rate): its end, before or after the item is
    /// ready, is this play's. A switch that ends before the request (a previous player's return) is not counted.
    private func requestModeSwitch(for generation: UUID) {
        modeRequestedFor = generation
        observeModeSwitch()
    }

    private func observeModeSwitch() {
        #if os(tvOS)
        guard modeSwitchObserver == nil else { return }
        // By name: AVKit's AVDisplayManager notification (tvOS 11.2), no AVKit-only symbol touched (crash lessons).
        modeSwitchObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("AVDisplayManagerModeSwitchEndNotification"), object: nil, queue: .main
        ) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in self?.noteModeSwitched() }
        }
        #endif
    }

    private func noteModeSwitched() {
        guard !ended, modeSwitchedAt == nil, !firstPlayReported, modeRequestedFor == itemGeneration else { return }
        modeSwitchedAt = Date()
    }

    package func playbackFailed(detail: String, codeName: String? = nil, code: Int? = nil, errorCodes: [PlayerErrorCode] = [],
                        reportsError: Bool = true) {
        guard !ended, !handlingFailure else { return }
        handlingFailure = true
        #if os(tvOS)
        // #35: a failed item gives the TV back its default mode (as its view leaving did); a recovery or a fallback item
        // asks again for its own.
        TVDisplayModeHold.shared.ended(id)
        #endif
        if reportsError, let context = eventContext {
            var event = PlaybackEvent(event: "media-error")
            event.strategy = context.strategy
            event.path = context.path
            event.codeName = codeName ?? "PlayerError"
            event.code = code
            event.message = String(detail.prefix(200))
            event.currentTime = finite(player.currentTime().seconds)
            if let range = player.currentItem?.loadedTimeRanges.last?.timeRangeValue {
                event.bufferedEnd = finite(CMTimeRangeGetEnd(range).seconds)
            }
            report(event)
        }
        let failedSession = sessionID
        let failedURL = currentURL
        let failedStrategy = currentStrategy
        let failedContext = eventContext
        clearItem(reconnecting: true)
        // Build 27: two device errors have a known cure, tried once instead of
        // (and counting as) a recovery. Never forced, never repeated.
        if let fallback = PlaybackFallback.for(errorCodes), canRecover {
            switch fallback {
            case .streamPlaylist:
                // -11868: the TV cannot show the master playlist's (HDR)
                // variant. Play the same session's media playlist instead,
                // with no display criteria.
                if let failedURL, let failedStrategy, let url = Self.streamPlaylistURL(for: failedURL) {
                    _ = takeRecoverySlot()
                    handlingFailure = false
                    reconnecting = hasPlayed
                    var context = failedContext ?? PlaybackEvent(event: "play-start")
                    context.path = url.path
                    eventContext = context
                    firstPlayReported = false
                    watchedSeconds = 0
                    stalls = 0
                    let generation = UUID()
                    itemGeneration = generation
                    installItem(url: url, strategy: failedStrategy, mode: nil, assetCriteria: false, generation: generation)
                    return
                }
            case .audioEncode:
                // 'fmt?': the copied audio cannot be decoded here. Resolve
                // again with re-encoded audio, and remember the channel.
                if !audioEncodeRequested {
                    _ = takeRecoverySlot()
                    AudioEncodeMemory.remember(channel.identityKey)
                    reconnecting = hasPlayed
                    scheduleRecovery(after: 0, session: failedSession)
                    return
                }
            }
        }
        if hasPlayed, let delay = takeRecoverySlot() {
            reconnecting = true
            scheduleRecovery(after: delay, session: failedSession)
        } else if stepToNextFeed() {
            // 1.12.0 (item 12, Q7 B): this feed never showed a picture: the next one, quietly (its session is released
            // before the next resolve, as a recovery's is).
            reconnecting = false
            scheduleRecovery(after: 0, session: failedSession)
        } else {
            reconnecting = false
            player.replaceCurrentItem(with: nil) // no picture is coming (`clearItem`)
            error = hasPlayed ? "The stream ended. Try again to reconnect." : "This channel couldn’t start playing. Try again, or choose another channel."
            canRetry = true
        }
    }

    private var canRecover: Bool {
        let now = clock()
        return recoveries.filter { now.timeIntervalSince($0) < recoveryWindow }.count < recoveryDelays.count
    }

    /// Uses one of the window's recoveries and says how long to wait before it; nil when none is left.
    private func takeRecoverySlot() -> TimeInterval? {
        let now = clock()
        recoveries.removeAll { now.timeIntervalSince($0) >= recoveryWindow }
        guard recoveries.count < recoveryDelays.count else { return nil }
        let delay = recoveryDelays[recoveries.count]
        recoveries.append(now)
        return delay
    }

    /// A callback can arrive while start() is finishing: wait for it (and the spacing), then check dismissal
    /// before issuing exactly one new resolve.
    private func scheduleRecovery(after delay: TimeInterval, session: String?) {
        let pending = resolveTask
        Task { [weak self] in
            await pending?.value
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            await self?.recoverAfterFailure(session: session)
        }
    }

    // Kept separate from the AVPlayer callback so takeover/fallback/dismissal
    // can be verified with synthetic sessions and no media connection.
    package func recoverAfterFailure(session: String?) async {
        guard !ended else { return }
        let takenOver = if let session { await client.sessionWasTakenOver(session) } else { false }
        guard !ended else { return }
        if takenOver {
            sessionID = nil
            reconnecting = false
            player.replaceCurrentItem(with: nil)
            error = "Playback moved to another device."
            canRetry = false
        } else { start() }
    }

    package func retry() {
        guard canRetry, resolveTask == nil, !ended else { return }
        zapClock.pressed(at: ZapClock.now()) // #36: Try again is a new press, unless this play has already played
        recoveries = []
        hasPlayed = false
        error = nil
        clearItem()
        start()
    }

    /// The same session's media playlist: `…/master.m3u8?token=…` →
    /// `…/stream.m3u8?token=…`; nil for any other URL.
    nonisolated package static func streamPlaylistURL(for url: URL) -> URL? {
        guard url.lastPathComponent == "master.m3u8",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = (parts.path as NSString).deletingLastPathComponent + "/stream.m3u8"
        return parts.url
    }

    /// PigTV #616: `reconnecting`, in Picture in Picture: the last picture stays in its window until the new stream's (an
    /// empty player closes the window, and the play with it).
    private func clearItem(reconnecting: Bool = false) {
        // #37: a pause belongs to the item it paused
        pausedAt = nil
        placedAt = nil
        pausedEdge = nil
        pauseTimer?.cancel()
        pauseTimer = nil
        pauseNotice = nil
        currentURL = nil
        currentStrategy = nil
        finishMeasurement()
        itemGeneration = UUID()
        observation = nil
        playbackObservation = nil
        if let failedNotification { NotificationCenter.default.removeObserver(failedNotification) }
        failedNotification = nil
        if let stallNotification { NotificationCenter.default.removeObserver(stallNotification) }
        stallNotification = nil
        if let catchUpObserver { player.removeTimeObserver(catchUpObserver) }
        catchUpObserver = nil
        catchingUp = false
        player.defaultRate = 1
        conflictTask?.cancel()
        conflictTask = nil
        cancelWaitTimers()
        setPaused(false)
        clearTracks()
        itemPlayed = false
        recordingPrompt = nil
        player.pause()
        transportSeekQueue.reset()
        #if os(iOS)
        let keepsPicture = reconnecting && PictureInPictureState.shared.active
        #else
        let keepsPicture = false
        #endif
        if !keepsPicture { player.replaceCurrentItem(with: nil) }
        ready = false
    }

    private func finite(_ value: Double) -> Double? { value.isFinite ? value : nil }

    private func updateWatchTime(playing: Bool) {
        let now = Date()
        if let playingSince { watchedSeconds += max(0, now.timeIntervalSince(playingSince)) }
        playingSince = playing ? now : nil
    }

    private func finishMeasurement() {
        updateWatchTime(playing: false)
        if firstPlayReported, watchedSeconds >= 10, let context = eventContext {
            var event = PlaybackEvent(event: "play-end")
            event.strategy = context.strategy
            event.container = context.container
            event.videoMode = context.videoMode
            event.watchedSec = watchedSeconds
            event.stalls = stalls
            // A4.2: from the access log, before the item is removed.
            let log = player.currentItem?.accessLog()?.events ?? []
            event.droppedFrames = StreamInfoFormat.droppedFrames(log.map(\.numberOfDroppedVideoFrames))
            event.observedBitrate = log.last.map(\.observedBitrate).flatMap(finite).flatMap { $0 > 0 ? $0 : nil }
            report(event)
        }
        eventContext = nil
        firstPlayReported = false
        watchedSeconds = 0
    }

    private func report(_ event: PlaybackEvent) {
        let client = client
        Task { await client.reportPlaybackEvent(event) }
    }

    // MARK: #268 sync marker (Labs)

    @ObservationIgnored private var syncMarkerGate = SyncMarker.Gate()

    /// What the player knows now, for a sync marker. Reads only; playback is untouched.
    package func syncMarkerState(now: Date = Date()) -> SyncMarker.State {
        let item = player.currentItem
        let current = item.map { CMTimeGetSeconds($0.currentTime()) }
        let end = item?.seekableTimeRanges.last.map { CMTimeGetSeconds(CMTimeRangeGetEnd($0.timeRangeValue)) }
        let watching = playingSince.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return SyncMarker.State(currentTime: current, seekableEnd: end, watchedSec: watchedSeconds + watching,
                                stalls: stalls, rate: Double(player.rate), catchingUp: catchingUp)
    }

    /// #268: "Sound out of step" pressed: sends one `av-desync` event with the player's state. -> false when a press in
    /// the last 10 s was already sent (this one is ignored).
    @discardableResult
    package func markSoundOutOfStep(now: Date = Date()) -> Bool {
        guard syncMarkerGate.accept(at: now) else { return false }
        report(SyncMarker.event(syncMarkerState(now: now)))
        return true
    }

    nonisolated package static func errorChain(_ error: NSError?) -> [PlayerErrorCode] {
        var current = error
        var codes: [PlayerErrorCode] = []
        for _ in 0..<4 {
            guard let value = current else { break }
            codes.append(PlayerErrorCode(domain: value.domain, code: value.code))
            current = value.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return codes
    }

    nonisolated private static func failureCodes(_ error: NSError?) -> String {
        var current = error
        var codes: [String] = []
        for _ in 0..<4 {
            guard let value = current else { break }
            let domain: String
            switch value.domain {
            case "AVFoundationErrorDomain", "NSURLErrorDomain", "NSOSStatusErrorDomain":
                domain = value.domain
            default:
                domain = "PlayerError"
            }
            codes.append("\(domain) \(value.code)")
            current = value.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return codes.isEmpty ? "No player codes supplied." : codes.joined(separator: " → ")
    }

    package func confirmRecordingStop() {
        guard recordingConflict != nil, !ended, resolveTask == nil else { return }
        // Only a deliberate button press enters this path. Never automatically
        // repeat a 409 with force, even if the previous recording has ended.
        recordingConflict = nil
        start(force: true)
    }

    package func confirmViewerStop() {
        guard viewerConflict != nil, !ended, resolveTask == nil else { return }
        viewerConflict = nil
        start(force: true)
    }

    package func keepWatching(_ prompt: RecordingPrompt) {
        pendingDeclines.insert(prompt.scheduleId)
        recordingPrompt = nil
        // The poll loop retries transient failures quietly, without asking again.
        Task { await sendPendingDeclines() }
    }

    private func sendPendingDeclines() async {
        for id in pendingDeclines {
            do {
                let _: ActionResult = try await client.request("playback/conflict/decline", method: "POST",
                    body: DeclineBody(scheduleId: id))
                pendingDeclines.remove(id)
                coordinationWarning = nil
            } catch {
                if !ended { coordinationWarning = "Your choice isn’t confirmed with the server yet. Trying again…" }
            }
        }
    }

    private func startConflictPolling() {
        guard conflictTask == nil else { return }
        conflictTask = Task {
            while !Task.isCancelled && !ended {
                guard sceneActive else {
                    do { try await Task.sleep(for: conflictInterval) } catch { return }
                    continue
                }
                updateLiveEdge()
                refreshMetadata()
                await sendPendingDeclines()
                do {
                    let prompt: RecordingPrompt? = try await client.request("playback/conflict")
                    guard !ended, !Task.isCancelled else { return }
                    if pendingDeclines.isEmpty { coordinationWarning = nil }
                    if let current = recordingPrompt, current.programEnd <= Date().timeIntervalSince1970 * 1000 {
                        recordingPrompt = nil
                    }
                    if let prompt, prompt.programEnd > Date().timeIntervalSince1970 * 1000,
                       !seenPrompts.contains(prompt.id), recordingPrompt == nil {
                        seenPrompts.insert(prompt.id)
                        recordingPrompt = prompt
                    } else if prompt == nil || recordingPrompt?.id != prompt?.id {
                        recordingPrompt = nil
                    }
                } catch {
                    if Task.isCancelled || ended { return }
                    if error as? PigTVError == .http(404) { return } // older server
                    // Look review: a failed poll says nothing over the picture; the next one asks again.
                }
                do { try await Task.sleep(for: conflictInterval) }
                catch { return }
            }
        }
    }

    package func stop() async -> String? {
        if let stopTask { return await stopTask.value }
        ended = true
        stopping = true
        #if os(iOS)
        interruptions?.stop()
        #endif
        clearItem()
        #if os(tvOS)
        // #35: leaving the player gives the TV back its default mode; a channel that handed its mode to the next one
        // changes nothing.
        TVDisplayModeHold.shared.ended(id)
        if let modeSwitchObserver { NotificationCenter.default.removeObserver(modeSwitchObserver) }
        modeSwitchObserver = nil
        #endif
        let task = Task<String?, Never> {
            await resolveTask?.value
            // 1.12.0 Codex V1 (R2 #6): a play closed or replaced before its start took over the play it replaced waits for
            // that play's stop here; a session it could not release becomes this play's, released again below, and a
            // failure is this stop's answer (the next play's prerequisite), never a success.
            if let old = replaced {
                replaced = nil
                if await old.stop() != nil { adoptUnreleased(from: old) }
            }
            await PlayerAudioSession.shared.letGo(by: id)
            if let sessionID {
                do { try await client.release(sessionID) }
                catch PigTVError.http(404) { /* session already expired */ }
                catch {
                    releaseFailed = true
                    return "Playback stopped on this device, but the server did not confirm releasing its stream. Check PigTV before starting another stream."
                }
                self.sessionID = nil
            }
            return nil
        }
        stopTask = task
        return await task.value
    }
}
