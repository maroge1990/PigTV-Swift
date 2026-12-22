import SwiftUI
import Combine
import PigBase
import PigState
import SportCore

nonisolated package enum SettingsMetrics {
    #if os(tvOS)
    package static let menuWidth: CGFloat = 460
    /// What a focused first row may draw over the page's top (its lift and ring) before the fade under the tab bar.
    package static let barClearance: CGFloat = 22
    package static let columnSpacing: CGFloat = 40
    package static let menuSpacing: CGFloat = 10
    package static let menuPadding = EdgeInsets(top: 8, leading: 12, bottom: 24, trailing: 12)
    package static let rowPadding = EdgeInsets(top: 16, leading: 22, bottom: 16, trailing: 22)
    package static let icon: CGFloat = 30
    package static let pageWidth: CGFloat = 1100
    /// #447 (1.20.1): Settings › Sport's page (its tiles and favourites grids); on the Apple TV as wide as any page.
    package static let widePageWidth: CGFloat = pageWidth
    package static let pagePadding: CGFloat = 8
    package static let confirmSpacing: CGFloat = 18
    package static let confirmPadding = EdgeInsets(top: 26, leading: 28, bottom: 26, trailing: 28)
    #else
    package static let menuWidth: CGFloat = 280
    package static let columnSpacing: CGFloat = 12
    package static let menuSpacing: CGFloat = 8
    /// The top is the page's own (`SettingsPageBody`), so the list starts level with the content beside it. The leading edge
    /// is `menuLeading`: the page's margin.
    package static let menuPadding = EdgeInsets(top: 5, leading: 0, bottom: 20, trailing: 4)
    /// The page's margin (`PadMetrics.margin`: 24 on a 13-inch iPad, where 20 left the list 4 pt off the page's edge).
    package static func menuLeading(margin: Double) -> CGFloat { CGFloat(margin) }
    package static let rowPadding = EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
    package static let icon: CGFloat = 20
    /// Mark, 22 Dec 2026 ("Full width, short rows side by side"): every iPad page reaches TV Guide's right edge; short rows
    /// go two across (`SettingsPadGrid`). They were three widths: 680, 1040 and the whole column.
    package static let pageWidth: CGFloat = .infinity
    package static let widePageWidth: CGFloat = pageWidth
    package static let pagePadding: CGFloat = 20
    package static let confirmSpacing: CGFloat = 12
    package static let confirmPadding = EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
    #endif
}

private struct SettingsFocusIntoPageKey: EnvironmentKey { static let defaultValue = 0 }

/// #438 (1.20.0 Mac gate): an Apple TV Settings page holds the focus while true (a Sport tile lifted to move): the menu
/// beside it takes none, so a direction the page does not use never moves focus to the menu, whose focus closes the page.
package struct SettingsFocusHold {
    package let hold: @MainActor (Bool) -> Void

    package init(hold: @escaping @MainActor (Bool) -> Void) {
        self.hold = hold
    }
}

private struct SettingsFocusHoldKey: EnvironmentKey { static let defaultValue: SettingsFocusHold? = nil }

extension EnvironmentValues {
    /// #279: non-zero while a press on the Apple TV's Settings menu asks the opened page to take focus.
    package var settingsFocusIntoPage: Int {
        get { self[SettingsFocusIntoPageKey.self] }
        set { self[SettingsFocusIntoPageKey.self] = newValue }
    }

    /// #438: set beside the Apple TV's Settings menu; nil elsewhere.
    package var settingsHoldFocus: SettingsFocusHold? {
        get { self[SettingsFocusHoldKey.self] }
        set { self[SettingsFocusHoldKey.self] = newValue }
    }
}

/// #279: a Settings page's first control takes focus when a press on the television's menu opens the page (or presses
/// its row again). Nothing on touch.
private struct SettingsFirstFocus: ViewModifier {
    @Environment(\.settingsFocusIntoPage) private var request
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onAppear { if request > 0 { take() } }
            .onChange(of: request) { _, now in if now > 0 { take() } }
    }

    private func take() {
        Task { @MainActor in
            await Task.yield()
            focused = true
        }
    }
}

extension View {
    /// Marks a Settings page's first control (#279): it takes focus when a press opens the page on the television.
    @ViewBuilder
    package func settingsFirstFocus(_ isFirst: Bool = true) -> some View {
        #if os(tvOS)
        if isFirst { modifier(SettingsFirstFocus()) } else { self }
        #else
        self
        #endif
    }
}

nonisolated package enum SettingsType {
    #if os(tvOS)
    package static let menuTitle: Font = .system(size: PigType.body, weight: .bold)
    package static let menuSummary: Font = .system(size: PigType.caption)
    package static let pageTitle: Font = .system(size: PigType.display, weight: .heavy)
    package static let confirmTitle: Font = .system(size: PigType.cardTitle, weight: .bold)
    package static let confirmBody: Font = .system(size: PigType.secondary)
    package static let footnote: Font = .system(size: PigType.caption)
    #else
    package static let menuTitle: Font = .headline
    package static let menuSummary: Font = .footnote
    package static let pageTitle: Font = .title2.bold()
    package static let confirmTitle: Font = .headline
    package static let confirmBody: Font = .subheadline
    package static let footnote: Font = .footnote
    #endif
}

package struct SettingsPageBody<Content: View>: View {
    package let title: String
    package var showsTitle = true
    /// The page's widest: `SettingsMetrics.pageWidth` (text rows); #447 (1.20.1) `widePageWidth` for Settings › Sport.
    package var maxWidth: CGFloat = SettingsMetrics.pageWidth
    /// iPad: the room above the Form's first row, so its text sits level with the menu's first row's text (#227).
    /// #456 (1.20.1): 10 for a page that opens with a section heading (Settings › Sport), whose text is centred in a
    /// taller header than a row's.
    package var topMargin: CGFloat = 5
    @ViewBuilder package var content: Content

    package var body: some View {
        #if os(tvOS)
        ScrollView {
            VStack(alignment: .leading, spacing: PigSpacing.l) {
                // N12: no title drawn, as Settings › Sport and the summaries: the selected menu row already says it.
                content
            }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, SettingsMetrics.pagePadding).padding(.bottom, PigSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("settings.page")
        #else
        // #227 (Mark's iPad test, 4 Nov 2026): beside the menu, the page's first card starts on the menu's first row's
        // line. Before Apple 148 the page drew its own title there, so its content began about 60 pt lower than the menu;
        // the selected menu row already names the page, so the title is only VoiceOver's header now. The iPhone's pages
        // keep the navigation bar's title.
        Form { content }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, topMargin, for: .scrollContent) // the menu rows' text and the first row's on one line
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(showsTitle ? title : "")
            .accessibilityIdentifier("settings.page")
        #endif
    }

    package init(
        title: String,
        showsTitle: Bool = true,
        maxWidth: CGFloat = SettingsMetrics.pageWidth,
        topMargin: CGFloat = 5,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.showsTitle = showsTitle
        self.maxWidth = maxWidth
        self.topMargin = topMargin
        self.content = content()
    }
}
#if os(iOS)
/// Mark, 22 Dec 2026: iPad Settings' short rows, two side by side where the page is wide enough, one column on an upright
/// iPad. One clear Form row: each cell draws its own card (`settingsPadCard`).
package struct SettingsPadGrid<Content: View>: View {
    @ViewBuilder package let content: Content
    @State private var width: CGFloat = 0

    package var body: some View {
        let columns = SettingsPadColumns.count(width: Double(width))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SettingsPadColumns.gap, alignment: .top), count: columns),
                  alignment: .leading, spacing: CGFloat(PadMetrics.gap)) { content }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
    }

    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
}

nonisolated package enum SettingsPadColumns {
    /// Between the 13-inch iPad's upright page (about 690) and the smallest iPad's on its side (about 800).
    package static let wide: Double = 740
    /// TV Guide's columns' gap and row height.
    package static let gap: CGFloat = 12
    package static let rowHeight: CGFloat = 52
    package static func count(width: Double) -> Int { width >= wide ? 2 : 1 }
}

/// A label and its value in a `SettingsPadGrid` card.
package struct SettingsPadValueRow: View {
    let title: String
    let value: String
    var monospaced = false

    package var body: some View {
        // A long server address or large text: the value goes under its label, whole.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PigSpacing.m) {
                label
                Spacer(minLength: PigSpacing.s)
                worth.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                label
                worth.fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, PigSpacing.s)
        }
        .frame(minHeight: SettingsPadColumns.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private var label: some View { Text(title).foregroundStyle(Color.pigText) }
    private var worth: some View {
        Text(value).fontDesign(monospaced ? .monospaced : nil).foregroundStyle(Color.pigSecondary)
    }

    package init(_ title: String, value: String, monospaced: Bool = false) {
        self.title = title
        self.value = value
        self.monospaced = monospaced
    }
}

extension View {
    /// A `SettingsPadGrid` cell's card: TV Guide's row (its height, fill and corners).
    package func settingsPadCard() -> some View {
        padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: SettingsPadColumns.rowHeight, alignment: .leading)
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
    }

    /// A page pushed inside Settings: on the iPhone the page canvas, like the menu's pages; on the iPad, beside the menu,
    /// clear over the one backdrop behind both columns (#317, Mark: the right-hand side has no background of its own).
    package func settingsPushedPage() -> some View { modifier(SettingsPushedPage()) }
}

private struct SettingsPushedPage: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .compact {
            content.scrollContentBackground(.hidden).background(PigPageBackground())
        } else {
            content.scrollContentBackground(.hidden).background(ClearStackBackdrop())
        }
    }
}
#endif
