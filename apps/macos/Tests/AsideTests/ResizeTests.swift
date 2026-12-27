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
        let (panel, edges) = makePanel()
        edges.forEach { $0.allowsHeight = true }
        #expect(edge(panel, 2, 150)?.position == .left)
        #expect(edge(panel, 518, 150)?.position == .right)
        #expect(edge(panel, 260, 298)?.position == .top)
        #expect(edge(panel, 260, 2)?.position == .bottom)
        #expect(edge(panel, 9, 291)?.position == .topLeft)
        #expect(edge(panel, 511, 9)?.position == .bottomRight)
        #expect(edge(panel, 260, 150) == nil)
    }

    @Test func onlyTheWidthOfAShortBoxChanges() {
        let (panel, _) = makePanel()
        #expect(edge(panel, 260, 298) == nil)
        #expect(edge(panel, 2, 150)?.changesWidth == true)
        #expect(edge(panel, 9, 291)?.changesHeight == false)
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

    @Test func aShortChatDoesNotLowerTheLimit() {
        func height(content: CGFloat, growth: CGFloat) -> CGFloat {
            BoxController.chatHeight(content: content, limit: 420, growth: growth)
        }
        #expect(height(content: 1000, growth: 50) == 470)
        #expect(height(content: 1000, growth: -50) == 370)
        #expect(height(content: 200, growth: 0) == 420)
        #expect(height(content: 200, growth: 30) == 420)
        #expect(height(content: 200, growth: -30) == 170)
    }
}
