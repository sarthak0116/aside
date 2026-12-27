import AppKit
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

    @Test func everyEdgeAndCornerCanBeDragged() {
        let (panel, _) = makePanel()
        #expect(edge(panel, 2, 150)?.position == .left)
        #expect(edge(panel, 518, 150)?.position == .right)
        #expect(edge(panel, 260, 298)?.position == .top)
        #expect(edge(panel, 260, 2)?.position == .bottom)
        #expect(edge(panel, 9, 291)?.position == .topLeft)
        #expect(edge(panel, 511, 9)?.position == .bottomRight)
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
