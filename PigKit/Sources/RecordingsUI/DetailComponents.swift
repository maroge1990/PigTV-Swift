import SwiftUI
import PigBase
import PigState
import PlayerUI
import SportCore
import SportUI

/// D-44 (Apple 108): a page's hero card (R5-Programme-*, R5-Channel-*): the surface at the hero radius, no wash.
struct PigHeroCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) { content }
            .padding(DetailMetrics.heroPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }
}

/// #243 (Apple 170): the one hero for a programme, on the programme page and on the channel page (its programme on now).
/// The channel (small logo, name · number) with a status pill, the kicker, the title, date · times · length, progress
/// and what is left while it is on, the description, then the actions, inside the card on both pages. The channel page
/// adds its Up next column (`beside`): beside the hero on Apple TV, under a rule on touch. Before, the two pages laid
/// the same facts out two ways (a large logo and Watch inside the card on one, a small logo and the actions below the
/// card on the other).
struct ProgrammeHero<Actions: View>: View {
    let logo: String?
    let client: APIClient?
    let channelName: String
    /// "ABC TV · 2".
    let channelLine: String
    /// "On now", "Starts in 20 min", "Tomorrow", "Ended", "On now · REC".
    let kicker: String
    var kickerColour: Color = .pigAccentText
    /// The red dot before the kicker (the channel is recording).
    var recording = false
    /// nil: nothing in the guide right now.
    let title: String?
    let meta: String
    /// 0...1 while the programme is on.
    var progress: Double? = nil
    /// "29 min left".
    var remaining: String? = nil
    var description: String? = nil
    /// #56: the programme's LIVE / NEW badges and episode, under the title (nothing when it has none).
    var tags: ProgrammeTags? = nil
    var status: AnyView? = nil
    var beside: AnyView? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        PigHeroCard {
            #if os(tvOS)
            HStack(alignment: .top, spacing: PigSpacing.xl) {
                main.frame(maxWidth: .infinity, alignment: .leading)
                if let beside {
                    beside
                        .frame(width: ProgrammeHeroMetrics.besideWidth, alignment: .leading)
                        .padding(.leading, PigSpacing.xl)
                        .overlay(alignment: .leading) { Rectangle().fill(Color.pigBorder).frame(width: 1) }
                }
            }
            #else
            main
            if let beside {
                Rectangle().fill(Color.pigBorder).frame(height: 1).accessibilityHidden(true)
                beside
            }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("programme.hero")
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            HStack(alignment: .top, spacing: PigSpacing.l) {
                HStack(spacing: PigSpacing.m) {
                    ChannelLogoTile(logo: logo, client: client, name: channelName, size: DetailMetrics.smallLogo)
                    Text(channelLine).font(DetailType.channel).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let status { status }
            }
            HStack(spacing: PigSpacing.s) {
                if recording {
                    // D-85 (rules 13, 41): recording now is the rose filled mark; red means live only.
                    PigRecordingMark(state: .recording)
                }
                Eyebrow(text: kicker, colour: kickerColour)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, PigSpacing.s)
            if let title {
                Text(title).font(DetailType.title).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let tags { ProgrammeTagsRow(tags: tags, title: title) }
                Text(meta).font(DetailType.meta).foregroundStyle(Color.pigSecondary).pigFigures()
            } else {
                Text("No programme information right now").font(DetailType.meta).foregroundStyle(Color.pigSecondary)
            }
            if let progress {
                HStack(spacing: PigSpacing.m) {
                    PigProgressBar(fraction: progress, height: 6).frame(maxWidth: ProgrammeHeroMetrics.progressWidth)
                    if let remaining {
                        Text(remaining).font(DetailType.meta).foregroundStyle(Color.pigSecondary)
                            .pigFigures()
                    }
                }
            }
            if let description, !description.isEmpty {
                Text(description)
                    .font(DetailType.body).foregroundStyle(Color.pigSecondary).lineSpacing(6)
                    .frame(maxWidth: DetailMetrics.readingWidth, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, PigSpacing.xs)
            }
            DetailActions { actions }
                .padding(.top, PigSpacing.s)
        }
    }
}

nonisolated enum ProgrammeHeroMetrics {
    #if os(tvOS)
    static let besideWidth: CGFloat = 460
    static let progressWidth: CGFloat = 640
    #else
    static let besideWidth: CGFloat = 320
    static let progressWidth: CGFloat = 480
    #endif
}

/// N9 (D-85): a recording state at the hero's top right: the rose recording mark (a ring when set to record, filled while
/// it records or once recorded) and its words in the secondary colour. A schedule that waits is plain warning words with
/// no mark. Replaces the StatusPill (a red dot and red words on a red fill).
struct RecordingStatusMark: View {
    let state: PigRecordingState?
    let words: String

    var body: some View {
        HStack(spacing: PigSpacing.s) {
            if let state { PigRecordingMark(state: state).accessibilityHidden(true) }
            Text(words).foregroundStyle(state == nil ? Color.pigWarningText : Color.pigSecondary)
        }
        .font(DetailType.eyebrow)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("programme.recordingStatus")
    }
}

/// Favourite toggle for detail screens: reads and writes BrowseModel's
/// favourites (so the guide's Favourites filter and Home agree at once).
package struct FavouriteButton: View {
    package let model: BrowseModel
    private let library: LibraryStore
    package let channel: Channel
    /// The words before the channel is a favourite (1.9.0: the iPad channel card says "Favourite").
    package let addTitle: String
    @State private var busy = false
    @State private var failed = false

    package init(model: BrowseModel, channel: Channel, addTitle: String = "Add to favourites") {
        self.model = model
        self.library = model.library
        self.channel = channel
        self.addTitle = addTitle
    }

    package var body: some View {
        let saved = model.isFavourite(channel)
        Button {
            Task {
                busy = true
                failed = !(await model.setFavourite(channel, !saved))
                busy = false
            }
        } label: {
            // 1.5.0 (R6): the one button look: words only, filling the width its group gives it.
            PigOneWidthLabel(failed ? "Try again" : (saved ? "In favourites" : addTitle))
        }
        .pigSecondaryButton()
        .disabled(busy)
        .accessibilityValue(saved ? "In favourites" : "Not in favourites")
        .accessibilityIdentifier("details.favourite")
    }
}

extension View {
    /// #179: a screen's own fullScreenCover or sheet (not a `detailCover`) closes for a play started from outside the
    /// screen too: `close` sets its presentation state back.
    package func closesForOutsidePlay(_ close: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in close() }
    }
}
