import SwiftUI

// Brand 1.8 §14 (maroge1990/PigTV#280, the owner's picks of 11 Nov 2026): the shared parts that draw a page's states
// (`PageState`). One API each:
// - Loading (L1): `PigLoadingPage(identifier:) { … }` around a page's placeholder layout, built from `PigPlaceholderBar`,
//   `PigPlaceholderDisc` and `PigPlaceholderBlock`: neutral shapes where the content will sit, no words, pulsing gently
//   (still under Reduce Motion); VoiceOver hears one "Loading" for the page. The header, tabs and title stay real.
// - Empty (E1): `PigEmptyState(title:text:action:)`: the small pig mark, a title, one sentence and the page's one action,
//   centred; on Apple TV the action takes focus when the state appears.
// - Error (R1): `PigErrorState(failure:retry:)`: the Offline screen's pig in its retry ring (`RetryRing`), what happened,
//   what still works, the countdown to the automatic retry and "Try again" (focused on Apple TV).
// - Stale (R1, content on screen): `PigStaleNotice(since:retry:)`: a slim notice above the content, "Try again" beside it.
// A page fills its scroll area with a whole-page state with `pigStateFillsPage()`.

/// Sizes of the state parts.
nonisolated package enum PigStateMetrics {
    #if os(tvOS)
    package static let emptyMark: CGFloat = 110
    package static let ring: CGFloat = 200
    package static let ringWidth: CGFloat = 8
    package static let ringMark: CGFloat = 104
    package static let textWidth: CGFloat = 1000
    package static let title: Font = .system(size: PigType.pageTitle, weight: .heavy)
    package static let text: Font = .system(size: PigType.body)
    package static let countdown: Font = .system(size: PigType.body, weight: .medium)
    package static let notice: Font = .system(size: PigType.body, weight: .medium)
    package static let noticeIcon: Font = .system(size: PigType.cardTitle, weight: .semibold)
    #else
    package static var emptyMark: CGFloat { phone ? 64 : 72 }
    package static var ring: CGFloat { phone ? 130 : 140 }
    package static let ringWidth: CGFloat = 6
    package static var ringMark: CGFloat { phone ? 66 : 70 }
    package static let textWidth: CGFloat = 520
    package static let title: Font = .title2.bold()
    package static let text: Font = .body
    package static let countdown: Font = .subheadline
    package static let notice: Font = .footnote.weight(.medium)
    package static let noticeIcon: Font = .subheadline.weight(.semibold)
    private static var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    #endif
    /// The stale notice's outline.
    /// S7 (D-85): a notice's warning tint (it was a 2 pt warning outline).
    package static let noticeTint: Double = 0.14
}

/// #280 (one rule on every page, Apple TV; review of 204–205, M5): a state's button never takes focus from a control that
/// has it (the tab bar, where the viewer may be moving from tab to tab, or a banner row a league's answer arrived under);
/// it claims focus only when focus would otherwise be nowhere (nothing focused, or the focused control has just left the
/// screen with the content it belonged to). Down reaches it from above (it is the page's default focus).
package enum PigStateFocus {
    @MainActor package static func mayTake() -> Bool {
        #if os(tvOS)
        // The scene's focus system (UIScreen.focusedItem asserts in a scene-based app).
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        let system = window.flatMap { UIFocusSystem.focusSystem(for: $0) }
        return mayTake(focused: system?.focusedItem)
        #else
        return false
        #endif
    }

    /// Pure, for the tests: whether `focused` (the focus system's item) leaves focus nowhere.
    @MainActor package static func mayTake(focused: UIFocusItem?) -> Bool {
        guard let focused else { return true }
        // A view that has left its window (the placeholder or old content the state replaced) holds focus for nothing.
        if let view = focused as? UIView { return view.window == nil }
        // Any other item (SwiftUI's own focusable content, a tab bar item) is a control that has focus.
        return false
    }
}

/// The page's one action in an empty state.
package struct PigStateAction {
    package let label: String
    package var systemImage: String? = nil
    /// The rose primary; false where the screen already has one (one rose per screen): the secondary style.
    package var prominent = true
    package let run: () -> Void

    package init(label: String, systemImage: String? = nil, prominent: Bool = true, run: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.prominent = prominent
        self.run = run
    }
}

private extension View {
    @ViewBuilder func pigStateButton(prominent: Bool) -> some View {
        if prominent { pigPrimaryButton() } else { pigSecondaryButton() }
    }
}

extension View {
    /// A whole-page state (loading, empty, failed) fills its scroll view's height, centred.
    package func pigStateFillsPage() -> some View {
        containerRelativeFrame(.vertical, alignment: .center)
    }
}

// MARK: Empty (E1)

package struct PigEmptyState: View {
    package let title: String
    package let text: String
    package var action: PigStateAction? = nil
    package var identifier: String = "page.empty"
    /// Round 53 (R53TvRecEmpty): the TV Recordings banner draws the words alone, without the pig.
    package var showsMark = true
    /// Above and below the words (1.6.2 item 31: the TV Recordings hero's place is the banner's height).
    package var verticalPadding: CGFloat = PigSpacing.empty
    #if os(tvOS)
    @FocusState private var focused: Bool
    #endif

    package var body: some View {
        VStack(spacing: PigSpacing.m) {
            if showsMark {
                PigBrandMark(width: PigStateMetrics.emptyMark, height: PigStateMetrics.emptyMark * 797 / 1000)
            }
            Text(title).font(PigStateMetrics.title).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            // 1.17.0 (item 9): an empty state with no hint line draws the title alone.
            if !text.isEmpty {
                Text(text).font(PigStateMetrics.text).foregroundStyle(Color.pigSecondary).multilineTextAlignment(.center)
                    .frame(maxWidth: PigStateMetrics.textWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let action {
                Button(action: action.run) {
                    if let image = action.systemImage { Label(action.label, systemImage: image) } else { Text(action.label) }
                }
                .pigStateButton(prominent: action.prominent)
                #if os(iOS)
                .controlSize(.large)
                #elseif os(tvOS)
                .focused($focused)
                .onAppear { if PigStateFocus.mayTake() { focused = true } }
                #endif
                .padding(.top, PigSpacing.s)
                .accessibilityIdentifier("\(identifier).action")
            }
        }
        .padding(.vertical, verticalPadding).padding(.horizontal, PigSpacing.l)
        .frame(maxWidth: .infinity)
        #if os(tvOS)
        .defaultFocus($focused, true)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    package init(
        title: String,
        text: String,
        action: PigStateAction? = nil,
        identifier: String = "page.empty",
        showsMark: Bool = true,
        verticalPadding: CGFloat = PigSpacing.empty
    ) {
        self.title = title
        self.text = text
        self.action = action
        self.identifier = identifier
        self.showsMark = showsMark
        self.verticalPadding = verticalPadding
    }
}

// MARK: Error (R1)

package struct PigErrorState: View {
    package let failure: PageFailure
    /// Loads the page again; the countdown starts over when it returns.
    package let retry: () async -> Void
    package var identifier: String = "page.error"
    /// The model's own next request (its polling): the ring and countdown follow it and the view keeps no timer of its
    /// own. Without one (a model that does not poll) the view retries every 20 s itself.
    package var schedule: RefreshSchedule? = nil
    /// When the countdown to the next automatic attempt began (the last attempt, or the state appearing).
    @State private var started = Date()
    @State private var trying = false
    #if os(tvOS)
    @FocusState private var focused: Bool
    #endif

    package var body: some View {
        VStack(spacing: PigSpacing.l) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: PigSpacing.l) {
                    RetryRing(fraction: trying ? 1 : fraction(now: context.date),
                              ring: PigStateMetrics.ring, ringWidth: PigStateMetrics.ringWidth, mark: PigStateMetrics.ringMark)
                    VStack(spacing: PigSpacing.s) {
                        Text(failure.title).font(PigStateMetrics.title).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(failure.message) \(failure.stillWorks)").font(PigStateMetrics.text)
                            .foregroundStyle(Color.pigSecondary).multilineTextAlignment(.center)
                            .frame(maxWidth: PigStateMetrics.textWidth)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("\(identifier).message")
                    }
                    Text(countdown(now: context.date))
                        .font(PigStateMetrics.countdown).pigFigures()
                        .foregroundStyle(Color.pigSecondary)
                        .accessibilityIdentifier("\(identifier).countdown")
                }
            }
            Button { Task { await attempt() } } label: { Label(PageWords.tryAgain, systemImage: "arrow.clockwise") }
                .pigPrimaryButton()
                #if os(iOS)
                .controlSize(.large)
                #elseif os(tvOS)
                .focused($focused)
                .onAppear { if PigStateFocus.mayTake() { focused = true } }
                #endif
                .accessibilityIdentifier("\(identifier).retry")
        }
        .padding(.vertical, PigSpacing.empty).padding(.horizontal, PigSpacing.l)
        .frame(maxWidth: .infinity)
        #if os(tvOS)
        .defaultFocus($focused, true)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .task(id: started) {
            // One retry clock (#280): only a page whose model does not poll retries from here, 20 s after the last attempt
            // (as the Offline screen); otherwise the model's next scheduled request is the retry.
            guard Self.ownsRetryClock(schedule: schedule) else { return }
            do { try await Task.sleep(for: .seconds(RetryCountdown.period)) } catch { return }
            await attempt()
        }
    }

    /// Whether the view runs the automatic retry itself (pure, PageStateTests).
    nonisolated package static func ownsRetryClock(schedule: RefreshSchedule?) -> Bool { schedule == nil }

    private func fraction(now: Date) -> Double {
        schedule?.fraction(now: now) ?? RetryCountdown.fraction(from: started, now: now)
    }

    private func countdown(now: Date) -> String {
        let seconds = schedule?.remaining(now: now) ?? RetryCountdown.remaining(from: started, now: now)
        return trying || seconds == 0 ? PageWords.tryingAgain : RetryCountdown.text(seconds)
    }

    private func attempt() async {
        guard !trying else { return }
        trying = true
        await retry()
        trying = false
        started = Date()
    }

    package init(
        failure: PageFailure,
        retry: @escaping () async -> Void,
        identifier: String = "page.error",
        schedule: RefreshSchedule? = nil
    ) {
        self.failure = failure
        self.retry = retry
        self.identifier = identifier
        self.schedule = schedule
    }
}

// MARK: Stale (R1, content on screen)

package struct PigStaleNotice: View {
    /// When what is shown was received.
    package let since: Date?
    package let retry: () async -> Void
    package var identifier: String = "page.stale"
    @State private var trying = false

    package var body: some View {
        HStack(spacing: PigSpacing.m) {
            Image(systemName: "exclamationmark.triangle").font(PigStateMetrics.noticeIcon).foregroundStyle(Color.pigWarning)
                .accessibilityHidden(true)
            Text(PageWords.stale(since: since)).font(PigStateMetrics.notice).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier).text")
            Spacer(minLength: PigSpacing.s)
            Button {
                guard !trying else { return }
                Task {
                    trying = true
                    await retry()
                    trying = false
                }
            } label: { Label(trying ? PageWords.tryingAgain : PageWords.tryAgain, systemImage: "arrow.clockwise") }
                .pigSecondaryButton()
                .accessibilityIdentifier("\(identifier).retry")
        }
        .padding(.leading, PigSpacing.l).padding(.trailing, PigSpacing.s).padding(.vertical, PigSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        // S7 (D-85): the warning tint, no outline.
        .background(Color.pigWarning.opacity(PigStateMetrics.noticeTint), in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        #if os(tvOS)
        .focusSection()
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    package init(since: Date?, retry: @escaping () async -> Void, identifier: String = "page.stale") {
        self.since = since
        self.retry = retry
        self.identifier = identifier
    }
}

// MARK: Loading (L1)

/// The placeholder shapes' sizes: a line of text, a title line, a chip or button, a badge.
nonisolated package enum PigPlaceholderMetrics {
    #if os(tvOS)
    package static let line: CGFloat = 22
    package static let title: CGFloat = 32
    package static let chip: CGFloat = 56
    package static let disc: CGFloat = 32
    package static let rowHeight: CGFloat = 44
    #else
    package static let line: CGFloat = 12
    package static let title: CGFloat = 20
    package static let chip: CGFloat = 34
    package static let disc: CGFloat = 24
    package static let rowHeight: CGFloat = 30
    #endif
    /// How dim a placeholder gets at the bottom of its pulse, and half the pulse's period.
    package static let pulseLow: Double = 0.45
    package static let pulseHalf: Double = 0.8
}

/// A line of text that has not come yet.
package struct PigPlaceholderBar: View {
    package var width: CGFloat? = nil
    package var height: CGFloat = PigPlaceholderMetrics.line
    package var body: some View {
        // At most `width` (all of it when nil), narrower when the space is: a bar never pushes its card wider.
        Capsule().fill(Color.pigBorder).frame(maxWidth: width ?? .infinity).frame(height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    package init(width: CGFloat? = nil, height: CGFloat = PigPlaceholderMetrics.line) {
        self.width = width
        self.height = height
    }
}

/// A button or chip that has not come yet: `width` wide, side by side with others. Where the row is narrower (an iPad in
/// portrait), it gives way rather than widening the page (#280, review of 207: a fixed width pushed the Sport front's
/// loading state, and the real header with it, past both edges).
package struct PigPlaceholderChip: View {
    package var width: CGFloat
    package var body: some View {
        Capsule().fill(Color.pigBorder)
            .frame(minWidth: 0, idealWidth: width, maxWidth: width)
            .frame(height: PigPlaceholderMetrics.chip)
    }

    package init(width: CGFloat) {
        self.width = width
    }
}

/// A badge, logo or avatar that has not come yet.
package struct PigPlaceholderDisc: View {
    package var size: CGFloat = PigPlaceholderMetrics.disc
    package var body: some View { Circle().fill(Color.pigBorder).frame(width: size, height: size) }

    package init(size: CGFloat = PigPlaceholderMetrics.disc) {
        self.size = size
    }
}

/// A card, banner or list surface, with the shapes of what it will hold.
package struct PigPlaceholderBlock<Content: View>: View {
    package var width: CGFloat? = nil
    package var height: CGFloat? = nil
    package var radius: CGFloat = PigRadius.card
    package var inset: CGFloat = PigSpacing.l
    @ViewBuilder package var content: Content

    package var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(inset)
            .frame(width: width, height: height, alignment: .topLeading)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    package init(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        radius: CGFloat = PigRadius.card,
        inset: CGFloat = PigSpacing.l,
        @ViewBuilder content: () -> Content
    ) {
        self.width = width
        self.height = height
        self.radius = radius
        self.inset = inset
        self.content = content()
    }
}

extension PigPlaceholderBlock where Content == Color {
    /// A plain surface. (#280: its content is a clear colour, not EmptyView, which drops every modifier, so the surface
    /// was never drawn.)
    package init(width: CGFloat? = nil, height: CGFloat? = nil, radius: CGFloat = PigRadius.card) {
        self.init(width: width, height: height, radius: radius) { Color.clear }
    }
}

/// A page's placeholder layout: pulsing gently (still under Reduce Motion), not focusable or pressable, one "Loading"
/// for VoiceOver.
package struct PigLoadingPage<Content: View>: View {
    package var identifier: String = "page.loading"
    @ViewBuilder package var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    package var body: some View {
        content
            .opacity(dim && !reduceMotion ? PigPlaceholderMetrics.pulseLow : 1)
            .allowsHitTesting(false)
            #if os(tvOS)
            .focusable(false)
            #endif
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PageWords.loading)
            .accessibilityIdentifier(identifier)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: PigPlaceholderMetrics.pulseHalf).repeatForever(autoreverses: true)) { dim = true } // motion: L1's pulse (owner's pick, 11 Nov)
            }
    }

    package init(identifier: String = "page.loading", @ViewBuilder content: () -> Content) {
        self.identifier = identifier
        self.content = content()
    }
}

// MARK: Placeholder parts shared by the page layouts

/// A card in a rail: a kicker, a title and a line.
package struct PigPlaceholderCard: View {
    package var width: CGFloat? = nil
    package var height: CGFloat
    package var body: some View {
        PigPlaceholderBlock(width: width, height: height, inset: PigSpacing.m) {
            VStack(alignment: .leading, spacing: PigSpacing.xs) {
                PigPlaceholderBar(width: 110)
                PigPlaceholderBar(width: 240, height: PigPlaceholderMetrics.title)
                PigPlaceholderBar(width: 190)
            }
        }
    }

    package init(width: CGFloat? = nil, height: CGFloat) {
        self.width = width
        self.height = height
    }
}

/// A section's title line.
package struct PigPlaceholderTitle: View {
    package var width: CGFloat = 300
    package var body: some View { PigPlaceholderBar(width: width, height: PigPlaceholderMetrics.title) }

    package init(width: CGFloat = 300) {
        self.width = width
    }
}

/// A list of rows: a badge, a name and a value each.
package struct PigPlaceholderRows: View {
    package var count: Int
    package var badge = true
    package var body: some View {
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            ForEach(0..<count, id: \.self) { _ in
                HStack(spacing: PigSpacing.m) {
                    if badge { PigPlaceholderDisc() }
                    PigPlaceholderBar(width: 200)
                    Spacer(minLength: 0)
                    PigPlaceholderBar(width: 80)
                }
                .frame(height: PigPlaceholderMetrics.rowHeight)
            }
        }
    }

    package init(count: Int, badge: Bool = true) {
        self.count = count
        self.badge = badge
    }
}

/// A grid of game cards, `columns` across (or as many as fit: cards of `cardWidth`, or at least `minimum` wide and
/// sharing the row, as the real grid's columns are).
package struct PigPlaceholderGrid: View {
    package var count: Int
    package var cardWidth: CGFloat?
    package var cardHeight: CGFloat
    package var columns: Int? = nil
    package var minimum: CGFloat? = nil
    package var gap: CGFloat

    package var body: some View {
        let items: [GridItem] = columns.map { Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: $0) }
            ?? [GridItem(.adaptive(minimum: cardWidth ?? minimum ?? 260, maximum: cardWidth ?? .infinity), spacing: gap,
                         alignment: .topLeading)]
        LazyVGrid(columns: items, alignment: .leading, spacing: gap) {
            ForEach(0..<count, id: \.self) { _ in PigPlaceholderCard(width: columns == nil ? cardWidth : nil, height: cardHeight) }
        }
    }

    package init(
        count: Int,
        cardWidth: CGFloat? = nil,
        cardHeight: CGFloat,
        columns: Int? = nil,
        minimum: CGFloat? = nil,
        gap: CGFloat
    ) {
        self.count = count
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.columns = columns
        self.minimum = minimum
        self.gap = gap
    }
}
