import SwiftUI
import UniformTypeIdentifiers
import GuideCore
import PigBase
import PigState
import PlayerCore
import PlayerUI
import SportCore
import SportUI

// 1.9.0 (iPad parity, part 2; SPEC-1.9.0 G3, G4): the iPad Guide's one-line band (the Category button, then four equal day
// chips), the Category list card that opens under its button, and Settings › TV Guide › Categories on touch (its Edit
// categories… opens it). `GuidePadLayout` is the maths.

#if os(iOS)
/// The band at y 80, 44 high: the Category button, then Now, Tonight, Tomorrow and the next day. The lit chip follows what
/// the grid shows (G4).
struct GuidePadBand: View {
    let layout: GuidePadLayout
    /// The chosen row's name ("All" for All).
    let category: String
    let chips: [GuideDayChip]
    let lit: GuideDayChip?
    let openCategories: () -> Void
    let choose: (GuideDayChip) -> Void

    var body: some View {
        // A window too narrow for the button and four full chips scrolls the band sideways (GuidePadLayout.bandScrolls).
        if layout.bandScrolls {
            // The cue that more days are off to the right (Codex fix check): the indicator flashes on appear, and a fade
            // over the trailing edge stays (the content's trailing margin lets the last chip clear it at the end).
            ScrollView(.horizontal) { row }
                .scrollIndicatorsFlash(onAppear: true)
                .contentMargins(.trailing, CGFloat(GuidePadLayout.bandFade), for: .scrollContent)
                .overlay(alignment: .trailing) {
                    LinearGradient(colors: [Color.pigCanvas.opacity(0), Color.pigCanvas], startPoint: .leading, endPoint: .trailing)
                        .frame(width: CGFloat(GuidePadLayout.bandFade))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .frame(width: CGFloat(layout.metrics.contentWidth), height: CGFloat(GuidePadLayout.bandHeight), alignment: .leading)
        } else {
            row.frame(width: CGFloat(layout.metrics.contentWidth), height: CGFloat(GuidePadLayout.bandHeight), alignment: .leading)
        }
    }

    private var row: some View {
        HStack(spacing: CGFloat(PadMetrics.gap)) {
            Button(action: openCategories) {
                HStack(spacing: PigSpacing.s) {
                    Text(category).font(.system(size: CGFloat(GuidePadLayout.categorySize), weight: .heavy))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: PigSpacing.s)
                    Image(systemName: "chevron.down").font(.system(size: CGFloat(GuidePadLayout.lineSize), weight: .semibold))
                        .foregroundStyle(Color.pigSecondary).accessibilityHidden(true)
                }
                .padding(.horizontal, PigSpacing.l)
                .frame(width: CGFloat(layout.categoryWidth), height: CGFloat(GuidePadLayout.bandHeight), alignment: .leading)
                .foregroundStyle(Color.pigText)
                .background(Color.pigFillSecondary, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(category)
            .accessibilityHint("Category")
            .accessibilityIdentifier("guide.category")
            ForEach(chips) { chip in
                let isLit = chip.id == lit?.id
                Button { choose(chip) } label: {
                    Text(chip.title).font(.system(size: CGFloat(GuidePadLayout.categorySize), weight: .bold))
                        .lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.8)
                        .padding(.horizontal, PigSpacing.m)
                        .frame(width: CGFloat(layout.chipWidth), height: CGFloat(GuidePadLayout.bandHeight))
                        .foregroundStyle(isLit ? Color.pigAccentText : Color.pigText)
                        .background(isLit ? Color.pigSelection : Color.pigFillSecondary,
                                    in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chip.title)
                .accessibilityValue(chip.detail)
                .accessibilityAddTraits(isLit ? .isSelected : [])
                .accessibilityIdentifier("guide.day.\(chip.title)")
            }
        }
    }
}

/// G3: the TV's list card under the Category button, over the dimmed page: All, Favourites, a divider, then the account's
/// shown categories in its order (the chosen one tinted with a ✓), "Edit categories…" pinned at the foot. A tap outside
/// closes it with no change.
struct GuidePadCategoryList: View {
    let layout: GuidePadLayout
    let chips: [GuideChip]
    let chosen: String?
    let choose: (String) -> Void
    /// "Edit categories…": nil on a server without `guideCategories` (no editor to open).
    let edit: (() -> Void)?
    let close: () -> Void

    /// The rows' height, the divider's and the pinned foot's: the card hugs them up to the room under the band.
    private var height: CGFloat {
        let rows = Double(chips.count) * GuidePadLayout.listRow + (chips.count > 2 ? 9 : 0) + 2 * Double(PigSpacing.s)
        let foot = edit == nil ? 0 : GuidePadLayout.listRow + 1 + 2 * Double(PigSpacing.s)
        return CGFloat(min(layout.listMaxHeight, rows + foot))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 1.11.1 (item 14): no dim of its own; the pop-up host's backdrop is the one (PigPopUpHost). Codex round 2:
            // hidden from VoiceOver, so its focus lands in the list; VoiceOver's escape closes it (the list's, the host's).
            Color.clear.ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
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
                        .padding(PigSpacing.s)
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { if let chosen { proxy.scrollTo(chosen, anchor: .center) } }
                }
                if let edit {
                    Divider().overlay(Color.pigBorder).padding(.horizontal, PigSpacing.l)
                    Button(action: edit) {
                        HStack(spacing: PigSpacing.m) {
                            Image(systemName: "slider.horizontal.3").frame(width: 20).accessibilityHidden(true)
                            Text("Edit categories\u{2026}").font(.system(size: CGFloat(GuidePadLayout.titleSize), weight: .semibold))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.pigSecondary)
                        .padding(.horizontal, PigSpacing.l)
                        .frame(height: CGFloat(GuidePadLayout.listRow))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guide.categories.edit")
                    .padding(PigSpacing.s)
                }
            }
            .frame(width: CGFloat(GuidePadLayout.listWidth), height: height)
            .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: PigRadius.hero, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape, close)
            .accessibilityIdentifier("guide.categories")
            // 1.11.1 (item 13): it fades and grows about its own centre, as every pop-up.
            .pigPopUpCard(width: .narrow)
            .offset(x: CGFloat(layout.listOrigin.x), y: CGFloat(layout.listOrigin.y))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }

    private func row(_ chip: GuideChip) -> some View {
        let isChosen = chip.id == chosen
        return Button { choose(chip.id) } label: {
            HStack(spacing: PigSpacing.m) {
                Image(systemName: "checkmark").font(.system(size: CGFloat(GuidePadLayout.lineSize), weight: .bold))
                    .foregroundStyle(Color.pigAccentText).opacity(isChosen ? 1 : 0)
                    .frame(width: 20).accessibilityHidden(true)
                Text(chip.title).font(.system(size: CGFloat(GuidePadLayout.titleSize), weight: isChosen ? .bold : .semibold))
                    .foregroundStyle(isChosen ? Color.pigAccentText : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PigSpacing.l)
            .frame(height: CGFloat(GuidePadLayout.listRow))
            .background(isChosen ? Color.pigSelection : Color.clear,
                        in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(chip.id)
        .accessibilityLabel(chip.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("guide.filter.\(chip.id)")
    }
}

/// Settings › TV Guide on the iPad (G3's Edit categories… opens it). 1.11.0 R9: the account's categories in two columns
/// (`GuideCategoryColumns`: down the left, then down the right), each row a ≡ to drag it into its place and a switch to
/// show or hide it. Hidden ones sit at the end, dimmed, without a ≡. No hint, count or footer (C9). The model is the TV
/// page's (`GuideCategoriesModel`), so each change saves the whole list as there (a drag saves once, at its drop).
package struct GuideCategoriesTouchPage: View {
    @ObservedObject package var model: GuideCategoriesModel
    /// The iPhone's: one list the page's width (`iphone-design/9-settings`); the iPad splits it in two.
    package let oneColumn: Bool
    /// The ≡ drag under way: the dragged category and the order previewed (saved at the drop, cleared at any other end).
    @State private var drag = GuideCategoryDrag()
    /// Codex r2: the ≡ handles' drag delegate, one for the editor's life (a row's own would go when a drag across the
    /// columns redraws the row, and with it the drag's end).
    @State private var dragController = CategoryDragController()
    /// #449 (1.20.1): a row's width (both columns' are the same), for the lift's preview of the whole row.
    @State private var rowWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package static let rowHeight: CGFloat = 52
    package static let columnGap: CGFloat = 12
    /// The menu rows' text and the first row's on one line (#227, as `SettingsPageBody`'s top margin).
    package static let topLine: CGFloat = 5

    package var body: some View {
        Group {
            if let failed = model.failed, !model.fresh {
                PigErrorState(failure: failed, retry: { await model.refresh() }, identifier: "settings.categories.error")
            } else if let categories = model.categories {
                let rows = arranged(categories)
                let columns = GuideCategoryColumns.split(rows)
                ScrollView {
                    HStack(alignment: .top, spacing: Self.columnGap) {
                        if oneColumn {
                            column(rows, id: "all")
                        } else {
                            column(columns.left, id: "left")
                            column(columns.right, id: "right")
                        }
                    }
                    .padding(.horizontal, oneColumn ? PigPageHeaderMetrics.edge : SettingsMetrics.pagePadding)
                    .padding(.top, Self.topLine)
                    .padding(.bottom, PigSpacing.xl)
                    .animation(reduceMotion ? nil : PigMotion.reorder, value: drag.order)
                }
                .disabled(!model.fresh)
                // A drop outside any row still ends the drag with the order made (only this editor's own drag).
                .onDrop(of: [.text], isTargeted: nil) { _ in commitDrag() }
                .onAppear {
                    dragController.begin = { id in drag.begin(id, shown: shownIDs) }
                    dragController.end = { id in drag.end(id) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Categories")
        .task { await model.refresh() }
        .accessibilityIdentifier("settings.page")
    }

    /// The list as drawn: the drag's order while one moves, else the account's.
    private func arranged(_ categories: [PigBase.Category]) -> [PigBase.Category] {
        guard let order = drag.order else { return categories }
        return GuideCategoryList.reordered(categories, shownOrder: order)
    }

    private func column(_ rows: [PigBase.Category], id: String) -> some View {
        VStack(spacing: CGFloat(PadMetrics.gap)) {
            ForEach(rows) { category in row(category) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.categories.column.\(id)")
    }

    private func row(_ category: PigBase.Category) -> some View {
        HStack(spacing: PigSpacing.m) {
            handle(category)
            // #405: the app's switch (was the system Toggle); a tap on the row past the handle flips it.
            PigTouchSwitchRow(on: !category.hidden, action: { model.toggle(category.id) }) {
                Text(category.name).foregroundStyle(category.hidden ? Color.pigSecondary : Color.pigText)
                    .lineLimit(1).truncationMode(.tail)
            }
            .pigSwitchAccessibility(category.name, on: !category.hidden)
            .accessibilityIdentifier("settings.categories.row.\(category.id)")
        }
        .padding(.trailing, PigSpacing.l)
        .frame(height: Self.rowHeight)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .background(Color.pigRaised, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
        .opacity(drag.item == category.id ? 0.5 : 1)
        .onDrop(of: [.text], delegate: CategoryDrop(target: category, page: self))
    }

    /// ≡: dragged to move a shown category (hidden ones keep their place at the end and have none).
    @ViewBuilder
    private func handle(_ category: PigBase.Category) -> some View {
        let glyph = Image(systemName: "line.3.horizontal").font(.body.weight(.semibold))
            .foregroundStyle(Color.pigSecondary)
            .frame(width: CGFloat(PadMetrics.minTarget), height: Self.rowHeight)
            .contentShape(Rectangle())
        if category.hidden {
            glyph.hidden().accessibilityHidden(true)
        } else {
            glyph
                .overlay(CategoryDragHandle(id: category.id, controller: dragController, rowWidth: rowWidth))
                .accessibilityElement()
                .accessibilityLabel("Reorder \(category.name)")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("settings.categories.handle.\(category.id)")
                .accessibilityActions {
                    Button("Move up") { step(category.id, by: -1) }
                    Button("Move down") { step(category.id, by: 1) }
                }
        }
    }

    private var shownIDs: [String] { (model.categories ?? []).filter { !$0.hidden }.map(\.id) }

    /// VoiceOver's Move up / Move down: one place, saved at once.
    private func step(_ id: String, by delta: Int) {
        let order = shownIDs
        guard let index = order.firstIndex(of: id), order.indices.contains(index + delta) else { return }
        model.setShownOrder(GuideCategoryColumns.moved(order, moving: id, onto: order[index + delta]))
    }

    fileprivate var acceptsDrop: Bool { drag.accepts }

    fileprivate func dragEntered(_ target: PigBase.Category) {
        guard !target.hidden else { return }
        drag.entered(target.id, shown: shownIDs)
    }

    /// The drop: saves the order made, only from this editor's own drag (a drop from anywhere else is refused).
    fileprivate func commitDrag() -> Bool {
        let accepted = drag.accepts
        if let order = drag.drop(shown: shownIDs) { model.setShownOrder(order) }
        return accepted
    }

    /// A row the dragged category passes over takes it into its place; the drop saves the order made.
    private struct CategoryDrop: DropDelegate {
        let target: PigBase.Category
        let page: GuideCategoriesTouchPage

        func validateDrop(info: DropInfo) -> Bool { page.acceptsDrop }
        func dropEntered(info: DropInfo) { page.dragEntered(target) }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: page.acceptsDrop ? .move : .forbidden) }
        func performDrop(info: DropInfo) -> Bool { page.commitDrag() }
    }

    package init(model: GuideCategoriesModel, oneColumn: Bool = false) {
        _model = ObservedObject(wrappedValue: model)
        self.oneColumn = oneColumn
    }
}

/// Codex r1/r2: the ≡ handles' drag delegate, in UIKit, because SwiftUI's `onDrag` never says when a drag ends without a
/// drop here. One per editor, held in its `@State` (a `UIDragInteraction` holds its delegate weakly). The drag's end
/// (dropped, released outside the editor, cancelled) is reported for the category it began with, and the handle it began
/// on is kept until then: a drag across the columns redraws its row, which would otherwise drop the handle, its
/// interaction and so the end, leaving the preview on screen. The drag stays inside the app.
@MainActor
final class CategoryDragController: NSObject, UIDragInteractionDelegate {
    var begin: (String) -> Void = { _ in }
    var end: (String) -> Void = { _ in }
    /// The drag under way: its category and the handle it began on (kept alive until the drag ends).
    private var active: (id: String, handle: UIView, session: UIDragSession)?

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        // Codex r2 check: one category at a time; a second finger's drag would overwrite the first's preview and cleanup.
        guard active == nil, let handle = interaction.view as? CategoryHandleView, let id = handle.categoryID else { return [] }
        active = (id, handle, session)
        begin(id)
        return [UIDragItem(itemProvider: NSItemProvider(object: id as NSString))]
    }

    func dragInteraction(_ interaction: UIDragInteraction,
                         sessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool { true }

    /// #449 (1.20.1): the lift's preview is the whole row with the app's lift (`CategoryDragPreview`). With none, UIKit
    /// lifted a snapshot of the handle itself, a clear 44 × 52 view on its default dark platter: a black box.
    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem,
                         session: UIDragSession) -> UITargetedDragPreview? {
        guard let handle = interaction.view as? CategoryHandleView else { return nil }
        return CategoryDragPreview.lifted(from: handle)
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) {
        guard let active, active.session === session else { return }
        self.active = nil
        end(active.id)
    }
}

/// The ≡'s touch area: carries its category for the editor's drag delegate, and (#449) its row's width for the lift's
/// preview (the handle is the row's leading edge, as tall as the row).
final class CategoryHandleView: UIView {
    var categoryID: String?
    var rowWidth: CGFloat = 0
}

private struct CategoryDragHandle: UIViewRepresentable {
    let id: String
    let controller: CategoryDragController
    /// #449 (1.20.1): the row's width, for the lift's preview of the whole row.
    var rowWidth: CGFloat = 0

    func makeUIView(context: Context) -> CategoryHandleView {
        let view = CategoryHandleView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.categoryID = id
        view.rowWidth = rowWidth
        view.addInteraction(UIDragInteraction(delegate: controller))
        return view
    }

    func updateUIView(_ view: CategoryHandleView, context: Context) {
        view.categoryID = id
        view.rowWidth = rowWidth
    }
}

/// #449 (1.20.1): a category's lift in Settings › TV Guide on the iPad: the whole row (not the ≡ alone) on a clear platter
/// shaped as the row's rounded rect, with the app's lift as `SportReorderLift` draws it: the rose ring, the shadow (the
/// system's, along the row's shape) and 1.03 (none under Reduce Motion).
nonisolated enum CategoryDragPreview {
    static let ringWidth: CGFloat = 3
    static let scale: CGFloat = 1.03
    static let cornerRadius: CGFloat = PigRadius.card

    /// The dragged row in its ≡ handle's own space: from the handle's leading edge, `rowWidth` wide (never narrower than
    /// the handle), as tall as the handle (the row's height). Pure.
    static func rowRect(handle: CGRect, rowWidth: CGFloat) -> CGRect {
        CGRect(x: handle.minX, y: handle.minY, width: max(rowWidth, handle.width), height: handle.height)
    }

    /// The lift's scale: 1.03, or none under Reduce Motion. Pure.
    static func liftScale(reduceMotion: Bool) -> CGFloat { reduceMotion ? 1 : scale }

    /// The platter: clear (UIKit's default is a dark one, the black box), shown and shadowed along the row's rounded
    /// rect, at the preview's own origin.
    @MainActor
    static func parameters(row size: CGSize) -> UIDragPreviewParameters {
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        let shape = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: cornerRadius)
        parameters.visiblePath = shape
        parameters.shadowPath = shape
        return parameters
    }

    /// The preview lifted from `handle`: a snapshot of its whole row (taken from the nearest view that holds the row)
    /// with the rose ring, scaled 1.03 where the row is. nil when the handle is not on screen.
    @MainActor
    static func lifted(from handle: CategoryHandleView) -> UITargetedDragPreview? {
        let row = rowRect(handle: handle.bounds, rowWidth: handle.rowWidth)
        guard let container = container(holding: row, of: handle) else { return nil }
        let inContainer = handle.convert(row, to: container)
        guard let snapshot = container.resizableSnapshotView(from: inContainer, afterScreenUpdates: false,
                                                             withCapInsets: .zero) else { return nil }
        let look = UIView(frame: CGRect(origin: .zero, size: row.size))
        look.backgroundColor = .clear
        snapshot.frame = look.bounds
        look.addSubview(snapshot)
        look.layer.cornerRadius = cornerRadius
        look.layer.cornerCurve = .continuous
        look.layer.masksToBounds = true
        look.layer.borderWidth = ringWidth
        look.layer.borderColor = UIColor(Color.pigAccent).resolvedColor(with: handle.traitCollection).cgColor
        let lift = liftScale(reduceMotion: UIAccessibility.isReduceMotionEnabled)
        let target = UIDragPreviewTarget(container: container, center: CGPoint(x: inContainer.midX, y: inContainer.midY),
                                         transform: CGAffineTransform(scaleX: lift, y: lift))
        return UITargetedDragPreview(view: look, parameters: parameters(row: row.size), target: target)
    }

    /// The nearest view above `handle` whose bounds hold the whole `row` (in the handle's space).
    @MainActor
    private static func container(holding row: CGRect, of handle: UIView) -> UIView? {
        var view: UIView = handle
        while let parent = view.superview {
            view = parent
            if view.bounds.contains(handle.convert(row, to: view)) { return view }
        }
        return nil
    }
}
#endif
