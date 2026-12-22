import SwiftUI
import PigBase

// Lets a label style be chosen at runtime (SwiftUI's styles are distinct types).
package struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    package init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    package func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
