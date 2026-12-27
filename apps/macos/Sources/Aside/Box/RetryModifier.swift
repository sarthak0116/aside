import SwiftUI

/// Adds a Try again button beside the Copy button, for an answer that is wrong or weak.
struct RetryModifier: ViewModifier {
    let isShown: Bool
    let textSize: Double
    let onRetry: () -> Void

    func body(content: Content) -> some View {
        HStack(spacing: 14) {
            content
            if isShown {
                Button(action: onRetry) {
                    Text("Try again")
                        .font(.system(size: textSize - 2))
                        .frame(minHeight: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(HoverStyle(outset: 7))
                .padding(.vertical, -6)
                .help("Replace this answer with a new one")
            }
        }
    }
}
