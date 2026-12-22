import SwiftUI
import Combine
import PigBase
#if os(iOS)
import AVKit

/// Whether a Picture in Picture window is up (or about to be), so leaving the
/// app does not end the playback behind it.
@MainActor
final package class PictureInPictureState {
    package static let shared = PictureInPictureState()
    private(set) package var active = false
    /// Auto-PiP is armed while a player is on screen and playing video.
    package var armed = false
    package func set(active: Bool) { self.active = active }
}
#endif
