import SwiftUI

/// Text that changes in place. It keeps room for its widest version, so that nothing beside it moves.
struct SteadyText: View {
    let text: String
    /// All versions, or those that can be the widest.
    let widest: [String]
    var alignment = Alignment.leading

    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(widest, id: \.self) { Text($0).hidden() }
            Text(text)
        }
        // For versions that differ only in their numbers.
        .monospacedDigit()
    }
}
