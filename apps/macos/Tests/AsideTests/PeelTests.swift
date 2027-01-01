import AppKit
@testable import AsideCore
import Testing
@testable import Aside

/// The real box, off screen and without the keyboard, so this does not disturb the user.
@MainActor
struct PeelTests {
    private static let answer = """
        ```panel
        {"title": "Loan", "items": [
            {"type": "input", "id": "a", "kind": "text", "label": "Amount", "value": "100"},
            {"type": "input", "id": "rate", "kind": "slider", "label": "Rate", "value": 5},
            {"type": "result", "label": "Twice", "formula": "a * 2"},
            {"type": "list", "rows": [{"title": "Milk", "done": false}]}
        ]}
        ```
        """

    private func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView?) -> [Kind] {
        guard let view else { return [] }
        return [view as? Kind].compactMap { $0 } + view.subviews.flatMap { views(kind, in: $0) }
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(isDone())
    }

    private func open() async throws -> (BoxController, PeelHandle) {
        let chat = Chat(findClaude: { nil })
        let controller = BoxController(chat: chat)
        controller.apply(AsideCore.Settings())
        controller.panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        controller.panel.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(100))
        chat.open([Turn(question: "Loan?", answer: Self.answer)], shownCount: 0)
        try await wait { views(PeelHandle.self, in: controller.panel.contentView).first.map { $0.bounds.width > 100 } == true }
        // Until the box has its height.
        try await Task.sleep(for: .seconds(1))
        return (controller, try #require(views(PeelHandle.self, in: controller.panel.contentView).first))
    }

    private func close(_ controller: BoxController) { controller.windows.forEach { $0.orderOut(nil) } }

    /// Presses the handle, moves the pointer and lets go, as macOS would send it.
    private func drag(_ handle: PeelHandle, by distance: CGSize, x: CGFloat = 20) throws {
        let window = try #require(handle.window)
        let place = handle.convert(NSPoint(x: x, y: handle.bounds.midY), to: nil)
        let start = window.convertPoint(toScreen: place)
        for (type, share) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 0.5), (.leftMouseDragged, 1), (.leftMouseUp, 1)] {
            handle.mouseLocation = { NSPoint(x: start.x + distance.width * share, y: start.y + distance.height * share) }
            window.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
    }

    @Test func aPanelDraggedOutFloatsOnItsOwnAndGoesBack() async throws {
        let (controller, handle) = try await open()
        defer { close(controller) }
        #expect(!handle.mouseDownCanMoveWindow)
        try drag(handle, by: CGSize(width: -900, height: 100))
        let peeled = try #require(controller.peel.panels.first)
        #expect(controller.peel.panels.count == 1)
        #expect(peeled.state.place == .desktop)
        try await wait { peeled.alphaValue == 1 }
        #expect(peeled.isVisible)
        #expect(peeled.box.height > 100)
        // The pointer still holds the title.
        #expect(peeled.box.contains(handle.mouseLocation()))
        // It outlives its chat.
        peeled.state.ticks[[1, 0]] = true
        controller.panel.orderOut(nil)
        #expect(peeled.isVisible)

        peeled.performClose(nil)
        #expect(controller.peel.panels.isEmpty)
        #expect(!peeled.isVisible)
        #expect(peeled.state.place == .chat)
        #expect(peeled.state.ticks == [[1, 0]: true])
    }

    @Test func aPanelDroppedOnTheBoxStaysInTheChat() async throws {
        let (controller, handle) = try await open()
        defer { close(controller) }
        try drag(handle, by: CGSize(width: 40, height: -20))
        #expect(controller.peel.panels.isEmpty)
        // A press that hardly moves is a click, and only the button at the end of the row takes clicks.
        try drag(handle, by: CGSize(width: 1, height: 1))
        #expect(controller.peel.panels.isEmpty)
        try drag(handle, by: .zero, x: handle.bounds.maxX - 8)
        #expect(controller.peel.panels.count == 1)
    }

    /// Only a text field needs the keyboard. Everything else leaves it with the app the user works in.
    @Test func onlyTypingTakesTheKeyboard() async throws {
        let (controller, handle) = try await open()
        defer { close(controller) }
        try drag(handle, by: CGSize(width: -900, height: 100))
        let peeled = try #require(controller.peel.panels.first)
        try await wait { peeled.alphaValue == 1 }
        // Until the content has followed the height. Before that it scrolls.
        try await wait { views(NSScrollView.self, in: peeled.contentView).isEmpty }
        let field = try #require(views(NSTextField.self, in: peeled.contentView).first { $0.isEditable })
        let content = try #require(peeled.contentView)
        func hit(_ point: NSPoint) -> NSView? { content.hitTest(point) }
        #expect(peeled.becomesKeyOnlyIfNeeded)
        #expect(hit(field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil))?.needsPanelToBecomeKey == true)
        // The title and the row with the tick.
        for y in [content.bounds.maxY - 26, 40] {
            let view = try #require(hit(NSPoint(x: 60, y: y)))
            #expect(!view.needsPanelToBecomeKey)
            #expect(view.acceptsFirstMouse(for: nil))
        }
        #expect(!peeled.isKeyWindow)
        // A drag on the slider and a click on the row reach them, although the background moves the window.
        #expect(!peeled.isMovableByWindowBackground)
        // Where the slider is a view of its own, it follows the mouse itself, and only has to get the press.
        let slider = views(NSSlider.self, in: peeled.contentView).first
        if let slider {
            #expect(hit(slider.convert(NSPoint(x: slider.bounds.midX, y: slider.bounds.midY), to: nil)) === slider)
            #expect(slider.acceptsFirstMouse(for: nil))
        }
        for (y, distance) in [(118.0, 100.0), (40, 0)] where slider == nil || distance == 0 {
            for (type, x) in [(NSEvent.EventType.leftMouseDown, 60.0), (.leftMouseDragged, 60 + distance), (.leftMouseUp, 60 + distance)] {
                peeled.sendEvent(try #require(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: peeled.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                )))
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        if slider == nil {
            #expect(try #require(peeled.state.values.numbers["rate"]) > 20, "hit \(String(describing: hit(NSPoint(x: 60, y: 118)))) in \(peeled.box)")
        }
        #expect(peeled.state.ticks == [[1, 0]: true])
        #expect(!peeled.isKeyWindow)
    }

    @Test func staysOutOfScreenshotsLikeTheBox() async throws {
        let (controller, handle) = try await open()
        defer { close(controller) }
        var settings = AsideCore.Settings()
        settings.hideInScreenshots = true
        controller.apply(settings)
        try drag(handle, by: CGSize(width: -900, height: 100))
        let peeled = try #require(controller.peel.panels.first)
        #expect(controller.windows.contains(peeled))
        #expect(controller.windows.allSatisfy { $0.sharingType == .none })
    }
}
