import SwiftUI
import AVKit
import PigBase
import PigState
#if os(iOS)
// iPhone/iPad picture (live and recordings): a bare AVPlayerLayer view (PigTV's
// controls are the only ones on screen). It replaces AVPlayerViewController (build 31) so PigTV's own
// button can start Picture in Picture: AVPlayerViewController has no API for
// that. The PiP controller starts by itself when the app is left (auto-PiP),
// closing the PiP window ends playback (`onClosed`), and expanding it returns
// to this still-presented full-screen player. Apple TV uses CustomPlayerView.
package struct NativePlayer: UIViewRepresentable {
    package let player: AVPlayer
    package var pip: PiPHandle?
    /// The PiP window was closed (not expanded): end the playback.
    package var onClosed: () -> Void = {}

    final package class LayerView: UIView {
        override package static var layerClass: AnyClass { AVPlayerLayer.self }
        package var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    package func makeCoordinator() -> Coordinator { Coordinator(onClosed: onClosed) }

    package func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        context.coordinator.attachPiP(to: view.playerLayer, handle: pip)
        return view
    }

    package func updateUIView(_ view: LayerView, context: Context) {
        context.coordinator.onClosed = onClosed
        context.coordinator.attachPiP(to: view.playerLayer, handle: pip) // early in a launch PiP may not be supported yet
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    package static func dismantleUIView(_ view: LayerView, coordinator: Coordinator) {
        coordinator.controller?.delegate = nil
        coordinator.controller = nil
        PictureInPictureState.shared.set(active: false)
        PictureInPictureState.shared.armed = false
        view.playerLayer.player?.pause()
        view.playerLayer.player = nil
    }

    @MainActor
    final package class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        package var onClosed: () -> Void
        package var controller: AVPictureInPictureController?
        private var restoring = false
        package init(onClosed: @escaping () -> Void) { self.onClosed = onClosed }

        package func attachPiP(to layer: AVPlayerLayer, handle: PiPHandle?) {
            guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
                  let made = AVPictureInPictureController(playerLayer: layer) else { return }
            made.canStartPictureInPictureAutomaticallyFromInline = true
            made.delegate = self
            controller = made
            handle?.controller = made
            PictureInPictureState.shared.armed = true
        }

        package func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
            restoring = false
            PictureInPictureState.shared.set(active: true)
        }

        package func pictureInPictureController(_ controller: AVPictureInPictureController,
                                        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            // The full-screen player was never dismissed, so it is already there.
            restoring = true
            completionHandler(true)
        }

        package func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
            PictureInPictureState.shared.set(active: false)
            if !restoring { onClosed() }
            restoring = false
        }
    }

    package init(player: AVPlayer, pip: PiPHandle? = nil, onClosed: @escaping () -> Void = {}) {
        self.player = player
        self.pip = pip
        self.onClosed = onClosed
    }
}
#endif
