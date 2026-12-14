import SwiftUI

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
                .background(Color.pigSurface, in: RoundedRectangle(cornerRadius: PigRadius.card, style: .continuous))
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
            Color.pigCanvas.opacity(0.55).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("guide.categories.outside")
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
            .accessibilityIdentifier("guide.categories")
            .offset(x: CGFloat(layout.listOrigin.x), y: CGFloat(layout.listOrigin.y))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .presentationBackground(.clear)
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

/// Settings › TV Guide › Categories on touch (G3's Edit categories… opens it): the account's categories, a switch each to
/// show or hide, and the shown ones moved by dragging their handles (the TV's hold Select, D14). Hidden ones sit at the
/// end, dimmed. No hint, count or footer (C9). The model is the TV page's (`GuideCategoriesModel`), so each change saves the
/// whole list as there.
struct GuideCategoriesTouchPage: View {
    @ObservedObject var model: GuideCategoriesModel

    var body: some View {
        Group {
            if let failed = model.failed, !model.fresh {
                PigErrorState(failure: failed, retry: { await model.refresh() }, identifier: "settings.categories.error")
            } else if let categories = model.categories {
                List {
                    let shown = categories.filter { !$0.hidden }
                    Section {
                        ForEach(shown) { category in row(category) }
                            .onMove { from, to in
                                var order = shown.map(\.id)
                                order.move(fromOffsets: from, toOffset: to)
                                model.setShownOrder(order)
                            }
                    }
                    let hidden = categories.filter(\.hidden)
                    if !hidden.isEmpty {
                        Section { ForEach(hidden) { category in row(category) } }
                    }
                }
                .environment(\.editMode, .constant(.active))
                .disabled(!model.fresh)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Categories")
        .task { await model.refresh() }
        .accessibilityIdentifier("settings.page")
    }

    private func row(_ category: Category) -> some View {
        Toggle(isOn: Binding(get: { !category.hidden }, set: { _ in model.toggle(category.id) })) {
            Text(category.name).foregroundStyle(category.hidden ? Color.pigSecondary : Color.pigText)
                .lineLimit(1).truncationMode(.tail)
        }
        .tint(Color.pigAccent)
        .accessibilityIdentifier("settings.categories.row.\(category.id)")
    }
}

/// 1.9.0 (A3): the iPad's Search tab: the Search page (its results open the programme and channel cards over it). No Jump
/// to: the Guide's day chips and its free pan move the grid (G4).
struct GuidePadSearchTab: View {
    let app: AppModel
    let browse: BrowseModel

    var body: some View {
        NavigationStack {
            GuideSearchPage(model: browse, date: GuideNavigation.rounded(Date()), canJump: false, startWithJump: false,
                            openChannel: { app.presenter.present(.channelCard($0, origin: "Search")) },
                            openProgramme: { app.presenter.present(.programmeCard($0, $1, origin: "Search")) },
                            showGuide: { _ in }, actions: .app(app, browse: browse))
                .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .topLeading) { SportPadPig() }
    }
}
#endif
