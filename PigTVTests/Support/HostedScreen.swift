import SwiftUI
import UIKit
import XCTest
@testable import PigKit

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

    init(_ view: some View, size: CGSize? = nil) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        try AccessibilityTree.on()
        previousKey = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        if let size { window.frame = CGRect(origin: .zero, size: size) }
        window.rootViewController = UIHostingController(rootView: view)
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
    /// Turns the simulator's scene, as a UI test's XCUIDevice.orientation does. Call it before the screen is made, and put
    /// portrait back in tearDown. It throws when the scene does not turn, so a test never passes on the wrong shape.
    static func turn(_ orientation: UIInterfaceOrientationMask) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let wide = orientation == .landscape || orientation == .landscapeLeft || orientation == .landscapeRight
        func turned() -> Bool { (scene.screen.bounds.width > scene.screen.bounds.height) == wide }
        if turned() { return }
        var refusal: Error?
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { refusal = $0 }
        let end = Date().addingTimeInterval(10)
        while !turned() {
            guard Date() < end else { throw Missing(what: "the scene turned (\(refusal.map { "\($0)" } ?? "no reason given"))") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
    #endif

    // MARK: Reading

    /// Everything on the screen, front to back in the tree's order. Hidden views are left out.
    var elements: [Element] {
        var seen = Set<ObjectIdentifier>()
        var found: [Element] = []
        func visit(_ object: NSObject) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.accessibilityElementsHidden { return }
            let identifier = (object as? UIAccessibilityIdentification)?.accessibilityIdentifier
                ?? (object.responds(to: Selector(("accessibilityIdentifier")))
                    ? object.value(forKey: "accessibilityIdentifier") as? String : nil) ?? ""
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
        return found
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
