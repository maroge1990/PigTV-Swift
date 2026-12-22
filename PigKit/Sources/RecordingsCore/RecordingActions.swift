import Foundation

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
