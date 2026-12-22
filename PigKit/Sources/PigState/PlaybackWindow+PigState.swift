import SwiftUI
import Combine
#if os(iOS)
import AVKit

/// Whether a Picture in Picture window is up (or about to be), so leaving the
/// app does not end the playback behind it.
@MainActor
final class PictureInPictureState {
    static let shared = PictureInPictureState()
    private(set) var active = false
    /// Auto-PiP is armed while a player is on screen and playing video.
    var armed = false
    func set(active: Bool) { self.active = active }
}
#endif
