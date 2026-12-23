import SwiftUI
import UIKit
import PigBase
import PigState
import PlayerCore
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

/// Sizes (R53TvRecordings, in points).
enum RecordingsTVMetrics {
    static let comingUpWidth: CGFloat = 570
    static let comingUpRowHeight: CGFloat = 84
}

#if os(tvOS)

/// "All N recordings ›", "All N scheduled ›".
struct RecordingsTVAllRow: View {
    let title: String
    let height: CGFloat
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: PigType.cardTitle, weight: .semibold)).pigFigures()
                    .foregroundStyle(Color.pigSecondary)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: PigType.secondary, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.compact, lift: .row, restingFill: .clear))
        .accessibilityIdentifier(identifier)
    }
}

#endif
