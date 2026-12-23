import SwiftUI
import PigBase
import PigState
import SportCore

/// D-44: an iPhone (compact width) lists what is on now when upright and
/// becomes the grid when turned sideways (compact height), every model alike;
/// the iPad and the Apple TV always show the grid.
nonisolated enum GuideLayout {
    static func usesOnNowList(compactWidth: Bool, compactHeight: Bool) -> Bool {
        compactWidth && !compactHeight
    }
}
