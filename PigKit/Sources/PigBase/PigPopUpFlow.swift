import Foundation

// 1.11.1 (item 13): the one pop-up slot the iPad's pop-up host keeps (`PigPopUpHost`), pure. One pop-up at a time: a
// second one closes the first and opens once it has gone (never stacked); a close starts from wherever the open has got
// to; a pop-up asked for while another closes waits, and the latest request wins. Each pop-up's `onDismiss` runs once it
// has gone, or once it is dropped without ever showing, so a caller waiting for it (the app presenter's `didDismiss`, a
// play after the card) never waits for ever.
// #452 (1.20.1): one level of stacking, for the full lists only (All live games, Coming up: a token that `staysUnder`).
// Another site's pop-up asked for while a list is up opens over it (Record, Choose quality, the game card) and the list
// stays under it (`parent`); once the top one has gone the list is the one up again, unchanged. The list's own site
// letting it go closes what is over it first, then the list.

nonisolated package struct PigPopUpFlow: Equatable, Sendable {
    /// One request: `owner` is the presenting modifier (its binding), `id` this presentation of it.
    package struct Token: Hashable, Sendable {
        package let id: UUID
        package let owner: UUID
        /// #452 (1.20.1): a full list: another owner's pop-up opens over it, one level, instead of closing it first.
        package var staysUnder: Bool = false

        package init(id: UUID, owner: UUID, staysUnder: Bool = false) {
            self.id = id
            self.owner = owner
            self.staysUnder = staysUnder
        }
    }

    package enum Phase: Equatable, Sendable { case opening, open, closing }

    /// What the host does next.
    package enum Effect: Equatable, Sendable {
        /// Draw it at its start and open it.
        case open(Token)
        /// Close it from where it is; `askOwner`: its owner's binding still holds it, so set that back too.
        case close(Token, askOwner: Bool)
        /// Its close has finished: it leaves, and its `onDismiss` runs.
        case dismissed(Token)
        /// It waited and was never shown: its `onDismiss` runs. `askOwner`: its owner's binding still holds it (another
        /// owner's request took its place), so that is set back first (Codex round 1: else the app presenter, whose
        /// binding still held it, later waited for ever for the dismissal of a pop-up the host no longer had).
        case dropped(Token, askOwner: Bool)
        /// #452 (1.20.1): the pop-up over it has gone: the list under it is the one up again (open, as it was).
        case uncovered(Token)
    }

    private(set) package var shown: Token?
    private(set) package var phase: Phase = .open
    private(set) package var queued: Token?
    /// #452 (1.20.1): the list under `shown` (one level), up again once `shown` has gone.
    private(set) package var parent: Token?
    /// #452: the list's own site let it go while a pop-up was over it: once that one has gone, the list closes too.
    private var parentLeaves = false

    /// A pop-up is up and not closing (or a list stays under the one closing): it takes the touches and the page is
    /// hidden from VoiceOver.
    package var blocksPage: Bool { shown != nil && (phase != .closing || parent != nil) }

    /// #452 (1.20.1): whether `token` opens over what is up rather than closing it: what is up is a list with nothing
    /// under it yet, open (or opening), and `token` is another owner's and no list itself.
    package func opensOver(_ token: Token) -> Bool {
        guard let current = shown, parent == nil, phase != .closing else { return false }
        return current.staysUnder && !token.staysUnder && token.owner != current.owner
    }

    /// An owner asks for `token`: shown at once when nothing is up, else after what is up has closed.
    mutating package func present(_ token: Token) -> [Effect] {
        guard let current = shown else {
            shown = token
            phase = .opening
            return [.open(token)]
        }
        if current == token && phase != .closing { return [] }
        if queued == token { return [] }
        if opensOver(token) {
            parent = current
            shown = token
            phase = .opening
            return [.open(token)]
        }
        var effects: [Effect] = []
        if let waiting = queued { effects.append(.dropped(waiting, askOwner: waiting.owner != token.owner)) }
        queued = token
        if phase != .closing {
            phase = .closing
            // The same owner moved its binding on to the new one: it no longer holds the old.
            effects.append(.close(current, askOwner: current.owner != token.owner))
        }
        return effects
    }

    /// The open has settled.
    mutating package func opened(_ token: Token) {
        if shown == token && phase == .opening { phase = .open }
    }

    /// An owner's binding went back (its own Close, a play started elsewhere, the page going): its pop-up closes, or
    /// stops waiting.
    mutating package func dismiss(owner: UUID) -> [Effect] {
        var effects: [Effect] = []
        if let waiting = queued, waiting.owner == owner {
            queued = nil
            effects.append(.dropped(waiting, askOwner: false))
        }
        // #452: the list under the pop-up up goes: that one closes first (its owner told), then the list.
        if let under = parent, under.owner == owner {
            parentLeaves = true
            if let current = shown, phase != .closing {
                phase = .closing
                effects.append(.close(current, askOwner: true))
            }
            return effects
        }
        if let current = shown, current.owner == owner, phase != .closing {
            phase = .closing
            effects.append(.close(current, askOwner: false))
        }
        return effects
    }

    /// A tap outside, Escape or VoiceOver's escape: what is up closes from where it is, and tells its owner.
    mutating package func closeShown() -> [Effect] {
        guard let current = shown, phase != .closing else { return [] }
        phase = .closing
        return [.close(current, askOwner: true)]
    }

    /// A close has finished: it leaves, then the one waiting (if any) opens. #452: over a list, the list is up again
    /// first (the one waiting then opens over it, or closes it when the list's own site asked for it).
    mutating package func closed(_ token: Token) -> [Effect] {
        guard shown == token, phase == .closing else { return [] }
        shown = nil
        var effects: [Effect] = [.dismissed(token)]
        if let under = parent {
            parent = nil
            shown = under
            phase = .open
            effects.append(.uncovered(under))
            if parentLeaves {
                parentLeaves = false
                phase = .closing
                effects.append(.close(under, askOwner: false))
            } else if let next = queued {
                queued = nil
                effects += present(next)
            }
            return effects
        }
        if let next = queued {
            queued = nil
            shown = next
            phase = .opening
            effects.append(.open(next))
        }
        return effects
    }
}
