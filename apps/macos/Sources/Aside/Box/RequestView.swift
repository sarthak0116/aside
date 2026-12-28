import AsideCore
import SwiftUI

/// Asks the user to allow what Claude wants to add or change. Claude waits for the answer.
struct RequestView: View {
    let request: Request
    let textSize: Double
    @ObservedObject var code: ShownCode
    let copier: Copier
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            if let summary = request.summary { Text(summary) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(request.details.enumerated()), id: \.offset) { _, detail in
                    if request.code == nil {
                        Text(detail)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").accessibilityHidden(true)
                            Text(detail)
                        }
                    }
                }
            }
            if let text = request.code, code.id == request.id {
                CodeView(language: "javascript", code: text, textSize: textSize, id: "\(request.id)", copier: copier)
            }
            HStack(spacing: 8) {
                if request.code != nil {
                    CapsuleButton(title: code.id == request.id ? "Hide Code" : "Show Code", textSize: textSize) {
                        code.id = code.id == request.id ? nil : request.id
                    }
                }
                Spacer(minLength: 0)
                CapsuleButton(title: "Don't Allow", textSize: textSize) { onAnswer(false) }
                CapsuleButton(title: "Allow", textSize: textSize, isMain: true) { onAnswer(true) }
                    .tip("Allow", keys: "⌘↩")
            }
            .padding(.top, 2)
        }
        .font(.system(size: textSize))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

/// The request whose code is open.
final class ShownCode: ObservableObject {
    @Published var id: UUID?
}

struct CapsuleButton: View {
    let title: String
    let textSize: Double
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: textSize - 2, weight: .medium))
                .foregroundStyle(Color(nsColor: isMain ? .windowBackgroundColor : .labelColor))
                .padding(.horizontal, 11)
                .frame(height: max(26, textSize + 13))
                .background(Color(nsColor: .labelColor).opacity(isMain ? 1 : 0.08), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(HoverStyle())
    }
}
