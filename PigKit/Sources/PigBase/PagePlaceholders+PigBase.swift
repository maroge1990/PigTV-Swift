import SwiftUI
#if os(iOS)
/// The iPhone's On now list (`OnNowList`): rows of a logo tile, the channel's line, the title and the progress bar.
package struct OnNowPlaceholder: View {
    /// The list's row insets (OnNowList: 6 above and below each row, 16 leading, 12 trailing).
    private static let rowGap: CGFloat = 12
    private static let leading: CGFloat = 16
    private static let trailing: CGFloat = 12
    private static let top: CGFloat = 6

    package var body: some View {
        PigLoadingPage(identifier: "guide.loading") {
            VStack(alignment: .leading, spacing: Self.rowGap) {
                ForEach(0..<9, id: \.self) { row in
                    HStack(spacing: PigSpacing.m) {
                        PigPlaceholderBlock(width: 76, height: 48, radius: PigRadius.compact)
                        VStack(alignment: .leading, spacing: PigSpacing.xs) {
                            PigPlaceholderBar(width: 90)
                            PigPlaceholderBar(width: row % 2 == 0 ? 200 : 160, height: 14)
                            PigPlaceholderBar(width: 220, height: 4)
                        }
                        Spacer(minLength: 0)
                        PigPlaceholderDisc(size: 22)
                    }
                }
            }
            .padding(.leading, Self.leading).padding(.trailing, Self.trailing).padding(.top, Self.top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

/// The Coming up strip (Apple TV, iPad) and card (iPhone) while the schedules load: a surface of their size, no
/// "Nothing scheduled" before the answer.
package struct ComingUpPlaceholder: View {
    package var card = false
    package var body: some View {
        PigLoadingPage(identifier: "recordings.comingUp.loading") {
            PigPlaceholderBlock(height: card ? RecordingsMetrics.comingUpCardHeight : RecordingsMetrics.comingUpStripHeight,
                                radius: card ? PigRadius.hero : PigRadius.card) {
                HStack(spacing: PigSpacing.m) {
                    PigPlaceholderBar(width: card ? 140 : 120)
                    if !card {
                        PigPlaceholderBar(width: 260)
                        PigPlaceholderBar(width: 260)
                    }
                }
            }
        }
    }

    package init(card: Bool = false) {
        self.card = card
    }
}
#if os(iOS)
/// The iPhone's recording card (`RecordingStackCard`): the art, the kicker and title, Play and More.
package struct RecordingsPhonePlaceholder: View {
    package var body: some View {
        PigLoadingPage(identifier: "recordings.loading") {
            VStack(alignment: .leading, spacing: 0) {
                // The art gives way when the screen is short (an iPhone on its side), as the real card's does inside its
                // page view: the page's header stays on screen (review of 207).
                PigPlaceholderBlock(radius: 0).frame(minHeight: 0, maxHeight: RecordingsMetrics.phoneCardHeight * 0.58)
                    .layoutPriority(1)
                VStack(alignment: .leading, spacing: PigSpacing.m) {
                    PigPlaceholderBar(width: 140)
                    PigPlaceholderBar(width: 220, height: PigPlaceholderMetrics.title)
                    HStack(spacing: PigSpacing.m) {
                        Capsule().fill(Color.pigBorder).frame(height: 50)
                        PigPlaceholderDisc(size: 50)
                    }
                    .padding(.top, PigSpacing.s)
                }
                .padding(PigSpacing.l)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: RecordingsMetrics.phoneCardHeight)
            .background(Color.pigSurface)
            .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        }
        .layoutPriority(1) // its full height before the page's spacer below it, where the screen has room
    }

    package init() {}
}
#endif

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
