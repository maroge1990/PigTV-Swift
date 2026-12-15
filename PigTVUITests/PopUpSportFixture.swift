import Foundation

/// 1.11.1 (Codex round 2): the sport-pages fixture (times moved to the clock) made busy enough for the Sport home's
/// pop-ups. The fixture itself has 9 games in the row, under every grid's capacity, and no game on two channels, so
/// "All N games ›" and "Watch another channel" never showed and their UI tests always skipped. Built in the UI tests (not
/// a second fixture file, nor a change to the one the unit tests read): 26 copies of the live Premier League game (35 in
/// the row, past the 33 the largest grid holds), and the live AFL game on a second channel. Launch with
/// `PIGTV_UI_TEST_PAGES_JSON` set to `pages()`.
enum PopUpSportFixture {
    /// The live game that offers "Watch another channel" (two channel groups, both on air now).
    static let twoChannelGame = "espn:australian-football/afl:5"
    /// The live game copied to overflow the grid.
    static let copiedGame = "espn:soccer/eng.1:epl-live"
    /// The motion test's copies: 35 in the row, past every home grid (the 13-inch upright holds 33).
    static let copies = 26

    /// Codex fix check 1: the parity tests' copies, in landscape, so the home grid overflows and the All games card
    /// still fits without scrolling (`SportPadHomeLayout`, `SportPadAllGamesMetrics`). The fixture's row has 9 games.
    /// 11-inch (1180 x 820): the home grid holds 16 (4 rows of 76 in 368 pt); the card's grid (536 pt under its title,
    /// 4 columns of 222) holds 24 (6 rows of 82; 7 would be under 72): 11 copies, 20 games. 13-inch (1376 x 1032): the
    /// home grid holds 28 (7 rows of 72 in 556 pt); the card's grid (748 pt) holds 36 (9 rows of 76): 23 copies, 32
    /// games. Each is mid-range, so a game more or less in the row changes nothing.
    static func landscapeCardCopies(large: Bool) -> Int { large ? 23 : 11 }

    /// The fixture, base64, for `PIGTV_UI_TEST_PAGES_JSON`, with `copies` copies of the live Premier League game.
    static func pages(copies: Int = Self.copies) throws -> String {
        let fixture = try UIFixture.url("sport-pages-d43.json")
        guard let json = try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any] else {
            throw NSError(domain: "PopUpSportFixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "not an object"])
        }
        let delta = Date().timeIntervalSince1970 * 1000 - (json["now"] as? Double ?? 0)
        guard var pages = shifted(json, by: delta) as? [String: Any], var front = pages["front"] as? [String: Any],
              var games = front["games"] as? [[String: Any]] else {
            throw NSError(domain: "PopUpSportFixture", code: 2, userInfo: [NSLocalizedDescriptionKey: "no front games"])
        }
        guard let copied = games.first(where: { $0["id"] as? String == copiedGame }),
              let paired = games.firstIndex(where: { $0["id"] as? String == twoChannelGame }),
              var channels = games[paired]["channels"] as? [[String: Any]], var second = channels.first else {
            throw NSError(domain: "PopUpSportFixture", code: 3, userInfo: [NSLocalizedDescriptionKey: "the fixture changed"])
        }
        // A second channel, another name (its own group), on air over the same hours.
        second["id"] = "pos_ui_second"
        second["stableId"] = "s_ui_second"
        second["name"] = "Fox Sports 503 HD"
        channels.append(second)
        games[paired]["channels"] = channels
        for index in 1...copies {
            var copy = copied
            copy["id"] = "\(copiedGame)-ui\(index)"
            games.append(copy)
        }
        front["games"] = games
        pages["front"] = front
        return try JSONSerialization.data(withJSONObject: pages).base64EncodedString()
    }

    /// Every time (a number past 1e12 ms) moved by `delta`.
    private static func shifted(_ value: Any, by delta: Double) -> Any {
        if var dict = value as? [String: Any] {
            for (key, inner) in dict {
                if let number = inner as? Double, number > 1e12, !(inner is Bool) { dict[key] = number + delta } else { dict[key] = shifted(inner, by: delta) }
            }
            return dict
        }
        if let list = value as? [Any] { return list.map { shifted($0, by: delta) } }
        return value
    }
}
