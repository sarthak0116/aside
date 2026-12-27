import AppKit
import AsideCore
import Testing
@testable import Aside

@MainActor
struct ResizeTests {
    private func makePanel() -> (BoxPanel, [ResizeEdge]) {
        let panel = BoxPanel(content: NSView())
        panel.box = NSRect(x: -10_000, y: 500, width: 520, height: 300)
        return (panel, panel.addEdges())
    }

    /// Where a click lands, measured from the bottom left of the box.
    private func edge(_ panel: BoxPanel, _ x: CGFloat, _ y: CGFloat) -> ResizeEdge? {
        let room = panel.box.minX - panel.frame.minX
        return panel.contentView?.hitTest(NSPoint(x: x + room, y: y + room)) as? ResizeEdge
    }

    @Test func everyEdgeCanBeDragged() {
        let (panel, _) = makePanel()
        #expect(edge(panel, 2, 150)?.position == .left)
        #expect(edge(panel, 518, 150)?.position == .right)
        #expect(edge(panel, 260, 298)?.position == .top)
        #expect(edge(panel, 260, 2)?.position == .bottom)
        #expect(edge(panel, 260, 150) == nil)
    }

    @Test func aPressOnAnEdgeResizesInsteadOfMovingTheBox() throws {
        let (panel, edges) = makePanel()
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let right = try #require(edges.first { $0.position == .right })
        var calls: [String] = []
        right.onStart = { calls.append("start") }
        right.onDrag = { _ in calls.append("drag") }
        right.onEnd = { calls.append("end") }
        let room = panel.box.minX - panel.frame.minX
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: room + 518, y: room + 150), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
        #expect(calls == ["start", "drag", "end"])
        #expect(!right.mouseDownCanMoveWindow)
    }

    /// Points on the glass along the round edge, from close to one side to close to the other.
    @Test(arguments: [44.0, 300.0]) func theWholeRoundCornerCanBeDragged(height: CGFloat) {
        let (panel, _) = makePanel()
        panel.box.size.height = height
        let radius = BoxPanel.cornerRadius(forHeight: height)
        for degrees in stride(from: 25.0, through: 65, by: 5) {
            for depth in [1.0, 4, 7] {
                let angle = degrees * .pi / 180
                let x = radius - (radius - depth) * cos(angle), y = radius - (radius - depth) * sin(angle)
                #expect(edge(panel, x, y)?.position == .bottomLeft)
                #expect(edge(panel, 520 - x, y)?.position == .bottomRight)
                #expect(edge(panel, x, height - y)?.position == .topLeft)
                #expect(edge(panel, 520 - x, height - y)?.position == .topRight)
            }
        }
    }

    /// The send button is a circle of 26 points, 10 from the right side and 9 from the bottom edge.
    @Test func theSendButtonStaysFree() {
        let (panel, _) = makePanel()
        for degrees in stride(from: 0.0, to: 360, by: 10) {
            let angle = degrees * .pi / 180
            #expect(edge(panel, 520 - 23 + 12.9 * cos(angle), 22 + 12.9 * sin(angle)) == nil)
        }
    }

    /// Presses, moves and releases the mouse on the real box, as macOS would.
    @Test(arguments: [
        (NSCursor.FrameResizePosition.topLeft, -1.0, 1.0), (.topRight, 1, 1), (.bottomLeft, -1, -1), (.bottomRight, 1, -1),
    ]) func draggingACornerChangesTheWidthAndTheHeight(corner: NSCursor.FrameResizePosition, right: Double, up: Double) async throws {
        let controller = BoxController(chat: Chat(findClaude: { nil }))
        let panel = controller.panel
        var saved: [Double] = []
        controller.onResize = { saved = [$0, $1] }
        var settings = AsideCore.Settings()
        settings.height = 300
        controller.apply(settings)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        for _ in 0..<300 where panel.box.height != 300 { try await Task.sleep(for: .milliseconds(10)) }
        let area = try #require(NSScreen.main).visibleFrame
        panel.box.origin = NSPoint(x: area.minX + 150, y: area.minY + 150)
        let start = panel.box
        // On the round edge, 45 degrees around the corner.
        let inset = 26 - 22 * 0.5.squareRoot()
        var mouse = NSPoint(x: right > 0 ? start.maxX - inset : start.minX + inset, y: up > 0 ? start.maxY - inset : start.minY + inset)
        for edge in try #require(panel.contentView).subviews.compactMap({ $0 as? ResizeEdge }) { edge.mouseLocation = { mouse } }

        func send(_ type: NSEvent.EventType) throws {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: panel.convertPoint(fromScreen: mouse), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
        /// Moves the mouse in small steps. The corner must follow each one.
        func drag(_ width: Double, _ height: Double) async throws {
            let box = panel.box
            try send(.leftMouseDown)
            for step in 1...10 {
                mouse.x += right * width / 10
                mouse.y += up * height / 10
                try send(.leftMouseDragged)
                try await Task.sleep(for: .milliseconds(16))
                let part = Double(step) / 10
                #expect(panel.box.size == NSSize(width: box.width + width * part, height: box.height + height * part))
                // The opposite corner stays still.
                #expect((right > 0 ? panel.box.minX : panel.box.maxX) == (right > 0 ? start.minX : start.maxX))
                #expect((up > 0 ? panel.box.minY : panel.box.maxY) == (up > 0 ? start.minY : start.maxY))
            }
            try send(.leftMouseUp)
            try await Task.sleep(for: .milliseconds(50))
        }
        try await drag(80, 60)
        #expect(saved == [600, 360])
        try await drag(-150, -120)
        #expect(saved == [450, 240])
        #expect(panel.box.size == NSSize(width: 450, height: 240))
    }

    @Test func draggingOutwardsMakesTheBoxBigger() {
        let growth = { ResizeEdge($0, in: .zero).growth(from: .zero, to: NSPoint(x: 10, y: 20)) }
        #expect(growth(.topRight) == CGSize(width: 10, height: 20))
        #expect(growth(.bottomLeft) == CGSize(width: -10, height: -20))
        #expect(growth(.left) == CGSize(width: -10, height: 0))
    }

    @Test func theOppositeEdgeStaysStill() {
        let (panel, _) = makePanel()
        panel.grow(to: 200)
        #expect(panel.box.minY == 500)
        panel.keepsTop = true
        panel.grow(to: 250)
        #expect(panel.box.maxY == 700)
    }

    @Test func theBoxHasTheChosenHeightOrFitsItsChat() {
        func height(_ chosen: CGFloat, conversation: CGFloat, composer: CGFloat = 45) -> CGFloat {
            BoxController.boxHeight(chosen: chosen, composer: composer, conversation: conversation)
        }
        #expect(height(0, conversation: 0) == 45)
        #expect(height(0, conversation: 100) == 145)
        #expect(height(0, conversation: 1000) == 465)
        // Short, long and empty chats.
        #expect(height(600, conversation: 100) == 600)
        #expect(height(200, conversation: 1000) == 200)
        #expect(height(300, conversation: 0) == 300)
        // The input and a part of the chat always fit.
        #expect(height(120, conversation: 1000, composer: 150) == 210)
    }
}
