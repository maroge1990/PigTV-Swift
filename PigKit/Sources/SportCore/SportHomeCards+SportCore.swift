import SwiftUI
import PigBase

/// #448 items 8/18 (1.20.1, Board E2, Mark 20 Dec 2026): what a Sport home card says at the top right. Live: the red dot
/// and red status (the rose dot or ring before them when it records); to come: the day in grey and the time in bold, the
/// rose ring before them when it will record (in the right group, so it never moves the left label); a recording: its
/// total length.
nonisolated package enum SportHomeCorner: Equatable, Sendable {
    case live(status: String, mark: PigRecordingState?)
    case upcoming(day: String, time: String, mark: PigRecordingState?)
    case length(String?)
    /// A missed or failed recording's amber word; the card takes the warning tint (#416).
    case problem(String)
}
