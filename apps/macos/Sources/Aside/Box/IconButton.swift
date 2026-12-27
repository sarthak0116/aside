import SwiftUI

/// A button that shows only a symbol. Its tip and its name for VoiceOver say what it does.
struct IconButton: View {
    let symbol: String
    let label: String
    var keys = ""
    var size = 12.0
    /// False if something else marks the button under the pointer.
    var lightsUp = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
                .animation(Motion.isReduced ? nil : Motion.moving, value: symbol)
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(HoverStyle(lightsUp: lightsUp))
        .tip(label, keys: keys)
        .accessibilityLabel(label)
    }
}
