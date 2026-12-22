import Foundation
import PigBase

// 1.8.0 (iPad parity, B5) and 1.11.1 (RESPACE R2): the iPad Sport home banner's numbers, pure, so the tests (and a Linux
// harness) read them without SwiftUI. The banner is the Apple TV bar scaled, with slim game tiles; `SportFrontBannerMetrics
// .pad` draws from these. The Apple TV and the iPhone keep `SportFrontMetrics`.

/// B5's numbers, pure (the tests).
nonisolated package enum SportBannerPad {
    /// 1.11.1 (R2.1): the bar under the head, 88 high (was 56).
    package static let barHeight: CGFloat = 88
    /// The title: 30 pt on the 13-inch, 26 on the 11-inch.
    package static func title(_ size: PadMetrics.Size) -> CGFloat { size == .large ? PigPadType.title : PigPadType.titleSmall }

    /// 1.11.1 (R2.5): a window narrower than this (the 11-inch upright) takes the narrow ladder and open tile, and its bar
    /// one past game fewer.
    package static let narrowBelow: Double = 900
    package static func narrow(width: Double) -> Bool { width < narrowBelow }

    /// 1.11.1 (R2.2): the ladder column (its highlight) 240 wide, 180 on a narrow window; three rows of 24 (14 pt
    /// semibold); the position column 20.
    package static func ladderWidth(narrow: Bool) -> CGFloat { narrow ? 180 : 240 }
    package static let ladderRow: CGFloat = 24
    package static let ladderPos: CGFloat = 20
    /// R2.2: a row's highlight reaches this far left of the bar's inset, and its words start this far inside it, so the
    /// digits line up with the title's left inset.
    package static let ladderBleed: CGFloat = 6

    /// 1.11.1 (R2.3): the bar's tiles 64 (logos 36), the open tile 280 (200 on a narrow window); a W/L chip's words 5
    /// from its sides (12 pt, nothing above or below).
    package static let tile: CGFloat = 64
    package static let tileLogo: CGFloat = 36
    package static func openTile(narrow: Bool) -> CGFloat { narrow ? 200 : 280 }
    package static let chipPadding: CGFloat = 5

    /// 1.11.1 (R2.6): the head's buttons 44 high (were 36), their bottom 12 above the head's bottom edge.
    package static let buttonHeight: CGFloat = 44
    package static let buttonsAbove: CGFloat = 12
    /// The system prominent (glass) button's room above and below its words at the regular size (36 = 22 + 2 × 7): the
    /// words' line is `buttonHeight` less twice this.
    package static let prominentInset: CGFloat = 7

    /// R2.5: the bar event left out on a narrow window: the oldest finished one, while another finished one stays and it
    /// is not the chosen event (`open`). `finished`: the bar's events in order, true for a finished one.
    package static func droppedPast(finished: [Bool], open: Int?) -> Int? {
        guard finished.filter({ $0 }).count > 1, let oldest = finished.firstIndex(of: true), oldest != open else { return nil }
        return oldest
    }
}

/// 1.11.1 (item 2): on the iPad the banners are a paging scroll that follows the finger and rests on a card. The card it
/// rests on (`key`) becomes the current one: the key to make current, or nil when nothing changes (it rests where it
/// was, or on a card that has gone).
nonisolated package enum SportBannerPaging {
    package static func settled(on key: String?, keys: [String], current: Int) -> String? {
        guard let key, let index = keys.firstIndex(of: key), index != current else { return nil }
        return key
    }
}
