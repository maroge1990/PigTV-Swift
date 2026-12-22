import Foundation
import Combine
import PigBase

/// #540: what a planned Coming up row (a season game or event past the near window, `SportScheduleRules.Planned`) does when
/// pressed or held, and its mark. Before, it did nothing and said nothing. A season card carries no recording state (C-AC), so
/// what is set comes from the recording rules and schedules this app holds. Pure; tested (`SportPlannedRecordTests`).
nonisolated package struct SportPlannedRecord: Sendable {
    package enum Press: Equatable, Sendable {
        /// The Record pop-up: Record when it's listed, or Don't record it once its own rule is set.
        case ask(SportsGame, SportFutureRecord.Offer)
        /// Something other than the game's own rule records it (a team rule, a schedule someone made), on this channel.
        case booked(channel: String?)
        /// Not recordable yet: why.
        case notYet(String)
    }

    package static let notYetTitle = "Not yet"
    package static let bookedTitle = "Already set to record"
    /// A race weekend, a tournament (a `calendar` row): the server has no game to make a rule for until its sessions are listed.
    package static let eventNotYetWords = "You can record this event closer to the day, once it's on the Sport page."

    package static func bookedWords(channel: String?) -> String {
        let change = "You can change it in Recordings."
        guard let channel, !channel.isEmpty else { return change }
        return "It records on \(channel). \(change)"
    }

    /// A game's own rule, by its game: on, and waiting for the listing or with something scheduled.
    private let rules: [String: Int]
    /// A game's active schedule, by its game.
    private let schedules: [String: ScheduledRecording]

    /// `hidden`: rules and schedules being removed here (`RecordingsHome.key`).
    package init(rules: [RecordingRule], schedules: [ScheduledRecording], hidden: Set<String> = []) {
        self.rules = Dictionary(rules.compactMap { rule in
            guard rule.kind == "game", let game = rule.gameId, rule.isOn, rule.waiting == true || (rule.upcoming ?? 0) > 0,
                  !hidden.contains(RecordingsHome.key(rule)) else { return nil }
            return (game, rule.id)
        }, uniquingKeysWith: { first, _ in first })
        self.schedules = Dictionary(schedules.compactMap { item in
            guard let game = item.game, item.isActive, !hidden.contains(RecordingsHome.key(item)) else { return nil }
            return (game, item)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The season card with its rule on it, as the server puts it on a near-window card (`recordWhenListed`).
    package func card(_ game: SportsGame) -> SportsGame {
        var card = game
        card.recordWhenListed = rules[game.id].map { .init(ruleId: $0) }
        return card
    }

    /// The rose ring once anything will record it. `answered`: this device's answer the rules held here do not have yet.
    package func mark(_ game: SportsGame, answered: SportFutureRecord.Answer?) -> PigRecordingState? {
        let waiting = SportFutureRecord.waiting(card(game), answered: answered) != nil
        return waiting || other(game) != nil ? .willRecord : nil
    }

    package func press(_ game: SportsGame, planned: SportScheduleRules.Planned, answered: SportFutureRecord.Answer?, now: Date) -> Press {
        guard planned == .schedule else { return .notYet(Self.eventNotYetWords) }
        if let schedule = other(game) { return .booked(channel: schedule.channel_name) }
        let card = self.card(game)
        guard let offer = SportFutureRecord.offer(card, now: now, answered: answered) else {
            return .notYet(SportFrontBannerRules.notYetWords)
        }
        return .ask(card, offer)
    }

    /// The game's schedule when its own rule did not make it.
    private func other(_ game: SportsGame) -> ScheduledRecording? {
        guard let schedule = schedules[game.id] else { return nil }
        if let rule = rules[game.id], schedule.rule_id == rule { return nil }
        return schedule
    }
}

/// #540 (Codex R1): which of this device's answers the recording rules have caught up with. Those rules then say what is set, so
/// a rule deleted on another device clears its row here (the season's card never changes, so nothing else would). Only a read
/// that was published settles the answers held when it began: a slow earlier one, overtaken, says nothing of a later answer.
@MainActor
final package class SportPlannedAnswers: ObservableObject {
    @Published private(set) package var settled: [String: SportFutureRecord.Answer] = [:]

    package init() {}

    /// This device's answer for a game, until the rules have been read after it.
    package func pending(_ answer: SportFutureRecord.Answer?, for game: String) -> SportFutureRecord.Answer? {
        answer == settled[game] ? nil : answer
    }

    /// One read of the rules. `rules`: -> whether it was published (`BrowseModel.readRules`).
    package func read(answers: [String: SportFutureRecord.Answer], rules: @MainActor () async -> Bool) async {
        guard await rules(), settled != answers else { return }
        settled = answers
    }

    /// Reads the rules now and every `every` until its task ends (while Coming up is open).
    package func keepReading(every: Duration = .seconds(30), answers: @MainActor () -> [String: SportFutureRecord.Answer],
                             rules: @MainActor () async -> Bool) async {
        while !Task.isCancelled {
            await read(answers: answers(), rules: rules)
            do { try await Task.sleep(for: every) } catch { return }
        }
    }
}
