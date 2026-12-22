import Foundation
import PigBase

/// Server 1046 (`recordingWatchedFlag`): the flag alone; the server keeps the position it has.
nonisolated package struct RecordingWatchedFlagBody: Codable, Equatable, Sendable {
    package var watched: Bool

    package init(watched: Bool) {
        self.watched = watched
    }
}

/// R6 (Q3 B): Programme details' actions, one width, words only: Watch live while it is on, then Record (Record options
/// once it is set to record, opening the same record pop-up). Record series is gone (the pop-up's every new episode /
/// every episode does it) and so is Favourite (the channel's: on the channel page).
nonisolated package enum ProgrammeActions {
    package enum Record: Equatable, Sendable { case record, options, cancelling, nothing }

    package static let watchLive = "Watch live"
    package static let record = "Record"
    package static let recordOptions = "Record options"

    package static func titles(live: Bool, record: Record) -> [String] {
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
