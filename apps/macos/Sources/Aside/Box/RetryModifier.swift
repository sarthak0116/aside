import SwiftUI

/// Adds a Try again button beside the Copy button, for an answer that is wrong or weak.
struct RetryModifier: ViewModifier {
    let isShown: Bool
    let textSize: Double
    let onRetry: () -> Void

    func body(content: Content) -> some View {
        HStack(spacing: 4) {
            content
            if isShown {
                IconButton(symbol: "arrow.clockwise", label: "Try Again", size: textSize - 2, action: onRetry)
                    .padding(.vertical, -6)
            }
        }
    }
}
