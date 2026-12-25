import SwiftUI
import GuideUI
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore
import SportUI

// Sign in (D-44 batch 6, R5-SignIn-*): first the server, then two big tiles: Pair with browser (recommended) and
// Username and password. Pairing shows its code; the password tile opens the two fields.

/// Where Sign in is (pure, `SignInStepTests`).
nonisolated enum SignInStep: Equatable, Sendable {
    /// Step 1: the server's address.
    case server
    /// Step 2: how to sign in (the two tiles).
    case method
    /// Step 2, Username and password chosen.
    case password

    /// Sign in opens on the tiles when an address is known, unless the viewer asked for a different server.
    static func opening(server: String, askServer: Bool) -> SignInStep {
        askServer || server.trimmingCharacters(in: .whitespaces).isEmpty ? .server : .method
    }

    /// "pigtv.local:3000" from the saved address (scheme and trailing slash left out).
    static func shortAddress(_ server: String) -> String {
        var text = server.trimmingCharacters(in: .whitespaces)
        for scheme in ["http://", "https://"] where text.lowercased().hasPrefix(scheme) { text.removeFirst(scheme.count) }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }
}

package struct OnboardingView: View {
    @Bindable package var model: AppModel
    /// #647: opened from the Offline screen ("Use a different server"): the server step goes back to it.
    private let back: (() -> Void)?
    @State private var step: SignInStep? = OnboardingView.fixtureStep
    #if os(tvOS)
    @FocusState private var focus: SignInFocus?
    private enum SignInFocus: Hashable { case address, pair, password, username }
    /// #49 (#280): the field a step change asked for, taken when that step appears (it waited 200 ms before).
    @State private var pendingField = PendingUntil<SignInStep>()
    #endif

    /// #280: PIGTV_UI_TEST_SIGNIN_STEP=password opens on the password step (with PIGTV_UI_TEST_SIGNIN_ERROR=password, its
    /// note), DEBUG only.
    private static var fixtureStep: SignInStep? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIGTV_UI_TEST_SIGNIN_STEP"] == "password" { return .password }
        #endif
        return nil
    }

    private var current: SignInStep { step ?? SignInStep.opening(server: model.serverText, askServer: model.signInAtServer) }

    package var body: some View {
        ZStack {
            PigPageBackground()
            ScrollView {
                VStack(spacing: SignInMetrics.spacing) {
                    brand
                    if let pairing = model.pairing {
                        serverChip
                        pairingCard(pairing)
                    } else {
                        switch current {
                        case .server: serverStep.onAppear { takeField(.server) }
                        case .method: serverChip; methodStep.onAppear { takeField(.method) }
                        case .password: serverChip; passwordStep.onAppear { takeField(.password) }
                        }
                    }
                }
                .padding(.horizontal, SignInMetrics.sidePadding).padding(.vertical, SignInMetrics.topPadding)
                .frame(maxWidth: SignInMetrics.width)
                .frame(maxWidth: .infinity)
            }
        }
        #if os(tvOS)
        .buttonStyle(PigSecondaryButtonStyle())
        #endif
    }

    private func go(_ next: SignInStep) {
        // #280: a note belongs to the attempt that made it; another step starts clean (what was typed stays). A refused
        // saved sign-in's note stays on the tiles, where it is retried.
        if !(model.signInRetry == .saved && next == .method) { model.signInError = nil }
        #if os(tvOS)
        pendingField.request(next)
        #endif
        withAnimation(PigMotion.standard) { step = next }
    }

    /// The step that asked for its first field has appeared: its field takes focus (tvOS).
    private func takeField(_ appeared: SignInStep) {
        #if os(tvOS)
        guard pendingField.take(when: appeared) else { return }
        focus = appeared == .server ? .address : appeared == .password ? .username : .pair
        #endif
    }

    /// The kit's stacked lockup, with a static halo behind the pig only, and the welcome line.
    private var brand: some View {
        VStack(spacing: SignInMetrics.brandSpacing) {
            PigLockup(kind: .stacked, pigInkWidth: SignInMetrics.pigInk, trimmedToInk: true)
                .padding(DetailMetrics.heroPadding)
                .background { PigIdentityBackdrop(pigInkWidth: SignInMetrics.pigInk) }
                .padding(-DetailMetrics.heroPadding)
            Text(SignInMetrics.welcome).font(SignInType.welcome).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.bottom, PigSpacing.s)
    }

    // MARK: Step 1

    private var serverStep: some View {
        VStack(alignment: .leading, spacing: SignInMetrics.cardSpacing) {
            StepHeading(number: 1, title: "Server", active: true)
            TextField("http://pigtv.local:3000", text: $model.serverText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .pigField()
                .disabled(model.authBusy)
                #if os(tvOS)
                .focused($focus, equals: .address)
                #endif
                .accessibilityLabel("Server address")
                .accessibilityIdentifier("signin.address")
                .onSubmit(continueToMethod)
            Text("The server address only, with its port if needed. HTTP is fine on your home network.")
                .font(SignInType.hint).foregroundStyle(Color.pigSecondary)
            errorNote
            HStack(spacing: PigSpacing.m) {
                Button("Continue", action: continueToMethod)
                    .pigPrimaryButton()
                    .disabled(model.authBusy || model.serverText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("signin.continue")
                #if os(iOS)
                // N5 (D-85): no Back button on the television; Menu goes back.
                if let back {
                    Button("Back", action: back)
                        .disabled(model.authBusy)
                        .accessibilityIdentifier("signin.server.back")
                }
                #endif
                if model.authBusy { SignInWait("Checking…") }
            }
            StepHeading(number: 2, title: "How to sign in", active: false).padding(.top, PigSpacing.s)
        }
        .padding(SignInMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .onExitCommand(perform: back.map { back in { if !model.authBusy { back() } } })
        #endif
    }

    /// Opened from the Offline screen, a saved server that still does not answer goes back there, which says so.
    private func useSavedSignIn() {
        Task {
            await model.restoreSaved()
            if !model.loggedIn, model.signInError == nil, model.unreachable != nil { back?() }
        }
    }

    private func continueToMethod() {
        Task { if await model.checkServer() { go(.method) } }
    }

    /// Step 1 once done: the server (a check when this session reached it), with Change.
    private var serverChip: some View {
        HStack(spacing: PigSpacing.m) {
            if model.checkedServer == model.serverText {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pigSuccessText)
                    .font(SignInType.chipIcon).accessibilityLabel("Reached")
            } else {
                StepNumber(number: 1, active: false)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text("Server").font(SignInType.eyebrow).foregroundStyle(Color.pigSecondary)
                Text(SignInStep.shortAddress(model.serverText)).font(SignInType.chipValue).fontDesign(.monospaced).lineLimit(1)
            }
            Spacer(minLength: 12)
            Button("Change") {
                model.cancelPairing()
                go(.server)
            }
            .disabled(model.authBusy && model.pairing == nil)
            .accessibilityLabel("Change server")
            .accessibilityIdentifier("signin.server.change")
        }
        .padding(SignInMetrics.chipPadding)
        .background(Color.pigSelection, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        #if os(tvOS)
        .focusSection()
        #endif
    }

    // MARK: Step 2

    private var methodStep: some View {
        VStack(alignment: .leading, spacing: SignInMetrics.cardSpacing) {
            StepHeading(number: 2, title: "How to sign in", active: true)
            let tiles = Group {
                Button { model.startPairing() } label: {
                    SignInTile(systemImage: "qrcode", title: "Pair with browser", detail: SignInMetrics.pairDetail,
                               recommended: true)
                }
                .buttonStyle(SignInTileStyle(primary: true))
                #if os(tvOS)
                .focused($focus, equals: .pair)
                #endif
                .disabled(model.authBusy || model.serverText.isEmpty)
                .accessibilityIdentifier("signin.pair")
                Button { go(.password) } label: {
                    SignInTile(systemImage: "person.crop.circle", title: "Username and password",
                               detail: SignInMetrics.passwordDetail, recommended: false)
                }
                .buttonStyle(SignInTileStyle(primary: false))
                #if os(tvOS)
                .focused($focus, equals: .password)
                #endif
                .disabled(model.authBusy)
                .accessibilityIdentifier("signin.password")
            }
            if SignInMetrics.stacksTiles {
                VStack(spacing: SignInMetrics.tileSpacing) { tiles }
            } else {
                // Both tiles as tall as the taller one.
                HStack(alignment: .top, spacing: SignInMetrics.tileSpacing) { tiles }
                    .fixedSize(horizontal: false, vertical: true)
                    #if os(tvOS)
                    .focusSection()
                    #endif
            }
            errorNote
            // #280: a saved sign-in that was refused is tried again from its note ("Try again"); otherwise it is offered
            // (also under a note about another attempt, whose own "Try again" retries that attempt: review of 205, M2).
            if model.canRestore && model.signInRetry != .saved {
                Button("Use saved sign-in", action: useSavedSignIn)
                    .disabled(model.authBusy)
            }
            if model.authBusy { SignInWait("Connecting…") }
        }
        #if os(tvOS)
        .defaultFocus($focus, .pair)
        #endif
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: SignInMetrics.cardSpacing) {
            StepHeading(number: 2, title: "Username and password", active: true)
            TextField("Username", text: $model.username)
                .autocorrectionDisabled().textInputAutocapitalization(.never).disabled(model.authBusy)
                .textContentType(.username)
                .pigField()
                #if os(tvOS)
                .focused($focus, equals: .username)
                #endif
                .accessibilityIdentifier("signin.username")
            SecureField("Password", text: $model.password).disabled(model.authBusy)
                .textContentType(.password)
                .pigField()
                .accessibilityIdentifier("signin.passwordField")
            errorNote
            HStack(spacing: PigSpacing.m) {
                Button("Sign in") { Task { await model.login() } }
                    .pigPrimaryButton()
                    .disabled(model.authBusy || model.serverText.isEmpty || model.username.isEmpty || model.password.isEmpty)
                    .accessibilityIdentifier("signin.submit")
                #if os(iOS)
                // N5 (D-85): no Back button on the television; Menu goes back.
                Button("Back") { go(.method) }
                    .disabled(model.authBusy)
                    .accessibilityIdentifier("signin.back")
                #endif
                if model.authBusy { SignInWait("Connecting…") }
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .padding(SignInMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
        #if os(tvOS)
        .onExitCommand { go(.method) }
        #endif
    }

    /// #280: why the last attempt did not work, on the form (it keeps what was typed).
    @ViewBuilder
    private var errorNote: some View {
        if let failure = model.signInError {
            SignInErrorNote(failure: failure, retry: retryAction, busy: model.authBusy)
        }
    }

    /// Review of 205 (M2): the note's "Try again" retries the attempt the note is about; none where trying the same again
    /// cannot help (the note says what to do instead).
    private var retryAction: (() -> Void)? {
        switch model.signInRetry {
        case .saved?:
            guard model.canRestore else { return nil }
            return { useSavedSignIn() }
        case .server?: return { continueToMethod() }
        case .password?: return { Task { await model.login() } }
        case .pairing?: return { model.startPairing() }
        case nil: return nil
        }
    }

    private func pairingCard(_ pairing: PairStart) -> some View {
        VStack(alignment: .leading, spacing: SignInMetrics.cardSpacing) {
            StepHeading(number: 2, title: "Pair with your browser", active: true)
            Text(pairing.code).font(SignInType.code).fontDesign(.monospaced).tracking(8)
                .accessibilityLabel("Pairing code \(pairing.code.map(String.init).joined(separator: " "))")
            Text("Open PigTV in your browser, sign in, then approve this code in Settings → Devices.")
                .font(SignInType.body)
            Text("Expires \(pairing.expiry, style: .time)").font(SignInType.hint).foregroundStyle(Color.pigSecondary)
            SignInWait("Waiting for approval…")
            Button("Cancel pairing") { model.cancelPairing() }
                .accessibilityIdentifier("signin.cancelPairing")
        }
        .padding(SignInMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
    }

    package init(model: AppModel, back: (() -> Void)? = nil) {
        self.back = back
        _model = Bindable(wrappedValue: model)
    }
}

/// #280: a sign-in that did not work, said where it was tried: what happened and what to check, in plain words (no alert,
/// no code). "Try again" (when given) retries that same attempt.
struct SignInErrorNote: View {
    let failure: SignInFailure
    var retry: (() -> Void)? = nil
    var busy = false

    var body: some View {
        HStack(alignment: .top, spacing: PigSpacing.m) {
            Image(systemName: "exclamationmark.triangle").font(SignInType.body.weight(.semibold))
                .foregroundStyle(Color.pigWarningText).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(failure.title).font(SignInType.body.weight(.semibold))
                    .accessibilityIdentifier("signin.error.title")
                Text(failure.check).font(SignInType.hint).foregroundStyle(Color.pigSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("signin.error.check")
                if let retry {
                    Button(PageWords.tryAgain, action: retry)
                        .pigSecondaryButton()
                        .disabled(busy)
                        .padding(.top, PigSpacing.xs)
                        .accessibilityIdentifier("signin.error.retry")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(PigSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        // S7 (D-85): the warning tint, no outline.
        .background(Color.pigWarning.opacity(PigStateMetrics.noticeTint), in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("signin.error")
    }
}

/// A sign-in step's wait: the spinner beside its words, at the card's leading edge (the system's stacks them, centred).
private struct SignInWait: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            ProgressView()
            Text(words).font(SignInType.hint).foregroundStyle(Color.pigSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "1 Server": the step's number in a disc, then its name.
private struct StepHeading: View {
    let number: Int
    let title: String
    let active: Bool
    var body: some View {
        HStack(spacing: PigSpacing.s) {
            StepNumber(number: number, active: active)
            Text(title).font(SignInType.step).foregroundStyle(active ? Color.pigText : Color.pigSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(title)")
        .accessibilityAddTraits(.isHeader)
    }
}

private struct StepNumber: View {
    let number: Int
    let active: Bool
    var body: some View {
        Text("\(number)").font(SignInType.stepNumber).pigFigures()
            .foregroundStyle(active ? Color.pigOnAccent : Color.pigText)
            .frame(width: SignInMetrics.disc, height: SignInMetrics.disc)
            .background(active ? Color.pigAccent : Color.pigSurface, in: Circle())
            .accessibilityHidden(true)
    }
}

private struct SignInTile: View {
    let systemImage: String
    let title: String
    let detail: String
    let recommended: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: SignInMetrics.tileInner) {
            if recommended {
                Text("Recommended").font(SignInType.badge)
                    .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.xs)
                    .pigTranslucentBackground(Capsule())
                    .foregroundStyle(Color.pigAccentText)
            }
            Image(systemName: systemImage).font(SignInType.tileIcon).accessibilityHidden(true)
            Text(title).font(SignInType.tileTitle)
            Text(detail).font(SignInType.body).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .opacity(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: SignInMetrics.tileHeight, maxHeight: SignInMetrics.stacksTiles ? nil : .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// A sign-in tile: the recommended one is the screen's one rose primary. Focused (tvOS), the shared focus treatment
/// (PigFocus.swift); pressed (touch), the pink fill and a small press. S5 (D-85): on the television the recommended tile
/// rests translucent white like the other and turns rose only when focused; on touch it stays rose at rest.
struct SignInTileStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled

    static func rose(primary: Bool, focused: Bool) -> Bool {
        #if os(tvOS)
        return primary && focused
        #else
        return primary
        #endif
    }

    #if os(tvOS)
    static let restFill = Color.pigFillSecondary
    #else
    static let restFill = Color.pigRaised
    #endif

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: SignInMetrics.tileRadius, style: .continuous)
        let lit = focused || configuration.isPressed
        let rose = Self.rose(primary: primary, focused: focused)
        configuration.label
            .padding(SignInMetrics.tilePadding)
            .pigTarget()
            .foregroundStyle(rose ? Color.pigOnAccent : Color.pigText)
            .background(rose ? Color.pigAccent : lit ? PigFocus.fill : Self.restFill, in: shape)
            #if os(tvOS)
            .pigFocus(focused, in: shape, lift: .card)
            .opacity(enabled ? 1 : 0.5)
            #else
            .overlay { shape.strokeBorder(focused ? Color.pigAccent : .clear, lineWidth: 3).padding(-PigFocus.clearance).allowsHitTesting(false) }
            .scaleEffect(focused ? 1.03 : configuration.isPressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.5)
            .pigAnimation(value: focused, moves: true)
            #endif
    }
}

nonisolated enum SignInMetrics {
    #if os(tvOS)
    static let width: CGFloat = 1480
    static let sidePadding: CGFloat = 40
    static let topPadding: CGFloat = 30
    static let spacing: CGFloat = PigSpacing.xl
    static let brandSpacing: CGFloat = 14
    static let pigInk: CGFloat = 130
    static let cardSpacing: CGFloat = 20
    static let cardPadding = EdgeInsets(top: 34, leading: 40, bottom: 34, trailing: 40)
    static let chipPadding = EdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 16)
    static let disc: CGFloat = 34
    static let tileSpacing: CGFloat = 28
    static let tileInner: CGFloat = 14
    static let tilePadding = EdgeInsets(top: 36, leading: 40, bottom: 36, trailing: 40)
    static let tileHeight: CGFloat = 230
    static let tileRadius = PigRadius.hero
    static let stacksTiles = false
    static let welcome = "Your channels. Your server."
    static let pairDetail = "The TV shows a code; approve it in PigTV on another device. No typing with the remote."
    static let passwordDetail = "Type your PigTV account with the on-screen keyboard."
    #else
    static let width: CGFloat = 760
    static let sidePadding: CGFloat = 20
    static let topPadding: CGFloat = 40
    static let spacing: CGFloat = PigSpacing.xl
    static let brandSpacing: CGFloat = 10
    static let pigInk: CGFloat = 96
    static let cardSpacing: CGFloat = 14
    static let cardPadding = EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)
    static let chipPadding = EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 12)
    static let disc: CGFloat = 30
    static let tileSpacing: CGFloat = 16
    static let tileInner: CGFloat = 8
    static let tilePadding = EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)
    static let tileHeight: CGFloat = 0
    static let tileRadius = PigRadius.hero
    static var stacksTiles: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    static let welcome = "Your channels. Your server." // #243: one tagline on every platform
    static var pairDetail: String {
        "The \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") shows a code; approve it in PigTV on another device."
    }
    static let passwordDetail = "Type your PigTV account."
    #endif
}

nonisolated enum SignInType {
    #if os(tvOS)
    static let welcome: Font = .system(size: PigType.display, weight: .bold)
    static let step: Font = .system(size: PigType.cardTitle, weight: .bold)
    static let stepNumber: Font = .system(size: PigType.caption, weight: .heavy)
    static let eyebrow: Font = .system(size: PigType.caption, weight: .bold)
    static let chipValue: Font = .system(size: PigType.secondary, weight: .semibold)
    static let chipIcon: Font = .system(size: PigType.sectionTitle)
    static let hint: Font = .system(size: PigType.secondary)
    static let body: Font = .system(size: PigType.body)
    static let badge: Font = .system(size: PigType.caption, weight: .heavy)
    static let tileIcon: Font = .system(size: PigType.pageTitle, weight: .regular)
    static let tileTitle: Font = .system(size: PigType.sectionTitle, weight: .bold)
    static let code: Font = .system(size: PigType.jumbo, weight: .bold)
    #else
    static let welcome: Font = .title.bold()
    static let step: Font = .title3.bold()
    static let stepNumber: Font = .subheadline.weight(.heavy)
    static let eyebrow: Font = .caption.weight(.bold)
    static let chipValue: Font = .headline
    static let chipIcon: Font = .title2
    static let hint: Font = .footnote
    static let body: Font = .subheadline
    static let badge: Font = .caption2.weight(.heavy)
    static let tileIcon: Font = .title
    static let tileTitle: Font = .title3.bold()
    static let code: Font = .system(size: PigType.jumbo, weight: .bold)
    #endif
}
