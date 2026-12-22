import SwiftUI
import UIKit

// 1.5.0 (recording actions, board RFinal): the pieces the new action groups and pop-ups share. A group's buttons are one
// width (the widest label sets it), words only. A pop-up (the R4 Watch card, the R5 record card) is a card centred over
// the page it came from, dimmed and blurred, never a full-screen page; Back closes it.

/// A row of buttons of one width: each as wide as the widest one's own width, with `spacing` between them. A label that
/// should fill its button gives itself `.frame(maxWidth: .infinity)` (`PigOneWidthLabel`).
package struct PigOneWidthRow: Layout {
    package var spacing: CGFloat = PigSpacing.m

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

    package func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let size = widest(subviews, within: proposal.width)
        return CGSize(width: size.width * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1), height: size.height)
    }

    package func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = widest(subviews, within: bounds.width)
        var x = bounds.minX
        for view in subviews {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
        }
    }

    package init(spacing: CGFloat = PigSpacing.m) {
        self.spacing = spacing
    }
}

/// A button's words, centred and filling the width `PigOneWidthRow` gives it.
package struct PigOneWidthLabel: View {
    package let title: String
    package var colour: Color? = nil

    package init(_ title: String, colour: Color? = nil) {
        self.title = title
        self.colour = colour
    }

    /// Only a colour of its own is set here: otherwise the button style's (the focused rose's white words) applies.
    /// 1.6.2 (item 28): a label that toggles (Watched / Unwatched) is as wide as its longest words, unseen, so the row's
    /// one width never changes when it is pressed.
    package var body: some View {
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

#if os(tvOS)
/// What a pop-up sits on: the page it came from, blurred and dimmed (the presentation's background, so the page stays
/// under it). 1.12.0 (item 1, S16 on the Apple TV, the iPad's standard): the page blurred 6 pt under a 15 %
/// media-canvas scrim, no frost. The cover keeps the system's focus containment, Menu, focus return and one-at-a-time,
/// but it cannot blur the live page without a material, so it draws a capture of the page. Codex R1 #5: the capture is
/// taken just before the cover is requested (`PigPopUpTVCover`, `PigPopUpCapture.screen`), kept in the cover's state
/// and released with the cover; before, it was taken as the cover's view joined the window. The capture is still: a
/// video playing under the card shows frozen (or blank where the system will not draw it). Reduce Transparency: no
/// blur, the solid dim; no capture (or an incomplete one): the 15 % dim alone (`PigPopUpMotion.backdropLook`).
package struct PigPopUpBackdrop: View {
    /// A dark scrim in both appearances (the media canvas, never the page's own colour, which is light in light mode).
    package static let scrim = Color.pigMediaCanvas

    /// 1.12.0 (item 3): the pop-up's cover motion (`pigPopUp`): the blur and the dim come and go with it, over its
    /// capture; nil (a cover presented some other way) draws it open, dimmed.
    package var cover: PigPopUpCoverState? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// #453 (1.20.1): the appearance the cover is drawn in now.
    @Environment(\.colorScheme) private var colorScheme

    package var body: some View {
        let stage = cover?.stage ?? .open
        let capture = cover?.capture
        let look = PigPopUpMotion.backdropLook(hasCapture: capture != nil, reduceTransparency: reduceTransparency)
        ZStack {
            if look == .blurredCapture, let capture {
                Image(uiImage: capture)
                    .resizable()
                    .animation(PigMotion.popUp(PigPopUpMotion.backdropCurve(into: stage))) {
                        $0.blur(radius: CGFloat(PigPopUpMotion.blur(stage, reduceTransparency: reduceTransparency)), opaque: true)
                    }
            }
            Self.scrim.opacity(PigPopUpMotion.dim(reduceTransparency: reduceTransparency))
                .animation(PigMotion.popUp(PigPopUpMotion.backdropCurve(into: stage))) {
                    $0.opacity(PigPopUpMotion.backdrop(stage))
                }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        // #453 (1.20.1): Dark to Light (or back) with the pop-up up: the page under it draws again in the new appearance,
        // but its capture was of the old one (Live now and Coming up stayed dark until the pop-up was opened again).
        .onChange(of: colorScheme) { _, _ in cover?.recapture() }
    }
}

/// 1.12.0 (item 1; Codex R1 #5): the screen as it is just before a pop-up's cover is requested, drawn into one image:
/// the key window's root view, then each presentation above it still in the window (none of the cover is there yet).
/// Nil with no window, or when any layer draws incompletely (`drawHierarchy` returns false: `keptCapture`), so the
/// backdrop dims only rather than showing an opaque half-drawn page.
@MainActor
package enum PigPopUpCapture {
    /// #453 (1.20.1): `layers`: only the first so many (those under a cover, `layerCount` as it was requested), for a
    /// capture taken again while that cover is up; nil: every layer.
    package static func screen(layers limit: Int? = nil) -> UIImage? {
        guard let found = windowLayers() else { return nil }
        let window = found.window
        let layers = limit.map { Array(found.layers.prefix($0)) } ?? found.layers
        guard !layers.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = CGFloat(PigPopUpMotion.captureScale)
        format.opaque = true
        var drawn: [Bool] = []
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            for layer in layers {
                drawn.append(layer.drawHierarchy(in: layer.convert(layer.bounds, to: window), afterScreenUpdates: false))
            }
        }
        return PigPopUpMotion.keptCapture(image, drawn: drawn)
    }

    /// #453 (1.20.1): how many layers a capture would draw now: taken as a cover is requested, the layers under it.
    package static func layerCount() -> Int { windowLayers()?.layers.count ?? 0 }

    /// The key window's root view, then each presentation above it still in the window.
    private static func windowLayers() -> (window: UIWindow, layers: [UIView])? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap { $0.keyWindow }
            .first
        guard let window, let root = window.rootViewController else { return nil }
        var layers: [UIView] = []
        var next: UIViewController? = root
        while let controller = next {
            if let shown = controller.viewIfLoaded, shown.window === window { layers.append(shown) }
            next = controller.presentedViewController
        }
        return (window, layers)
    }
}

extension View {
    /// 1.12.0 (Codex R2 #11): the one pop-up backdrop (S16) under a pop-up drawn over its page, not in a cover (the
    /// Guide's long-press menu, anchored beside its programme). It draws `cover`'s capture of the page blurred 6 pt
    /// under the 15 % media-canvas scrim, solid under Reduce Transparency, and comes and goes with the cover's stage.
    package func pigPopUpOverlayBackground(_ cover: PigPopUpCoverState) -> some View {
        background { PigPopUpBackdrop(cover: cover) }
    }
}
#else
/// What a pop-up sits on: the page it came from, blurred and dimmed (the presentation's background, so the page stays
/// under it). 1.11.1 (item 14): the iPhone's; on the iPad the pop-up host's S16 backdrop replaces it (the real page
/// blurred 6 pt under a 15 % scrim, `PigPopUpHost`; under Reduce Transparency no blur and a solid scrim). The Apple TV
/// draws S16 from a capture of the page (1.12.0, item 1, above).
package struct PigPopUpBackdrop: View {
    /// How much the page behind is frosted.
    package enum Blur: Equatable { case ultraThin, regular }

    /// 1.6.2 (item 26): the agreed board (RQ1Ask: a dark 42 % scrim over a 14 px blur), so the page stays readable behind
    /// the card. Before, a regular frost under the page colour at 35 % nearly hid the page in light mode.
    package static let blur: Blur = .ultraThin
    /// A dark scrim in both appearances (the media canvas, never the page's own colour, which is light in light mode).
    package static let scrim = Color.pigMediaCanvas
    package static let scrimOpacity: Double = 0.4

    package var body: some View {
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
#endif

extension View {
    /// The content of a pop-up's presentation: centred over the dimmed, blurred page it came from. 1.11.1 (items 13-14):
    /// hosted on the iPad (`PigPopUpHost`), the card grows from `width`'s start (nil: the content grows its own card,
    /// `pigPopUpCard`) and the host draws the one backdrop.
    package func pigPopUpPresentation(width: PadCardWidth? = .medium) -> some View {
        modifier(PigPopUpPresentation(width: width))
    }

    /// 1.11.1 (item 14): the one background a pop-up's presentation sets, `PigPopUpBackdrop`, where it is a cover (the
    /// Apple TV; the iPhone, "iPhone later"). Hosted on the iPad it sets none: the host's backdrop is the only one.
    package func pigPopUpBackground() -> some View {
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
    /// 1.12.0 (item 3): a TV pop-up's cover motion, which its backdrop follows.
    @Environment(\.pigPopUpCover) private var cover

    func body(content: Content) -> some View {
        if hosted != nil {
            content
        } else {
            content.presentationBackground { backdrop }
        }
    }

    private var backdrop: PigPopUpBackdrop {
        #if os(tvOS)
        PigPopUpBackdrop(cover: cover)
        #else
        PigPopUpBackdrop()
        #endif
    }
}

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
                    .pigPrimaryButton()
                    .focused($resumeFocused)
                    .accessibilityIdentifier("watch.ask.fromStart")
                    Button(action: startAgain) {
                        Text(rows[1].title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .pigPrimaryButton()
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
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.width)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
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

/// R4: a recording Watch asks about (`RecordingActions.Start.ask`).
package struct WatchAsk: Identifiable {
    package let recording: Recording
    package let position: Double
    package var id: Int { recording.id }

    package init(recording: Recording, position: Double) {
        self.recording = recording
        self.position = position
    }
}

extension View {
    /// R4 on a page that plays its own recordings (Recordings, a recording's page): the Watch card as a pop-up over the
    /// page; its choice plays once the card has gone (`play`: the recording, and where to resume, nil from the start).
    package func watchAskPopUp(_ ask: Binding<WatchAsk?>, play: @escaping (Recording, Double?) -> Void) -> some View {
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
