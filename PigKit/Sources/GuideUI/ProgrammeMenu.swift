import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import RecordingsUI
import SportUI

/// What each item does, supplied by the screen that opens the menu: whether the card stays (with the error to show in
/// it, if any) or closes, then runs the item's next step.
struct ProgrammeMenuActions {
    var run: (ProgrammeMenuItem) async -> ProgrammeMenuOutcome
}

/// 1.12.0 (Codex V1, R2 #11): what an item did. The card closes itself (`ProgrammeMenuOverlay`: on the TV the shared
/// close plays first), then `then` runs. Before, the screen let the card go at once, so on the TV it only faded out.
enum ProgrammeMenuOutcome {
    /// It did not work, or did nothing: the card stays, showing `error` if any.
    case stays(error: String?)
    /// It worked: the card closes, then the next step (a page, a pop-up) runs.
    case closes(then: @MainActor () -> Void)
}

/// The card (Apple TV, iPad): the programme's title and channel, RECORD with its three items, a divider, then the rest.
/// Back (Menu) closes it; focus starts on its first item.
struct ProgrammeMenuCard: View {
    let subject: ProgrammeMenuSubject
    let items: [ProgrammeMenuItem]
    let choose: (ProgrammeMenuItem) -> Void
    let close: () -> Void
    var busy: ProgrammeMenuItem? = nil
    var error: String? = nil
    @FocusState private var focus: String?

    var body: some View {
        fitted
        .padding(EdgeInsets(top: PigSpacing.l, leading: PigSpacing.m, bottom: PigSpacing.m, trailing: PigSpacing.m))
        .frame(width: Self.width, alignment: .leading)
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .shadow(color: Color.pigShadow.opacity(0.7), radius: 50, y: 40)
        #if os(tvOS)
        .focusSection()
        .defaultFocus($focus, items.first?.id)
        .onExitCommand(perform: close)
        #endif
        .onAppear { focus = items.first?.id }
    }

    /// #255: on a short screen (iPhone landscape) the card is capped by its overlay and its rows scroll; they ran off the
    /// bottom of the screen. When they fit, nothing changes.
    @ViewBuilder
    private var fitted: some View {
        #if os(tvOS)
        content
        #else
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.visible).accessibilityIdentifier("menu.scroll")
        }
        #endif
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: PigSpacing.xs) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                Text(subject.title).font(Self.titleFont).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                #if os(tvOS)
                // #279: at 23 pt on the television the channel and times can need a second line.
                Text(subject.subtitle).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .pigFigures().lineLimit(2).fixedSize(horizontal: false, vertical: true)
                #else
                Text(subject.subtitle).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .pigFigures().lineLimit(1)
                #endif
            }
            .padding(.horizontal, PigSpacing.s).padding(.bottom, PigSpacing.s)
            .accessibilityElement(children: .combine)
            let record = items.filter(\.isRecordSection)
            if !record.isEmpty {
                Text("Record").font(Self.sectionFont).foregroundStyle(Color.pigSecondary)
                    .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                    .accessibilityAddTraits(.isHeader)
                ForEach(record) { item in row(item) }
                Rectangle().fill(Color.pigBorder).frame(height: 1).padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.s)
                    .accessibilityHidden(true)
            }
            ForEach(items.filter { !$0.isRecordSection }) { item in row(item) }
            if let error {
                Text(error).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, PigSpacing.s).padding(.top, PigSpacing.xs)
            }
        }
    }

    private func row(_ item: ProgrammeMenuItem) -> some View {
        Button { choose(item) } label: {
            HStack(spacing: PigSpacing.m) {
                if item.isRecordSection {
                    // D-85 (rules 14, 41): the rose ring (will record) on "Record this"; the other rows keep its place.
                    if let mark = Self.recordMark(item.id) {
                        PigRecordingMark(state: mark, size: Self.dot).accessibilityHidden(true)
                    } else {
                        Color.clear.frame(width: Self.dot, height: Self.dot).accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(item.title).font(item.isRecordSection ? Self.itemFont : Self.moreFont)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let detail = item.detail {
                        Text(detail).font(Self.subtitleFont).foregroundStyle(Color.pigSecondary).pigFigures()
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if busy == item { ProgressView() }
            }
            .padding(.horizontal, PigSpacing.m).padding(.vertical, item.isRecordSection ? PigSpacing.m : PigSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigMenuRowStyle())
        .focused($focus, equals: item.id)
        .disabled(busy != nil || !item.isAvailable)
        .opacity(item.isAvailable ? 1 : 0.45)
        .accessibilityLabel(item.accessibilityTitle)
        .accessibilityIdentifier("menu.\(item.id)")
    }

    /// The mark before a record row: the rose ring on "Record this", none on the others.
    nonisolated static func recordMark(_ id: String) -> PigRecordingState? { id == "recordThis" ? .willRecord : nil }

    #if os(tvOS)
    static let width: CGFloat = 520
    static let dot: CGFloat = 14
    static let titleFont: Font = .system(size: PigType.cardTitle, weight: .heavy)
    static let subtitleFont: Font = .system(size: PigType.caption)
    static let sectionFont: Font = .system(size: PigType.caption, weight: .bold)
    static let itemFont: Font = .system(size: PigType.body, weight: .bold)
    static let moreFont: Font = .system(size: PigType.secondary, weight: .semibold)
    #else
    static let width: CGFloat = 360
    static let dot: CGFloat = 10
    static let titleFont: Font = .title3.weight(.heavy)
    static let subtitleFont: Font = .footnote
    static let sectionFont: Font = .caption2.weight(.bold)
    static let itemFont: Font = .body.weight(.bold)
    static let moreFont: Font = .body.weight(.semibold)
    #endif
}

/// The card's place beside the focused programme: on its right when the programme is in the left half of the screen,
/// else on its left, vertically centred on it and kept on screen. Pure; tested.
nonisolated enum ProgrammeMenuPlacement {
    static let margin: CGFloat = 24

    static func origin(card: CGSize, beside anchor: CGRect, in bounds: CGSize, gap: CGFloat = 20, margin: CGFloat = margin) -> CGPoint {
        var x = anchor.midX < bounds.width / 2 ? anchor.maxX + gap : anchor.minX - gap - card.width
        x = min(max(margin, x), max(margin, bounds.width - margin - card.width))
        var y = anchor.midY - card.height / 2
        y = min(max(margin, y), max(margin, bounds.height - margin - card.height))
        return CGPoint(x: x, y: y)
    }
}

/// The menu over a screen: the screen dimmed, the card beside `anchor` (window coordinates). Tapping outside closes it
/// on touch; Menu closes it on the TV.
/// 1.12.0 (Codex R2 #11): on the Apple TV the menu is a pop-up like the rest: the S16 backdrop (the page's capture
/// blurred 6 pt under the 15 % media-canvas scrim, solid under Reduce Transparency: `pigPopUpOverlayBackground`) and
/// the fade and grow (`PigPopUpMotion`, the card about its own centre from 94 %), still anchored beside its programme
/// with its focus as before. Before, it drew a 70 % canvas scrim of its own and faded in and out with the standard
/// motion. The iPad keeps its scrim (it has no page capture).
/// Codex V1: every close (Menu, an item that worked, an outside play) plays the shared close, then the Guide lets it go,
/// then the item's next step runs (`dismiss(then:)`). Before, an item that worked or an outside play let it go at once
/// and it only faded out.
struct ProgrammeMenuOverlay: View {
    let subject: ProgrammeMenuSubject
    let anchor: CGRect
    let now: Date
    let actions: ProgrammeMenuActions
    let close: () -> Void
    @State private var size = CGSize(width: ProgrammeMenuCard.width, height: 400)
    @State private var busy: ProgrammeMenuItem?
    @State private var error: String?
    #if os(tvOS)
    /// The menu's motion and its capture of the page, as a pop-up cover's.
    @State private var cover = PigPopUpCoverState()
    /// Codex V2: the close under way and the item's step queued behind it (an outside play drops the step).
    @State private var closer = ProgrammeMenuClose()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            let local = anchor.offsetBy(dx: -frame.minX, dy: -frame.minY)
            let origin = ProgrammeMenuPlacement.origin(card: size, beside: local, in: geometry.size)
            ZStack(alignment: .topLeading) {
                #if os(tvOS)
                Color.clear
                if cover.capture != nil {
                    // The capture is drawn at the start values (no blur yet): now it opens, so the blur grows from none.
                    Color.clear.onAppear { cover.appeared() }
                }
                #else
                Color.pigCanvas.opacity(0.7)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                #endif
                ProgrammeMenuCard(subject: subject, items: ProgrammeMenu.items(subject, now: now), choose: choose,
                                  close: { dismiss() }, busy: busy, error: error)
                    #if os(tvOS)
                    .pigPopUpCard(width: .narrow)
                    .environment(\.pigPopUpCover, cover)
                    .animation(PigMotion.popUp(PigPopUpMotion.fadeCurve(into: cover.stage, reduceMotion: reduceMotion))) {
                        $0.opacity(PigPopUpMotion.cardOpacity(cover.stage, reduceMotion: reduceMotion))
                    }
                    #endif
                    // #255: never taller than the screen less the placement's margins (its rows scroll instead).
                    .frame(maxHeight: max(200, geometry.size.height - 2 * ProgrammeMenuPlacement.margin))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .ignoresSafeArea()
        #if os(tvOS)
        .pigPopUpOverlayBackground(cover)
        .onAppear { begin() }
        // Codex V1: an outside play closes it with the same close (the Guide leaves it to the menu on the TV).
        // Codex V2: and drops an item's next step queued behind a close already playing (the outside play is next).
        .closesForOutsidePlay { closer.dropPending(); dismiss() }
        // It comes and goes by its own motion: every close (Menu, an item that worked, an outside play) has played
        // before the Guide lets it go, so nothing is left to fade. Before, an item that worked faded it out only.
        .transition(.identity)
        #else
        .transition(.opacity)
        #endif
    }

    #if os(tvOS)
    /// Its first frame is drawn at the start values (nothing shows): the page is captured. It opens once the capture is
    /// drawn (above), or at once with none (the backdrop is the plain dim).
    private func begin() {
        cover.capture = PigPopUpCapture.screen()
        if cover.capture == nil { cover.appeared() }
    }
    #endif

    /// Every close (Menu, an item that worked, an outside play): on the TV the shared close plays (the fade, the card
    /// shrinking to 97 % about its centre, still beside its programme), then the Guide lets the menu go, then `then` runs
    /// (the item's next step). The iPad lets it go at once, then `then`, as before. A close already playing wins.
    /// Codex V2: the step waits in `closer`, which an outside play during the close empties.
    private func dismiss(then: (@MainActor () -> Void)? = nil) {
        #if os(tvOS)
        guard cover.stage != .after, closer.begin(then: then) else { return }
        cover.stage = .after
        let seconds = PigPopUpMotion.closeSeconds(reduceMotion: reduceMotion)
        let close = self.close
        let closer = self.closer
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            close()
            closer.finish()?()
        }
        #else
        close()
        then?()
        #endif
    }

    private func choose(_ item: ProgrammeMenuItem) {
        #if os(tvOS)
        guard cover.stage != .after else { return } // closing: no other item
        #endif
        busy = item
        error = nil
        Task {
            let outcome = await actions.run(item)
            busy = nil
            switch outcome {
            case .stays(let failure): error = failure
            case .closes(let then): dismiss(then: then)
            }
        }
    }
}
