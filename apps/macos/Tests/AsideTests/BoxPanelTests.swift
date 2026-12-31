import AppKit
@testable import AsideCore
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

    /// The real box, off screen and without the keyboard, so this does not disturb the user.
    @Test func typingAfterAClickOnAnAnswerGoesToTheInput() async throws {
        let panel = BoxController(chat: Chat(findClaude: { nil })).panel
        panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))
        func type(_ text: String, _ key: UInt16) throws {
            panel.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: key
            )))
        }
        for (text, key, draft) in [("h", UInt16(4), "h"), ("i", 34, "hi"), (" ", 49, "hi "), ("a", 0, "hi a")] {
            panel.makeFirstResponder(nil)
            #expect(!(panel.firstResponder is NSTextView))
            // SwiftUI hears about it a moment later. Nobody types that soon after a click.
            try await Task.sleep(for: .milliseconds(50))
            try type(text, key)
            #expect((panel.firstResponder as? NSTextView)?.string == draft)
        }
    }

    /// The corner that resizes the box must not take the click.
    @Test func newChatIsInTheTopRightCorner() async throws {
        let chat = Chat(findClaude: { nil })
        let controller = BoxController(chat: chat), panel = controller.panel
        panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        chat.send("hello")
        let room = panel.box.minX - panel.frame.minX
        // Again and again until the box has grown and the button is there.
        for _ in 0..<100 where !chat.turns.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
            // Near the side of the button that is closest to the corner.
            let place = NSPoint(x: room + panel.box.width - 16, y: room + panel.box.height - 16)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                panel.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                )))
            }
        }
        #expect(chat.turns.isEmpty)
        #expect(!chat.lastChat.isEmpty)
    }

    /// The chat scrolls to its last question then, and the button must be drawn all the same.
    @Test(.enabled(if: CGDisplayIsAsleep(CGMainDisplayID()) == 0, "macOS draws nothing while the display is asleep."))
    func moreButtonIsThereWhenALongChatOpens() async throws {
        let chat = Chat(findClaude: { nil })
        let controller = BoxController(chat: chat), panel = controller.panel
        panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))
        let answer = Array(repeating: "A line.", count: 40).joined(separator: "\n\n")
        chat.open((1...3).map { Turn(question: "\($0)", answer: answer) }, shownCount: 0)

        func scrollView(in view: NSView?) -> NSScrollView? {
            (view as? NSScrollView) ?? view?.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        func top() -> CGFloat { scrollView(in: panel.contentView)?.documentVisibleRect.minY ?? 0 }
        // Until the chat has been at the last question for a while.
        var last: CGFloat = 0, stillCount = 0
        for _ in 0..<100 where stillCount < 5 {
            try await Task.sleep(for: .milliseconds(100))
            stillCount = top() > 0 && top() == last ? stillCount + 1 : 0
            last = top()
        }
        #expect(stillCount == 5)
        let room = panel.box.minX - panel.frame.minX
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: room + panel.box.width / 2, y: room + 65), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
        for _ in 0..<50 where top() == last { try await Task.sleep(for: .milliseconds(100)) }
        #expect(top() > last)
    }

    @Test func pageKeysScrollAndCmdWCloses() throws {
        let panel = BoxPanel(content: NSView())
        panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        var pages: [CGFloat] = []
        panel.onPage = { pages.append($0) }
        for key in [UInt16(121), 116] {
            panel.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, characters: "\u{f72d}", charactersIgnoringModifiers: "\u{f72d}", isARepeat: false, keyCode: key
            )))
        }
        #expect(pages == [1, -1])
        #expect(panel.validateMenuItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")))
        panel.performClose(nil)
        #expect(!panel.isVisible)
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
