import SwiftUI
import Combine

nonisolated enum SettingsSportMetrics {
    #if os(tvOS)
    static let tileHeight: CGFloat = 108
    static let rowHeight: CGFloat = 84
    static let numberWidth: CGFloat = 36
    static let delayWidth: CGFloat = 76
    static let badge: CGFloat = 30
    #else
    static let tileHeight: CGFloat = 0
    static let rowHeight: CGFloat = 52
    static let numberWidth: CGFloat = 0
    static let delayWidth: CGFloat = 46
    static let badge: CGFloat = 22
    #endif
}
