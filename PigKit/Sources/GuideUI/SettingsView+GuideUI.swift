import SwiftUI
import Combine
import PigBase
import PigState
import PlayerCore

// Read-only settings value. On TV it sits on the same cell surface as the
// guide so the page matches the other tabs; elsewhere it is a Form row.
package struct SettingsRow: View {
    package let title: String
    package let value: String
    package var wraps = false
    package var monospaced = false
    /// The value's most lines (default: 2 when it wraps, else 1).
    package var lines: Int?
    @Environment(\.colorScheme) private var scheme
    package init(_ title: String, value: String, wraps: Bool = false, monospaced: Bool = false, lines: Int? = nil) {
        self.title = title; self.value = value; self.wraps = wraps; self.monospaced = monospaced; self.lines = lines
    }
    package var body: some View {
        #if os(tvOS)
        HStack(alignment: .firstTextBaseline, spacing: PigSpacing.l) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            Spacer()
            Text(value).fontWeight(.semibold).fontDesign(monospaced ? .monospaced : nil)
                .lineLimit(lines ?? (wraps ? 2 : 1)).multilineTextAlignment(.trailing)
        }
        .font(.system(size: PigType.body))
        .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.l)
        .background(Color.guideCell(scheme), in: RoundedRectangle(cornerRadius: PigRadius.card))
        .accessibilityElement(children: .combine)
        #else
        LabeledContent(title) { Text(value).fontDesign(monospaced ? .monospaced : nil).foregroundStyle(Color.pigText) }
            .listRowBackground(Color.pigRaised)
        #endif
    }
}
