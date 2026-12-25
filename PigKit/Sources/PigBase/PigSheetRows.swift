import SwiftUI

// The rows the iPhone's sheets share (iPhone design spec, section 6: hold menus and filters are sheets too): a hold
// menu's actions and a list of choices, words only, 52 pt high. The iPad and the Apple TV keep the system's menus.

nonisolated package enum PigSheetRowMetrics {
    package static let height: CGFloat = 52
    package static let gap: CGFloat = 8
    /// The main action at a sheet's foot (spec, section 6).
    package static let action: CGFloat = 50
    package static let corner: CGFloat = 14
    package static let words: CGFloat = 17
    package static let title: CGFloat = 22
    /// How long a finger rests before a hold menu opens (the system menu's own).
    package static let hold: Double = 0.5
}

extension View {
    /// What holding this shows: the system's menu; on the iPhone the same actions as rows in a sheet under `title`.
    /// `offers` is asked at the hold: a card with no action opens nothing.
    @ViewBuilder
    package func pigHoldMenu<Items: View>(_ title: String, offers: @escaping () -> Bool = { true },
                                          @ViewBuilder items: @escaping () -> Items) -> some View {
        #if os(iOS)
        if PigPopUpShape.device == .sheet {
            modifier(PigHoldSheet(title: title, offers: offers, items: items))
        } else {
            contextMenu { items() }
        }
        #else
        contextMenu { items() }
        #endif
    }
}

/// An action in a hold menu (`pigHoldMenu`). Not a plain `Button`: the sheet has to close as it runs, and a button style
/// that did it was passed by when VoiceOver pressed the row.
package struct PigHoldButton: View {
    let title: String
    let role: ButtonRole?
    let action: @MainActor () -> Void
    @Environment(\.pigHoldRun) private var run

    package init(_ title: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    package var body: some View {
        Button(role: role) {
            if let run { run(action) } else { action() }
        } label: {
            Text(title)
        }
    }
}

private struct PigHoldRunKey: EnvironmentKey {
    static let defaultValue: (@MainActor (@escaping @MainActor () -> Void) -> Void)? = nil
}

extension EnvironmentValues {
    /// How a hold menu's action runs in the iPhone's sheet; nil in the system's menu.
    var pigHoldRun: (@MainActor (@escaping @MainActor () -> Void) -> Void)? {
        get { self[PigHoldRunKey.self] }
        set { self[PigHoldRunKey.self] = newValue }
    }
}

#if os(iOS)
extension View {
    /// A hold on the iPhone, for what opens more than a menu (a programme's details). `named` is VoiceOver's action.
    package func pigOnHold(_ named: String = "Show menu", perform: @escaping () -> Void) -> some View {
        modifier(PigHold(named: named, action: perform))
    }
}

private struct PigHold: ViewModifier {
    let named: String
    let action: () -> Void
    @State private var held = 0

    func body(content: Content) -> some View {
        content
            // Before the card's own press, so letting go of a hold is never also a press.
            .highPriorityGesture(LongPressGesture(minimumDuration: PigSheetRowMetrics.hold).onEnded { _ in
                held += 1
                action()
            })
            .accessibilityAction(named: named, action)
            .sensoryFeedback(.impact, trigger: held)
    }
}

private struct PigHoldSheet<Items: View>: ViewModifier {
    let title: String
    let offers: () -> Bool
    let items: () -> Items
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .pigOnHold { if offers() { shown = true } }
            .pigPopUp(isPresented: $shown) {
                VStack(alignment: .leading, spacing: PigSheetRowMetrics.gap) {
                    PigSheetTitle(title)
                    PigHoldItems(items: items)
                }
                .padding(PigSheetMetrics.padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hold.menu")
                .pigPopUpPresentation(width: .narrow)
            }
            // Something opened from outside (a tapped alert) closes the menu with the other pop-ups.
            .onReceive(NotificationCenter.default.publisher(for: .pigCloseCovers)) { _ in shown = false }
    }
}

/// The actions under a hold menu's title. One action a menu: the sheet closes, then it runs (what it opens waits for the
/// sheet to have gone), and a second tap while it closes does nothing.
struct PigHoldItems<Items: View>: View {
    @ViewBuilder let items: () -> Items
    @Environment(\.pigPopUpDismiss) private var dismiss
    @Environment(\.pigPopUpHost) private var host

    var body: some View {
        items()
            .buttonStyle(PigSheetRowStyle())
            .environment(\.pigHoldRun) { action in
                guard host?.stage != .after else { return }
                dismiss?()
                action()
            }
    }
}

/// A choice from a list (a filter's sports, its order): each a row, the chosen one ticked.
package struct PigSheetChoices: View {
    package struct Choice: Identifiable {
        package let id: String
        package let title: String
        package let chosen: Bool

        package init(id: String, title: String, chosen: Bool) {
            self.id = id
            self.title = title
            self.chosen = chosen
        }
    }

    let title: String
    let choices: [Choice]
    let identifier: String
    /// A last row that is not a choice (Edit categories…).
    let more: More?
    let choose: (Choice) -> Void

    package struct More {
        let title: String
        let action: () -> Void

        package init(_ title: String, action: @escaping () -> Void) {
            self.title = title
            self.action = action
        }
    }

    package init(title: String, choices: [Choice], identifier: String, more: More? = nil, choose: @escaping (Choice) -> Void) {
        self.title = title
        self.choices = choices
        self.identifier = identifier
        self.more = more
        self.choose = choose
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: PigSheetRowMetrics.gap) {
            PigSheetTitle(title)
            ForEach(choices) { choice in
                Button { choose(choice) } label: {
                    HStack {
                        Text(choice.title)
                        Spacer(minLength: PigSpacing.m)
                        if choice.chosen {
                            Image(systemName: "checkmark").foregroundStyle(Color.pigAccentText).accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(PigSheetRowStyle())
                .accessibilityAddTraits(choice.chosen ? .isSelected : [])
                .accessibilityIdentifier("\(identifier).\(choice.id)")
            }
            if let more {
                Button(more.title, action: more.action)
                    .buttonStyle(PigSheetRowStyle())
                    .accessibilityIdentifier("\(identifier).more")
            }
        }
        .padding(PigSheetMetrics.padding)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// A sheet's heading.
package struct PigSheetTitle: View {
    let words: String

    package init(_ words: String) { self.words = words }

    package var body: some View {
        Text(words).font(.system(size: PigSheetRowMetrics.title, weight: .bold)).foregroundStyle(Color.pigText).lineLimit(2)
            .padding(.bottom, PigSpacing.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A row of a sheet: words at the left on the raised surface.
package struct PigSheetRowStyle: ButtonStyle {
    package init() {}

    package func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigSheetRowMetrics.corner, style: .continuous)
        configuration.label
            .font(.system(size: PigSheetRowMetrics.words, weight: .semibold))
            .foregroundStyle(Color.pigText)
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: PigSheetRowMetrics.height, alignment: .leading)
            .background(Color.pigRaised, in: shape)
            .contentShape(shape)
            .opacity(PigPress.opacity(pressed: configuration.isPressed))
    }
}

/// A sheet's action at its foot, the full width: the main one rose; a second (Cancel recording) on the raised surface.
package struct PigSheetActionStyle: ButtonStyle {
    package var main = true
    @Environment(\.isEnabled) private var enabled

    package init(main: Bool = true) { self.main = main }

    package func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PigSheetRowMetrics.corner, style: .continuous)
        configuration.label
            .font(.system(size: PigSheetRowMetrics.words, weight: .bold))
            .foregroundStyle(main ? Color.pigOnAccent : Color.pigText)
            .lineLimit(1)
            .padding(.horizontal, PigSpacing.l)
            .frame(maxWidth: .infinity, minHeight: PigSheetRowMetrics.action)
            .background(main ? Color.pigAccent : Color.pigRaised, in: shape)
            .contentShape(shape)
            .opacity(enabled ? PigPress.opacity(pressed: configuration.isPressed) : 0.45)
    }
}
#endif
