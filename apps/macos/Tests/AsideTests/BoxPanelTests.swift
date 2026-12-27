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

    @Test func upArrowInAnEmptyInputEditsTheLastQuestion() {
        #expect(BoxPanel.startsEdit(in: editor(), modifiers: arrow))
    }

    @Test func leavesTypedTextAlone() {
        #expect(!BoxPanel.startsEdit(in: editor("new"), modifiers: arrow))
    }

    @Test(arguments: [NSEvent.ModifierFlags.command, .option, .control, .shift])
    func ignoresOtherShortcuts(modifier: NSEvent.ModifierFlags) {
        #expect(!BoxPanel.startsEdit(in: editor(), modifiers: arrow.union(modifier)))
    }

    @Test func ignoresTextThatCannotBeEdited() {
        let editor = editor()
        editor.isEditable = false
        #expect(!BoxPanel.startsEdit(in: editor, modifiers: arrow))
    }

    @Test func escapeCancelsAnEditBeforeItHidesTheBox() throws {
        /// Stays off screen and cannot take the user's typing.
        final class TestPanel: BoxPanel {
            override var canBecomeKey: Bool { false }
        }
        let panel = TestPanel(content: NSView())
        panel.setFrameTopLeftPoint(NSPoint(x: -9000, y: -9000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        var isEditing = true
        panel.onEscape = {
            defer { isEditing = false }
            return isEditing
        }
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
        panel.sendEvent(escape)
        #expect(panel.isVisible)
        panel.sendEvent(escape)
        #expect(!panel.isVisible)
    }
}
