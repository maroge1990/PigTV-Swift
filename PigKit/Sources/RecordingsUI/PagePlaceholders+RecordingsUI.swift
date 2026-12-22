import SwiftUI

/// Recordings on Apple TV and iPad: the featured recording (its art, the kicker, title, line and three buttons), then
/// "Ready to watch" and its cards.
package struct RecordingsPlaceholder: View {
    /// Play or Resume, Details and Delete, at their sizes (they fit beside the art on the narrowest iPad).
    #if os(tvOS)
    private static let chips: [CGFloat] = [200, 150, 150]
    #else
    private static let chips: [CGFloat] = [110, 86, 86]
    #endif

    package var body: some View {
        PigLoadingPage(identifier: "recordings.loading") {
            VStack(alignment: .leading, spacing: RecordingsMetrics.gap) {
                HStack(alignment: .center, spacing: RecordingsMetrics.gap * 1.6) {
                    PigPlaceholderBlock(width: RecordingsMetrics.featuredArtWidth, height: RecordingsMetrics.featuredArtHeight,
                                        radius: PigRadius.hero)
                    VStack(alignment: .leading, spacing: PigSpacing.s) {
                        PigPlaceholderBar(width: 260)
                        PigPlaceholderBar(width: 520, height: PigPlaceholderMetrics.title * 1.8)
                        PigPlaceholderBar(width: 300)
                        HStack(spacing: PigSpacing.m) {
                            PigPlaceholderChip(width: Self.chips[0])
                            PigPlaceholderChip(width: Self.chips[1])
                            PigPlaceholderChip(width: Self.chips[2])
                        }
                        .padding(.top, PigSpacing.m)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: PigSpacing.s) {
                    PigPlaceholderTitle(width: 220)
                    // In a fixed scroll view, as the real row is: the cards past the edge are cut off, never widening the page.
                    ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: RecordingsMetrics.spacing) {
                        ForEach(0..<6, id: \.self) { _ in
                            PigPlaceholderBlock(width: RecordingsMetrics.cardWidth, inset: PigSpacing.s) {
                                VStack(alignment: .leading, spacing: PigSpacing.s) {
                                    PigPlaceholderBlock(height: (RecordingsMetrics.cardWidth - 2 * PigSpacing.s) / RecordingsMetrics.artRatio,
                                                        radius: PigRadius.compact)
                                    PigPlaceholderBar(width: 220)
                                    PigPlaceholderBar(width: 140)
                                }
                            }
                        }
                    }
                    .padding(.vertical, PigSpacing.s).padding(.horizontal, PigSpacing.xs)
                    }
                    .scrollDisabled(true)
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    package init() {}
}
