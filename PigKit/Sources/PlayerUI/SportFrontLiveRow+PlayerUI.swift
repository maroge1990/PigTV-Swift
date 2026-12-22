import SwiftUI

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
