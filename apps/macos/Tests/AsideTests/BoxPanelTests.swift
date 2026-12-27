import AppKit
import Testing
@testable import Aside

@MainActor
struct BoxPanelTests {
    /// What macOS sends with every arrow key.
    private let arrow: NSEvent.ModifierFlags = [.numericPad, .function]

    private func editor(_ text: String = "") -> NSTextView {
        let editor = NSTextView()
        editor.string = text
        return editor
    }

    @Test func bringsBackTheLastQuestionWithTheCursorAtTheEnd() {
        let editor = editor(), question = "What's a \"monad\"?\nKeep it short 👩‍👩‍👧"
        #expect(BoxPanel.bringBack(question, in: editor, modifiers: arrow))
        #expect(editor.string == question)
        #expect(editor.selectedRange() == NSRange(location: question.utf16.count, length: 0))
    }

    @Test func leavesTypedTextAlone() {
        let editor = editor("new")
        #expect(!BoxPanel.bringBack("old", in: editor, modifiers: arrow))
        #expect(editor.string == "new")
    }

    @Test func doesNothingWithoutAnEarlierQuestion() {
        #expect(!BoxPanel.bringBack(nil, in: editor(), modifiers: arrow))
    }

    @Test(arguments: [NSEvent.ModifierFlags.command, .option, .control, .shift])
    func ignoresOtherShortcuts(modifier: NSEvent.ModifierFlags) {
        let editor = editor()
        #expect(!BoxPanel.bringBack("old", in: editor, modifiers: arrow.union(modifier)))
        #expect(editor.string.isEmpty)
    }

    @Test func ignoresTextThatCannotBeEdited() {
        let editor = editor()
        editor.isEditable = false
        #expect(!BoxPanel.bringBack("old", in: editor, modifiers: arrow))
        #expect(editor.string.isEmpty)
    }
}
