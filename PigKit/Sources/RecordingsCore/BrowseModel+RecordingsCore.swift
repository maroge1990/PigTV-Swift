import Foundation

/// The scheduled list's read tickets (Codex check of 320; Codex sign-off of #347): each read takes a number when it is
/// asked for; an answer is published only if it was asked after the last one published, and only publishing advances
/// that watermark, so an answer its reader drops (no longer its own) never refuses an older one still to be published.
/// Pure (`ScheduleTicketsTests`).
nonisolated package struct ScheduleTickets: Sendable, Equatable {
    private(set) package var asked = 0
    private(set) package var published = 0

    mutating package func ask() -> Int {
        asked += 1
        return asked
    }

    /// True when `ticket`'s answer is newer than every one published: it is published, and the watermark moves to it.
    mutating package func publish(_ ticket: Int) -> Bool {
        guard ticket > published else { return false }
        published = ticket
        return true
    }

    package init() {}
}
