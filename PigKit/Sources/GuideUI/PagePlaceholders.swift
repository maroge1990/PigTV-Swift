import SwiftUI

// #280 (L1): the loading layouts of the TV Guide, Search, Recordings, Scheduled and Settings › Sport, drawn from the shared
// placeholder parts (PageStateViews.swift) at the sizes of what they stand for (the grid's channel tiles and programme
// cells, the On now rows, the featured recording and its cards, the Coming up strip and card, the scheduled rows, the
// settings rows), so nothing jumps when the content arrives. Neutral shapes only: no words, times or names. Each page's
// real header and controls stay drawn around them.

/// The TV Guide's grid on Apple TV and iPad (`GuideGridView`): the time header, then rows of a channel tile and programme
/// cells of the grid's own pitch.
package struct GuideGridPlaceholder: View {
    private let metrics = GuideGridMetrics()
    /// Half-hour columns per cell, a row at a time (they repeat).
    private static let rows: [[CGFloat]] = [[1, 1, 1, 1, 1], [2, 1, 2], [1, 2, 1, 1], [3, 2], [1, 1, 2, 1], [2, 2, 1]]

    package var body: some View {
        PigLoadingPage(identifier: "guide.loading") {
            GeometryReader { geometry in
                let timeline = max(0, geometry.size.width - metrics.channelWidth)
                let column = timeline * CGFloat(GuideNavigation.step) / CGFloat(GuideNavigation.visibleDuration)
                let count = max(1, Int(((geometry.size.height - metrics.headerHeight) / metrics.rowHeight).rounded(.up)))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            PigPlaceholderBar(width: min(110, column * 0.5)).frame(width: column, alignment: .leading)
                        }
                    }
                    .padding(.leading, metrics.channelWidth + metrics.inset)
                    .frame(height: metrics.headerHeight)
                    ForEach(0..<count, id: \.self) { row in
                        HStack(spacing: metrics.gap) {
                            PigPlaceholderBlock(width: metrics.channelWidth - metrics.gap, height: metrics.rowHeight - metrics.gap,
                                                radius: PigRadius.compact)
                            ForEach(Array(Self.rows[row % Self.rows.count].enumerated()), id: \.offset) { _, span in
                                PigPlaceholderBlock(width: max(0, span * column - metrics.gap), height: metrics.rowHeight - metrics.gap,
                                                    radius: PigRadius.compact)
                            }
                        }
                        .frame(height: metrics.rowHeight, alignment: .leading)
                        .frame(width: geometry.size.width, alignment: .leading)
                        .clipped()
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .clipped()
            }
        }
    }

    package init() {}
}


