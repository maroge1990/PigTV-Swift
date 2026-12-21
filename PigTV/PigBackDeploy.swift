import SwiftUI

// #262: iPhone and iPad run from iOS 17 (the Apple TV stays on tvOS 26.5). The few newer APIs the app draws with go
// through these modifiers, so a call site reads the same on every OS: on iOS 26 (and tvOS) each is exactly the API it
// replaces; on older iOS it falls back to the nearest older look or behaviour.

extension View {
    /// A Liquid Glass button (`.glass`); before iOS 26 a bordered one. The caller's tint applies to both.
    @ViewBuilder
    func pigGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// The prominent Liquid Glass button (`.glassProminent`); before iOS 26 a bordered prominent one.
    @ViewBuilder
    func pigGlassProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// A Liquid Glass background in `shape`; before iOS 26 the regular material in the same shape.
    @ViewBuilder
    func pigGlassBackground(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
