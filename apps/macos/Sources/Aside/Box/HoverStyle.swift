import SwiftUI

/// A small button that lights up under the pointer, so it is clear what a click will hit.
struct HoverStyle: ButtonStyle {
    /// How far the light reaches past the sides of a label that has no background of its own.
    var outset = 0.0
    var lightsUp = true

    func makeBody(configuration: Configuration) -> some View { HoverLabel(configuration: configuration, outset: outset, lightsUp: lightsUp) }
}

final class Hover: ObservableObject {
    @Published var isOn = false
}

private struct HoverLabel: View {
    let configuration: ButtonStyleConfiguration
    let outset: Double
    let lightsUp: Bool
    @StateObject private var hover = Hover()

    var body: some View {
        configuration.label
            .overlay {
                // Not `.primary`, which would be paler on a pale button.
                Capsule().fill(Color.primary.opacity(hover.isOn && lightsUp ? 0.1 : 0))
                    .padding(.horizontal, -outset)
                    .allowsHitTesting(false)
            }
            .animation(Motion.fading, value: hover.isOn)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.9 : 1)
            .animation(Motion.moving, value: configuration.isPressed)
            .onHover { hover.isOn = $0 }
    }
}
