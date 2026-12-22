import PigBase
import PlayerCore
#if os(tvOS)
import SwiftUI
import UIKit

/// SPEC §4 (P-D6, #378): the presses SwiftUI's commands cannot tell apart, read in UIKit under the player. A click of
/// Left/Right (a tap of the arrow press, on release), Left/Right held past `PlayerTransport.holdDelay`, and a swipe on the
/// touch surface (an indirect pan, only while `panEnabled`). The recognisers sit on the window, so they see the presses
/// that reach the player's full-screen Button (the focused view) without taking focus; none cancels the press, so
/// SwiftUI's `onMoveCommand` still runs and the player ignores Left/Right there while the transport owns them.
/// Device check: the simulator cannot hold an arrow or swipe the touch surface.
struct PlayerRemoteInput: UIViewRepresentable {
    /// The transport has the remote: the player's Button is focused and nothing open takes Left/Right. The recognisers
    /// sit on the window, so without this a press meant for something else (the tuning card's Close player, a cover over
    /// the player, a card's cursor) would reach the transport. Codex round 2: read when a press is received, and a press
    /// under way is cancelled when it turns off, so no press can start on one side of a focus or card change and act on
    /// the other.
    var enabled: Bool
    /// Swipes scrub (paused, nothing else open).
    var panEnabled: Bool
    let click: @MainActor (_ forward: Bool) -> Void
    let hold: @MainActor (_ forward: Bool) -> Void
    /// The swipe moved `dx` points since the last call, at `velocity` points a second. `fresh`: none of this swipe's
    /// movements has been taken yet. Returns whether this one was (it scrubs).
    let pan: @MainActor (_ dx: Double, _ velocity: Double, _ fresh: Bool) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> InputView {
        let view = InputView(coordinator: context.coordinator)
        view.isUserInteractionEnabled = false
        update(context.coordinator, view: view)
        return view
    }

    func updateUIView(_ view: InputView, context: Context) { update(context.coordinator, view: view) }

    static func dismantleUIView(_ view: InputView, coordinator: Coordinator) { view.detach() }

    private func update(_ coordinator: Coordinator, view: InputView) {
        if coordinator.enabled, !enabled { view.cancelPresses() }
        coordinator.enabled = enabled
        coordinator.panEnabled = panEnabled
        coordinator.click = click
        coordinator.hold = hold
        coordinator.pan = pan
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = false
        var panEnabled = false
        var click: (Bool) -> Void = { _ in }
        var hold: (Bool) -> Void = { _ in }
        var pan: (Double, Double, Bool) -> Bool = { _, _, _ in false }
        private var fresh = false

        @objc func tapLeft(_ recognizer: UITapGestureRecognizer) { if enabled, recognizer.state == .ended { click(false) } }
        @objc func tapRight(_ recognizer: UITapGestureRecognizer) { if enabled, recognizer.state == .ended { click(true) } }
        @objc func holdLeft(_ recognizer: UILongPressGestureRecognizer) { if enabled, recognizer.state == .began { hold(false) } }
        @objc func holdRight(_ recognizer: UILongPressGestureRecognizer) { if enabled, recognizer.state == .began { hold(true) } }

        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .began { fresh = true }
            guard enabled, panEnabled, let view = recognizer.view else { return }
            switch recognizer.state {
            case .began, .changed:
                let dx = Double(recognizer.translation(in: view).x)
                let velocity = Double(recognizer.velocity(in: view).x)
                recognizer.setTranslation(.zero, in: view)
                if dx != 0, pan(dx, velocity, fresh) { fresh = false }
            default:
                break
            }
        }

        /// A swipe scrubs only while enabled, and only a sideways one (Up/Down keep their own meaning).
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            guard enabled, panEnabled, let view = pan.view else { return false }
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) >= abs(velocity.y)
        }

        /// A press is taken only while the transport has the remote when it goes down.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool { enabled }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    /// Adds the recognisers to its window while it is in one, and takes them away when it leaves.
    final class InputView: UIView {
        private let recognizers: [UIGestureRecognizer]
        private weak var attached: UIWindow?

        init(coordinator: Coordinator) {
            func presses(_ type: UIPress.PressType) -> [NSNumber] { [NSNumber(value: type.rawValue)] }
            let holdLeft = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.holdLeft(_:)))
            let holdRight = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.holdRight(_:)))
            let tapLeft = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapLeft(_:)))
            let tapRight = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapRight(_:)))
            for (recognizer, type) in [(holdLeft, UIPress.PressType.leftArrow), (holdRight, .rightArrow)] {
                recognizer.allowedPressTypes = presses(type)
                recognizer.allowedTouchTypes = []
                recognizer.minimumPressDuration = PlayerTransport.holdDelay
            }
            for (recognizer, type) in [(tapLeft, UIPress.PressType.leftArrow), (tapRight, .rightArrow)] {
                recognizer.allowedPressTypes = presses(type)
                recognizer.allowedTouchTypes = []
            }
            tapLeft.require(toFail: holdLeft)
            tapRight.require(toFail: holdRight)
            let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
            pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
            pan.allowedPressTypes = []
            pan.delegate = coordinator
            recognizers = [holdLeft, holdRight, tapLeft, tapRight, pan]
            for recognizer in recognizers {
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
                if recognizer !== pan { recognizer.delegate = coordinator }
            }
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, window !== attached else { return }
            detach()
            for recognizer in recognizers { window.addGestureRecognizer(recognizer) }
            attached = window
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil { detach() }
            super.willMove(toWindow: newWindow)
        }

        /// Ends the presses and swipe under way (a recogniser turned off and on again is cancelled and reset).
        func cancelPresses() {
            for recognizer in recognizers where recognizer.isEnabled {
                recognizer.isEnabled = false
                recognizer.isEnabled = true
            }
        }

        func detach() {
            guard let window = attached else { return }
            for recognizer in recognizers { window.removeGestureRecognizer(recognizer) }
            attached = nil
        }
    }
}
#endif
