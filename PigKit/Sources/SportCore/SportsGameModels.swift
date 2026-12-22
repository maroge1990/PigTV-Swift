import Foundation

/// C-O is a complete server-projected delayed state. Never tick its game clocks locally.
nonisolated struct SportsPreferences: Codable, Equatable, Sendable {
  var avoidSpoilers: Bool
  var scoreDelaySeconds: Int
  var revision: Int
}

nonisolated struct SportsGame: Decodable, Identifiable, Equatable, Sendable {
  let id: String
  let league: String
  let title: String
  let start: Double
  let end: Double?
  let session: String?
  let circuit: Circuit?
  let format: String?
  let competitors: [Competitor]
  let status: String
  let freshness: String
  let progress: Progress
  let scores: [String]?
  let situation: Situation?
  let breakLabel: String?
  let availability: String
  let broadcastStatus: String
  let channels: [SportEventChannel]
  let events: [Airing]
  let canWatch: Bool
  let dataSource: String?
  /// C-R (server 0381): the card is a followed team's or driver's game; absent on the C-O routes.
  var followed: Bool? = nil
  /// C-R since server 0493 (#249, additive): the competitor indices the household follows, as the server matched them
  /// (aliases, abbreviations: a follow saved as "ARI" is the Arizona Cardinals). Absent on older servers.
  var followedSides: [Int]? = nil
  /// C-R (server 0415, #198): an upcoming recording on one of the card's channels during its airing. Decoded
  /// tolerantly: a malformed one is dropped (`recordingMark` is nil), never the card.
  var recording: RecordingMark? = nil
  /// C-R since 0437 (#218, additive): a weekly league's next round past the 72 hours (normally no channels yet).
  var nextRound: Bool? = nil
  /// C-R since 0465 (#234): the game waits on a `game` rule to be recorded once the guide lists it.
  var recordWhenListed: RecordWhenListed? = nil
  /// C-O/C-R since 0423 (#203, D-42 point 5, additive): the coverage is on air while play starts within 30 minutes;
  /// `status` stays `scheduled`. Decoded leniently: absent (an older server) or of another type is not on air.
  var onAir: Lenient<Bool>? = nil
  /// C-R since #353 (server 0862+, additive): `channels` and then each later airing of one of them that `channels` leaves
  /// out (a Test's day two on day one's channel), by start; absent when it would equal `channels` or from an older server.
  /// Record offers these (Watch keeps `channels`). Decoded leniently: malformed is absent.
  var slots: Lenient<[SportEventChannel]>? = nil
  /// C-R since #353 (D-72, additive): the game's schedules whose cancel is under way, each with its guide slot (ms);
  /// absent when none or from an older server. Record waits ("Cancelling…") on an airing that overlaps one.
  var recordingCancelling: Lenient<[CancellingSlot]>? = nil
  /// C-R since 1.3.1 (additive, on every front card): false for a game the front page's row leaves out (an unfollowed
  /// associate nations' cricket international); the server's counts already leave it out. Absent from an older server
  /// (`SportFrontBannerRules.inRow` judges then); decoded leniently: of another type is absent.
  var inRow: Lenient<Bool>? = nil
  /// C-O/C-R since 1.4.0 (server, additive): the game's stage in ESPN's words ("Round 20", "3rd Test", "Semifinals - 1st
  /// Leg"); absent when none or from an older server. Decoded leniently.
  var stage: Lenient<String>? = nil
  /// C-O/C-R (spec O4, 13 Dec 2026, additive): where the game is played, from ESPN's `competitions[].venue`; null or
  /// absent when none or from an older server. Decoded leniently: malformed is absent, never the card.
  var venue: Lenient<Venue>? = nil

  /// C-R since server 3.10.0 (1.14.0, additive): the competition's own logo (ESPN's league or series logo, the F1 logo),
  /// a logo-cache path, null when none; absent from an older server. Decoded leniently: malformed is absent.
  var competitionLogo: Lenient<String>? = nil

  /// The competition's logo when it is a same-server logo-cache path (never a source URL), else nil.
  var cachedCompetitionLogo: String? { competitionLogo?.value.flatMap { FixtureText.cached($0) } }

  /// The venue's name ("Bank of America Stadium"), nil when none.
  var venueName: String? { venue?.value.flatMap { $0.name.isEmpty ? nil : $0.name } }

  struct Venue: Decodable, Equatable, Sendable {
    let name: String
    var city: String? = nil

    enum CodingKeys: String, CodingKey { case name, city }

    init(name: String, city: String? = nil) {
      self.name = name
      self.city = city
    }

    /// A venue needs its name; a city of another type is left out.
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      name = try c.decode(String.self, forKey: .name).trimmingCharacters(in: .whitespacesAndNewlines)
      let town = ((try? c.decodeIfPresent(String.self, forKey: .city)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
      city = town?.isEmpty == false ? town : nil
    }
  }

  /// Record's airings: `slots` when the server sent them, else `channels`.
  var recordSlots: [SportEventChannel] { slots?.value.flatMap { $0.isEmpty ? nil : $0 } ?? channels }

  struct CancellingSlot: Decodable, Equatable, Sendable {
    let scheduleId: Int
    let start: Double
    let end: Double
  }

  /// #203: on air before play: worded "On air · starts 3:10 pm" with the live dot and Watch, never as a result.
  var isOnAir: Bool { onAir?.value == true && status == "scheduled" }

  struct RecordWhenListed: Decodable, Equatable, Sendable {
    var ruleId: Int? = nil
    enum CodingKeys: String, CodingKey { case ruleId }
    init(ruleId: Int? = nil) { self.ruleId = ruleId }
    /// Never throws: a field of the wrong type is left out.
    init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      ruleId = (try? c.decodeIfPresent(Int.self, forKey: .ruleId)) ?? nil
    }
  }

  /// The card's recording, when the server gave a usable one.
  var recordingMark: RecordingMark? { recording?.isValid == true ? recording : nil }

  struct RecordingMark: Decodable, Equatable, Sendable {
    var scheduleId: Int? = nil
    var status: String? = nil
    var ruleId: Int? = nil
    /// The titles of the recordings that win its clash; present only when this one loses and waits.
    var clashesWith: [String]? = nil

    enum CodingKeys: String, CodingKey { case scheduleId, status, ruleId, clashesWith }

    init(scheduleId: Int? = nil, status: String? = nil, ruleId: Int? = nil, clashesWith: [String]? = nil) {
      self.scheduleId = scheduleId
      self.status = status
      self.ruleId = ruleId
      self.clashesWith = clashesWith
    }

    /// Never throws: a field of the wrong type is left out.
    init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      scheduleId = (try? c.decodeIfPresent(Int.self, forKey: .scheduleId)) ?? nil
      status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil
      ruleId = (try? c.decodeIfPresent(Int.self, forKey: .ruleId)) ?? nil
      clashesWith = ((try? c.decodeIfPresent([String].self, forKey: .clashesWith)) ?? nil)?.filter { !$0.isEmpty }
    }

    var isValid: Bool { scheduleId != nil && !(status ?? "").isEmpty }
    var isRecording: Bool { status == "recording" }
    /// "Recording" while it records, else "Set to record".
    var label: String { isRecording ? "Recording" : "Set to record" }
    /// "Clashes with A, B" when it loses its clash; nil otherwise.
    var clashLine: String? {
      guard let titles = clashesWith, !titles.isEmpty else { return nil }
      return "Clashes with \(titles.joined(separator: ", "))"
    }
  }

  struct Competitor: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let logo: String?
    /// C-O (#334, additive): the team's short code ("GB"), for the player's live games list. Absent on older servers;
    /// one that is empty or of another type is left out, never the competitor.
    var abbreviation: String? = nil
    /// C-O/C-R (spec O4, 13 Dec 2026, additive): the team's overall record as ESPN sums it up ("7-6"; football "W-D-L").
    /// The server leaves it out for an account with Avoid spoilers on, and when ESPN has none; one that is empty or of
    /// another type is left out, never the competitor.
    var record: String? = nil
    /// C-O (live switcher L5, 14 Dec 2026, additive): ESPN's `team.shortDisplayName` ("Eagles", "Man City"), for the
    /// player's Live games rows. Absent when none or from an older server; empty or of another type is left out.
    var shortName: String? = nil
    /// C-O (#421, 1.19.0, additive): ESPN's team colour and alternate colour, six hex digits without "#" ("97233f"), for
    /// the Sport home cards' team tint (`SportCardTint`). Absent when ESPN gives none or from an older server; one that
    /// is not six hex digits (or of another type) is left out, never the competitor. Stored lower-case.
    var color: String? = nil
    var alternateColor: String? = nil

    enum CodingKeys: String, CodingKey { case id, name, logo, abbreviation, record, shortName, color, alternateColor }

    init(id: String, name: String, logo: String?, abbreviation: String? = nil, record: String? = nil,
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
    static func hexColour(_ raw: String?) -> String? {
      guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
      if text.hasPrefix("#") { text.removeFirst() }
      guard text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
      return text.lowercased()
    }

    /// The Live games rows' name (L1): the short name, else the abbreviation, else the name.
    var switcherName: String { shortName ?? abbreviation ?? name }

    init(from decoder: Decoder) throws {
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
    var cachedLogo: String? {
      logo.flatMap {
        $0.hasPrefix("/api/logo/") && !$0.contains("?") && !$0.contains("..") ? $0 : nil
      }
    }
  }
  struct Circuit: Decodable, Equatable, Sendable {
    let name: String
    let city: String?
    let country: String?
  }
  struct Progress: Decodable, Equatable, Sendable {
    let clock: String?
    let period: Int?
    let half: String?
    let day: String?
    let overs: String?
  }
  struct Situation: Decodable, Equatable, Sendable {
    let down: Int?
    let distance: Int?
    let yardLine: Int?
    let possession: String?
    let balls: Int?
    let strikes: Int?
    let outs: Int?
    let onFirst: Bool?
    let onSecond: Bool?
    let onThird: Bool?
  }
  struct Airing: Decodable, Equatable, Sendable {
    let id: String
    let start: Double
    let end: Double
  }

  enum Family: String, CaseIterable, Sendable {
    case australianFootball, basketball, football, americanFootball, baseball, cricket, motorsport,
      guide
  }
  var family: Family {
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
  var terminal: Bool { ["finished", "cancelled", "postponed"].contains(status) }
  var statusLabel: String {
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
  var availabilityLabel: String {
    if status == "finished" { return "Event ended · playback unavailable" }
    if availability == "unmatched" { return "No channel found" }
    if availability == "unavailable" { return "Channel unavailable" }
    return channels.first?.name ?? "No channel found"
  }
  /// The same strings feed sighted and accessible content, with no raw status prose.
  func progressLabel() -> String {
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
  func visibleScores(hidden: Bool) -> [String]? {
    guard !hidden, freshness == "fresh", family != .motorsport, scores?.count == 2 else {
      return nil
    }
    return scores
  }
  func situationLabel(hidden: Bool) -> String? {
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
}

/// The one answer to "is a game under way" (polling, liveness): `live`, `break` (half-time and the like) and `suspended`
/// (play stopped, expected to resume). Sites that choose what to DRAW for a status keep their own words.
nonisolated enum SportStatus {
  static let underWayStatuses: Set<String> = ["live", "break", "suspended"]
  static func underWay(_ status: String) -> Bool { underWayStatuses.contains(status) }
}

/// #234 (Mark, 4 Nov): a future game the guide does not list yet (no channels) can be recorded once it is: what selecting
/// its card offers. Nil when the card has a channel (its usual Watch / details), is not a two-sided game to come,
/// or is already set to record.
nonisolated enum SportFutureRecord {
  enum Offer: Equatable { case record, cancel(ruleId: Int) }
  static let recordTitle = "Record when it's listed"
  static let cancelTitle = "Don't record it"
  static let waitingLabel = "Records when it's listed"

  /// This device's answer (Apple 154): the rule it added (or nil, removed), and what the card said when it answered.
  struct Answer: Equatable, Sendable { let basis: Int?; let rule: Int? }

  /// `answered`: this device's own answer, used only while the card still says what it said when answered (Apple 155,
  /// 152 Codex round 2: a refreshed card that says something else is newer, e.g. a rule replaced on another device).
  static func offer(_ game: SportsGame, now: Date, answered: Answer? = nil) -> Offer? {
    guard game.channels.isEmpty, game.status == "scheduled", game.competitors.count == 2,
          game.recordingMark == nil, game.start > now.timeIntervalSince1970 * 1000 else { return nil }
    if let id = waiting(game, answered: answered) { return .cancel(ruleId: id) }
    return .record
  }

  /// The rule a card waits on: this device's answer while the card has not changed since, else the card's.
  static func waiting(_ game: SportsGame, answered: Answer?) -> Int? {
    if let answered, answered.basis == game.recordWhenListed?.ruleId { return answered.rule }
    return game.recordWhenListed?.ruleId
  }
}
