import Foundation

// C-AD (server D-95, `/api/info` flag `alerts`): PigTV's own alerts on the iPhone and iPad, sent through Apple. The
// account's switches and quiet hours, this device's registration, and what a tapped alert asks for. Pure models and the
// calls; `AlertCenter` (PigState) drives them.

/// `GET /api/alerts` (and the answer of each `PUT`).
nonisolated package struct AlertSettings: Decodable, Equatable, Sendable {
    package struct Kind: Decodable, Equatable, Sendable {
        package let id: String
        package var on: Bool
        package init(id: String, on: Bool) { self.id = id; self.on = on }
    }

    /// `HH:MM` by the server's clock.
    package struct QuietHours: Decodable, Equatable, Sendable {
        package var on: Bool
        package var from: String
        package var to: String
        package init(on: Bool, from: String, to: String) { self.on = on; self.from = from; self.to = to }
    }

    /// False: this server has no push key, so there is no page to show.
    package var available: Bool
    package var kinds: [Kind]
    package var quietHours: QuietHours
    /// The games with Remind me (C-R card ids), the account's on every device.
    package var reminders: [String]

    package init(available: Bool, kinds: [Kind], quietHours: QuietHours, reminders: [String] = []) {
        self.available = available; self.kinds = kinds; self.quietHours = quietHours; self.reminders = reminders
    }

    private enum CodingKeys: String, CodingKey { case available, kinds, quietHours, reminders }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = try c.decode(Bool.self, forKey: .available)
        kinds = try c.decodeIfPresent([Kind].self, forKey: .kinds) ?? []
        quietHours = try c.decodeIfPresent(QuietHours.self, forKey: .quietHours) ?? QuietHours(on: true, from: "22:00", to: "07:00")
        reminders = try c.decodeIfPresent([String].self, forKey: .reminders) ?? []
    }
}

nonisolated package struct AlertSettingsUpdate: Encodable, Equatable, Sendable {
    package struct Quiet: Encodable, Equatable, Sendable {
        package var on: Bool?
        package var from: String?
        package var to: String?
        package init(on: Bool? = nil, from: String? = nil, to: String? = nil) { self.on = on; self.from = from; self.to = to }
    }
    /// Only what is named changes.
    package var kinds: [String: Bool]?
    package var quietHours: Quiet?
    package init(kinds: [String: Bool]? = nil, quietHours: Quiet? = nil) { self.kinds = kinds; self.quietHours = quietHours }
}

nonisolated package struct AlertDevice: Encodable, Equatable, Sendable {
    package var token: String
    package var platform: String
    package var name: String
    package var on: Bool
    package init(token: String, platform: String, name: String, on: Bool) {
        self.token = token; self.platform = platform; self.name = name; self.on = on
    }

    /// Apple's address as the server reads it.
    package static func hex(_ token: Data) -> String { token.map { String(format: "%02x", $0) }.joined() }
}

nonisolated package struct AlertTestResult: Decodable, Equatable, Sendable {
    package let sent: Bool
    package var reason: String?
}

nonisolated package struct AlertReminderBody: Encodable, Equatable, Sendable {
    package let gameId: String
    package let on: Bool
}

extension APIClient {
    /// The server has `/api/alerts` (its `available` says whether it can send).
    package var alertsEnabled: Bool { info?.features.alerts == true }

    package func alertSettings() async throws -> AlertSettings { try await request("alerts") }

    package func updateAlertSettings(_ update: AlertSettingsUpdate) async throws -> AlertSettings {
        try await request("alerts", method: "PUT", body: update)
    }

    /// Nil: the server answered 409, another account's app has this `installId` (`newId`) or there is no push key.
    package func registerAlertDevice(_ installID: String, _ device: AlertDevice) async throws -> AlertSettings? {
        do { return try await request("alerts/devices/\(installID)", method: "PUT", body: device) }
        catch PigTVError.http(409) { return nil }
    }

    package func deleteAlertDevice(_ installID: String) async throws {
        _ = try await response("alerts/devices/\(installID)", method: "DELETE")
    }

    package func testAlertDevice(_ installID: String) async throws -> AlertTestResult {
        try await request("alerts/devices/\(installID)/test", method: "POST")
    }

    package func setAlertReminder(gameID: String, on: Bool) async throws -> AlertSettings {
        try await request("alerts/reminders", method: "PUT", body: AlertReminderBody(gameId: gameID, on: on))
    }
}

/// What a tapped alert (or one of its buttons) asks for, carried as a `pigtv://alert` link so it goes through the same
/// gate as a Top Shelf link.
nonisolated package struct AlertTap: Equatable, Sendable {
    package enum Action: String, Sendable { case open, watch, record, play }
    package var kind: String
    package var gameID: String?
    package var recordingID: Int?
    /// Several in one alert.
    package var count: Int
    package var action: Action

    package init(kind: String, gameID: String? = nil, recordingID: Int? = nil, count: Int = 1, action: Action = .open) {
        self.kind = kind; self.gameID = gameID; self.recordingID = recordingID; self.count = count; self.action = action
    }

    /// The payload's `pigtv` object. Nil: not one of PigTV's alerts.
    package init?(userInfo: [AnyHashable: Any], action: Action = .open) {
        guard let pigtv = userInfo["pigtv"] as? [String: Any], let kind = pigtv["kind"] as? String, !kind.isEmpty else { return nil }
        let game = (pigtv["gameId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        self.init(kind: kind, gameID: game, recordingID: pigtv["recordingId"] as? Int,
                  count: pigtv["count"] as? Int ?? 1, action: action)
    }

    package var url: URL {
        var parts = URLComponents()
        parts.scheme = "pigtv"
        parts.host = "alert"
        var items = [URLQueryItem(name: "kind", value: kind), URLQueryItem(name: "action", value: action.rawValue),
                     URLQueryItem(name: "count", value: String(count))]
        if let gameID { items.append(URLQueryItem(name: "game", value: gameID)) }
        if let recordingID { items.append(URLQueryItem(name: "recording", value: String(recordingID))) }
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    package init?(url: URL) {
        guard url.scheme?.lowercased() == "pigtv", url.host?.lowercased() == "alert",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        guard let kind = value("kind") else { return nil }
        self.init(kind: kind, gameID: value("game").map { String($0.prefix(200)) },
                  recordingID: value("recording").flatMap(Int.init), count: value("count").flatMap(Int.init) ?? 1,
                  action: value("action").flatMap(Action.init) ?? .open)
    }

    /// Where a tap lands.
    package enum Destination: Equatable, Sendable {
        case game(String)
        case recording(Int)
        case tab(String)
        case nowhere
    }

    package var destination: Destination {
        switch kind {
        case "gameStarting", "gameReminder", "gameChanged":
            if count <= 1, let gameID { return .game(gameID) }
            return .tab("sport")
        case "sportWeekend": return .tab("sport")
        case "recordingReady":
            if count <= 1, let recordingID { return .recording(recordingID) }
            return .tab("recordings")
        case "recordingProblem", "recordingClash", "downloadFinished": return .tab("recordings")
        case "providerDown", "diskLow", "subscriptionEnding", "dataStale", "newDevice", "backupFailed": return .tab("settings")
        default: return .nowhere
        }
    }
}
