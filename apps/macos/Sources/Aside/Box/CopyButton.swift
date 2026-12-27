import AppKit
import SwiftUI

/// Copies text and remembers what was copied for a moment, so its button can say so.
final class Copier: ObservableObject {
    @Published private(set) var copiedID: String?
    private let pasteboard: NSPasteboard
    private var reset: DispatchWorkItem?

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Copies code exactly as it is.
    func copy(_ text: String, id: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        showCopied(id)
    }

    /// Copies an answer without Markdown symbols. Apps such as Mail use the rich text, others the plain text.
    func copy(answer: String, id: String) {
        let text = CopiedAnswer(answer)
        pasteboard.clearContents()
        pasteboard.setData(text.rtf, forType: .rtf)
        pasteboard.setString(text.plain, forType: .string)
        showCopied(id)
    }

    func copy(_ picture: RenderedDrawing, id: String) {
        pasteboard.clearContents()
        pasteboard.setData(picture.png, forType: .png)
        showCopied(id)
    }

    private func showCopied(_ id: String) {
        copiedID = id
        reset?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.copiedID = nil }
        reset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

struct CopyButton: View {
    var title = "Copy"
    let id: String
    let textSize: Double
    @ObservedObject var copier: Copier
    let copy: () -> Void

    var body: some View {
        Button(action: copy) {
            Text(copier.copiedID == id ? "Copied" : title)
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
