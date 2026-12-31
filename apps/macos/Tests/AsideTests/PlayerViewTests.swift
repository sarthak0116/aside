import AppKit
import AsideCore
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct PlayerViewTests {
    private func panel() async throws -> (BoxPanel, PlayerState) {
        let player = try JSONDecoder().decode(Player.self, from: Data(#"""
            {"code":"a\nb","script":"function run({a}, show) { for (const line of [1, 2, 3, 99]) show({line, note: 'Note', array: a}); }",
             "inputs":[{"name":"a","label":"Numbers","value":[3,1,2]}]}
            """#.utf8))
        let state = PlayerState(player)
        await state.start()
        let view = NSHostingView(rootView: PlayerView(state: state, textSize: 13).frame(width: 400, height: 500, alignment: .top))
        let panel = BoxPanel(content: view)
        panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        panel.setContentSize(NSSize(width: 400, height: 500))
        panel.orderFrontRegardless()
        panel.makeKey()
        try await Task.sleep(for: .milliseconds(200))
        return (panel, state)
    }

    private func field(in view: NSView) -> NSTextField? {
        view as? NSTextField ?? view.subviews.lazy.compactMap(field).first
    }

    private func click(_ panel: NSPanel, fromTop y: CGFloat) throws {
        let content = try #require(panel.contentView)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: content.frame.midX, y: content.frame.maxY - y), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
    }

    private func press(_ key: Int, _ code: UInt16, in panel: NSPanel) throws {
        let text = String(UnicodeScalar(key)!)
        panel.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
        )))
    }

    @Test func arrowKeysMoveOnlyAfterAClickOnThePlayer() async throws {
        let (panel, state) = try await panel()
        defer { panel.orderOut(nil) }
        let right = NSRightArrowFunctionKey, left = NSLeftArrowFunctionKey
        // In the field, the arrow keys move the cursor.
        // Not with a click, because a text field can wait forever for the end of one that a test sends.
        panel.makeFirstResponder(try #require(panel.contentView.flatMap(field)))
        #expect(panel.firstResponder is NSTextView)
        try press(right, 124, in: panel)
        #expect(state.index == 0)
        // The picture.
        try click(panel, fromTop: 180 + GlassPanel.room)
        // SwiftUI moves the focus a moment later.
        for _ in 0..<200 where panel.firstResponder is NSTextView { try await Task.sleep(for: .milliseconds(10)) }
        try press(right, 124, in: panel)
        try press(right, 124, in: panel)
        #expect(state.index == 2)
        try press(left, 123, in: panel)
        #expect(state.index == 1)
        // The last step names a line that the code does not have.
        state.move(to: 3)
        try await Task.sleep(for: .milliseconds(100))
        #expect(state.index == 3)
    }
}
