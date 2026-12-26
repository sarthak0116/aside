import AppKit
import SwiftUI

/// Copies text and remembers what was copied for a moment, so its button can say so.
final class Copier: ObservableObject {
    @Published private(set) var copiedID: String?
    private var reset: DispatchWorkItem?

    func copy(_ text: String, id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedID = id
        reset?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.copiedID = nil }
        reset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

struct CopyButton: View {
    let text: String
    let id: String
    let textSize: Double
    @ObservedObject var copier: Copier

    var body: some View {
        Button { copier.copy(text, id: id) } label: {
            Text(copier.copiedID == id ? "Copied" : "Copy")
                .font(.system(size: textSize - 2, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .contentTransition(.opacity)
                .animation(Motion.fading, value: copier.copiedID == id)
                .frame(minHeight: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
