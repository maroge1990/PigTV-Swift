import Foundation

// 1.11.1 (item 13): the one pop-up slot the iPad's pop-up host keeps (`PigPopUpHost`), pure. One pop-up at a time: a
// second one closes the first and opens once it has gone (never stacked); a close starts from wherever the open has got
// to; a pop-up asked for while another closes waits, and the latest request wins. Each pop-up's `onDismiss` runs once it
// has gone, or once it is dropped without ever showing, so a caller waiting for it (the app presenter's `didDismiss`, a
// play after the card) never waits for ever.

nonisolated struct PigPopUpFlow: Equatable, Sendable {
    /// One request: `owner` is the presenting modifier (its binding), `id` this presentation of it.
    struct Token: Hashable, Sendable {
        let id: UUID
        let owner: UUID
    }

    enum Phase: Equatable, Sendable { case opening, open, closing }

    /// What the host does next.
    enum Effect: Equatable, Sendable {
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
    }

    private(set) var shown: Token?
    private(set) var phase: Phase = .open
    private(set) var queued: Token?

    /// A pop-up is up and not closing: it takes the touches and the page is hidden from VoiceOver.
    var blocksPage: Bool { shown != nil && phase != .closing }

    /// An owner asks for `token`: shown at once when nothing is up, else after what is up has closed.
    mutating func present(_ token: Token) -> [Effect] {
        guard let current = shown else {
            shown = token
            phase = .opening
            return [.open(token)]
        }
        if current == token && phase != .closing { return [] }
        if queued == token { return [] }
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
    mutating func opened(_ token: Token) {
        if shown == token && phase == .opening { phase = .open }
    }

    /// An owner's binding went back (its own Close, a play started elsewhere, the page going): its pop-up closes, or
    /// stops waiting.
    mutating func dismiss(owner: UUID) -> [Effect] {
        var effects: [Effect] = []
        if let waiting = queued, waiting.owner == owner {
            queued = nil
            effects.append(.dropped(waiting, askOwner: false))
        }
        if let current = shown, current.owner == owner, phase != .closing {
            phase = .closing
            effects.append(.close(current, askOwner: false))
        }
        return effects
    }

    /// A tap outside, Escape or VoiceOver's escape: what is up closes from where it is, and tells its owner.
    mutating func closeShown() -> [Effect] {
        guard let current = shown, phase != .closing else { return [] }
        phase = .closing
        return [.close(current, askOwner: true)]
    }

    /// A close has finished: it leaves, then the one waiting (if any) opens.
    mutating func closed(_ token: Token) -> [Effect] {
        guard shown == token, phase == .closing else { return [] }
        shown = nil
        var effects: [Effect] = [.dismissed(token)]
        if let next = queued {
            queued = nil
            shown = next
            phase = .opening
            effects.append(.open(next))
        }
        return effects
    }
}
