import SwiftUI

/// A17 (Mark, after #377): the Apple TV Guide's categories are one line under the header that scrolls left and right
/// through every category (`GuideView.categoryStrip`), as the Guide's chips did before round 53. It replaces the header's
/// pills, which wrapped onto two rows with the rest behind a More menu (499, 500). The strip's sizes and where it puts the
/// chosen category, pure.
nonisolated enum GuideCategoryStrip {
    /// Inside the strip's clipped sides, before the first pill and after the last: room for a focused pill's ring (4 pt)
    /// and lift (6 pt), so the end pills are never cut.
    static let edge: CGFloat = 12
    /// How far past its top and bottom the strip draws (it clips only its sides): the focused pill's ring, lift and shadow.
    static let overdraw: CGFloat = 32
    /// The widest a pill draws: a longer name is cut short with an ellipsis (its label stays whole for VoiceOver), so one
    /// server name never fills the screen on its own.
    static let maxPill: CGFloat = 900

    /// A pill's width from its ideal width (`PigRootPillFlow.pillSize`), capped at `maxPill`.
    static func width(ideal: CGFloat) -> CGFloat { min(max(0, ideal), maxPill) }

    /// Where the chosen category is scrolled to: the first at the leading edge, the last at the trailing edge, any other
    /// in the middle (its neighbours in view either side); nil for an id the strip does not hold.
    static func anchor(_ id: String, in ids: [String]) -> UnitPoint? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        if index == 0 { return .leading }
        if index == ids.count - 1 { return .trailing }
        return .center
    }
}
