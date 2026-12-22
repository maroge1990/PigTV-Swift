import SwiftUI
import AVKit

/// The next automatic retry of the Offline screen (pure, `OfflineRetryTests`): every 20 seconds from the last attempt.
nonisolated package enum RetryCountdown {
    package static let period: TimeInterval = 20
    /// The ring advances once a second (its clock, not a transition).
    package static let tick: TimeInterval = 1

    /// Whole seconds until the next attempt (20 … 0).
    package static func remaining(from start: Date, now: Date) -> Int {
        let left = period - now.timeIntervalSince(start)
        return max(0, Int(left.rounded(.up)))
    }

    /// How much of the ring is still drawn: 1 at the attempt, 0 when the next one is due.
    package static func fraction(from start: Date, now: Date) -> Double {
        min(1, max(0, (period - now.timeIntervalSince(start)) / period))
    }

    package static func text(_ seconds: Int) -> String { "Trying again in \(seconds) second\(seconds == 1 ? "" : "s")" }
}

/// The pig mark inside the retry ring: the pink arc is the time left before the next attempt. The Offline screen draws it
/// at its own size (the defaults); a page that failed to load draws the same ring smaller (`PigErrorState`, #280).
package struct RetryRing: View {
    package let fraction: Double
    package var ring: CGFloat = OfflineMetrics.ring
    package var ringWidth: CGFloat = OfflineMetrics.ringWidth
    package var mark: CGFloat = OfflineMetrics.mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package var body: some View {
        ZStack {
            Circle().stroke(Color.pigBorder, lineWidth: ringWidth)
            Circle().trim(from: 0, to: fraction)
                .stroke(Color.pigAccent, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: RetryCountdown.tick), value: fraction) // motion: the countdown's clock, not a transition
            PigBrandMark(width: mark, height: mark * 797 / 1000)
        }
        .frame(width: ring, height: ring)
        .accessibilityHidden(true)
    }

    package init(
        fraction: Double,
        ring: CGFloat = OfflineMetrics.ring,
        ringWidth: CGFloat = OfflineMetrics.ringWidth,
        mark: CGFloat = OfflineMetrics.mark
    ) {
        self.fraction = fraction
        self.ring = ring
        self.ringWidth = ringWidth
        self.mark = mark
    }
}

nonisolated package enum OfflineMetrics {
    #if os(tvOS)
    package static let ring: CGFloat = 300
    package static let ringWidth: CGFloat = 10
    package static let mark: CGFloat = 180
    package static let spacing: CGFloat = PigSpacing.l
    package static let messageWidth: CGFloat = 1100
    package static let actionsGap: CGFloat = 16
    package static let padding: CGFloat = 96
    #else
    package static var ring: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 180 : 220 }
    package static var ringWidth: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 7 : 8 }
    package static var mark: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 96 : 120 }
    package static let spacing: CGFloat = PigSpacing.l
    package static let messageWidth: CGFloat = 560
    package static let actionsGap: CGFloat = 8
    package static let padding: CGFloat = 24
    #endif
}
