import Foundation
import QuartzCore
import SwiftUI
import UIKit
import PigBase

#if DEBUG
/// The probe's JSON as an (almost invisible) accessibility element (UI tests only). A plain UIView whose label is
/// computed when asked, so the probe never re-renders anything to publish its figures.
package struct GuidePerfProbeLabel: UIViewRepresentable {
    final package class ProbeView: UIView {
        override package init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityIdentifier = "debug.guidePerf"
            isUserInteractionEnabled = false
            alpha = 0.02
        }
        required package init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override package var accessibilityLabel: String? {
            get { GuidePerfProbe.shared?.json ?? "off" }
            set {}
        }
    }

    package func makeUIView(context: Context) -> ProbeView { ProbeView(frame: CGRect(x: 0, y: 0, width: 8, height: 8)) }
    package func updateUIView(_ view: ProbeView, context: Context) {}

    package init() {}
}
#endif
