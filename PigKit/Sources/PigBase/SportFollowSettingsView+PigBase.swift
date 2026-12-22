import SwiftUI
import Combine

nonisolated package enum SettingsSportMetrics {
    #if os(tvOS)
    package static let tileHeight: CGFloat = 108
    package static let rowHeight: CGFloat = 84
    package static let numberWidth: CGFloat = 36
    package static let delayWidth: CGFloat = 76
    package static let badge: CGFloat = 30
    #else
    package static let tileHeight: CGFloat = 0
    package static let rowHeight: CGFloat = 52
    package static let numberWidth: CGFloat = 0
    package static let delayWidth: CGFloat = 46
    package static let badge: CGFloat = 22
    #endif
}
