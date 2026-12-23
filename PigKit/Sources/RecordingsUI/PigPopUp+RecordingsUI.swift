import SwiftUI
import UIKit
import PigBase
import PigState
import PlayerCore
import SportCore

/// R4 (Q1 A): what Watch asks on a recording partly watched. A centred card: the title, then two full-width buttons
/// stacked, Resume (with the position at its end, focused) and Start again. Back closes it; focus goes back to the Watch
/// that opened it (the presentation restores it).
package struct WatchAskCard: View {
    package let title: String
    package let position: Double
    /// Item 11 (1.21.0): one still being recorded: the rows are Watch from start and Watch from live (the Recordings
    /// page's, `RecordedRules.choices(live: true)`); `resume` is the first, `startAgain` the second.
    package var live = false
    package let resume: () -> Void
    package let startAgain: () -> Void
    package let close: () -> Void
    @FocusState private var resumeFocused: Bool
    /// The TV pop-up's cover it is in, if any (its Menu closes it).
    @Environment(\.pigPopUpCover) private var cover

    package var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            Text(title).font(Metrics.title).lineLimit(2).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: Metrics.buttonGap) {
                if live {
                    let rows = RecordedRules.choices(live: true)
                    Button(action: resume) {
                        Text(rows[0].title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .modifier(WatchAskButton())
                    .focused($resumeFocused)
                    .accessibilityIdentifier("watch.ask.fromStart")
                    Button(action: startAgain) {
                        Text(rows[1].title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .modifier(WatchAskButton())
                    .accessibilityIdentifier("watch.ask.fromLive")
                } else {
                    Button(action: resume) {
                        HStack {
                            Text(RecordingActions.resume)
                            Spacer(minLength: PigSpacing.l)
                            Text(RecordingActions.resumeClock(position)).pigFigures()
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                    }
                    .modifier(WatchAskButton())
                    .focused($resumeFocused)
                    .accessibilityLabel("Resume from \(RecordingActions.resumeClock(position))")
                    .accessibilityIdentifier("watch.ask.resume")
                    Button(action: startAgain) {
                        Text(RecordingActions.startAgain).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .modifier(WatchAskButton())
                    .accessibilityIdentifier("watch.ask.startAgain")
                }
            }
        }
        .pigPopUpPadding(Metrics.padding)
        .pigPopUpWidth(Metrics.width)
        .pigPopUpSurface()
        #if os(tvOS)
        .focusSection()
        // 1.12.0 (Codex R1 #4 follow-up): in a pop-up's cover (`pigPopUp`) Menu is the cover's: its close plays, then the
        // request is set back. Before, the card's own handler set it back at once.
        .onExitCommand(perform: cover == nil ? close : nil)
        #endif
        .defaultFocus($resumeFocused, true)
        .onAppear { resumeFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch.ask")
    }

    private enum Metrics {
        #if os(tvOS)
        static let width: CGFloat = 720
        static let padding = EdgeInsets(top: 48, leading: 48, bottom: 48, trailing: 48)
        static let gap: CGFloat = 32
        static let buttonGap: CGFloat = 20
        static let title: Font = .system(size: PigType.sectionTitle, weight: .heavy)
        #else
        static let width: CGFloat = 420
        static let padding = EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24)
        static let gap: CGFloat = 16
        static let buttonGap: CGFloat = 12
        static let title: Font = .title3.weight(.heavy)
        #endif
    }

    package init(
        title: String,
        position: Double,
        live: Bool = false,
        resume: @escaping () -> Void,
        startAgain: @escaping () -> Void,
        close: @escaping () -> Void
    ) {
        self.title = title
        self.position = position
        self.live = live
        self.resume = resume
        self.startAgain = startAgain
        self.close = close
    }
}

/// The Watch card's buttons; in the iPhone's sheet the rows every sheet has.
private struct WatchAskButton: ViewModifier {
    @Environment(\.pigPopUpInSheet) private var inSheet

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if inSheet { content.buttonStyle(PigSheetRowStyle()) } else { content.pigPrimaryButton() }
        #else
        content.pigPrimaryButton()
        #endif
    }
}

/// R4: a recording Watch asks about (`RecordingActions.Start.ask`).
struct WatchAsk: Identifiable {
    let recording: Recording
    let position: Double
    var id: Int { recording.id }
}

extension View {
    /// R4 on a page that plays its own recordings (Recordings, a recording's page): the Watch card as a pop-up over the
    /// page; its choice plays once the card has gone (`play`: the recording, and where to resume, nil from the start).
    func watchAskPopUp(_ ask: Binding<WatchAsk?>, play: @escaping (Recording, Double?) -> Void) -> some View {
        modifier(WatchAskPopUp(ask: ask, play: play))
    }
}

private struct WatchAskPopUp: ViewModifier {
    @Binding var ask: WatchAsk?
    let play: (Recording, Double?) -> Void
    /// The choice made, played once the card has gone (a player cannot present over the closing card).
    /// 1.12.0 (Codex V1): kept in `PigPopUpDeferredChoice`, which drops it itself for an outside play (tested through
    /// the dismissal by the notification, PigPopUpDeferredChoiceTests).
    @State private var chosen = PigPopUpDeferredChoice<(recording: Recording, resumeAt: Double?)>()

    func body(content: Content) -> some View {
        // 1.11.1 (item 13): on the iPad in the pop-up host over the blurred page; a cover elsewhere, as before.
        content.pigPopUp(item: $ask, afterClose: {
            guard let choice = chosen.take() else { return }
            play(choice.recording, choice.resumeAt)
        }) { asked in
            WatchAskCard(title: asked.recording.title, position: asked.position,
                         resume: { chosen.choose((recording: asked.recording, resumeAt: asked.position)); ask = nil },
                         startAgain: { chosen.choose((recording: asked.recording, resumeAt: nil)); ask = nil },
                         close: { ask = nil })
                .pigPopUpPresentation(width: .narrow)
        }
        // 1.12.0 (Codex R2 #8): an outside play closes the card; its choice drops itself (`PigPopUpDeferredChoice`), so
        // the card's close (already under way when the choice was made) never plays the recording over it.
        .closesForOutsidePlay { ask = nil }
    }
}
