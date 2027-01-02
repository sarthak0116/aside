import SwiftUI

/// Adds the Try Again button beside the Copy button, for an answer that is wrong or weak.
struct RetryModifier: ViewModifier {
    let isShown: Bool
    let buttons: RetryButtons

    func body(content: Content) -> some View {
        HStack(spacing: 4) {
            content
            if isShown { buttons }
        }
    }
}

/// Try Again and, after it, a button that brings back the answer before.
struct RetryButtons: View {
    let textSize: Double
    let onRetry: () -> Void
    /// Nil if this answer did not replace another one.
    let onBringBack: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            IconButton(symbol: "arrow.clockwise", label: "Try Again", size: textSize - 2, action: onRetry)
            if let onBringBack {
                IconButton(symbol: "arrow.uturn.backward", label: "Bring Back the Other Answer", size: textSize - 2, action: onBringBack)
            }
        }
        .padding(.vertical, -6)
    }
}
