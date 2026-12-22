import Foundation
import Combine

/// #278 (audit D4/S1): one change to a recording rule, as Settings › Sport asks `BrowseModel.changeRule` for it. The
/// requests are C-M's: `PUT rules/:id {enabled: true}`, `POST rules` with the body, `DELETE rules/:id`.
nonisolated enum RuleChange: Sendable {
    case enable(id: Int)
    case add(RuleBody)
    case delete(id: Int)
}

/// #278: what Settings › Sport needs of the one owner of the recording rules (`BrowseModel`, whose `RecordingsStore`
/// Scheduled lists too): the store to read and observe, its reload (generations and tombstones) and its one-at-a-time
/// change. Narrow, so a test can hand the page model a real `BrowseModel` over a local server.
protocol RecordingRuleOwner: AnyObject {
    var recordingStore: RecordingsStore { get }
    func reloadRules() async
    @discardableResult
    func changeRule(_ choose: () -> RuleChange?) async throws -> Bool
    /// The same, with the rule the server answered (nil for a DELETE, or an owner that does not say).
    func changeRuleAnswering(_ choose: () -> RuleChange?) async throws -> RuleAnswered
    /// #301: commits the removal of `key` (`PendingRemoval.key`) now when its Undo is open (a rule's Undo, before an
    /// unfollow decides about its rule). #313: only that one; another action's open Undo is left as it is.
    func settlePendingRemoval(_ key: String)
    /// 1.16.0 (Q4): removes `rule` at once with the Undo toast (`message`) on `presenter`, sent when the Undo runs out, as
    /// Recordings removes a rule. -> whether it was offered (false: its removal is already under way).
    func removeRuleWithUndo(_ rule: RecordingRule, message: String, presenter: AppPresenter) -> Bool
}

/// What a rule change came to: whether it was sent, and the rule's id and `enabled` as the server answered them.
nonisolated struct RuleAnswered: Sendable {
    nonisolated struct Rule: Decodable, Sendable {
        let id: Int?
        var enabled: Bool? = nil
        /// Server 1099: the rule books nothing now (its maker follows none of its sport's competitions).
        var dormant: Bool? = nil
        /// 1.16.0: the team rule's ESPN id (nil: by name).
        var espnId: String? = nil
    }
    let sent: Bool
    var rule: Rule? = nil
}

extension RecordingRuleOwner {
    /// An owner that answers no rule (a test's): the list decides.
    func changeRuleAnswering(_ choose: () -> RuleChange?) async throws -> RuleAnswered {
        RuleAnswered(sent: try await changeRule(choose))
    }
    /// An owner with no Undo (a test's) offers none.
    func removeRuleWithUndo(_ rule: RecordingRule, message: String, presenter: AppPresenter) -> Bool { false }
}
