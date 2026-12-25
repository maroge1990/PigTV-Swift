import Foundation
import PigBase

// The Sport home's rules for a game: which are in the live and starting soon row, the short scores, clock and stage its card
// shows, and which recording a press plays. Pure and Foundation only (tests `SportFrontBannersTests`). Scores come only from
// the answer: a value the server nulled is never shown, and the page's own "scores hidden" decision hides the rest.

nonisolated package enum SportFrontBannerRules {
    // MARK: A game's recording, pressed

    /// What pressing a game's recording does, decided again at the press.
    package enum Action: Equatable, Sendable {
        /// 1.5.0 (R3): Finished and recorded: the recording, decided at the press from a fresh list: partly watched asks
        /// first (the R4 card: Resume or Start again), else from its start (never near its end: the coverage after a game
        /// is a spoiler).
        case watch
        /// 1.5.0 (R3): Watched / Unwatched: marks this login's recording watched (its position kept), or not (back at
        /// the start, 1.6.2 item 27).
        case toggleWatched
        /// 1.5.0 (R3): Delete, at once with the 10 s Undo, as on Recordings.
        case delete
        /// iPhone and iPad (1.5.0 is Apple TV first, PARITY): finished, partly watched: the recording from where this
        /// login left it (the player asks).
        case resume
        /// iPhone and iPad: finished: the recording from its start.
        case fromStart
    }

    /// 1.4.2 (Codex round 1, high): a game to come the server cannot make a rule for yet (not in its sports catalogue:
    /// further ahead than it reads): Record opens closer to the day, never a Record that fails.
    package static let notYetWords = "You can record this game closer to the day, once it's on the Sport page."

    /// How Watch plays a game's recording.
    package enum Play: Equatable, Sendable {
        /// A finished recording, in the ordinary player, from its start (never asked).
        case finished(Recording, fromBeginning: Bool)
        /// 1.5.0 (R4): a finished recording partly watched: the card asks Resume (at `position`) or Start again.
        case ask(Recording, position: Double)
        /// One still recording (finishing late), in the recording player from its start, never near its live edge (the
        /// coverage after the game is a spoiler).
        case recording(Recording)
    }

    /// The recording Resume and From start both play (Codex round 1, medium: they could open different ones):
    /// the one pressed (`recordingId`) when the list has it, else the game's (`SportCardRules`); nil for none.
    package static func bannerRecording(gameId: String, recordingId: Int?, in recordings: [Recording]) -> Recording? {
        if let recordingId,
           let byId = recordings.first(where: { $0.id == recordingId && ($0.gameId == nil || $0.gameId == gameId) }) {
            return byId
        }
        return SportCardRules.recording(ofGameId: gameId, in: recordings)?.recording
    }

    /// Watch, decided from a fresh recordings list: that one recording, in the player its status calls for (finished:
    /// the R4 card when partly watched, else the ordinary player from its start; still recording: the recording player
    /// from its start); nil for any other action, no recording, or one that cannot play yet.
    package static func play(_ action: Action, gameId: String, recordingId: Int?, in recordings: [Recording]) -> Play? {
        guard [Action.watch, .resume, .fromStart].contains(action),
              let recording = bannerRecording(gameId: gameId, recordingId: recordingId, in: recordings) else { return nil }
        if recording.playLabel != nil {
            switch action {
            case .resume: return .finished(recording, fromBeginning: false)
            case .fromStart: return .finished(recording, fromBeginning: true)
            default: break
            }
            if case .ask(let position) = RecordingActions.start(recording, progress: recording.progress()) {
                return .ask(recording, position: position)
            }
            return .finished(recording, fromBeginning: true)
        }
        if recording.canWatchFromStart { return .recording(recording) }
        return nil
    }

    // MARK: A game asked for from outside the page

    /// Whether the page shows a game asked for from outside it (a Top Shelf game link, #232; Codex round 1, medium): a
    /// followed name's game, or one in the live and starting soon row.
    package static func shows(_ id: SportsGame.ID, front: SportFront) -> Bool {
        if front.game(id) != nil, front.follows.contains(where: { $0.gameId == id }) { return true }
        let row = tvRow(front)
        return (row.live + row.soon).contains { $0.id == id }
    }

    // MARK: Live and starting soon

    /// How far ahead a game to come is listed. Mark (9 Dec, on 423): three days listed too many games; the next 12 hours.
    package static let soonWindow: Double = 12 * 3_600 * 1000

    /// Build 2 (D6, Q3 option B): the games on now and soon: every live game (`inLiveNow`), any sport, the most recent start
    /// first; then the games starting within 12 hours, by start.
    package struct TVRow: Equatable, Sendable {
        package let live: [SportsGame]
        package let soon: [SportsGame]
        package var isEmpty: Bool { live.isEmpty && soon.isEmpty }
    }

    package static func tvRow(_ front: SportFront) -> TVRow {
        let open = front.games.filter { !$0.terminal && !SportFrontText.isNextRound($0) && inRow($0) }
        let live = open.filter { SportFrontText.inLiveNow($0, at: front.now) }
            .sorted { $0.start != $1.start ? $0.start > $1.start : $0.id < $1.id }
        let soon = open.filter { !SportFrontText.inLiveNow($0, at: front.now) && $0.start <= front.now + soonWindow }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        return TVRow(live: live, soon: soon)
    }

    /// The row's international cricket rule (`CricketNations`, a file of its own so the contract checks
    /// need nothing else of this file).
    package static func inRow(_ game: SportsGame) -> Bool { CricketNations.inRow(game) }

    package static var internationalCricket: Set<String> { CricketNations.internationalCricket }

    /// A scoreboard's two scores, or nil while scores are hidden or without the scores feed. Mark, 12 Dec 2026 (1.3.1):
    /// a followed game shows its score too (before, status only).
    package static func miniScores(_ game: SportsGame, in front: SportFront, hidden: Bool) -> [String]? {
        guard let scores = SportFrontText.drawn(game, in: front, hidden: hidden).scores, scores.count == 2 else { return nil }
        return scores
    }

    /// The short status an opened scoreboard adds: the live clock ("Q3 4:12", "2nd half 62'"), nothing more than LIVE
    /// without the scores feed, or the start ("7:15 pm", "Thu 7:00 am").
    package static func miniStatus(_ game: SportsGame, in front: SportFront, hidden: Bool, now: Date, calendar: Calendar = .current) -> String {
        // PigTV#621: on air with no word that play has begun: "On air" (with no scores feed too), never "Live".
        if !SportStatus.underWay(game.status), SportFrontText.inLiveNow(game, at: front.now) { return SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar) }
        if SportFrontText.showsLive(game) {
            if front.scoresUnavailable { return "" }
            return SportFrontText.cardClock(game, in: front, hidden: hidden, calendar: calendar)
        }
        return compactStart(game, now: now, calendar: calendar)
    }

    /// Mark (8 Dec, AgreedTV): short times on the row's tiles: "7:15 pm", "Thu 7 am", "Wed 12:30 am" (no ":00").
    package static func compactStart(_ game: SportsGame, now: Date, calendar: Calendar = .current) -> String {
        guard !SportFrontText.isNextRound(game) else { return SportFrontText.startLine(game, now: now, calendar: calendar) }
        return compactWhen(SportFrontText.date(game.start), now: now, calendar: calendar)
    }

    package static func compactWhen(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let minute = calendar.component(.minute, from: date)
        var style = Date.FormatStyle(date: .omitted, time: .omitted, timeZone: calendar.timeZone)
            .hour(.defaultDigits(amPM: .abbreviated))
        if minute != 0 { style = style.minute(.twoDigits) }
        let time = date.formatted(style)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return "\(formatter.string(from: date)) \(time)"
    }

    // MARK: Stages

    /// D3: a stage is shown for a final or knockout stage of any competition, or any stage of a cup ("FA Cup Fourth
    /// Round"); never a league round, week or an ordinary series match ("Round 20", "Week 5", "3rd Test").
    package static func stageShown(_ stage: String, competition: String) -> Bool {
        knockout(stage) || isCup(competition)
    }

    /// A cup competition by its name ("FA Cup", "Champions League", "Copa Libertadores", "League Cup"); never a league
    /// that is called one ("NASCAR Cup Series", "Sheffield Shield": Codex 1.4.0 fix check).
    package static func isCup(_ competition: String) -> Bool {
        competition.range(of: #"\b(cup(?!\s+series)|copa|coupe|pokal|coppa|champions league|europa|conference league|libertadores|sudamericana)\b"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A stage that is a cup tie or a final series' ("Semifinals - 1st Leg", "Grand Final", "Wild Card"), never a league
    /// round ("Round 20", "Week 5").
    package static func knockout(_ stage: String) -> Bool {
        stage.range(of: #"\b(final|semi|quarter|round of \d+|play-?off|knockout|elimination|qualif|leg\b|wild card|divisional|conference|super bowl)"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Words

    package static let noScoresTitle = "No scores right now"
}
