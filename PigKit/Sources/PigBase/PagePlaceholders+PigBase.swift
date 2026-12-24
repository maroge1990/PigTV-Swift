import SwiftUI
#if os(iOS)
/// The iPhone's On now list (`OnNowList`): rows of a logo tile, the channel's line, the title and the progress bar.
package struct OnNowPlaceholder: View {
    /// The list's cards (OnNowList: 88 high, 8 apart, 16 from the edges).
    package var body: some View {
        PigLoadingPage(identifier: "guide.loading") {
            VStack(spacing: PigSpacing.s) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: PigSpacing.m) {
                        PigPlaceholderBlock(width: 66, height: 46, radius: PigRadius.card)
                        VStack(alignment: .leading, spacing: PigSpacing.s) {
                            PigPlaceholderBar(width: 90)
                            PigPlaceholderBar(width: row % 2 == 0 ? 190 : 150, height: 14)
                            PigPlaceholderBar(width: 210, height: 4)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, PigSpacing.m)
                    .frame(height: 88)
                    .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                }
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    package init() {}
}
#endif

/// Search's results (`GuideSearchPage`): the section's line, then result rows (a logo tile, the title and its line).
package struct SearchResultsPlaceholder: View {
    #if os(tvOS)
    private let logo = CGSize(width: 136, height: 76)
    #else
    private let logo = CGSize(width: 72, height: 40)
    #endif

    package var body: some View {
        PigLoadingPage(identifier: "search.loading") {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                PigPlaceholderBar(width: 260).padding(.top, PigSpacing.xs)
                ForEach(0..<5, id: \.self) { row in
                    PigPlaceholderBlock(inset: PigSpacing.s) {
                        HStack(spacing: PigSpacing.l) {
                            RoundedRectangle(cornerRadius: PigRadius.compact, style: .continuous).fill(Color.pigBorder)
                                .frame(width: logo.width, height: logo.height)
                            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                                PigPlaceholderBar(width: row % 2 == 0 ? 360 : 280, height: PigPlaceholderMetrics.title)
                                PigPlaceholderBar(width: 300)
                            }
                        }
                    }
                }
            }
        }
    }

    package init() {}
}

/// Scheduled's Coming up (and the rules column): rows of the day and time, the title and its line, and the row's button.
package struct ScheduledRowsPlaceholder: View {
    package var rows = 4
    package var compact = false
    #if os(tvOS)
    private let height: CGFloat = 96
    #else
    private let height: CGFloat = 66
    #endif

    package var body: some View {
        PigLoadingPage(identifier: "scheduled.loading") {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                ForEach(0..<rows, id: \.self) { row in
                    PigPlaceholderBlock(height: height, inset: PigSpacing.m) {
                        HStack(spacing: PigSpacing.m) {
                            if !compact {
                                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                                    PigPlaceholderBar(width: 90)
                                    PigPlaceholderBar(width: 60)
                                }
                                .frame(width: compact ? 0 : 120, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                                PigPlaceholderBar(width: row % 2 == 0 ? 300 : 240, height: PigPlaceholderMetrics.title * 0.8)
                                PigPlaceholderBar(width: 200)
                            }
                            Spacer(minLength: 0)
                            PigPlaceholderChip(width: compact ? PigPlaceholderMetrics.chip : 120)
                        }
                    }
                }
            }
        }
    }

    package init(rows: Int = 4, compact: Bool = false) {
        self.rows = rows
        self.compact = compact
    }
}

/// Settings › Sport: Hide scores, the "Your sport" heading, then the sports' rows (#280: Score delay is one level down).
package struct SettingsSportPlaceholder: View {
    package var body: some View {
        PigLoadingPage(identifier: "settings.sport.loading") {
            VStack(alignment: .leading, spacing: PigSpacing.s) {
                #if os(tvOS)
                PigPlaceholderBlock(height: SettingsSportMetrics.tileHeight)
                PigPlaceholderBar(width: 420, height: PigPlaceholderMetrics.title).padding(.vertical, PigSpacing.xs)
                #endif
                ForEach(0..<3, id: \.self) { _ in
                    PigPlaceholderBlock(height: SettingsSportMetrics.rowHeight, inset: PigSpacing.s) {
                        HStack(spacing: PigSpacing.m) {
                            PigPlaceholderBar(width: 180)
                            Spacer(minLength: 0)
                            PigPlaceholderDisc(size: SettingsSportMetrics.badge)
                            PigPlaceholderBar(width: 120)
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
        }
    }

    package init() {}
}
