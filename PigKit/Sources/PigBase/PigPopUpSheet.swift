import SwiftUI

// The iPhone's pop-ups (iPhone design spec, section 6; Mark, 22 Dec 2026): every pop-up comes up from the bottom edge, the
// full width of the screen, as tall as what it holds and never past the page's header; a list longer than that scrolls
// inside. A small grab bar at the top; a swipe down, a tap outside, Escape or VoiceOver's escape closes it. It is shown by
// the same host as the iPad's cards (`PigPopUpHost`: one at a time, the page blurred under the scrim, the page hidden from
// VoiceOver), so only its shape and its motion differ. The iPad and the Apple TV keep their centred cards.

/// The shape a pop-up takes on a device.
nonisolated package enum PigPopUpShape: Equatable, Sendable {
    /// Centred, fading and growing in (the iPad, the Apple TV).
    case card
    /// Up from the bottom edge (the iPhone).
    case sheet

    package static func of(isPad: Bool, tv: Bool) -> PigPopUpShape { tv || isPad ? .card : .sheet }

    /// This device's.
    package static var device: PigPopUpShape {
        #if os(tvOS)
        .card
        #else
        of(isPad: PadIdiom.isPad, tv: false)
        #endif
    }
}

/// The sheet's sizes and what a drag on it means. Pure (PigPopUpSheetTests).
nonisolated package enum PigSheetMetrics {
    package static let corner: CGFloat = 28
    package static let grab = CGSize(width: 38, height: 5)
    package static let grabTop: CGFloat = 8
    /// The strip at the top that always drags the sheet, whatever scrolls under it.
    package static let grabStrip: CGFloat = 26
    /// A `PadCard`'s padding in the sheet: its first line clears the grab bar.
    package static let padding = EdgeInsets(top: 26, leading: 16, bottom: 24, trailing: 16)
    /// The page left showing above the tallest sheet: its header (752 of an 844 pt phone); less on a phone held sideways.
    package static let clearance: CGFloat = 92
    package static let sidewaysClearance: CGFloat = 24
    /// How far the content's own foot padding runs into the home indicator's strip (never under a keyboard).
    package static func footOverlap(_ foot: CGFloat) -> CGFloat { foot > 44 ? 0 : min(foot, 20) }

    /// The tallest the sheet's content may be. `screen` is the whole window, `foot` the home indicator's strip or the
    /// keyboard, which the content stays above.
    package static func tallest(screen: CGSize, foot: CGFloat) -> CGFloat {
        let clear = screen.height > screen.width ? clearance : sidewaysClearance
        return max(0, screen.height - clear - foot + footOverlap(foot))
    }

    /// How far past its top a list inside is pulled to close the sheet (a list's rubber band moves about half as far as the
    /// finger).
    package static let overscroll: CGFloat = 60

    /// Whether letting go closes it: a quarter of its height or 120 pt down, or a flick that would end that far.
    package static func closes(dragged: CGFloat, predicted: CGFloat, height: CGFloat) -> Bool {
        guard dragged > 0 else { return false }
        let far = min(120, height / 4)
        return dragged >= far || predicted >= 2.5 * far
    }
}

extension PigPopUpMotion {
    /// How much of the sheet is up: 0 below the screen's edge, 1 in place. Reduce Motion: in place throughout (it fades).
    nonisolated package static func sheetShown(_ stage: Stage, reduceMotion: Bool) -> Double {
        if reduceMotion { return 1 }
        switch stage {
        case .before, .after: return 0
        case .open: return 1
        case .held(let ms):
            // A critically damped spring from rest, as `sheetCurve`'s.
            let angle = 2 * Double.pi / springResponse * ms / 1000
            return 1 - exp(-angle) * (1 + angle)
        }
    }

    /// The slide: the pop-ups' spring with no overshoot at all (it would lift the sheet off the screen's edge), and the
    /// pop-ups' own close.
    nonisolated package static func sheetCurve(into stage: Stage, reduceMotion: Bool) -> Curve {
        if reduceMotion { return .instant }
        switch stage {
        case .open: return .settle(response: springResponse, damping: 1)
        case .after: return .decelerate(seconds: scaleCloseSeconds)
        case .before, .held: return .instant
        }
    }

    /// The pop-up's opacity: a sheet only fades under Reduce Motion.
    nonisolated package static func opacity(_ stage: Stage, shape: PigPopUpShape, reduceMotion: Bool) -> Double {
        shape == .sheet && !reduceMotion ? 1 : cardOpacity(stage, reduceMotion: reduceMotion)
    }
}

private struct PigPopUpInSheetKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Inside the iPhone's sheet: a card draws no surface or width of its own there (`pigPopUpWidth`, `pigPopUpSurface`).
    package var pigPopUpInSheet: Bool {
        get { self[PigPopUpInSheetKey.self] }
        set { self[PigPopUpInSheetKey.self] = newValue }
    }
}

extension View {
    /// A pop-up card's own width; in the iPhone's sheet it takes the sheet's.
    package func pigPopUpWidth(_ width: CGFloat, alignment: Alignment = .leading) -> some View {
        modifier(PigPopUpOwnWidth(width: width, alignment: alignment))
    }

    /// A pop-up card's own surface; in the iPhone's sheet the sheet draws it.
    package func pigPopUpSurface(_ colour: Color = .pigSurface, radius: CGFloat = PigRadius.hero) -> some View {
        modifier(PigPopUpOwnSurface(colour: colour, radius: radius))
    }
}

extension View {
    /// A pop-up card's own padding; in the iPhone's sheet the sheet's, which clears the grab bar.
    package func pigPopUpPadding(_ own: EdgeInsets) -> some View { modifier(PigPopUpOwnPadding(own: own)) }
}

private struct PigPopUpOwnPadding: ViewModifier {
    let own: EdgeInsets
    @Environment(\.pigPopUpInSheet) private var inSheet

    func body(content: Content) -> some View { content.padding(inSheet ? PigSheetMetrics.padding : own) }
}

private struct PigPopUpOwnWidth: ViewModifier {
    let width: CGFloat
    let alignment: Alignment
    @Environment(\.pigPopUpInSheet) private var inSheet

    func body(content: Content) -> some View {
        content.frame(minWidth: inSheet ? 0 : width, maxWidth: inSheet ? .infinity : width, alignment: alignment)
    }
}

private struct PigPopUpOwnSurface: ViewModifier {
    let colour: Color
    let radius: CGFloat
    @Environment(\.pigPopUpInSheet) private var inSheet

    func body(content: Content) -> some View {
        content.background(inSheet ? Color.clear : colour, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

#if os(iOS)
/// How tall a sheet is and who scrolls a long one.
nonisolated package enum PigSheetFit: Equatable, Sendable {
    /// As tall as its content; one taller than the room scrolls, all of it.
    case scrolls
    /// As tall as its content, which holds its own scroll view (a heading that stays above a list).
    case ownScroll
    /// All the room, whatever it holds (a list that loads as it goes).
    case tall
}

/// A pop-up on the iPhone: its content on the sheet (above).
package struct PigPopUpSheet<Content: View>: View {
    package let fit: PigSheetFit
    package let close: () -> Void
    @ViewBuilder package let content: () -> Content
    @Environment(\.pigPopUpCard) private var card
    @Environment(\.pigPopUpHost) private var host
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// How far down a finger has pulled it.
    @State private var pulled: CGFloat = 0
    /// How much of it is up (`PigPopUpMotion.sheetShown`), following the host's stage on the sheet's own curve.
    @State private var up: Double = 0
    @State private var height: CGFloat = 0

    package var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let screen = CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                                height: proxy.size.height + insets.top + insets.bottom)
            ZStack(alignment: .bottom) {
                // In a cover (no host) nothing else takes the tap outside.
                if card == nil {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                }
                sheet(room: PigSheetMetrics.tallest(screen: screen, foot: insets.bottom), foot: insets.bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .pigPopUpBackground()
    }

    private func sheet(room: CGFloat, foot: CGFloat) -> some View {
        let stage = card?.stage ?? .open
        let reduceMotion = card?.reduceMotion ?? systemReduceMotion
        let shape = UnevenRoundedRectangle(topLeadingRadius: PigSheetMetrics.corner, topTrailingRadius: PigSheetMetrics.corner,
                                           style: .continuous)
        return Group {
            switch fit {
            case .scrolls:
                PigSheetHug(most: room) {
                    ScrollView(.vertical) { content().frame(maxWidth: .infinity) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .pigSheetPullsToClose(close: requestClose)
                }
            case .ownScroll:
                PigSheetHug(most: room) { content().frame(maxWidth: .infinity) }
            case .tall:
                content().frame(maxWidth: .infinity).frame(height: room, alignment: .top)
            }
        }
        .environment(\.pigPopUpInSheet, true)
        .overlay(alignment: .top) { grab }
        .padding(.bottom, -PigSheetMetrics.footOverlap(foot))
        .contentShape(Rectangle())
        .gesture(pull)
        .clipShape(PigSheetClip(corner: PigSheetMetrics.corner))
        .background { shape.fill(Color.pigSurface).ignoresSafeArea(edges: [.bottom, .horizontal]) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .offset(y: pulled)
        // #674: not `animation(_:body:)`, whose offset jumped to its new place instead of moving there.
        .offset(y: reduceMotion ? 0 : ((height > 0 ? height : room) + foot) * CGFloat(1 - up))
        .onChange(of: stage, initial: true) { _, now in
            // In a cover (no host) the cover brings it: in place from the start.
            withAnimation(card == nil ? nil : PigMotion.popUp(PigPopUpMotion.sheetCurve(into: now, reduceMotion: reduceMotion))) {
                up = PigPopUpMotion.sheetShown(now, reduceMotion: reduceMotion)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("pop.sheet")
    }

    /// Through the host when hosted, so a sheet kept up while it saves stays (`pigPopUpDismissDisabled`).
    private func requestClose() {
        if let host, card != nil { host.requestClose() } else { close() }
    }

    private var grab: some View {
        Capsule().fill(Color.pigText.opacity(0.35))
            .frame(width: PigSheetMetrics.grab.width, height: PigSheetMetrics.grab.height)
            .padding(.top, PigSheetMetrics.grabTop)
            .frame(maxWidth: .infinity, minHeight: PigSheetMetrics.grabStrip, alignment: .top)
            .contentShape(Rectangle())
            .highPriorityGesture(pull)
            .accessibilityHidden(true)
    }

    /// A pull down follows the finger. A list inside keeps its own scrolling (its gesture wins over this one).
    private var pull: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { pulled = max(0, $0.translation.height) }
            .onEnded { value in
                if PigSheetMetrics.closes(dragged: value.translation.height, predicted: value.predictedEndTranslation.height,
                                          height: height) {
                    requestClose()
                }
                // Still up (it was let go early, or its content keeps it up while it saves): back into place.
                if card == nil || host?.stage != .after { withAnimation(PigMotion.popUp(.settle(response: 0.3, damping: 1))) { pulled = 0 } }
            }
    }

    package init(fit: PigSheetFit = .scrolls, close: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.fit = fit
        self.close = close
        self.content = content
    }
}

/// As tall as its content would be, never more than `most` (its scroll view scrolls from there).
private struct PigSheetHug: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let list = subviews.first else { return .zero }
        let ideal = list.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, most))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The sheet's rounded top; its sides and foot run on past the safe area, so nothing is cut there.
nonisolated private struct PigSheetClip: Shape {
    let corner: CGFloat

    func path(in rect: CGRect) -> Path {
        let past: CGFloat = 200
        return UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + past))
    }
}

extension View {
    /// A list scrolling inside the sheet: pulled down well past its top and let go, it closes the sheet.
    package func pigSheetPullsToClose(close: @escaping () -> Void) -> some View {
        modifier(PigSheetPullsToClose(close: close))
    }
}

private struct PigSheetPullsToClose: ViewModifier {
    let close: () -> Void
    /// How far past its top the list is, kept out of the view's state (it changes on every frame of a scroll).
    @State private var top = Past()

    private final class Past { var pull: CGFloat = 0 }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) } action: { _, now in
                top.pull = now
            }
            .onScrollPhaseChange { old, new in
                if old == .interacting, new != .interacting, top.pull >= PigSheetMetrics.overscroll { close() }
            }
    }
}
#endif
