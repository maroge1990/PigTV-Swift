import Foundation

/// How dark the players' glass is made under it, so words read over a bright picture (look review, 22 Dec 2026). The layout
/// and the round icon buttons are as approved. The strengths are Mark's pick of 24 Dec 2026, seen over snow, a bright match
/// and an evening match (PlayerGlass board): dark enough that the red clock reads over snow, light enough to stay glass.
nonisolated package enum PlayerPlate {
    /// The info card, the lists and the switcher's open row.
    package static let panel = 0.45
    /// A small pill over the picture. Darker than the panel: clear glass adds no dark of its own, regular glass does.
    package static let pill = 0.55
    /// A row darker than the plate by `dimming` of what is left (the switcher's peeks, the Quality list).
    package static func panel(dimming: Double) -> Double { panel + (1 - panel) * min(1, max(0, dimming)) }
}
