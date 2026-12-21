import Foundation

// 1.5.0 (recording actions, Mark 13 Dec 2026; board RFinal): the words and choices of a recording's actions, pure and
// Foundation only (tests `RecordingActionsTests`). Rules: the buttons of a group are one width (`PigOneWidthRow`), words
// only, never an icon; the verb is Watch everywhere; Watched toggles to Unwatched.

nonisolated enum RecordingActions {
    /// The one verb of a recording that can play (the Recordings banner, the Recording page).
    static let watch = "Watch"
    /// While it is still being made (C-L, #17).
    static let watchFromStart = "Watch from start"

    /// What Watch does: a recording partly watched asks first (the R4 card: Resume at the position, or Start again);
    /// one not started, or watched, plays from its start at once.
    enum Start: Equatable, Sendable {
        case fromStart
        case ask(position: Double)
    }

    /// Codex round 1 (medium): asked from the saved position and the watched flag, as the player's own question was (more
    /// than 10 s in, not watched), not from the progress bar, which needs a length; with a length, not inside its last
    /// 30 s.
    static func start(_ item: Recording, progress: RecordingProgress) -> Start {
        guard !progress.watched, let position = item.position_sec,
              RecordingResume.prompt(position: position, watched: false) != nil else { return .fromStart }
        if let duration = item.duration_sec, duration > 0, position >= duration - 30 { return .fromStart }
        return .ask(position: position)
    }

    /// The Watched toggle's words: Watched marks it watched; once watched it reads Unwatched, which clears it.
    static func watchedTitle(watched: Bool) -> String { watched ? "Unwatched" : "Watched" }
    /// 1.6.2 (item 28): every title a button can show in place of `title` (itself included): a one-width row is sized
    /// from the longest, so pressing Watched (it then reads Unwatched) never resizes the buttons.
    static func sameWidthTitles(_ title: String) -> [String] {
        let toggle = [watchedTitle(watched: false), watchedTitle(watched: true)]
        return toggle.contains(title) ? toggle : [title]
    }
    /// VoiceOver: what the toggle does.
    static func watchedLabel(watched: Bool) -> String { watched ? "Mark as not watched" : "Mark as watched" }

    /// What the toggle sends (`PUT recordings/:id/position`): the position kept (the server needs one), and the flag
    /// forced. 1.6.2 (item 27, Mark): Unwatched puts it back at the start (position 0), so Watch plays from the start
    /// with no Resume / Start again ask; Watched keeps the position.
    static func toggleBody(_ item: Recording, progress: RecordingProgress) -> RecordingWatchedBody {
        let position = item.position_sec.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
        return RecordingWatchedBody(position_sec: progress.watched ? 0 : position, watched: !progress.watched)
    }

    /// The recording as the list has it once the toggle has been taken (shown at once, before the list is read again):
    /// marked unwatched, it is back at the start (item 27), whatever position the body carried.
    static func toggled(_ item: Recording, to body: RecordingWatchedBody) -> Recording {
        var copy = item
        copy.watched = body.watched
        copy.position_sec = body.watched ? body.position_sec : 0
        return copy
    }

    /// R4: the card's Resume line, the position at its trailing end ("41:20").
    static func resumeClock(_ position: Double) -> String { RecordingResume.clock(position) }
    static let resume = "Resume"
    static let startAgain = "Start again"
}

/// The Watched toggle's body (server 0207 takes `watched` beside the position).
nonisolated struct RecordingWatchedBody: Codable, Equatable, Sendable {
    var position_sec: Double
    var watched: Bool
}

/// Server 1046 (`recordingWatchedFlag`): the flag alone; the server keeps the position it has.
nonisolated struct RecordingWatchedFlagBody: Codable, Equatable, Sendable {
    var watched: Bool
}

/// R6 (Q3 B): Programme details' actions, one width, words only: Watch live while it is on, then Record (Record options
/// once it is set to record, opening the same record pop-up). Record series is gone (the pop-up's every new episode /
/// every episode does it) and so is Favourite (the channel's: on the channel page).
nonisolated enum ProgrammeActions {
    enum Record: Equatable, Sendable { case record, options, cancelling, nothing }

    static let watchLive = "Watch live"
    static let record = "Record"
    static let recordOptions = "Record options"

    static func titles(live: Bool, record: Record) -> [String] {
        var out: [String] = []
        if live { out.append(watchLive) }
        switch record {
        case .record: out.append(Self.record)
        case .options: out.append(recordOptions)
        case .cancelling: out.append(PageWords.cancelling)
        case .nothing: break
        }
        return out
    }
}
