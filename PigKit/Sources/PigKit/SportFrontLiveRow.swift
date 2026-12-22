import SwiftUI

// 1.4.0 (T3 option A): a game's competition badge (short words in the colour of its sport's button), drawn by the TV
// player's live games and the tuning card, and the focus style every Sport game tile shares.

/// 1.4.0 (T3 option A): the competition badge on a row tile: 34 pt tall, 19 pt heavy text, ~10 pt padding, ~8 pt
/// corners, in the colour of that sport's button below.
struct SportCompetitionBadge: View {
    let text: String
    let colorName: String

    var body: some View {
        Text(text)
            .font(.system(size: SportRowTile.badgeText, weight: .heavy)).lineLimit(1).fixedSize()
            .foregroundStyle(Color.pigOnStatus)
            .padding(.horizontal, SportRowTile.badgePadding)
            .frame(height: SportRowTile.badgeHeight)
            .background(Color(colorName), in: RoundedRectangle(cornerRadius: SportRowTile.badgeRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The badge's sizes, words and colour, pure (`SportFrontBannersTests`).
enum SportRowTile {
    #if os(tvOS)
    static let badgeHeight: CGFloat = 34
    static let badgeText: CGFloat = 19
    static let badgePadding: CGFloat = 10
    static let badgeRadius: CGFloat = 8
    #else
    static let badgeHeight: CGFloat = 22
    static let badgeText: CGFloat = 12
    static let badgePadding: CGFloat = 6
    static let badgeRadius: CGFloat = 5
    #endif

    /// The badge's words: a cricket match's format ("TEST", "ODI", "T20"), else a short league code, else the league's
    /// initials.
    nonisolated static func badge(_ game: SportsGame) -> String {
        if let format = game.format?.lowercased(), SportFrontBannerRules.internationalCricket.contains(game.league)
            || game.league.localizedCaseInsensitiveContains("cricket") {
            switch format {
            case "test", "first-class": return "TEST"
            case "odi", "list-a": return "ODI"
            case "t20", "t20i": return "T20"
            default: break
            }
        }
        if let known = shortLeagues[game.league] { return known }
        if game.league.count <= 5 { return game.league.uppercased() }
        let initials = game.league.split(whereSeparator: { $0 == " " || $0 == "-" }).compactMap(\.first).map { String($0) }
        return String(initials.joined().uppercased().prefix(4))
    }

    nonisolated static let shortLeagues: [String: String] = ["Champions League": "UCL", "Europa League": "UEL", "A-League": "ALM",
                                                 "Big Bash": "BBL", "Six Nations": "6N", "Super Rugby": "SR",
                                                 "Rugby World Cup": "RWC", "Cricket": "INTL", "Women's Cricket": "INTL"]

    /// The colour of the sport button the game's sport has below the row (its first league's), so badge and button match.
    nonisolated static func badgeColorName(_ game: SportsGame, in front: SportFront) -> String {
        let sport = front.sports.first { $0.league == game.league }?.sportName ?? game.league
        let chip = SportFrontBannerRules.chip(sport, in: front)
        return SportFrontText.leagueColorName(chip.league ?? game.league)
    }
}

/// D13 (build 2, M3 option A): a game tile's focus: the shared lift (`PigFocusLift.tile`: scale 1.08, the soft
/// shadow) and the ring round the whole tile; the tile draws its own surface and focus fill. Touch: the press dim.
/// 1.4.0 (D1): the Sport home row's tile opens in place under the same lift (capped to 10 pt an edge at 580 wide).
/// 1.19.0 (#429): a full list's rows hand in `press`, where a press's start and end are noted, so a hold never also
/// fires the row's action (`SportListPress.take`; one press at a time, so one state serves the whole list).
struct SportGameTileStyle: ButtonStyle {
    var press: Binding<SportListPress>? = nil
    @Environment(\.isFocused) private var focused

    init(press: Binding<SportListPress>? = nil) {
        self.press = press
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous)
        #if os(tvOS)
        configuration.label
            .pigTarget()
            .foregroundStyle(Color.pigText)
            .pigFocus(focused, in: shape, lift: .tile)
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
        #else
        configuration.label
            .foregroundStyle(Color.pigText)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
            .onChange(of: configuration.isPressed) { _, pressed in note(pressed) }
        #endif
    }

    private func note(_ pressed: Bool) {
        guard let press else { return }
        press.wrappedValue.note(pressed: pressed, at: Date())
    }
}
