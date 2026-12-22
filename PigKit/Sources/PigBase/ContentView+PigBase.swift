import SwiftUI
import AVKit

/// The next automatic retry of the Offline screen (pure, `OfflineRetryTests`): every 20 seconds from the last attempt.
nonisolated enum RetryCountdown {
    static let period: TimeInterval = 20
    /// The ring advances once a second (its clock, not a transition).
    static let tick: TimeInterval = 1

    /// Whole seconds until the next attempt (20 … 0).
    static func remaining(from start: Date, now: Date) -> Int {
        let left = period - now.timeIntervalSince(start)
        return max(0, Int(left.rounded(.up)))
    }

    /// How much of the ring is still drawn: 1 at the attempt, 0 when the next one is due.
    static func fraction(from start: Date, now: Date) -> Double {
        min(1, max(0, (period - now.timeIntervalSince(start)) / period))
    }

    static func text(_ seconds: Int) -> String { "Trying again in \(seconds) second\(seconds == 1 ? "" : "s")" }
}

/// The pig mark inside the retry ring: the pink arc is the time left before the next attempt. The Offline screen draws it
/// at its own size (the defaults); a page that failed to load draws the same ring smaller (`PigErrorState`, #280).
struct RetryRing: View {
    let fraction: Double
    var ring: CGFloat = OfflineMetrics.ring
    var ringWidth: CGFloat = OfflineMetrics.ringWidth
    var mark: CGFloat = OfflineMetrics.mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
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
}

nonisolated enum OfflineMetrics {
    #if os(tvOS)
    static let ring: CGFloat = 300
    static let ringWidth: CGFloat = 10
    static let mark: CGFloat = 180
    static let spacing: CGFloat = PigSpacing.l
    static let messageWidth: CGFloat = 1100
    static let actionsGap: CGFloat = 16
    static let padding: CGFloat = 96
    #else
    static var ring: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 180 : 220 }
    static var ringWidth: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 7 : 8 }
    static var mark: CGFloat { UIDevice.current.userInterfaceIdiom == .phone ? 96 : 120 }
    static let spacing: CGFloat = PigSpacing.l
    static let messageWidth: CGFloat = 560
    static let actionsGap: CGFloat = 8
    static let padding: CGFloat = 24
    #endif
}
