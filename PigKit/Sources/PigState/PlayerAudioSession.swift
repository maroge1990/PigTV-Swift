import AVFoundation

/// PigTV #616: the app's one audio session, shared by its players. A closed player lets go of it only after its last
/// requests (its place saved, its stream), and another may have started playing by then: the session is given up when the
/// last player that asked for it lets go. One change at a time, off the main thread (both calls can block).
package actor PlayerAudioSession {
    package static let shared = PlayerAudioSession()

    private let activate: @Sendable () throws -> Void
    private let deactivate: @Sendable () -> Void
    private var players: Set<UUID> = []

    /// `activate` and `deactivate`: tests count them.
    package init(activate: @escaping @Sendable () throws -> Void = {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
    }, deactivate: @escaping @Sendable () -> Void = {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }) {
        self.activate = activate
        self.deactivate = deactivate
    }

    /// Before `player` plays, and again after an interruption took the session away.
    package func use(by player: UUID) throws {
        players.insert(player)
        try activate()
    }

    /// `player` has stopped. Nothing for one that never asked.
    package func letGo(by player: UUID) {
        guard players.remove(player) != nil, players.isEmpty else { return }
        deactivate()
    }
}
