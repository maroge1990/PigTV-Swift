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
/// under it). 1.11.1 (item 14): only where there is no host; on the iPad and the iPhone the pop-up host's S16 backdrop replaces it (the real page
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
    /// Apple TV). Hosted on the iPad and the iPhone it sets none: the host's backdrop is the only one.
    package func pigPopUpBackground() -> some View {
        modifier(PigPopUpBackground())
    }
}

private struct PigPopUpPresentation: ViewModifier {
    let width: PadCardWidth?
    @Environment(\.pigPopUpDismiss) private var dismissHosted
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        #if os(iOS)
        // The iPhone's sheet, up from the bottom edge (nil: the content draws its own, a `PadCard`).
        if PigPopUpShape.device == .sheet, width != nil {
            PigPopUpSheet(close: { if let dismissHosted { dismissHosted() } else { dismiss() } }) { content }
        } else {
            centred(content)
        }
        #else
        centred(content)
        #endif
    }

    private func centred(_ content: Content) -> some View {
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
