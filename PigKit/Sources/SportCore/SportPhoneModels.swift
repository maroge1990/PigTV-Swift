import Foundation
import PigBase

// D-44 (R5-Front-iPhone, Apple 139): the iPhone Sport front page from C-R. Under the header a 212 pt carousel of the
// follows (in the order sent: playing now, then the next to start, #215), one card each; then one card per sport under
// its "Football ›" header, each game a fixture row: logo · Team v Team · logo on the left, the score on the right, the
// state, time and channel on a second line (#205, #213: the cached `/api/logo/` badges, a monogram only without one).
// Spoiler-free (the answer's or the account's, unknown counts as on: #192) hides every score, in the words and in what
// VoiceOver reads. Pure (tests `SportPhoneLayoutTests`).

/// PigTV#675: how a row of the iPhone's full lists (All live games, All coming up) stands on its sheet, as the iPad's and the
/// Apple TV's rows do: a followed team's or event's game on the follow tint, every other with no backing and a line under it
/// (none under the last).
nonisolated package enum SportPhoneRowLook: Equatable, Sendable {
    case followed
    case plain(line: Bool)

    package static func of(followed: Bool, last: Bool) -> SportPhoneRowLook { followed ? .followed : .plain(line: !last) }
}

/// #254: a long score ("245/6 (48.2)", AFL's "9.6 (60)") split into what fits between two names and the rest.
nonisolated package enum SportScoreText {
    /// One side's score: (main, detail). Cricket keeps runs/wickets and moves the overs; AFL shows its total points
    /// and moves goals.behinds; anything else is shown whole.
    package static func split(_ score: String) -> (main: String, detail: String?) {
        let text = score.trimmingCharacters(in: .whitespaces)
        guard text.hasSuffix(")"), let open = text.lastIndex(of: "(") else { return (text, nil) }
        let head = text[..<open].trimmingCharacters(in: .whitespaces)
        let inner = text[text.index(after: open)..<text.index(before: text.endIndex)].trimmingCharacters(in: .whitespaces)
        guard !head.isEmpty, !inner.isEmpty else { return (text, nil) }
        let isNumber = { (s: String) in !s.isEmpty && s.allSatisfy(\.isNumber) }
        let goalsBehinds = head.split(separator: ".").count == 2 && head.split(separator: ".").allSatisfy { isNumber(String($0)) }
        if goalsBehinds && isNumber(inner) { return (inner, head) }
        if inner.hasSuffix("ov") { return (head, inner) }
        if inner.allSatisfy({ $0.isNumber || $0 == "." }) { return (head, "\(inner) ov") }
        return (head, inner)
    }

    /// "284 & 206 (86.5 ov) – 390 & 314/6d" as the player's card draws it: every bracket after a side's score left out
    /// ("99 & 295 (107.1 ov) (f/o)" has two).
    package static func card(_ score: String) -> String {
        score.components(separatedBy: " – ").map { side in
            var text = side
            while case let (main, detail?) = split(text), !detail.isEmpty { text = main }
            return text
        }.joined(separator: " – ")
    }

    /// Two sides' scores: the short score and its detail (nil when nothing was moved).
    package static func short(_ scores: [String]) -> (main: String, detail: String?) {
        let parts = scores.map(split)
        let details = parts.compactMap(\.detail)
        return (parts.map(\.main).joined(separator: "–"), details.isEmpty ? nil : details.joined(separator: " – "))
    }
}
