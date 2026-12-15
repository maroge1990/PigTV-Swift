import SwiftUI

// Apple's design checklist and brand 1.8 §8, §14, §16 (maroge1990/PigTV#280): two named animations, in this one place,
// instead of the ten hand-picked durations the views used (0.12, 0.15, 0.16, 0.18, 0.2, 0.22, 0.25 s and the system
// default). `standard` is the default: short and smooth, with no bounce (a panel, a fade, chrome showing or hiding, a
// switch). `momentum` is a spring for something that follows a gesture or a scroll (a carousel, a list scrolled to an
// item). Reduce Motion: a change that moves or scales something has no animation, and a slide becomes a fade.
// BrandRulesTests fails on a literal duration or a bare `withAnimation {` outside this file (the splash's brand cycle,
// the television's focus lift and a countdown clock are marked where they are).

nonisolated enum PigMotion {
    /// The standard animation's length, for UIKit animators (the guide grid's scroll).
    static let standardDuration: Double = 0.2
    /// The default: smooth, no bounce.
    static var standard: Animation { .smooth(duration: standardDuration) }
    /// For movement that follows a gesture or a scroll.
    static var momentum: Animation { .spring(duration: 0.35, bounce: 0.15) }
    /// Mark, 9 Dec 2026 (TestFlight 423): something large that moves a whole screen-width (the Sport banners): slow and
    /// smooth, no bounce, so it tracks to its place instead of flicking off screen.
    static var glide: Animation { .smooth(duration: 0.6) }
    /// Build 2 D14 (M4 option A): the rows sliding past a sport being moved in Apple TV Settings › Sport (0.3 s).
    static var reorder: Animation { .smooth(duration: 0.3) }

    /// The Apple TV players' switcher (P-D7, #378): its sections push sideways and its rows move a pitch on this one
    /// curve (0.3 s, ease-out, no bounce). The stack's rise and fall are `playerRise`.
    static let playerDuration: Double = 0.3
    static var player: Animation { .easeOut(duration: playerDuration) }
    /// The switcher's section change: `player`, or the standard fade under Reduce Motion (its transitions are fades
    /// there).
    static func playerStack(reduceMotion: Bool) -> Animation { reduceMotion ? standard : player }

    /// 1.4.3 (item 17, Mark 13 Dec): the stack's rise and fall at about a row's speed. They used `player` (one row step,
    /// one pitch in 0.3 s) to carry the whole stack past the screen's bottom edge, several pitches, so the close read as a
    /// flick. Now the time is a row step's per pitch of the distance, at least one step, at most `playerRiseCap` (as
    /// `glide` for a screen-width move), on an ease-in-out so it neither snaps away nor arrives with a jolt. The open
    /// matches the close.
    static let playerRiseCap: Double = 0.65
    static func playerRiseDuration(distance: CGFloat, pitch: CGFloat) -> Double {
        guard pitch > 0, distance > 0 else { return playerDuration }
        return min(playerRiseCap, max(playerDuration, Double(distance / pitch) * playerDuration))
    }
    /// The rise and fall's time for the stack drawn: a Sport play's (pills, game rows) or live TV's (channel rows).
    static func playerRiseDuration(game: Bool) -> Double {
        playerRiseDuration(distance: PlayerSwitcherLayout.riseDistance(game: game), pitch: PlayerSwitcherLayout.pitch(game: game))
    }
    /// The switcher's open and close: the distance-matched ease-in-out, or the standard fade under Reduce Motion.
    static func playerRise(game: Bool, reduceMotion: Bool) -> Animation {
        reduceMotion ? standard : .easeInOut(duration: playerRiseDuration(game: game))
    }

    /// The stack's arrival and exit: rising from below the screen (`PlayerSwitcherLayout.riseDistance`, the distance its
    /// time is matched to), or a fade under Reduce Motion.
    static func rise(game: Bool, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .offset(y: PlayerSwitcherLayout.riseDistance(game: game))
    }

    /// A section change: Right pushes the old rows out to the left and brings the new ones in from the right; Left mirrors
    /// it. A fade under Reduce Motion.
    static func push(forward: Bool, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading),
                           removal: .move(edge: forward ? .leading : .trailing))
    }

    /// The animation for a change, or none: under Reduce Motion a change that moves or scales has none (a fade keeps
    /// the standard animation, which moves nothing).
    static func animation(moves: Bool, momentum: Bool = false, glide: Bool = false, reduceMotion: Bool) -> Animation? {
        if moves && reduceMotion { return nil }
        if glide { return Self.glide }
        return momentum ? Self.momentum : standard
    }

    /// What a slide in from `edge` becomes: the slide with a fade, or the fade alone under Reduce Motion.
    static func slide(_ edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    /// 1.10.0 (SPEC-1.10.0, Motion): the iPad player's lists rise from their button over 0.25 s (the card, pills and
    /// transport fade in together on `standard`, 0.2 s). Reduce Motion: the standard fade.
    static let padListDuration: Double = 0.25
    static func padList(reduceMotion: Bool) -> Animation {
        reduceMotion ? standard : .easeOut(duration: padListDuration)
    }

    /// A list's arrival: growing up out of its caret (`anchor`, the caret's point at the list's bottom edge), or a fade
    /// under Reduce Motion.
    static func padListRise(anchor: UnitPoint, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .scale(scale: 0.92, anchor: anchor).combined(with: .offset(y: PigSpacing.m)).combined(with: .opacity)
    }

    /// 1.11.1 (items 13-14, POPUP-MOTION-SPEC B "Fade and grow"): an iPad pop-up's curves (`PigPopUpMotion`, pure): the
    /// backdrop's and the fade's ease-out, the grow's spring. `instant`: no animation.
    static func popUp(_ curve: PigPopUpMotion.Curve) -> Animation? {
        switch curve {
        case .instant: nil
        case .decelerate(let seconds): .easeOut(duration: seconds)
        case .settle(let response, let damping): .spring(response: response, dampingFraction: damping)
        }
    }
}

private struct PigAnimationModifier<V: Equatable>: ViewModifier {
    let value: V
    let moves: Bool
    let momentum: Bool
    var glide = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(PigMotion.animation(moves: moves, momentum: momentum, glide: glide, reduceMotion: reduceMotion),
                          value: value)
    }
}

private struct PigSlideModifier: ViewModifier {
    let edge: Edge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(PigMotion.slide(edge, reduceMotion: reduceMotion))
    }
}

extension View {
    /// `.animation(_:value:)` with one of the two named animations. `moves`: the change moves or scales something, so
    /// Reduce Motion turns it off; `momentum`: it follows a gesture or a scroll.
    func pigAnimation<V: Equatable>(value: V, moves: Bool = false, momentum: Bool = false) -> some View {
        modifier(PigAnimationModifier(value: value, moves: moves, momentum: momentum))
    }

    /// The slow glide (`PigMotion.glide`) for a change that moves something a screen-width; none under Reduce Motion.
    func pigGlide<V: Equatable>(value: V) -> some View {
        modifier(PigAnimationModifier(value: value, moves: true, momentum: false, glide: true))
    }

    /// A transition that slides in from `edge` with a fade; the fade alone under Reduce Motion.
    func pigSlide(from edge: Edge) -> some View { modifier(PigSlideModifier(edge: edge)) }
}

/// `withAnimation` with a named animation, or none (`nil` under Reduce Motion for a change that moves).
@MainActor func pigWithAnimation<Result>(moves: Bool = false, momentum: Bool = false, reduceMotion: Bool,
                                         _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(PigMotion.animation(moves: moves, momentum: momentum, reduceMotion: reduceMotion), body)
}

/// Apple's checklist (#280): a plain card or row on touch shows that it is pressed: it dims, and without Reduce Motion
/// settles a little. Before Apple 206 the iPhone's plain cards (Sport, Recordings, Scheduled, On now) gave no sign.
struct PigPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
            .scaleEffect(PigPress.scale(pressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(PigMotion.animation(moves: true, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// The pressed look's values. Pure.
nonisolated enum PigPress {
    static func opacity(pressed: Bool) -> Double { pressed ? 0.6 : 1 }
    static func scale(pressed: Bool, reduceMotion: Bool) -> CGFloat { pressed && !reduceMotion ? 0.98 : 1 }
}

extension View {
    /// A plain card or row: the pressed state on touch; the television keeps `.plain` and its system focus effect.
    @ViewBuilder func pigPressable() -> some View {
        #if os(tvOS)
        buttonStyle(.plain)
        #else
        buttonStyle(PigPressStyle())
        #endif
    }
}
