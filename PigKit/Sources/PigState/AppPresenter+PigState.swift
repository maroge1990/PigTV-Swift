import SwiftUI
import Observation
import PigBase
import PlayerCore
#if os(tvOS)
extension View {
    /// #452 (1.20.1, Apple TV): inside a full list's cover (All live games, Coming up): the app's pop-ups (Record, Change
    /// recording, the Watch card) present over the list while it is up, so the list stays under their backdrop and Menu
    /// on them goes back to the row that opened them (a cover cannot present over another from under it). The Undo toast
    /// (Record's Cancel recording) is drawn here too: the root's is under the list's cover. A notice waits for the root.
    package func appPopUpsOver(_ presenter: AppPresenter, app: AppModel, browse: BrowseModel?) -> some View {
        modifier(AppPopUpLayer(presenter: presenter, app: app, browse: browse))
    }
}

/// The split by area: the app's pop-ups are drawn by the root, which knows every area's pages (`AppPopUp`). A full list's
/// cover is in an area below it, so `appPopUpsOver` draws them through this. `PigTVApp.init` sets it, before any view.
package enum AppPopUpPages {
    package static var page: ((AppPresentation, AppModel, BrowseModel, AppPresenter) -> AnyView)?
}

/// #452 (1.20.1): `appPopUpsOver`: claims the presenter's pop-ups while it is in the window.
private struct AppPopUpLayer: ViewModifier {
    let presenter: AppPresenter
    let app: AppModel
    let browse: BrowseModel?
    @State private var layer = UUID()

    func body(content: Content) -> some View {
        content
            .pigPopUp(item: Binding(get: { presenter.popUp(for: layer) }, set: { presenter.hostSet($0) }),
                      onDismiss: { presenter.didDismiss() }) { item in
                if let browse, let page = AppPopUpPages.page { page(item, app, browse, presenter) }
            }
            .overlay(alignment: .bottom) { UndoToast(presenter: presenter, covered: true) }
            .onAppear { presenter.claimPopUps(layer) }
            .onDisappear { presenter.releasePopUps(layer) }
    }
}
#endif

/// The Undo toast (D-44 R5-Undo): what was done and the Undo button, gone after 10 s
/// (AppPresenter). An overlay, never a cover. On the TV it takes focus when it appears, so Select undoes at once.
/// #618: with no Undo open, the same place tells a failure that answered late (`AppPresenter.notice`): words only.
package struct UndoToast: View {
    package let presenter: AppPresenter
    /// A player covers it, or it is not the root's: a notice waits (its time would run out unseen), as it does for
    /// anything opened over the pages (`PigPopUpsUp`).
    package let covered: Bool
    @FocusState private var focused: Bool
    #if os(iOS)
    /// The iPhone's tab bar is at the bottom: the toast sits above it.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var bottom: CGFloat { sizeClass == .compact ? 96 : Self.bottom }
    #else
    private var bottom: CGFloat { Self.bottom }
    #endif

    #if os(tvOS)
    private static let title: Font = .system(size: PigType.body, weight: .bold)
    private static let detail: Font = .system(size: PigType.caption)
    private static let bottom: CGFloat = 64
    #else
    private static let title: Font = .subheadline.weight(.bold)
    private static let detail: Font = .caption
    private static let bottom: CGFloat = 24
    #endif

    package var body: some View {
        if let pending = presenter.pendingUndo {
            HStack(spacing: PigSpacing.l) {
                VStack(alignment: .leading, spacing: PigSpacing.xxs) {
                    Text(pending.message).font(Self.title).foregroundStyle(Color.pigText).lineLimit(2)
                    if let detail = pending.detail {
                        Text(detail).font(Self.detail).foregroundStyle(Color.pigSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Button("Undo") { presenter.undoPending() }
                    .pigPrimaryButton()
                    .focused($focused)
                    .accessibilityLabel("Undo: \(pending.message)")
                    .accessibilityIdentifier("undo.toast.undo")
            }
            .padding(.leading, PigSpacing.xl).padding(.trailing, PigSpacing.m).padding(.vertical, PigSpacing.m)
            .modifier(ToastCard(bottom: bottom))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("undo.toast")
            #if os(tvOS)
            .focusSection()
            .onChange(of: focused) { _, now in presenter.undoButtonFocused = now }
            // Apple 128: a claim made while the toast slides in, with the focus engine still leaving the row that
            // went, can be dropped on a slow device (CI's runner). Claim until it takes, for at most a second.
            .task(id: pending.id) {
                for _ in 0..<10 where !focused {
                    focused = true
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            #endif
        } else if !covered, !PigPopUpsUp.shared.any, let notice = presenter.notice {
            Text(notice.text).font(Self.title).foregroundStyle(Color.pigText).lineLimit(4)
                .padding(.horizontal, PigSpacing.xl).padding(.vertical, PigSpacing.m)
                .modifier(ToastCard(bottom: bottom))
                .allowsHitTesting(false)
                .accessibilityIdentifier("notice.toast")
                // Its time counts only while it is on screen: covered again before the end, it is told again from the start.
                .task(id: notice.id) {
                    AccessibilityNotification.Announcement(notice.text).post()
                    do { try await Task.sleep(for: AppPresenter.noticeWindow) } catch { return }
                    presenter.noticeSeen(notice.id)
                }
                .id(notice.id)
        }
    }

    package init(presenter: AppPresenter, covered: Bool = false) {
        self.presenter = presenter
        self.covered = covered
    }
}

/// The toast's card: raised, with a shadow, sliding up from the foot of the screen.
private struct ToastCard: ViewModifier {
    let bottom: CGFloat

    func body(content: Content) -> some View {
        content
            .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .shadow(color: Color.pigShadow.opacity(0.5), radius: 30, y: 14)
            .padding(.horizontal, PigSpacing.s)
            .padding(.bottom, bottom)
            .pigSlide(from: .bottom)
    }
}
