import Foundation
import OSLog
import SwiftUI
import PigBase

/// Audit R11: predictive channel warming, client side. When the server's
/// admin turned "Warm the next channel" on (`warmingEnabled`), the player asks it to start the stream of the channel
/// its remote's up/down or "Last channel" is likely to go to next, so that
/// play's resolve adopts a stream that is already running. Browsing and focus
/// never warm anything. The owner chose a cautious policy:
///
/// - one warm channel at a time (a new target replaces, and cancels, the old);
/// - only while the app is active and no real play is mid-start;
/// - a target must hold for `dwell` first, so a quick run of switches sends nothing;
/// - while watching, the likely channel is re-requested every `refresh`
///   (the server's warm stream lives 90 s from its last request);
/// - fire-and-forget: no errors shown, no retry, failure is a debug log line.
///
/// Callers only report *what is likely* (`setPlayerTarget`)
/// and the app's state (`setActive`, `beginStart`, ...); this type owns the
/// single in-flight task and the policy. The clock and the request are
/// injected so the policy is testable without waiting.
package struct WarmTarget: Equatable, Sendable {
    package let sourceId: Int
    package let channelId: String
    /// The channel's durable key, for the audio-encode memory resolve also reads.
    package let identityKey: String
    /// The channel's own identity, as its resolve names it (#646).
    package var stableId: String? = nil
}

/// Where a playing channel is in a list the player steps through.
package enum PlayerChannels {
    /// Its own listing, else (#646: the list was read since, in another order) the channel itself wherever it is now.
    package static func index(of channel: Channel, in list: [Channel]) -> Int? {
        list.firstIndex { $0.isSameListing(as: channel) } ?? list.firstIndex { $0.isSame(as: channel) }
    }

    /// Whether the row at `index` is the one that `channel`, playing, is marked on: one row, wherever the channel is now.
    package static func isPlaying(_ index: Int, in list: [Channel], playing channel: Channel) -> Bool {
        list.indices.contains(index) && list[index].isSame(as: channel)
            && (list[index].id == channel.id || Self.index(of: channel, in: list) == index)
    }
}

extension Channel {
    package var warmTarget: WarmTarget { WarmTarget(sourceId: sourceId, channelId: rawID, identityKey: identityKey, stableId: stableId) }
}

@MainActor
final package class ChannelWarmer {
    package typealias Sleep = @Sendable (Duration) async throws -> Void
    /// Sends one warm request; true when the server warmed it (a 200).
    package typealias Send = @MainActor (WarmTarget) async -> Bool

    package static let defaultDwell: Duration = .milliseconds(1500)
    package static let defaultRefresh: Duration = .seconds(60)
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PigTV", category: "Warming")

    private let dwell: Duration
    private let refresh: Duration
    private let sleep: Sleep
    private let send: Send

    /// The server supports warming and its admin turned it on.
    private(set) package var enabled = false
    /// The scene is active (not inactive or backgrounded).
    private(set) package var active = true
    /// The player is on screen: only then is anything warmed.
    private(set) package var playerOpen = false
    private var starting = Set<UUID>()
    private var playerTarget: WarmTarget?

    /// What the running task is for (nil: nothing scheduled).
    private(set) package var scheduled: WarmTarget?
    private var task: Task<Void, Never>?

    package init(dwell: Duration = ChannelWarmer.defaultDwell, refresh: Duration = ChannelWarmer.defaultRefresh,
         sleep: @escaping Sleep = { try await Task.sleep(for: $0) }, send: @escaping Send) {
        self.dwell = dwell
        self.refresh = refresh
        self.sleep = sleep
        self.send = send
    }

    /// A real play is resolving (a started play or a channel change).
    package var isStarting: Bool { !starting.isEmpty }

    private var eligible: Bool { enabled && active && !isStarting }
    private var wanted: WarmTarget? { playerOpen ? playerTarget : nil }

    // MARK: Inputs

    package func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        if !value { playerTarget = nil }
        reconcile()
    }

    /// Backgrounding cancels everything and forgets the target: warming never
    /// starts again by itself.
    package func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        if !value { playerTarget = nil }
        reconcile()
    }

    /// The player opened (or changed channel); `target` is the channel the
    /// remote's up/down or "Last channel" is most likely to go to.
    package func setPlayerTarget(_ target: WarmTarget?) {
        playerOpen = true
        playerTarget = target
        reconcile()
    }

    package func playerClosed() {
        playerOpen = false
        playerTarget = nil
        starting.removeAll()
        reconcile()
    }

    /// A real play started resolving. Cancels any warm request at once: a warm
    /// must never get in a real play's way. `endStart` (or `playerClosed`) lifts it.
    package func beginStart(_ id: UUID) {
        starting.insert(id)
        reconcile()
    }

    package func endStart(_ id: UUID) {
        guard starting.remove(id) != nil else { return }
        reconcile()
    }

    // MARK: Policy

    /// Brings the single task in line with the inputs. Unchanged target,
    /// unchanged task: callers may repeat themselves freely.
    private func reconcile() {
        let want = eligible ? wanted : nil
        if want == scheduled, task != nil || want == nil { return }
        task?.cancel()
        task = nil
        scheduled = want
        guard let want else { return }
        task = Task { [weak self] in await self?.run(want) }
    }

    private func run(_ target: WarmTarget) async {
        do {
            try await sleep(dwell)
            while !Task.isCancelled {
                // Re-checked after every wait: the inputs may have moved on
                // in a way that cancel() has not reached yet.
                guard eligible, wanted == target else { return }
                let warmed = await send(target)
                guard warmed, !Task.isCancelled else {
                    if !warmed { Self.log.debug("warm: not warmed (nothing free, off, or failed)") }
                    return
                }
                try await sleep(refresh)
            }
        } catch {
            // Cancelled while waiting: superseded, backgrounded or a play began.
        }
    }

    // MARK: The player's choice

    /// The channel the player's remote is most likely to go to: the previous
    /// channel when the viewer has just switched (they often flip back),
    /// otherwise the next one up, as `AppModel.zap(1)` would pick it.
    package static func likelyNext(current: Channel, previous: Channel?, justSwitched: Bool, list: [Channel]) -> Channel? {
        if justSwitched, let previous, !previous.isSame(as: current) { return previous }
        guard !list.isEmpty else { return nil }
        let index = PlayerChannels.index(of: current, in: list) ?? -1
        let next = list[(index + 1) % list.count]
        return next.isSame(as: current) ? nil : next
    }
}
