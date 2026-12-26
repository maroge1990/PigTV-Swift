import SwiftUI
import Observation
import PigBase
import RecordingsCore
import SportCore

// An event's channel picker and the screen-level presenter that owns it.
// 1.12.0 (item 10, Mark): the event details page is gone (nothing in the app opened it).

nonisolated package enum SportPage: String, Sendable {
    case channels
    /// 1.12.1 (item E): a game card hold menu Choose quality (Apple TV and iPad): the feeds on air, quality first.
    case quality

    /// 1.12.0 (item 12, Q7 B, Mark): whether a game offers Choose a channel (a card's "Watch another channel", a cricket
    /// lead's "Other channels"). Not on Apple TV: Select plays the best feed at once and the player's Quality list is the
    /// only watch-side choice (the 1.6.0 item 18 pop-up card is gone from the TV). iPhone and iPad keep theirs.
    package static func offersChoice(tv: Bool) -> Bool { !tv }

    /// This build's answer.
    package static var offersChoice: Bool { offersChoice(tv: onTV) }

    package static var onTV: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }
}

/// An open channel picker.
package struct SportPresentation: Identifiable {
    package let event: SportEvent
    package let page: SportPage
    /// #347 (Codex review of 320): the game a recording made from the page is for (the front card's id, or a page item's
    /// `card`), sent as its `gameId`; nil: none, as before.
    package var gameID: String? = nil
    package var id: String { "\(event.id)|\(page.rawValue)" }
}

/// Owns the channel picker for a whole screen (the Sport tab,
/// Home), so a card scrolled away, or a lazy cell recycled, cannot take an
/// open page with it. Cards call `open`/`play`; the screen's `sportPages`
/// presents. `close(then:)` keeps the old behaviour: the action runs once the
/// page has closed, since the player cannot present over a cover.
@MainActor @Observable
final package class SportPresenter {
    /// #452 (Codex fix check): `generation` moves on with every change (a picker opened, closed or replaced).
    package var presented: SportPresentation? { didSet { generation += 1 } }
    /// #452 (Codex fix check): moves on each time `presented` is set (opened, closed, replaced), so work started under
    /// one state of the screen (a hold menu's quick Record) can tell whether it still owns it. Not drawn.
    @ObservationIgnored private(set) package var generation = 0
    /// Apple 154 (152 Codex round 1): an answer being saved (no second one meanwhile), a failure to show, and the answers
    /// saved since the cards were drawn (game id -> its rule id, or nil once removed), so a card changes at once.
    private(set) package var futureSaving = false
    package var futureError: String?
    /// 1.4.2 (Codex round 2): a word for the viewer, such as a banner game that can be recorded closer to the day.
    package var notice: String?
    private(set) package var futureAnswers: [String: SportFutureRecord.Answer] = [:]
    @ObservationIgnored private var afterDismiss: (() -> Void)?
    /// #36 (Apple 401): when the play waiting for the page to close was pressed (ZapClock's clock).
    @ObservationIgnored private var afterDismissPressed: TimeInterval?
    private let app: AppModel
    /// D-39: the tab the screen belongs to ("sport-front", "tv"), recorded with every play started here.
    package let origin: String?

    package init(app: AppModel, origin: String? = nil) { self.app = app; self.origin = origin }

    package func open(_ event: SportEvent, _ page: SportPage, gameID: String? = nil) {
        presented = SportPresentation(event: event, page: page, gameID: gameID)
    }
    package func play(_ event: SportEvent) { app.playSportEvent(event, origin: origin) }

    /// #234: what a card without a listing offers (its hold menu, the record page), if anything.
    package func futureOffer(_ game: SportsGame) -> SportFutureRecord.Offer? {
        SportFutureRecord.offer(game, now: Date(), answered: futureAnswers[game.id])
    }
    /// This device's answer for a card, if any.
    package func futureAnswer(_ game: SportsGame) -> SportFutureRecord.Answer? { futureAnswers[game.id] }
    /// #345: an answer given on the record page (the rule added, or nil once removed), so the card says it at once.
    /// `planned` (#540): a season game's, whose card never says what is set: the rules do, once read (`readRules`).
    package func noteFuture(_ game: SportsGame, rule: Int?, planned: Bool = false) {
        plannedAnswers[game.id] = planned ? .given : nil
        futureAnswers[game.id] = .init(basis: game.recordWhenListed?.ruleId, rule: rule)
    }
    /// A season game's answer: given here, then read back from the rules (`readRules`), which ends it `plannedKept` later.
    private enum Planned { case given, confirmed }
    @ObservationIgnored private var plannedAnswers: [String: Planned] = [:]
    /// Long enough for a card of the game drawn before the answer (it came near meanwhile) to be read again.
    @ObservationIgnored package var plannedKept: Duration = .seconds(120)

    /// #540 (Codex R1, R2): one read of the recording rules, then the answers it has caught up with go: at once any
    /// whose rule will not record any more (deleted or switched off on another device), and a season game's soon after (the
    /// rules say it now, and its card once it is near). So no card says for good what is no longer set. Only answers held
    /// when a published read began.
    package func readRules(_ browse: BrowseModel) async {
        let held = futureAnswers
        guard await browse.readRules() == .published else { return }
        let recording = Set(browse.recordingStore.rules.filter { $0.recordsGame != nil }.map(\.id))
        for (game, answer) in held where futureAnswers[game] == answer {
            if let rule = answer.rule, !recording.contains(rule) {
                forget(game)
            } else if plannedAnswers[game] == .given {
                plannedAnswers[game] = .confirmed
                Task { [weak self, kept = plannedKept] in
                    try? await Task.sleep(for: kept)
                    guard let self, self.futureAnswers[game] == answer, self.plannedAnswers[game] == .confirmed else { return }
                    self.forget(game)
                }
            }
        }
    }

    private func forget(_ game: String) {
        futureAnswers[game] = nil
        plannedAnswers[game] = nil
    }

    /// #540: the rules now and every `every`, until the task ends (while Coming up is open).
    package static func keepReadingRules(_ presenter: SportPresenter?, browse: BrowseModel, every: Duration = .seconds(30)) async {
        while !Task.isCancelled {
            if let presenter { await presenter.readRules(browse) } else { _ = await browse.readRules() }
            do { try await Task.sleep(for: every) } catch { return }
        }
    }
    /// The answer: add or remove the game's `game` rule (C-M). The card says so at its next refresh.
    package func answerFuture(_ game: SportsGame) {
        guard let offer = futureOffer(game), let browse = app.browse else { return }
        guard !futureSaving, !browse.mutationBusy else {
            futureError = "PigTV is still saving another change. Try again in a moment."
            return
        }
        futureSaving = true
        Task {
            defer { futureSaving = false }
            switch offer {
            case .record:
                if let rule = await browse.addGameRule(game) { futureAnswers[game.id] = .init(basis: game.recordWhenListed?.ruleId, rule: rule) }
                else { futureError = browse.actionError ?? "It couldn't be set to record. Try again." }
            case .cancel(let id):
                if await browse.deleteRule(id: id, game: game.id) { futureAnswers[game.id] = .init(basis: game.recordWhenListed?.ruleId, rule: nil) }
                else { futureError = browse.actionError ?? "It couldn't be changed. Try again." }
            }
        }
    }

    /// 1.19.0 (#429): an action (a play) waits for the page to finish closing. #452 (1.20.1): on the Apple TV a pick in
    /// Choose quality over a full list closes the list first (`sportPagesOver`).
    package var actsAfterClose: Bool { afterDismiss != nil }

    /// #452 (1.20.1, Apple TV): the full list's cover presenting the pages over itself while it is up
    /// (`sportPagesOver`): a cover cannot present over another from under it. Nil: the screen's (`sportPages`).
    private(set) package var popUpLayer: UUID?

    package func claimPopUps(_ layer: UUID) { popUpLayer = layer }

    package func releasePopUps(_ layer: UUID) {
        if popUpLayer == layer { popUpLayer = nil }
    }

    package func close(then action: @escaping () -> Void) {
        afterDismiss = action
        afterDismissPressed = ZapClock.now()
        presented = nil
    }

    /// Codex 1.12.1 R1: a play started from outside (Top Shelf, a "watch when it starts" reminder: `pigCloseCovers`) has
    /// taken over. What is open closes and the play kept for after it (a Choose quality pick) is dropped, never run over
    /// the newer one when the dismissal finishes.
    package func outsidePlay() {
        afterDismiss = nil
        afterDismissPressed = nil
        presented = nil
    }

    /// The cover's `onDismiss`.
    package func dismissed() {
        let action = afterDismiss
        let pressed = afterDismissPressed
        afterDismiss = nil
        afterDismissPressed = nil
        guard let action else { return }
        app.withPlayOrigin(origin) {
            if let pressed { app.withPlayPress(pressed, action) } else { action() }
        }
    }
}
