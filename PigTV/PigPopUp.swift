import SwiftUI

// 1.5.0 (recording actions, board RFinal): the pieces the new action groups and pop-ups share. A group's buttons are one
// width (the widest label sets it), words only. A pop-up (the R4 Watch card, the R5 record card) is a card centred over
// the page it came from, dimmed and blurred, never a full-screen page; Back closes it.

/// A row of buttons of one width: each as wide as the widest one's own width, with `spacing` between them. A label that
/// should fill its button gives itself `.frame(maxWidth: .infinity)` (`PigOneWidthLabel`).
struct PigOneWidthRow: Layout {
    var spacing: CGFloat = PigSpacing.m

    /// Each button's size: the widest one's own, never more than a share of a width offered (the words then shorten
    /// rather than the row running past its card).
    private func widest(_ subviews: Subviews, within width: CGFloat?) -> CGSize {
        var widest = CGSize.zero
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            widest.width = max(widest.width, size.width)
            widest.height = max(widest.height, size.height)
        }
        if let width, width.isFinite, !subviews.isEmpty {
            let share = (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
            widest.width = max(0, min(widest.width, share))
        }
        return widest
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let size = widest(subviews, within: proposal.width)
        return CGSize(width: size.width * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = widest(subviews, within: bounds.width)
        var x = bounds.minX
        for view in subviews {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
        }
    }
}

/// A button's words, centred and filling the width `PigOneWidthRow` gives it.
struct PigOneWidthLabel: View {
    let title: String
    var colour: Color? = nil

    init(_ title: String, colour: Color? = nil) {
        self.title = title
        self.colour = colour
    }

    /// Only a colour of its own is set here: otherwise the button style's (the focused rose's white words) applies.
    /// 1.6.2 (item 28): a label that toggles (Watched / Unwatched) is as wide as its longest words, unseen, so the row's
    /// one width never changes when it is pressed.
    var body: some View {
        ZStack {
            ForEach(RecordingActions.sameWidthTitles(title).filter { $0 != title }, id: \.self) { other in
                Text(other).lineLimit(1).hidden().accessibilityHidden(true)
            }
            words
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var words: some View {
        let words = Text(title).lineLimit(1).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        if let colour { words.foregroundStyle(colour) } else { words }
    }
}

/// What a pop-up sits on: the page it came from, blurred and dimmed (the presentation's background, so the page stays
/// under it). 1.11.1 (item 14): the Apple TV's and the iPhone's; on the iPad the pop-up host's S16 backdrop replaces it
/// (the real page blurred 6 pt under a 15 % scrim, `PigPopUpHost`; under Reduce Transparency no blur and a solid scrim).
struct PigPopUpBackdrop: View {
    /// How much the page behind is frosted.
    enum Blur: Equatable { case ultraThin, regular }

    /// 1.6.2 (item 26): the agreed board (RQ1Ask: a dark 42 % scrim over a 14 px blur), so the page stays readable behind
    /// the card. Before, a regular frost under the page colour at 35 % nearly hid the page in light mode.
    static let blur: Blur = .ultraThin
    /// A dark scrim in both appearances (the media canvas, never the page's own colour, which is light in light mode).
    static let scrim = Color.pigMediaCanvas
    static let scrimOpacity: Double = 0.4

    var body: some View {
        ZStack {
            switch Self.blur {
            case .ultraThin: Rectangle().fill(.ultraThinMaterial)
            case .regular: Rectangle().fill(.regularMaterial)
            }
            Self.scrim.opacity(Self.scrimOpacity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// The content of a pop-up's presentation: centred over the dimmed, blurred page it came from. 1.11.1 (items 13-14):
    /// hosted on the iPad (`PigPopUpHost`), the card grows from `width`'s start (nil: the content grows its own card,
    /// `pigPopUpCard`) and the host draws the one backdrop.
    func pigPopUpPresentation(width: PadCardWidth? = .medium) -> some View {
        modifier(PigPopUpPresentation(width: width))
    }

    /// 1.11.1 (item 14): the one background a pop-up's presentation sets, `PigPopUpBackdrop`, where it is a cover (the
    /// Apple TV; the iPhone, "iPhone later"). Hosted on the iPad it sets none: the host's backdrop is the only one.
    func pigPopUpBackground() -> some View {
        modifier(PigPopUpBackground())
    }
}

private struct PigPopUpPresentation: ViewModifier {
    let width: PadCardWidth?

    func body(content: Content) -> some View {
        grown(content)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pigPopUpBackground()
    }

    @ViewBuilder
    private func grown(_ content: Content) -> some View {
        if let width { content.pigPopUpCard(width: width) } else { content }
    }
}

private struct PigPopUpBackground: ViewModifier {
    @Environment(\.pigPopUpCard) private var hosted

    func body(content: Content) -> some View {
        if hosted != nil {
            content
        } else {
            content.presentationBackground { PigPopUpBackdrop() }
        }
    }
}

/// R4 (Q1 A): what Watch asks on a recording partly watched. A centred card: the title, then two full-width buttons
/// stacked, Resume (with the position at its end, focused) and Start again. Back closes it; focus goes back to the Watch
/// that opened it (the presentation restores it).
struct WatchAskCard: View {
    let title: String
    let position: Double
    let resume: () -> Void
    let startAgain: () -> Void
    let close: () -> Void
    @FocusState private var resumeFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            Text(title).font(Metrics.title).lineLimit(2).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: Metrics.buttonGap) {
                Button(action: resume) {
                    HStack {
                        Text(RecordingActions.resume)
                        Spacer(minLength: PigSpacing.l)
                        Text(RecordingActions.resumeClock(position)).pigFigures()
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                }
                .pigPrimaryButton()
                .focused($resumeFocused)
                .accessibilityLabel("Resume from \(RecordingActions.resumeClock(position))")
                .accessibilityIdentifier("watch.ask.resume")
                Button(action: startAgain) {
                    Text(RecordingActions.startAgain).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .pigPrimaryButton()
                .accessibilityIdentifier("watch.ask.startAgain")
            }
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.width)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .focusSection()
        .onExitCommand(perform: close)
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
    @State private var chosen: (recording: Recording, resumeAt: Double?)?

    func body(content: Content) -> some View {
        // 1.11.1 (item 13): on the iPad in the pop-up host over the blurred page; a cover elsewhere, as before.
        content.pigPopUp(item: $ask, afterClose: {
            guard let chosen else { return }
            self.chosen = nil
            play(chosen.recording, chosen.resumeAt)
        }) { asked in
            WatchAskCard(title: asked.recording.title, position: asked.position,
                         resume: { chosen = (asked.recording, asked.position); ask = nil },
                         startAgain: { chosen = (asked.recording, nil); ask = nil },
                         close: { ask = nil })
                .pigPopUpPresentation(width: .narrow)
        }
        .closesForOutsidePlay { ask = nil }
    }
}
