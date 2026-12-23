import Foundation

/// How dark the players' glass is made under it, so words read over a bright picture (look review, 22 Dec 2026: white
/// titles measured 3.48:1 and the red clock 1.21:1). The layout and the round icon buttons are as approved. The review's
/// picture was a harsh test pattern: tune these on real footage.
nonisolated package enum PlayerPlate {
    /// The info card, the lists and the switcher's open row.
    package static let panel = trial("PIGTV_TRIAL_PANEL", 0.72)
    /// A small pill over the picture.
    package static let pill = trial("PIGTV_TRIAL_PILL", 0.6)
    private static func trial(_ name: String, _ usual: Double) -> Double {
        ProcessInfo.processInfo.environment[name].flatMap(Double.init) ?? usual
    }
    /// A row darker than the plate by `dimming` of what is left (the switcher's peeks, the Quality list).
    package static func panel(dimming: Double) -> Double { panel + (1 - panel) * min(1, max(0, dimming)) }
}
