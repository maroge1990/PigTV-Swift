import Foundation

// 1.11.1 (items 13-14, POPUP-MOTION-SPEC option B "Fade and grow", S16): how every centred pop-up on the iPad comes and
// goes, pure. The backdrop (the real page blurred 6 pt under a 15 % media-canvas scrim, no frost) opens over 200 ms and
// closes over 180 ms, both ease-out. The card is opaque 150 ms in (ease-out) and fades out over 180 ms; it grows from
// 94 % (97 % for the wide 960 pt card, `PadCardWidth.wide`) on a spring with no visible overshoot (response 0.30 s,
// damping 0.86) and shrinks to 97 % over the 180 ms close, about its own centre. Reduce Motion: a fade only (no scale),
// 200 ms in, 150 ms out; the blur and dim stay. Reduce Transparency: no blur, the solid fallback dim, the same timings.
// The SwiftUI animations are built from these in `PigMotion` (`popUp`). If animating the blur radius drops frames on an
// older iPad, the fallback is a pre-blurred snapshot of the page cross-faded in (not built).

nonisolated enum PigPopUpMotion {
    /// The page's blur when a pop-up is up (S16).
    static let blurRadius: Double = 6
    /// The scrim over the blurred page: `pigMediaCanvas` at 15 %.
    static let dimOpacity: Double = 0.15
    /// Reduce Transparency: no blur, and the same scrim's colour at an opacity that reads as solid (90 %).
    static let solidDimOpacity: Double = 0.9

    /// The backdrop's open and close (seconds, ease-out).
    static let backdropOpenSeconds: Double = 0.2
    static let backdropCloseSeconds: Double = 0.18
    /// The card's fade: opaque by 150 ms; gone over the 180 ms close (ease-out).
    static let fadeInSeconds: Double = 0.15
    static let fadeOutSeconds: Double = 0.18
    /// Reduce Motion's fade (no scale).
    static let reducedFadeInSeconds: Double = 0.2
    static let reducedFadeOutSeconds: Double = 0.15

    /// The card grows from here: 94 %, or 97 % for the widest card.
    static let startScale: Double = 0.94
    static let wideStartScale: Double = 0.97
    /// The close shrinks it to 97 % over 180 ms (ease-out).
    static let closeScale: Double = 0.97
    static let scaleCloseSeconds: Double = 0.18
    /// The grow: a spring with no visible overshoot (6 % of the card's size overshoots by about 0.03 %).
    static let springResponse: Double = 0.30
    static let springDamping: Double = 0.86

    /// Where a pop-up's motion is. `held`: UI tests only (PIGTV_UI_TEST_POPUP_HOLD), the opening stopped that many
    /// milliseconds in, so a screenshot can show it mid-open.
    enum Stage: Equatable, Sendable {
        /// Inserted, not yet drawn open: the start values, set with no animation.
        case before
        case open
        /// Closing (touches reach the page from here).
        case after
        case held(milliseconds: Double)
    }

    /// The curve a change takes, named apart from SwiftUI so it can be tested (`PigMotion.popUp` builds the animation).
    enum Curve: Equatable, Sendable {
        /// At once (the start values, a held frame).
        case instant
        /// Ease-out over the seconds given.
        case decelerate(seconds: Double)
        /// A spring.
        case settle(response: Double, damping: Double)
    }

    /// The start scale for a card of `width` (the widest card grows less: it is already near the screen's width).
    static func startScale(for width: PadCardWidth) -> Double { width == .wide ? wideStartScale : startScale }

    // MARK: Values at each stage

    /// How much of the backdrop shows (the blur's and the scrim's fraction), 0...1.
    static func backdrop(_ stage: Stage) -> Double {
        switch stage {
        case .before, .after: 0
        case .open: 1
        case .held(let ms): decelerate(ms / 1000 / backdropOpenSeconds)
        }
    }

    /// The page's blur radius.
    static func blur(_ stage: Stage, reduceTransparency: Bool) -> Double {
        reduceTransparency ? 0 : blurRadius * backdrop(stage)
    }

    /// The scrim's full opacity: 15 %, or solid under Reduce Transparency (with the same timings).
    static func dim(reduceTransparency: Bool) -> Double {
        reduceTransparency ? solidDimOpacity : dimOpacity
    }

    /// 1.12.0 (item 1, S16 on the Apple TV): what a TV pop-up's cover draws under its card. A cover cannot blur the live
    /// page without a material (the frost Mark ruled out), so the cover draws a capture of the page taken as it opens,
    /// blurred 6 pt under the 15 % scrim. Reduce Transparency: no blur, the solid dim. No capture: the 15 % dim alone
    /// over the page (never the frost).
    enum BackdropLook: Equatable, Sendable {
        /// The page's capture, blurred `blurRadius`, under the `dimOpacity` scrim.
        case blurredCapture
        /// Reduce Transparency: the scrim at `solidDimOpacity`, no blur.
        case solid
        /// No capture: the `dimOpacity` scrim alone.
        case dim
    }

    /// The TV backdrop's look for a capture there or not.
    static func backdropLook(hasCapture: Bool, reduceTransparency: Bool) -> BackdropLook {
        if reduceTransparency { return .solid }
        return hasCapture ? .blurredCapture : .dim
    }

    /// The scale a TV capture is drawn at: one pixel a point is plenty under a 6 pt blur (a quarter of a 4K capture's
    /// memory), and it is released when the cover closes.
    static let captureScale: Double = 1

    /// 1.12.0 (item 3, fade and grow on the Apple TV): what a TV pop-up's cover does when its site's request changes.
    enum CoverStep: Equatable, Sendable {
        case none
        /// Show the request now (nothing is up).
        case open
        /// Play the close; the cover leaves at its end, and a request made meanwhile opens then (never stacked).
        case close
    }

    /// The cover's step for the request on screen (`shown`), the site's request now, and whether a close is playing.
    static func coverStep(shown: AnyHashable?, requested: AnyHashable?, closing: Bool) -> CoverStep {
        guard let shown else { return requested == nil ? .none : .open }
        if requested == shown || closing { return .none }
        return .close
    }

    /// The card's opacity.
    static func cardOpacity(_ stage: Stage, reduceMotion: Bool) -> Double {
        switch stage {
        case .before, .after: 0
        case .open: 1
        case .held(let ms): decelerate(ms / 1000 / (reduceMotion ? reducedFadeInSeconds : fadeInSeconds))
        }
    }

    /// The card's scale about its centre (1 throughout under Reduce Motion).
    static func cardScale(_ stage: Stage, width: PadCardWidth, reduceMotion: Bool) -> Double {
        if reduceMotion { return 1 }
        let start = startScale(for: width)
        switch stage {
        case .before: return start
        case .open: return 1
        case .after: return closeScale
        case .held(let ms): return start + (1 - start) * springProgress(seconds: ms / 1000)
        }
    }

    // MARK: Curves into each stage

    /// The backdrop's curve into `stage` (Reduce Motion keeps it).
    static func backdropCurve(into stage: Stage) -> Curve {
        switch stage {
        case .open: .decelerate(seconds: backdropOpenSeconds)
        case .after: .decelerate(seconds: backdropCloseSeconds)
        case .before, .held: .instant
        }
    }

    /// The card's fade into `stage`.
    static func fadeCurve(into stage: Stage, reduceMotion: Bool) -> Curve {
        switch stage {
        case .open: .decelerate(seconds: reduceMotion ? reducedFadeInSeconds : fadeInSeconds)
        case .after: .decelerate(seconds: reduceMotion ? reducedFadeOutSeconds : fadeOutSeconds)
        case .before, .held: .instant
        }
    }

    /// The card's scale into `stage` (none under Reduce Motion: it does not scale).
    static func scaleCurve(into stage: Stage, reduceMotion: Bool) -> Curve {
        if reduceMotion { return .instant }
        switch stage {
        case .open: return .settle(response: springResponse, damping: springDamping)
        case .after: return .decelerate(seconds: scaleCloseSeconds)
        case .before, .held: return .instant
        }
    }

    /// When a close has finished (the backdrop, the fade and the shrink all end by then): the pop-up leaves the host and
    /// its `onDismiss` runs.
    static func closeSeconds(reduceMotion: Bool) -> Double {
        max(backdropCloseSeconds, reduceMotion ? reducedFadeOutSeconds : max(fadeOutSeconds, scaleCloseSeconds))
    }

    /// When an open has settled (the spring by about its response).
    static func openSeconds(reduceMotion: Bool) -> Double {
        max(backdropOpenSeconds, reduceMotion ? reducedFadeInSeconds : max(fadeInSeconds, springResponse))
    }

    // MARK: The curves themselves (for a held frame)

    /// The ease-out curve (cubic Bézier 0, 0, 0.58, 1, as Core Animation's and SwiftUI's) at `fraction` of its time.
    static func decelerate(_ fraction: Double) -> Double {
        let x = min(1, max(0, fraction))
        if x == 0 || x == 1 { return x }
        // x(s) = 3(1-s)s²·0.58 + s³ rises monotonically: bisect for the s that gives x, then y(s) = 3(1-s)²s·0 + 3(1-s)s² + s³.
        var low = 0.0, high = 1.0, s = x
        for _ in 0..<60 {
            s = (low + high) / 2
            let at = 3 * (1 - s) * s * s * 0.58 + s * s * s
            if at < x { low = s } else { high = s }
        }
        return 3 * (1 - s) * s * s + s * s * s
    }

    /// The spring's progress (0 at the start, 1 at rest) `seconds` in: an underdamped spring from rest, its undamped
    /// period `springResponse`, damped by `springDamping` (SwiftUI's `spring(response:dampingFraction:)`).
    static func springProgress(seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        let natural = 2 * Double.pi / springResponse
        let decay = springDamping * natural
        let damped = natural * (1 - springDamping * springDamping).squareRoot()
        return 1 - exp(-decay * seconds) * (cos(damped * seconds) + decay / damped * sin(damped * seconds))
    }
}
