import SwiftUI
import UIKit
import PigBase
import PigState
import SportUI

#if os(iOS)
// The iPhone's Settings (iPhone design spec, section 8; `iphone-design/9-settings`): a menu of pages, each with what it is
// set to underneath, then a page under its own "‹ Settings". The pages are the iPad's; Settings › Sport is laid out two
// across (`SettingsSportLook.phone`).

/// A page moved to from the menu, or one further in (an older server's names for a sport).
nonisolated enum SettingsPhoneRoute: Hashable, Sendable {
    case page(SettingsPage)
    /// `opening`: which opening of it, so a save that ends after it was left never closes the same step opened again.
    case step(SettingsPadStep, opening: UUID = UUID())
}

nonisolated enum SettingsPhoneMetrics {
    static let edge = PigPageHeaderMetrics.edge
    static let menuRow: CGFloat = 58
    /// A page's rows.
    static let row: CGFloat = 52
    static let corner: CGFloat = 18
    static let rowPadding: CGFloat = 16
    static let header: CGFloat = 44
    static let back: CGFloat = 16
    /// Kept clear each side of a page's name, for "‹ Settings".
    static let titleRoom: CGFloat = 96
}

struct SettingsPhoneMenu: View {
    let rows: [SettingsMenuRow]
    let open: (SettingsPage) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(rows, id: \.page) { row in
                    if row.page != rows.first?.page { Rectangle().fill(Color.pigBorder).frame(height: 1).accessibilityHidden(true) }
                    Button { open(row.page) } label: { face(row) }
                        .buttonStyle(PigPressStyle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([row.page.title, row.value].compactMap { $0 }.joined(separator: ", "))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { open(row.page) }
                        .accessibilityIdentifier("settings.menu.\(row.page.rawValue)")
                }
            }
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: SettingsPhoneMetrics.corner, style: .continuous))
            .padding(.horizontal, SettingsPhoneMetrics.edge)
            .padding(.vertical, PigSpacing.s)
        }
    }

    private func face(_ row: SettingsMenuRow) -> some View {
        HStack(spacing: PigSpacing.s) {
            VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                Text(row.page.title).font(.body.weight(.medium)).foregroundStyle(Color.pigText)
                // Until it is read the line keeps its place.
                Text(row.value ?? " ").font(.footnote).pigFigures().foregroundStyle(Color.pigSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.pigSecondary)
        }
        .padding(.horizontal, SettingsPhoneMetrics.rowPadding).padding(.vertical, PigSpacing.s)
        .frame(maxWidth: .infinity, minHeight: SettingsPhoneMetrics.menuRow, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// "‹ Settings" at the left, the page's name in the middle.
struct SettingsPhonePageHeader: View {
    let back: String
    let title: String
    let action: () -> Void

    var body: some View {
        ZStack {
            Text(title).font(.headline).foregroundStyle(Color.pigText).lineLimit(1)
                .padding(.horizontal, SettingsPhoneMetrics.titleRoom)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.page.title")
            SettingsBackLink(title: back, size: SettingsPhoneMetrics.back, action: action)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: SettingsPhoneMetrics.header)
        .padding(.horizontal, SettingsPhoneMetrics.edge)
    }
}

/// The system's swipe from the left edge, kept for a page that draws its own header: UIKit turns the swipe off with the
/// navigation bar hidden. The menu and each page have one, so the swipe always has an owner that says whether there is
/// anything to go back to.
struct SettingsSwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        /// Never on the menu itself: a swipe with nothing to go back to locks the stack.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
#endif
