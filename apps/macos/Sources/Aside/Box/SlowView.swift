import SwiftUI

/// Shown while `claude` is silent for a long time. Waiting is still fine, so nothing is cancelled.
struct SlowView: View {
    let textSize: Double
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            Text("Taking longer than usual").font(.system(size: textSize))
            Spacer(minLength: 0)
            Button(action: onRetry) {
                Text("Try again")
                    .font(.system(size: textSize - 2, weight: .medium))
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Color(nsColor: .labelColor))
    }
}
