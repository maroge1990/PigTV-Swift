import Combine
import SwiftUI
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore
import SportUI

#if os(tvOS)
nonisolated enum GuideCategoryMetrics {
    /// C8: the band's two halves, 872 wide and 140 high, 16 apart.
    static let halfWidth: CGFloat = 872
    static let bandHeight: CGFloat = 140
    static let gap: CGFloat = 16
    /// The Category row (872 × 62) over the day chips (206 × 62).
    static let rowHeight: CGFloat = 62
    static let chipWidth: CGFloat = 206
    /// The list card: x 80–720 (640 wide), about 870 high, the hero radius (the board drew 28; the brand scale has 32); rows 64 high.
    static let cardWidth: CGFloat = 640
    static let cardHeight: CGFloat = 870
    static let cardRadius = PigRadius.hero
    /// The card's top-left on the screen (x 80, y 140: the Guide content's corner under the tab bar).
    static let cardOrigin = CGPoint(x: 80, y: 140)
    static let listRow: CGFloat = 64
    /// Settings › TV Guide › Categories: rows 64 high, 10 apart.
    static let settingsRow: CGFloat = 64
    static let settingsGap: CGFloat = 10
    static let numberWidth: CGFloat = 44
    /// C10: the details panel's artwork slot.
    static let art = CGSize(width: 206, height: 116)
    static let artRadius = PigRadius.compact
}

/// C8: the Category row leading the band: the chosen name (26 heavy) and a chevron; no "Category" word.
struct GuideCategoryButton: View {
    let title: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: PigSpacing.m) {
                Text(title).font(.system(size: PigType.cardTitle, weight: .heavy)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: PigSpacing.s)
                Image(systemName: "chevron.down").font(.system(size: PigType.secondary, weight: .semibold))
                    .foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(width: GuideCategoryMetrics.halfWidth, height: GuideCategoryMetrics.rowHeight, alignment: .leading)
        }
        .buttonStyle(GuideCategoryButtonStyle())
        .accessibilityLabel(title)
        .accessibilityIdentifier("guide.category")
    }
}

/// The Category row's look: the surface at rest (radius 18), the shared focus treatment.
private struct GuideCategoryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.pigText)
            .pigTarget()
            .background(focused ? PigFocus.fill : Color.pigFillSecondary,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
    }
}

/// C4: the list card over the Guide: All, Favourites, a divider, then the Sport row (when any category is marked sport)
/// and the account's shown categories in its order; "Edit categories…" pinned at the foot. Focus opens on the chosen row;
/// Up/Down move; Select chooses and closes; Menu closes with no change.
struct GuideCategoryListCard: View {
    @State private var moreAbove = false
    let chips: [GuideChip]
    let chosen: String?
    let choose: (String) -> Void
    /// "Edit categories…": nil on a server without `guideCategories` (no editor to open).
    let edit: (() -> Void)?
    let close: () -> Void
    @FocusState private var focused: String?
    /// The pop-up's cover it is in (`pigPopUp`), if any (its Menu closes it).
    @Environment(\.pigPopUpCover) private var cover
    private static let editID = "\u{0}edit"

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 1.12.0 (Codex R2 #11): no scrim of its own. The page behind is under the one pop-up backdrop (S16, its
            // cover's `pigPopUpBackground`); the 55 % canvas scrim drawn here doubled it.
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                                if index == 2 {
                                    Divider().overlay(Color.pigBorder).padding(.horizontal, PigSpacing.l)
                                        .padding(.vertical, PigSpacing.xs)
                                }
                                row(chip)
                            }
                        }
                        .padding(.vertical, PigSpacing.m).padding(.horizontal, PigSpacing.s)
                    }
                    .scrollIndicators(.hidden)
                    // A soft fade at an end with more rows past it (the list scrolls under it).
                    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > PigSpacing.m } action: { _, more in
                        moreAbove = more
                    }
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [moreAbove ? .clear : Color.primary, Color.primary], startPoint: .top, endPoint: .bottom)
                                .frame(height: 64)
                            Color.primary
                            LinearGradient(colors: [Color.primary, .clear], startPoint: .top, endPoint: .bottom).frame(height: 64)
                        }
                    }
                    .onAppear {
                        let start = chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id
                        if let start { proxy.scrollTo(start, anchor: .center) }
                    }
                }
                if let edit {
                Divider().overlay(Color.pigBorder).padding(.horizontal, PigSpacing.l)
                Button(action: edit) {
                    HStack(spacing: PigSpacing.m) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(Color.pigSecondary)
                            .frame(width: 28).accessibilityHidden(true)
                        Text("Edit categories\u{2026}").font(.system(size: PigType.cardTitle, weight: .semibold))
                            .foregroundStyle(Color.pigSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, PigSpacing.l)
                    .frame(height: GuideCategoryMetrics.listRow)
                }
                .buttonStyle(GuideCategoryRowStyle(chosen: false))
                .focused($focused, equals: Self.editID)
                .accessibilityIdentifier("guide.categories.edit")
                .padding(.horizontal, PigSpacing.s).padding(.vertical, PigSpacing.s)
                }
            }
            .frame(width: GuideCategoryMetrics.cardWidth, height: GuideCategoryMetrics.cardHeight)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: GuideCategoryMetrics.cardRadius, style: .continuous))
            .focusSection()
            .defaultFocus($focused, chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id)
            .onAppear {
                let start = chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id
                Task { @MainActor in await Task.yield(); focused = start }
            }
        }
        // 1.12.0 (Codex R1 #4 follow-up): in its cover Menu is the cover's: the close plays, then the request is set back.
        // Before, this handler set it back at once.
        .onExitCommand(perform: cover == nil ? close : nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.categories")
    }

    private func row(_ chip: GuideChip) -> some View {
        let isChosen = chip.id == chosen
        return Button { choose(chip.id) } label: {
            HStack(spacing: PigSpacing.m) {
                Image(systemName: "checkmark").font(.system(size: PigType.secondary, weight: .bold))
                    .foregroundStyle(Color.pigAccentText).opacity(isChosen ? 1 : 0)
                    .frame(width: 28).accessibilityHidden(true)
                Text(chip.title).font(.system(size: PigType.cardTitle, weight: isChosen ? .bold : .semibold))
                    .foregroundStyle(isChosen ? Color.pigAccentText : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(height: GuideCategoryMetrics.listRow)
        }
        .buttonStyle(GuideCategoryRowStyle(chosen: isChosen))
        .focused($focused, equals: chip.id)
        .id(chip.id)
        .accessibilityLabel(chip.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("guide.filter.\(chip.id)")
    }
}

/// A row of the list card: the chosen one on the rose tint (S11), focus the shared treatment.
private struct GuideCategoryRowStyle: ButtonStyle {
    let chosen: Bool
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .pigTarget()
            .background(focused ? PigFocus.fill : chosen ? Color.pigSelection : Color.clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .pigFocus(focused, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous), lift: .control)
    }
}

/// Settings › TV Guide › Categories (C5, C6): the heading, then a row per category (number, name, switch). Select shows
/// or hides; hold Select lifts a shown row (D14: rose ring, shadow, 1.03), Up/Down moves it, Select drops and saves, Menu
/// puts it back. Hidden rows sit at the end, dimmed, without a number. No hint, count or footer (C9).
package struct GuideCategoriesSettingsPage: View {
    @ObservedObject package var model: GuideCategoriesModel
    @State private var reorder: SportReorder?
    @FocusState private var focusedRow: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GuideCategoryMetrics.settingsGap) {
                Text("Categories").font(.system(size: PigType.sectionTitle, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, PigSpacing.s)
                if let failed = model.failed, !model.fresh {
                    PigErrorState(failure: failed, retry: { await model.refresh() }, identifier: "settings.categories.error")
                } else if let categories = model.categories {
                    let rows = shown(categories)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, category in
                        row(category, number: category.hidden ? nil : index + 1)
                            .settingsFirstFocus(index == 0)
                    }
                    // Drawn at once from the app's list; edited once the page's own read is in.
                    .disabled(!model.fresh)
                } else {
                    ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, SettingsMetrics.pagePadding).padding(.bottom, PigSpacing.xl)
            .frame(maxWidth: SettingsMetrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        // D14: the other rows slide past the moving one (0.3 s); none under Reduce Motion.
        .animation(reduceMotion ? nil : PigMotion.reorder, value: reorder?.order)
        .animation(reduceMotion ? nil : PigMotion.reorder, value: model.categories?.map(\.id))
        .onChange(of: focusedRow) { _, now in
            if let moving = reorder?.moving, now != moving { focusedRow = moving }
        }
        .onDisappear { if reorder != nil { reorder = nil } }
        .task { await model.refresh() }
        .accessibilityIdentifier("settings.page")
    }

    /// The rows in the order shown: the move's while a row is lifted, else the account's.
    private func shown(_ categories: [PigBase.Category]) -> [PigBase.Category] {
        guard let order = reorder?.order else { return categories }
        return GuideCategoryList.reordered(categories, shownOrder: order)
    }

    private func row(_ category: PigBase.Category, number: Int?) -> some View {
        let lifted = reorder?.moving == category.id
        return Button { press(category) } label: {
            HStack(spacing: PigSpacing.m) {
                Text(number.map { String($0) } ?? "").font(.system(size: PigType.cardTitle, weight: .semibold,
                                                                     design: .rounded))
                    .pigFigures().foregroundStyle(Color.pigSecondary)
                    .frame(width: GuideCategoryMetrics.numberWidth, alignment: .leading)
                Text(category.name).font(.system(size: PigType.cardTitle, weight: .semibold))
                    .foregroundStyle(category.hidden ? Color.pigSecondary : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: PigSpacing.m)
                PigSwitch(on: !category.hidden)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: GuideCategoryMetrics.settingsRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PigSurfaceButtonStyle(cornerRadius: PigRadius.card))
        .focused($focusedRow, equals: category.id)
        // The hold lifts a shown row; the Button keeps the plain press (show or hide, or while moving, the drop).
        .simultaneousGesture(LongPressGesture(minimumDuration: SportReorder.holdSeconds).onEnded { _ in lift(category) })
        .disabled(reorder != nil && !lifted)
        .modifier(SportReorderLift(lit: lifted))
        .zIndex(lifted ? 1 : 0)
        .onMoveCommand(perform: lifted ? { direction in step(direction) } : nil)
        .onExitCommand(perform: lifted ? { cancelMove() } : nil)
        .accessibilityLabel([number.map { String($0) }, category.name].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(category.hidden ? "Off" : "On")
        .accessibilityIdentifier("settings.categories.row.\(category.id)")
    }

    private func lift(_ category: PigBase.Category) {
        guard reorder == nil, !category.hidden, let categories = model.categories else { return }
        let order = shown(categories).filter { !$0.hidden }.map(\.id)
        guard order.count > 1 else { return }
        var next = SportReorder(order: order)
        guard let index = order.firstIndex(of: category.id), next.begin(index) else { return }
        reorder = next
        focusedRow = category.id
    }

    private func press(_ category: PigBase.Category) {
        guard var current = reorder else { model.toggle(category.id); return }
        switch current.press() {
        case .release:
            reorder = current
        case .drop(let save):
            // The order is applied before the move's state goes, so the rows never jump back.
            if let save { model.setShownOrder(save) }
            reorder = nil
        }
    }

    private func step(_ direction: MoveCommandDirection) {
        guard var current = reorder else { return }
        switch direction {
        case .up: current.move(.up)
        case .down: current.move(.down)
        default: return
        }
        reorder = current
    }

    private func cancelMove() {
        guard var current = reorder else { return }
        current.cancel()
        reorder = nil
    }

    package init(model: GuideCategoriesModel) {
        _model = ObservedObject(wrappedValue: model)
    }
}
#endif
