import Foundation

/// C-O is a complete server-projected delayed state. Never tick its game clocks locally.
nonisolated package struct SportsPreferences: Codable, Equatable, Sendable {
  package var avoidSpoilers: Bool
  package var scoreDelaySeconds: Int
  package var revision: Int
}

nonisolated package struct SportsGame: Decodable, Identifiable, Equatable, Sendable {
  package let id: String
  package let league: String
  package let title: String
  package let start: Double
  package let end: Double?
  package let session: String?
  package let circuit: Circuit?
  package let format: String?
  package let competitors: [Competitor]
  package let status: String
  package let freshness: String
  package let progress: Progress
  package let scores: [String]?
  package let situation: Situation?
  package let breakLabel: String?
  package let availability: String
  package let broadcastStatus: String
  package let channels: [SportEventChannel]
  package let events: [Airing]
  package let canWatch: Bool
  package let dataSource: String?
  /// C-R (server 0381): the card is a followed team's or driver's game; absent on the C-O routes.
  package var followed: Bool? = nil
  /// C-R since server 0493 (#249, additive): the competitor indices the household follows, as the server matched them
  /// (aliases, abbreviations: a follow saved as "ARI" is the Arizona Cardinals). Absent on older servers.
  package var followedSides: [Int]? = nil
  /// C-R (server 0415, #198): an upcoming recording on one of the card's channels during its airing. Decoded
  /// tolerantly: a malformed one is dropped (`recordingMark` is nil), never the card.
  package var recording: RecordingMark? = nil
  /// C-R since 0437 (#218, additive): a weekly league's next round past the 72 hours (normally no channels yet).
  package var nextRound: Bool? = nil
  /// C-R since 0465 (#234): the game waits on a `game` rule to be recorded once the guide lists it.
  package var recordWhenListed: RecordWhenListed? = nil
  /// C-O/C-R since 0423 (#203, D-42 point 5, additive): the coverage is on air while play starts within 30 minutes;
  /// `status` stays `scheduled`. Decoded leniently: absent (an older server) or of another type is not on air.
  package var onAir: Lenient<Bool>? = nil
  /// C-R since #353 (server 0862+, additive): `channels` and then each later airing of one of them that `channels` leaves
  /// out (a Test's day two on day one's channel), by start; absent when it would equal `channels` or from an older server.
  /// Record offers these (Watch keeps `channels`). Decoded leniently: malformed is absent.
  package var slots: Lenient<[SportEventChannel]>? = nil
  /// C-R since #353 (D-72, additive): the game's schedules whose cancel is under way, each with its guide slot (ms);
  /// absent when none or from an older server. Record waits ("Cancelling…") on an airing that overlaps one.
  package var recordingCancelling: Lenient<[CancellingSlot]>? = nil
  /// C-R since 1.3.1 (additive, on every front card): false for a game the front page's row leaves out (an unfollowed
  /// associate nations' cricket international); the server's counts already leave it out. Absent from an older server
  /// (`SportFrontBannerRules.inRow` judges then); decoded leniently: of another type is absent.
  package var inRow: Lenient<Bool>? = nil
  /// C-O/C-R since 1.4.0 (server, additive): the game's stage in ESPN's words ("Round 20", "3rd Test", "Semifinals - 1st
  /// Leg"); absent when none or from an older server. Decoded leniently.
  package var stage: Lenient<String>? = nil
  /// C-O/C-R (spec O4, 13 Dec 2026, additive): where the game is played, from ESPN's `competitions[].venue`; null or
  /// absent when none or from an older server. Decoded leniently: malformed is absent, never the card.
  package var venue: Lenient<Venue>? = nil

  /// C-R since server 3.10.0 (1.14.0, additive): the competition's own logo (ESPN's league or series logo, the F1 logo),
  /// a logo-cache path, null when none; absent from an older server. Decoded leniently: malformed is absent.
  package var competitionLogo: Lenient<String>? = nil

  /// The competition's logo when it is a same-server logo-cache path (never a source URL), else nil.
  package var cachedCompetitionLogo: String? { competitionLogo?.value.flatMap { FixtureText.cached($0) } }

  /// The venue's name ("Bank of America Stadium"), nil when none.
  package var venueName: String? { venue?.value.flatMap { $0.name.isEmpty ? nil : $0.name } }

  package struct Venue: Decodable, Equatable, Sendable {
    package let name: String
    package var city: String? = nil

    package enum CodingKeys: String, CodingKey { case name, city }

    package init(name: String, city: String? = nil) {
      self.name = name
      self.city = city
    }

    /// A venue needs its name; a city of another type is left out.
    package init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      name = try c.decode(String.self, forKey: .name).trimmingCharacters(in: .whitespacesAndNewlines)
      let town = ((try? c.decodeIfPresent(String.self, forKey: .city)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
      city = town?.isEmpty == false ? town : nil
    }
  }

  /// Record's airings: `slots` when the server sent them, else `channels`.
  package var recordSlots: [SportEventChannel] { slots?.value.flatMap { $0.isEmpty ? nil : $0 } ?? channels }

  package struct CancellingSlot: Decodable, Equatable, Sendable {
    package let scheduleId: Int
    package let start: Double
    package let end: Double
  }

  /// #203: on air before play: worded "On air · starts 3:10 pm" with the live dot and Watch, never as a result.
  package var isOnAir: Bool { onAir?.value == true && status == "scheduled" }

  package struct RecordWhenListed: Decodable, Equatable, Sendable {
    package var ruleId: Int? = nil
    package enum CodingKeys: String, CodingKey { case ruleId }
    package init(ruleId: Int? = nil) { self.ruleId = ruleId }
    /// Never throws: a field of the wrong type is left out.
    package init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      ruleId = (try? c.decodeIfPresent(Int.self, forKey: .ruleId)) ?? nil
    }
  }

  /// The card's recording, when the server gave a usable one.
  package var recordingMark: RecordingMark? { recording?.isValid == true ? recording : nil }

  package struct RecordingMark: Decodable, Equatable, Sendable {
    package var scheduleId: Int? = nil
    package var status: String? = nil
    package var ruleId: Int? = nil
    /// The titles of the recordings that win its clash; present only when this one loses and waits.
    package var clashesWith: [String]? = nil

    package enum CodingKeys: String, CodingKey { case scheduleId, status, ruleId, clashesWith }

    package init(scheduleId: Int? = nil, status: String? = nil, ruleId: Int? = nil, clashesWith: [String]? = nil) {
      self.scheduleId = scheduleId
      self.status = status
      self.ruleId = ruleId
      self.clashesWith = clashesWith
    }

    /// Never throws: a field of the wrong type is left out.
    package init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      scheduleId = (try? c.decodeIfPresent(Int.self, forKey: .scheduleId)) ?? nil
      status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil
      ruleId = (try? c.decodeIfPresent(Int.self, forKey: .ruleId)) ?? nil
      clashesWith = ((try? c.decodeIfPresent([String].self, forKey: .clashesWith)) ?? nil)?.filter { !$0.isEmpty }
    }

    package var isValid: Bool { scheduleId != nil && !(status ?? "").isEmpty }
    package var isRecording: Bool { status == "recording" }
    /// "Recording" while it records, else "Set to record".
    package var label: String { isRecording ? "Recording" : "Set to record" }
    /// "Clashes with A, B" when it loses its clash; nil otherwise.
    package var clashLine: String? {
      guard let titles = clashesWith, !titles.isEmpty else { return nil }
      return "Clashes with \(titles.joined(separator: ", "))"
    }
  }

  package struct Competitor: Decodable, Equatable, Sendable, Identifiable {
    package let id: String
    package let name: String
    package let logo: String?
    /// C-O (#334, additive): the team's short code ("GB"), for the player's live games list. Absent on older servers;
    /// one that is empty or of another type is left out, never the competitor.
    package var abbreviation: String? = nil
    /// C-O/C-R (spec O4, 13 Dec 2026, additive): the team's overall record as ESPN sums it up ("7-6"; football "W-D-L").
    /// The server leaves it out for an account with Avoid spoilers on, and when ESPN has none; one that is empty or of
    /// another type is left out, never the competitor.
    package var record: String? = nil
    /// C-O (live switcher L5, 14 Dec 2026, additive): ESPN's `team.shortDisplayName` ("Eagles", "Man City"), for the
    /// player's Live games rows. Absent when none or from an older server; empty or of another type is left out.
    package var shortName: String? = nil
    /// C-O (#421, 1.19.0, additive): ESPN's team colour and alternate colour, six hex digits without "#" ("97233f"), for
    /// the Sport home cards' team tint (`SportCardTint`). Absent when ESPN gives none or from an older server; one that
    /// is not six hex digits (or of another type) is left out, never the competitor. Stored lower-case.
    package var color: String? = nil
    package var alternateColor: String? = nil

    package enum CodingKeys: String, CodingKey { case id, name, logo, abbreviation, record, shortName, color, alternateColor }

    package init(id: String, name: String, logo: String?, abbreviation: String? = nil, record: String? = nil,
         shortName: String? = nil, color: String? = nil, alternateColor: String? = nil) {
      self.id = id
      self.name = name
      self.logo = logo
      self.abbreviation = abbreviation
      self.record = record
      self.shortName = shortName
      self.color = color
      self.alternateColor = alternateColor
    }

    /// Six hex digits (an optional leading "#" and surrounding spaces dropped), lower-case; nil for anything else.
    package static func hexColour(_ raw: String?) -> String? {
      guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
      if text.hasPrefix("#") { text.removeFirst() }
      guard text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
      return text.lowercased()
    }

    /// The Live games rows' name (L1): the short name, else the abbreviation, else the name.
    package var switcherName: String { shortName ?? abbreviation ?? name }

    package init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      name = try c.decode(String.self, forKey: .name)
      logo = try c.decodeIfPresent(String.self, forKey: .logo)
      let code = ((try? c.decodeIfPresent(String.self, forKey: .abbreviation)) ?? nil)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      abbreviation = code?.isEmpty == false ? code : nil
      let summary = ((try? c.decodeIfPresent(String.self, forKey: .record)) ?? nil)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      record = summary?.isEmpty == false ? summary : nil
      let short = ((try? c.decodeIfPresent(String.self, forKey: .shortName)) ?? nil)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      shortName = short?.isEmpty == false ? short : nil
      color = Self.hexColour((try? c.decodeIfPresent(String.self, forKey: .color)) ?? nil)
      alternateColor = Self.hexColour((try? c.decodeIfPresent(String.self, forKey: .alternateColor)) ?? nil)
    }
    /// Only use cached same-server logos. Never fetch source URLs from a card.
    package var cachedLogo: String? {
      logo.flatMap {
        $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil
      }
    }
  }
  package struct Circuit: Decodable, Equatable, Sendable {
    package let name: String
    package let city: String?
    package let country: String?
  }
  package struct Progress: Decodable, Equatable, Sendable {
    package let clock: String?
    package let period: Int?
    package let half: String?
    package let day: String?
    package let overs: String?
  }
  package struct Situation: Decodable, Equatable, Sendable {
    package let down: Int?
    package let distance: Int?
    package let yardLine: Int?
    package let possession: String?
    package let balls: Int?
    package let strikes: Int?
    package let outs: Int?
    package let onFirst: Bool?
    package let onSecond: Bool?
    package let onThird: Bool?
  }
  package struct Airing: Decodable, Equatable, Sendable {
    package let id: String
    package let start: Double
    package let end: Double

      package init(id: String, start: Double, end: Double) {
          self.id = id
          self.start = start
          self.end = end
      }
  }

  package enum Family: String, CaseIterable, Sendable {
    case australianFootball, basketball, football, americanFootball, baseball, cricket, motorsport,
      guide
  }
  package var family: Family {
    switch league {
    case "AFL", "AFLW": .australianFootball
    case "NBA": .basketball
    case "EPL", "FA Cup", "UEFA", "Championship": .football
    case "NFL": .americanFootball
    case "MLB": .baseball
    case "Cricket": .cricket
    case "F1": .motorsport
    default: .guide
    }
  }
  package var terminal: Bool { ["finished", "cancelled", "postponed"].contains(status) }
  package var statusLabel: String {
    switch status {
    case "finished": "Final"
    case "cancelled": "Cancelled"
    case "postponed": "Postponed"
    case "suspended": "Suspended"
    case "break": breakLabel ?? "Break"
    case "live" where freshness == "fresh": "Live"
    case "scheduled": isOnAir ? "On air" : "Upcoming"
    default:
      broadcastStatus == "on-tv"
        ? "On TV now" : freshness == "buffering" ? "Buffering" : "Status unavailable"
    }
  }
  package var availabilityLabel: String {
    if status == "finished" { return "Event ended · playback unavailable" }
    if availability == "unmatched" { return "No channel found" }
    if availability == "unavailable" { return "Channel unavailable" }
    return channels.first?.name ?? "No channel found"
  }
  /// The same strings feed sighted and accessible content, with no raw status prose.
  package func progressLabel() -> String {
    guard freshness == "fresh", family != .motorsport else { return "" }
    var parts: [String] = []
    if let period = progress.period, period > 0 {
      switch family {
      case .australianFootball:
        parts.append(period <= 4 ? "Quarter \(period)" : "Extra time \(period - 4)")
      case .basketball, .americanFootball:
        parts.append(period <= 4 ? "Quarter \(period)" : "Overtime \(period - 4)")
      case .football:
        parts.append(
          [
            1: "First half", 2: "Second half", 3: "Extra time · first half",
            4: "Extra time · second half", 5: "Penalties",
          ][period] ?? "Period \(period)")
      case .baseball: parts.append("\(progress.half?.capitalized ?? "Inning") \(period)")
      default: break
      }
    }
    if let clock = progress.clock { parts.append(clock) }
    if family == .cricket {
      if let format { parts.append(format.uppercased()) }
      if let day = progress.day { parts.append(day) }
      if let overs = progress.overs { parts.append("\(overs) overs") }
    }
    return parts.joined(separator: " · ")
  }
  package func visibleScores(hidden: Bool) -> [String]? {
    guard !hidden, freshness == "fresh", family != .motorsport, scores?.count == 2 else {
      return nil
    }
    return scores
  }
  package func situationLabel(hidden: Bool) -> String? {
    guard !hidden, freshness == "fresh", let situation else { return nil }
    if family == .americanFootball {
      var parts: [String] = []
      if let down = situation.down, let distance = situation.distance {
        parts.append("Down \(down) · \(distance) yards")
      }
      if let yard = situation.yardLine { parts.append("Yard line \(yard)") }
      return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    if family == .baseball {
      var parts: [String] = []
      if let balls = situation.balls, let strikes = situation.strikes {
        parts.append("\(balls) balls · \(strikes) strikes")
      }
      if let outs = situation.outs { parts.append("\(outs) outs") }
      let bases = [
        ("First", situation.onFirst), ("Second", situation.onSecond), ("Third", situation.onThird),
      ].compactMap { $0.1 == true ? $0.0 : nil }
      if !bases.isEmpty { parts.append("On base: " + bases.joined(separator: ", ")) }
      return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    return nil
  }

    package init(
        id: String,
        league: String,
        title: String,
        start: Double,
        end: Double?,
        session: String?,
        circuit: Circuit?,
        format: String?,
        competitors: [Competitor],
        status: String,
        freshness: String,
        progress: Progress,
        scores: [String]?,
        situation: Situation?,
        breakLabel: String?,
        availability: String,
        broadcastStatus: String,
        channels: [SportEventChannel],
        events: [Airing],
        canWatch: Bool,
        dataSource: String?,
        followed: Bool? = nil,
        followedSides: [Int]? = nil,
        recording: RecordingMark? = nil,
        nextRound: Bool? = nil,
        recordWhenListed: RecordWhenListed? = nil,
        onAir: Lenient<Bool>? = nil,
        slots: Lenient<[SportEventChannel]>? = nil,
        recordingCancelling: Lenient<[CancellingSlot]>? = nil,
        inRow: Lenient<Bool>? = nil,
        stage: Lenient<String>? = nil,
        venue: Lenient<Venue>? = nil,
        competitionLogo: Lenient<String>? = nil
    ) {
        self.id = id
        self.league = league
        self.title = title
        self.start = start
        self.end = end
        self.session = session
        self.circuit = circuit
        self.format = format
        self.competitors = competitors
        self.status = status
        self.freshness = freshness
        self.progress = progress
        self.scores = scores
        self.situation = situation
        self.breakLabel = breakLabel
        self.availability = availability
        self.broadcastStatus = broadcastStatus
        self.channels = channels
        self.events = events
        self.canWatch = canWatch
        self.dataSource = dataSource
        self.followed = followed
        self.followedSides = followedSides
        self.recording = recording
        self.nextRound = nextRound
        self.recordWhenListed = recordWhenListed
        self.onAir = onAir
        self.slots = slots
        self.recordingCancelling = recordingCancelling
        self.inRow = inRow
        self.stage = stage
        self.venue = venue
        self.competitionLogo = competitionLogo
    }
}

/// The one answer to "is a game under way" (polling, liveness): `live`, `break` (half-time and the like) and `suspended`
/// (play stopped, expected to resume). Sites that choose what to DRAW for a status keep their own words.
nonisolated package enum SportStatus {
  package static let underWayStatuses: Set<String> = ["live", "break", "suspended"]
  package static func underWay(_ status: String) -> Bool { underWayStatuses.contains(status) }
}

/// #234 (Mark, 4 Nov): a future game the guide does not list yet (no channels) can be recorded once it is: what selecting
/// its card offers. Nil when the card has a channel (its usual Watch / details), is not a two-sided game to come,
/// or is already set to record.
nonisolated package enum SportFutureRecord {
  package enum Offer: Equatable { case record, cancel(ruleId: Int) }
  package static let recordTitle = "Record when it's listed"
  package static let cancelTitle = "Don't record it"
  package static let waitingLabel = "Records when it's listed"

  /// This device's answer (Apple 154): the rule it added (or nil, removed), and what the card said when it answered.
  package struct Answer: Equatable, Sendable { package let basis: Int?; package let rule: Int? }

  /// `answered`: this device's own answer, used only while the card still says what it said when answered (Apple 155,
  /// 152 Codex round 2: a refreshed card that says something else is newer, e.g. a rule replaced on another device).
  package static func offer(_ game: SportsGame, now: Date, answered: Answer? = nil) -> Offer? {
    guard game.channels.isEmpty, game.status == "scheduled", game.competitors.count == 2,
          game.recordingMark == nil, game.start > now.timeIntervalSince1970 * 1000 else { return nil }
    if let id = waiting(game, answered: answered) { return .cancel(ruleId: id) }
    return .record
  }

  /// The rule a card waits on: this device's answer while the card has not changed since, else the card's.
  package static func waiting(_ game: SportsGame, answered: Answer?) -> Int? {
    if let answered, answered.basis == game.recordWhenListed?.ruleId { return answered.rule }
    return game.recordWhenListed?.ruleId
  }
}
