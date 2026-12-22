import SwiftUI
import Combine

// Read-only settings value. On TV it sits on the same cell surface as the
// guide so the page matches the other tabs; elsewhere it is a Form row.
struct SettingsRow: View {
    let title: String
    let value: String
    var wraps = false
    var monospaced = false
    /// The value's most lines (default: 2 when it wraps, else 1).
    var lines: Int?
    @Environment(\.colorScheme) private var scheme
    init(_ title: String, value: String, wraps: Bool = false, monospaced: Bool = false, lines: Int? = nil) {
        self.title = title; self.value = value; self.wraps = wraps; self.monospaced = monospaced; self.lines = lines
    }
    var body: some View {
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
