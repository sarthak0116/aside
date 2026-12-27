import AsideCore
import SwiftUI

/// The newest question while it is corrected in the input.
struct QuestionEdit {
    let turn: Turn.ID
    let question: String
    /// What was in the input before. It comes back afterwards.
    let draft: String
}

/// A changed question that did not take the place of the old one.
struct UnusedEdit {
    let turn: Turn.ID
    let text: String
    /// False if the user cancelled, or if it was already offered again.
    var wasSent: Bool
}

extension BoxState {
    /// Puts the newest question in the input. Returns false if there is nothing to edit now.
    @discardableResult
    func startEdit(of chat: Chat) -> Bool {
        guard edit == nil, !chat.isAnswering, let turn = chat.turns.last else { return false }
        startEdit(of: turn)
        return true
    }

    private func startEdit(of turn: Turn) {
        edit = QuestionEdit(turn: turn.id, question: turn.question, draft: draft)
        draft = turn.question
        if let unusedEdit, unusedEdit.turn == turn.id { draft = unusedEdit.text }
    }

    /// Returns false if no question is being edited.
    @discardableResult
    func cancelEdit() -> Bool {
        guard let edit else { return false }
        endEdit(edit, wasSent: false)
        return true
    }

    /// Asks the changed question in place of the old one.
    func submit(_ edit: QuestionEdit, to chat: Chat) {
        let question = draft
        guard question.contains(where: { !$0.isWhitespace }) else { return }
        endEdit(edit, wasSent: true)
        chat.replaceLastQuestion(with: question)
    }

    private func endEdit(_ edit: QuestionEdit, wasSent: Bool) {
        unusedEdit = draft == edit.question ? nil : UnusedEdit(turn: edit.turn, text: draft, wasSent: wasSent)
        self.edit = nil
        draft = edit.draft
    }

    /// Call it each time the turns change. It ends the edit when its question is no longer the newest one, for example
    /// after New Chat, so the text cannot replace a question in another chat.
    func follow(_ turns: [Turn]) {
        if let edit, edit.turn != turns.last?.id { leave(edit) }
        // The new attempt failed and the old question is back. Offer the changed text again, or it would be lost.
        guard let last = turns.last, last.id == unusedEdit?.turn, unusedEdit?.wasSent == true else { return }
        unusedEdit?.wasSent = false
        if draft.isEmpty { startEdit(of: last) }
    }

    /// Keeps everything that was typed as an ordinary draft.
    private func leave(_ edit: QuestionEdit) {
        let changed = draft == edit.question ? "" : draft
        self.edit = nil
        draft = [edit.draft, changed].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// Says that the input holds an old question, because sending it replaces the answer.
struct QuestionEditView: View {
    let textSize: Double
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "pencil").accessibilityHidden(true)
            Text("Editing your last question")
            Spacer(minLength: 0)
            RemoveButton(label: "Cancel Editing", keys: "esc", action: onCancel)
        }
        .font(.system(size: textSize - 1, weight: .medium))
        .padding(EdgeInsets(top: 7, leading: 16, bottom: 0, trailing: 11))
    }
}

/// Places a question on the right, with a pencil beside it while the pointer is over the row.
struct EditableQuestion: ViewModifier {
    let isEditable: Bool
    let onEdit: () -> Void
    @StateObject private var hover = Hover()

    func body(content: Content) -> some View {
        content
            // Voice Control and VoiceOver do not hover.
            .accessibilityActions { if isEditable { Button("Edit Question", action: onEdit) } }
            .overlay(alignment: .leading) {
                if isEditable, hover.isOn { pencil.offset(x: -30).transition(.appearing) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 80)
            .contentShape(.rect)
            .onHover { hover.isOn = $0 }
    }

    private var pencil: some View {
        IconButton(symbol: "pencil", label: "Edit Question", keys: "↑", action: onEdit)
    }
}
