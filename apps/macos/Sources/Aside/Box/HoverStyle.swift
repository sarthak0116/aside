import SwiftUI

/// A small button that lights up under the pointer, so it is clear what a click will hit.
struct HoverStyle: ButtonStyle {
    /// How far the light reaches past the sides of a label that has no background of its own.
    var outset = 0.0

    func makeBody(configuration: Configuration) -> some View { HoverLabel(configuration: configuration, outset: outset) }
}

private final class Hover: ObservableObject {
    @Published var isOn = false
}

private struct HoverLabel: View {
    let configuration: ButtonStyleConfiguration
    let outset: Double
    @StateObject private var hover = Hover()

    var body: some View {
        configuration.label
            .overlay {
                Capsule().fill(.primary.opacity(hover.isOn ? 0.1 : 0))
                    .padding(.horizontal, -outset)
                    .allowsHitTesting(false)
            }
            .animation(Motion.fading, value: hover.isOn)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .onHover { hover.isOn = $0 }
    }
}
