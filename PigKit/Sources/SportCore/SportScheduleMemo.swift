import Foundation
import PigBase

/// PigTV#622: Coming up's rows, kept until something they show changes. The list asks for them at every redraw (a page
/// loading, a filter, a row's press), and a season is over a thousand rows. Not observed: asking never redraws anything.
@MainActor
final package class SportScheduleMemo {
    /// Everything the rows are made of. Comparing two is quick: arrays and dictionaries nothing has changed share their storage.
    package struct Input: Equatable {
        package var scope: SportScheduleRules.Scope
        /// The server's pages; nil: the front page's cards (an older server, and until the first page has come).
        package var items: [SportUpcomingItem]?
        package var front: SportFront
        package var labels: [String: String]
        package var rules: [RecordingRule]
        package var schedules: [ScheduledRecording]
        /// Rules and schedules being removed here, and those just removed (`RecordingsHome.key`).
        package var removing: Set<String>
        package var removed: Set<String>
        /// This device's Record when it's listed answers (`SportPresenter.futureAnswers`).
        package var answers: [String: SportFutureRecord.Answer]

        package init(scope: SportScheduleRules.Scope, items: [SportUpcomingItem]?, front: SportFront, labels: [String: String],
                     rules: [RecordingRule] = [], schedules: [ScheduledRecording] = [], removing: Set<String> = [],
                     removed: Set<String> = [], answers: [String: SportFutureRecord.Answer] = [:]) {
            self.scope = scope
            self.items = items
            self.front = front
            self.labels = labels
            self.rules = rules
            self.schedules = schedules
            self.removing = removing
            self.removed = removed
            self.answers = answers
        }
    }

    private struct Kept {
        let input: Input
        /// The device's zone, for an account with none (`SportScheduleRules.timeZone`).
        let timeZone: TimeZone
        /// Its 12 or 24 hour clock and its day names.
        let locale: Locale
        /// When it was built, and the first end of an airing it shows (a session that is over leaves its row).
        let from: Date
        let until: Date
        let rows: [SportScheduleRules.Row]
    }

    private var kept: Kept?
    /// How often the rows were built (tests).
    private(set) package var builds = 0

    package init() {}

    package func rows(_ input: Input, now: Date = Date()) -> [SportScheduleRules.Row] {
        let timeZone = SportScheduleRules.timeZone(input.front.timezone)
        let locale = Locale.current
        if let kept, kept.timeZone == timeZone, kept.locale == locale, now >= kept.from, now < kept.until, kept.input == input { return kept.rows }
        let rows = Self.build(input, timeZone: timeZone, now: now)
        builds += 1
        kept = Kept(input: input, timeZone: timeZone, locale: locale, from: now, until: Self.nextEnd(input, after: now), rows: rows)
        return rows
    }

    private static func build(_ input: Input, timeZone: TimeZone, now: Date) -> [SportScheduleRules.Row] {
        let front = input.front, answers = input.answers
        let context = SportScheduleRules.Context(labels: input.labels, timeZone: timeZone, now: now,
                                                 sport: { SportFrontLayout.sport(of: $0, in: front) })
        let mark = { (game: SportsGame) in
            SportHomeRules.mark(game, waiting: SportFutureRecord.waiting(game, answered: answers[game.id]) != nil)
        }
        guard let items = input.items else {
            return SportScheduleRules.rows(input.scope, cards: SportHomeRules.comingUp(front), context: context, mark: mark)
        }
        // #540: what the rules and schedules held here say of the season's games.
        let planned = SportPlannedRecord(rules: input.rules, schedules: input.schedules, hidden: input.removing.union(input.removed))
        return SportScheduleRules.rows(input.scope, upcoming: items, frontGames: front.games, asOf: front.now, context: context,
                                       mark: mark, plannedMark: { planned.mark($0, answered: answers[$0.id]) })
    }

    private static func nextEnd(_ input: Input, after now: Date) -> Date {
        let now = now.timeIntervalSince1970 * 1000
        var next = Double.infinity
        for game in input.front.games + (input.items ?? []).lazy.map(\.game) {
            for channel in game.recordSlots { if let end = channel.endTime, end > now, end < next { next = end } }
        }
        return next.isFinite ? Date(timeIntervalSince1970: next / 1000) : .distantFuture
    }
}
