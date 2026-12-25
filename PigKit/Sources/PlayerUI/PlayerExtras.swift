import PigBase
import PigState
import PlayerCore
import SportCore
#if os(iOS)
import SwiftUI
import AVFoundation

// What the iPad's and the iPhone's players (PadPlayerChrome.swift, PlayerPhone.swift) share beside their card: a control's
// fill, its press, the hold that keeps the controls up under a finger, and the scrub bar.

/// Rule 33 (D-85): the touch player's controls are a translucent white fill (18% at rest, 20% prominent) over the dark
/// panel, never outlined.
nonisolated enum PlayerButtonFill {
    static let restOpacity: Double = 0.18
    static let prominentOpacity: Double = 0.2
    @MainActor static var rest: Color { Color.pigMediaText.opacity(restOpacity) }
    @MainActor static var prominent: Color { Color.pigMediaText.opacity(prominentOpacity) }
}

/// The touch players' press look. Codex review of 406: it also tells the player's `PlayerControlHold` while a finger is
/// down on the control, so the idle timer never hides a control from under a press.
struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlayerPressLabel(configuration: configuration)
    }
}

private struct PlayerPressLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.playerControlHold) private var hold
    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in hold?.set(pressed) }
            .onDisappear { if configuration.isPressed { hold?.set(false) } }
    }
}

/// Codex review of 406: the controls a finger is on (a player button from touch-down to release or cancel, the scrub
/// bar while dragging). The touch players' idle timers do not hide the controls while it is held, and count the idle
/// time from its release.
@MainActor final package class PlayerControlHold {
    private var pressed = 0
    private(set) package var releasedAt: Date?
    package var held: Bool { pressed > 0 }

    package func set(_ down: Bool, now: Date = Date()) {
        if down { pressed += 1; return }
        guard pressed > 0 else { return }
        pressed -= 1
        if pressed == 0 { releasedAt = now }
    }

    /// The later of `input` and the last release.
    package func lastInput(_ input: Date) -> Date { max(input, releasedAt ?? .distantPast) }

    package init() {}
}

private struct PlayerControlHoldKey: EnvironmentKey {
    static let defaultValue: PlayerControlHold? = nil
}

extension EnvironmentValues {
    /// The touch player's `PlayerControlHold` (nil outside one).
    package var playerControlHold: PlayerControlHold? {
        get { self[PlayerControlHoldKey.self] }
        set { self[PlayerControlHoldKey.self] = newValue }
    }
}

/// The draggable scrub bar: a 44 pt tall touch area around a 6 pt track.
/// `changed` follows the finger; `ended` seeks. VoiceOver adjusts by 15 s.
struct TouchScrubBar: View {
    let fraction: Double
    let changed: (Double) -> Void
    let ended: (Double) -> Void
    let skip: (Double) -> Void
    /// 1.10.0 (Codex): the drag let go or was cancelled; the iPad clears its preview (a cancel never seeks).
    var released: (() -> Void)? = nil
    /// Codex review of 406: a drag in progress (reset by SwiftUI on a cancel too) holds the controls up.
    @GestureState private var dragging = false
    @Environment(\.playerControlHold) private var hold
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knob: CGFloat = 22
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.3)).frame(height: 6)
                Capsule().fill(Color.pigMediaAccent).frame(width: max(0, width * fraction), height: 6)
                Circle().fill(Color.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.4), radius: 3)
                    .offset(x: min(max(0, width * fraction - knob / 2), max(0, width - knob)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { changed(PlayerSeekWindow.fraction(forX: $0.location.x, width: width)) }
                .onEnded { ended(PlayerSeekWindow.fraction(forX: $0.location.x, width: width)) })
        }
        .frame(height: 44)
        .onChange(of: dragging) { _, down in hold?.set(down); if !down { released?() } }
        // A bar taken away mid-drag never says it let go: what the drag showed goes with it.
        .onDisappear {
            if dragging { hold?.set(false) }
            released?()
        }
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            skip(direction == .increment ? 15 : -15)
        }
        .accessibilityIdentifier("player.scrub")
    }
}
#endif
