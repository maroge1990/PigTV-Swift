#if os(iOS)
import AVFoundation
import PigBase
import UIKit

/// PigTV #627: tells a player's owner when to play on after a phone call or Siri (`PlaybackInterruption` holds the rule).
@MainActor
final package class InterruptionWatch {
    private var rule = PlaybackInterruption()
    private var observers: [NSObjectProtocol] = []

    /// `resume`: play again (the audio session has to be asked for first). `onScreen`: tests answer for the app.
    package init(_ player: AVPlayer, onScreen: @escaping @MainActor () -> Bool = InterruptionWatch.appOnScreen,
                 resume: @escaping @MainActor () -> Void) {
        let center = NotificationCenter.default
        let reasonKey = AVPlayer.rateDidChangeReasonKey
        observers = [
            center.addObserver(forName: AVPlayer.rateDidChangeNotification, object: player, queue: .main) { @Sendable [weak self] note in
                let reason = note.userInfo?[reasonKey]
                let interrupted = (reason as? AVPlayer.RateDidChangeReason) == .audioSessionInterrupted
                    || (reason as? String) == AVPlayer.RateDidChangeReason.audioSessionInterrupted.rawValue
                MainActor.assumeIsolated {
                    if interrupted { self?.rule.stopped() } else { self?.rule.changed() }
                }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { @Sendable [weak self, weak player] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                MainActor.assumeIsolated {
                    guard let self, let player else { return }
                    switch type {
                    case .began: self.rule.began(playing: player.rate != 0)
                    case .ended: if self.rule.ended(mayResume: options.contains(.shouldResume), onScreen: onScreen()) { resume() }
                    default: break
                    }
                }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { @Sendable [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.rule.cameOnScreen() == true { resume() }
                }
            },
        ]
    }

    package static func appOnScreen() -> Bool {
        UIApplication.shared.applicationState != .background || PictureInPictureState.shared.active
    }

    /// The play is over.
    package func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }
}
#endif
