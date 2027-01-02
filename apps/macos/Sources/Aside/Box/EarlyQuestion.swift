import AsideCore
import SwiftUI

extension BoxState {
    /// Return while Claude is still answering. The question waits in the input, where it can still be changed.
    func waitToSend(to chat: Chat) {
        guard draft.contains(where: { !$0.isWhitespace }) else { return }
        waitsFor = chat.turns.last?.id
    }

    /// Returns false if no question is waiting.
    @discardableResult
    func cancelWaiting() -> Bool {
        defer { waitsFor = nil }
        return waitsFor != nil
    }

    /// Sends the waiting question once the answer is there. After a problem, Stop or in another chat, it stays in the input.
    func sendWaiting(to chat: Chat) {
        guard let turnID = waitsFor, !chat.isAnswering else { return }
        waitsFor = nil
        guard let last = chat.turns.last, last.id == turnID, last.problem == nil, !last.wasStopped else { return }
        submit(to: chat)
    }
}

/// Says that the question in the input is not sent yet.
struct WaitingView: View {
    static let title = "Sends when this answer is done"
    let textSize: Double
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock").accessibilityHidden(true)
            Text(Self.title)
            Spacer(minLength: 0)
            RemoveButton(label: "Don't Send", keys: "esc", action: onCancel)
        }
        .font(.system(size: textSize - 1, weight: .medium))
        .padding(EdgeInsets(top: 7, leading: 16, bottom: 0, trailing: 11))
    }
}
