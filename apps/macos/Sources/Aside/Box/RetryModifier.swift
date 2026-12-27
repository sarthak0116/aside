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
                        .font(.system(size: textSize - 2, weight: .medium))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .frame(minHeight: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -6)
                .help("Replace this answer with a new one")
            }
        }
    }
}
