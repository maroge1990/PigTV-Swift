import SwiftUI
import UIKit
import XCTest
@testable import PigBase
@testable import RecordingsUI
@testable import SportCore
@testable import SportUI

/// A real screen in a window inside the unit-test host, read through its accessibility tree: the same identifiers, words
/// and frames a UI test reads, without launching the app for each check (a hosted screen takes about a second, a launch
/// ten or more). It is for what a screen shows and what a press on a named control does. It is not for the remote's or a
/// finger's own behaviour (focus moves, holds, drags, Menu): those stay in PigTVUITests.
///
/// SwiftUI only builds its accessibility tree for a client; UI automation asks for it from outside, so a test inside the
/// app has to switch the same setting on (`AccessibilityTree.on`). It is test code only: nothing here ships.
@MainActor
final class HostedScreen {
    struct Element: CustomStringConvertible {
        let identifier: String
        let label: String
        let value: String
        let frame: CGRect
        let isButton: Bool
        let isEnabled: Bool
        fileprivate let object: NSObject

        var description: String { "\(identifier.isEmpty ? "-" : identifier) “\(label)” \(frame)" }

        /// What Select or a tap does to it. false: it does nothing.
        @MainActor @discardableResult
        func press() -> Bool { object.accessibilityActivate() }
    }

    let window: UIWindow
    private let previousKey: UIWindow?

    /// `keepsSize`: the page stays `size` whatever becomes of its window. An iPhone's scene can still be turning back upright
    /// from an earlier test's player, and UIKit then turns a window that filled it too: 844 x 390 became 390 x 844.
    init(_ view: some View, size: CGSize? = nil, keepsSize: Bool = false) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        try AccessibilityTree.on()
        previousKey = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        var frame = size
        #if os(iOS)
        if frame == nil, let way = Self.way {
            let screen = scene.screen.bounds.size
            let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
            frame = way == .portrait ? CGSize(width: short, height: long) : CGSize(width: long, height: short)
        }
        #endif
        if let frame { window.frame = CGRect(origin: .zero, size: frame) }
        let page = UIHostingController(rootView: view)
        if keepsSize, let frame { window.rootViewController = FixedSize(page, size: frame) } else { window.rootViewController = page }
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    /// Call at the end of each test: the next one must not find this screen.
    func close() {
        window.isHidden = true
        window.rootViewController = nil
        previousKey?.makeKey()
        AccessibilityTree.restore()
    }

    #if os(iOS)
    enum Way: String, CaseIterable { case portrait, landscape }
    /// The shape of the screens made next: a window as large as this device's screen held that way. iPadOS refuses to turn
    /// a windowed scene from inside the app, so the scene itself stays as it is; the pages lay out to their window. Put
    /// nil back in tearDown.
    static var way: Way?
    #endif

    /// Holds a page at one size in a window of any other.
    private final class FixedSize: UIViewController {
        private let page: UIViewController
        private let size: CGSize

        init(_ page: UIViewController, size: CGSize) {
            self.page = page
            self.size = size
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            addChild(page)
            page.view.autoresizingMask = []
            page.view.frame = CGRect(origin: .zero, size: size)
            view.addSubview(page.view)
            page.didMove(toParent: self)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            page.view.frame = CGRect(origin: .zero, size: size)
        }
    }

    // MARK: Reading

    /// Everything on the screen, front to back in the tree's order. Hidden views are left out.
    var elements: [Element] {
        var seen = Set<ObjectIdentifier>()
        // SwiftUI makes its nodes as they are asked for: one let go during the walk can leave its address to the next, which
        // would then count as seen. Each is kept until the walk ends.
        var kept: [NSObject] = []
        var found: [Element] = []
        func visit(_ object: NSObject) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            kept.append(object)
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.accessibilityElementsHidden { return }
            let identifier = object.responds(to: Selector(("accessibilityIdentifier")))
                ? object.value(forKey: "accessibilityIdentifier") as? String ?? "" : ""
            let label = object.accessibilityLabel ?? ""
            if !identifier.isEmpty || object.isAccessibilityElement {
                let traits = object.accessibilityTraits
                found.append(Element(identifier: identifier, label: label, value: object.accessibilityValue ?? "",
                                     frame: object.accessibilityFrame, isButton: traits.contains(.button),
                                     isEnabled: !traits.contains(.notEnabled), object: object))
            }
            var children: [NSObject] = []
            if let listed = object.accessibilityElements {
                children = listed.compactMap { $0 as? NSObject }
            } else {
                let count = object.accessibilityElementCount()
                if count != NSNotFound, count > 0 {
                    children = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
                }
            }
            if let view = object as? UIView { children += view.subviews }
            children.forEach(visit)
        }
        visit(window)
        return withExtendedLifetime(kept) { found }
    }

    func element(_ identifier: String) -> Element? { elements.first { $0.identifier == identifier } }
    func exists(_ identifier: String) -> Bool { element(identifier) != nil }
    /// Each identifier once (SwiftUI can give one to a container and its content).
    func identifiers(startingWith prefix: String) -> [String] {
        var seen = Set<String>()
        return elements.map(\.identifier).filter { $0.hasPrefix(prefix) && seen.insert($0).inserted }
    }

    /// The words on screen: every label, whole.
    var words: [String] { elements.map(\.label).filter { !$0.isEmpty } }
    /// `text` is somewhere on screen, alone or inside a longer label.
    func says(_ text: String) -> Bool { words.contains { $0.contains(text) } }

    /// A text field, by its identifier, or by its prompt or spoken label: tvOS 27.0 gives a test inside the app a text
    /// field without its identifier (later versions, and UI automation on every version, give it).
    struct Field { let isEnabled: Bool }
    func field(_ identifier: String, _ prompt: String) -> Field? {
        if let named = element(identifier) { return Field(isEnabled: named.isEnabled) }
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if view.isHidden || view.alpha < 0.01 { continue }
            if let text = view as? UITextField,
               [text.placeholder, text.attributedPlaceholder?.string, text.accessibilityLabel].contains(prompt) {
                return Field(isEnabled: text.isEnabled)
            }
            views += view.subviews
        }
        return elements.first { !$0.isButton && $0.label == prompt }.map { Field(isEnabled: $0.isEnabled) }
    }

    @discardableResult
    func find(field identifier: String, _ prompt: String, _ what: String = "", file: StaticString = #filePath,
              line: UInt = #line) async throws -> Field {
        try await until("\(what.isEmpty ? "no field" : what) (\(identifier), “\(prompt)”)", file: file, line: line) {
            field(identifier, prompt) != nil
        }
        return try XCTUnwrap(field(identifier, prompt), file: file, line: line)
    }

    func button(_ label: String) -> Element? { elements.first { $0.isButton && $0.label == label } }

    /// For a failure's message: what is on screen instead.
    var summary: String { elements.prefix(80).map(\.description).joined(separator: "\n") }

    // MARK: Waiting

    func until(_ what: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
               _ holds: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !holds() {
            guard Date() < end else {
                XCTFail("\(what). On screen:\n\(summary)", file: file, line: line)
                throw Missing(what: what)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Waits for `identifier` and returns it.
    @discardableResult
    func find(_ identifier: String, _ what: String = "", timeout: TimeInterval = 10, file: StaticString = #filePath,
              line: UInt = #line) async throws -> Element {
        try await until(what.isEmpty ? identifier : "\(what) (\(identifier))", timeout: timeout, file: file, line: line) {
            exists(identifier)
        }
        return try XCTUnwrap(element(identifier), file: file, line: line)
    }

    struct Missing: Error, CustomStringConvertible {
        let what: String
        var description: String { "not on screen: \(what)" }
    }
}

/// The simulator's accessibility automation setting, as UI automation turns it on. The first value is put back.
@MainActor
enum AccessibilityTree {
    private typealias Get = @convention(c) () -> Int32
    private typealias Set = @convention(c) (Int32) -> Void
    private static var before: Int32?

    struct Unavailable: Error, CustomStringConvertible {
        var description: String { "libAccessibility has no automation switch on this system: the screen cannot be read" }
    }

    private static func functions() throws -> (Get, Set) {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY),
              let get = dlsym(library, "_AXSAutomationEnabled"), let set = dlsym(library, "_AXSSetAutomationEnabled")
        else { throw Unavailable() }
        return (unsafeBitCast(get, to: Get.self), unsafeBitCast(set, to: Set.self))
    }

    static func on() throws {
        let (get, set) = try functions()
        if before == nil { before = get() }
        set(1)
    }

    static func restore() {
        guard let value = before, let (_, set) = try? functions() else { return }
        set(value)
        before = nil
    }
}
