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
        right.onDrag = { _, _ in calls.append("drag") }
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

    private static let corners: [(NSCursor.FrameResizePosition, Double, Double)] = [
        (.topLeft, -1, 1), (.topRight, 1, 1), (.bottomLeft, -1, -1), (.bottomRight, 1, -1),
    ]

    /// The real box, 520 by 300, and a mouse on one of its round corners.
    @MainActor private final class Drag {
        let controller = BoxController(chat: Chat(findClaude: { nil }))
        var panel: BoxPanel { controller.panel }
        var saved: [Double] = []
        let area: NSRect
        private var mouse = NSPoint.zero

        init(right: Double, up: Double, above bottom: CGFloat = 250) async throws {
            area = try #require(NSScreen.main).visibleFrame
            controller.onResize = { [unowned self] in saved = [$0, $1] }
            var settings = AsideCore.Settings()
            settings.height = 300
            controller.apply(settings)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            for _ in 0..<300 where panel.box.height != 300 { try await Task.sleep(for: .milliseconds(10)) }
            // The box glides a little past its height and back, so it can have the right height before it is still.
            try await Task.sleep(for: .seconds(Motion.settle))
            panel.box.origin = NSPoint(x: area.minX + 250, y: area.minY + bottom)
            let box = panel.box
            // On the round edge, 45 degrees around the corner.
            let inset = 26 - 22 * 0.5.squareRoot()
            mouse = NSPoint(x: right > 0 ? box.maxX - inset : box.minX + inset, y: up > 0 ? box.maxY - inset : box.minY + inset)
            for edge in try #require(panel.contentView).subviews.compactMap({ $0 as? ResizeEdge }) {
                edge.mouseLocation = { [unowned self] in mouse }
            }
        }

        func send(_ type: NSEvent.EventType, option: Bool = false) async throws {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: panel.convertPoint(fromScreen: mouse), modifierFlags: option ? .option : [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
            try await Task.sleep(for: .milliseconds(30))
        }

        func move(_ x: Double, _ y: Double, option: Bool = false) async throws {
            mouse.x += x
            mouse.y += y
            try await send(.leftMouseDragged, option: option)
        }
    }

    /// Presses, moves and releases the mouse on the real box, as macOS would.
    @Test(arguments: corners)
    func draggingACornerChangesTheWidthAndTheHeight(corner: NSCursor.FrameResizePosition, right: Double, up: Double) async throws {
        let drag = try await Drag(right: right, up: up), panel = drag.panel
        defer { panel.orderOut(nil) }
        for (width, height) in [(8.0, 6.0), (-15, -12)] {
            let start = panel.box
            try await drag.send(.leftMouseDown)
            for step in 1...10 {
                try await drag.move(right * width, up * height)
                let count = Double(step)
                // The opposite corner stays still.
                #expect(panel.box == NSRect(
                    x: right > 0 ? start.minX : start.minX - width * count, y: up > 0 ? start.minY : start.minY - height * count,
                    width: start.width + width * count, height: start.height + height * count
                ))
            }
            try await drag.send(.leftMouseUp)
        }
        #expect(drag.saved == [450, 240])
        #expect(panel.box.size == NSSize(width: 450, height: 240))
    }

    @Test(arguments: corners)
    func optionResizesFromAllSides(corner: NSCursor.FrameResizePosition, right: Double, up: Double) async throws {
        let drag = try await Drag(right: right, up: up), panel = drag.panel, start = panel.box
        defer { panel.orderOut(nil) }
        try await drag.send(.leftMouseDown, option: true)
        for step in 1...10 {
            try await drag.move(right * 8, up * 6, option: true)
            #expect(panel.box == start.insetBy(dx: -8 * CGFloat(step), dy: -6 * CGFloat(step)))
        }
        // Back past the start, so the box gets smaller than it was.
        try await drag.move(right * -110, up * -90, option: true)
        #expect(panel.box == start.insetBy(dx: 30, dy: 30))
        // Letting go of Option brings the opposite corner back.
        try await drag.move(right * 40, up * 40)
        #expect(panel.box.size == NSSize(width: 530, height: 310))
        #expect((right > 0 ? panel.box.minX : panel.box.maxX) == (right > 0 ? start.minX : start.maxX))
        #expect((up > 0 ? panel.box.minY : panel.box.maxY) == (up > 0 ? start.minY : start.maxY))
        try await drag.send(.leftMouseUp)
        #expect(drag.saved == [530, 310])
    }

    /// The box opens just above the Dock. The input is at the bottom, and must not slide behind it.
    @Test func optionStopsAtTheDockWhileTheTopFollowsTheMouse() async throws {
        let drag = try await Drag(right: 1, up: 1, above: 12), panel = drag.panel, start = panel.box
        defer { panel.orderOut(nil) }
        try await drag.send(.leftMouseDown, option: true)
        try await drag.move(0, 100, option: true)
        #expect(panel.box.minY == drag.area.minY)
        #expect(panel.box.maxY == start.maxY + 100)
        try await drag.send(.leftMouseUp)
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
        panel.stretch = (panel.box, 1)
        panel.grow(to: 250)
        #expect(panel.box.maxY == 700)
    }

    @Test func theBoxOpensWhereTheUserMovedIt() async throws {
        let controller = BoxController(chat: Chat(findClaude: { nil })), panel = controller.panel
        defer { controller.hide() }
        var moves: [CGPoint] = [], isPressed = false
        controller.onMove = { [unowned controller] in
            moves.append($0)
            var settings = AsideCore.Settings()
            (settings.x, settings.y) = ($0.x, $0.y)
            controller.apply(settings)
        }
        controller.isMousePressed = { isPressed }
        panel.alphaValue = 0
        // The box gets its height before it opens, as after a launch.
        try await Task.sleep(for: .milliseconds(300))
        controller.show()
        try await Task.sleep(for: .seconds(Motion.settle))
        let usual = panel.box.origin
        // Aside itself moves the box too, which is not for the next time.
        panel.box.origin.x += 5
        try await Task.sleep(for: .milliseconds(300))
        #expect(moves.isEmpty)
        isPressed = true
        panel.box.origin = NSPoint(x: usual.x + 40, y: usual.y + 60)
        try await Task.sleep(for: .milliseconds(300))
        #expect(moves.isEmpty)
        isPressed = false
        try await Task.sleep(for: .milliseconds(300))
        #expect(moves == [CGPoint(x: 40, y: 60)])
        controller.hide()
        panel.box.origin = .zero
        controller.show()
        #expect(panel.box.origin == NSPoint(x: usual.x + 40, y: usual.y + 60))
        // Reset in Settings.
        controller.apply(AsideCore.Settings())
        #expect(panel.box.origin == usual)
    }

    @Test func theBoxOpensOnTheScreenAlsoIfItIsSmaller() {
        let area = NSRect(x: 100, y: 50, width: 1000, height: 600), size = NSSize(width: 500, height: 300)
        func origin(_ x: Double, _ y: Double) -> NSPoint { BoxController.origin(of: size, movedBy: CGPoint(x: x, y: y), in: area) }
        #expect(origin(0, 0) == NSPoint(x: 350, y: 62))
        #expect(origin(900, 900) == NSPoint(x: 600, y: 350))
        #expect(origin(-900, -900) == NSPoint(x: 100, y: 50))
    }

    @Test func theBoxHasTheChosenHeightOrFitsItsChat() {
        func height(_ chosen: CGFloat, conversation: CGFloat, composer: CGFloat = 45) -> CGFloat {
            BoxController.boxHeight(chosen: chosen, composer: composer, conversation: conversation)
        }
        let header = BoxView.headerHeight
        #expect(height(0, conversation: 0) == 45)
        #expect(height(0, conversation: 100) == 145 + header)
        #expect(height(0, conversation: 1000) == 465 + header)
        // Short, long and empty chats.
        #expect(height(600, conversation: 100) == 600)
        #expect(height(200, conversation: 1000) == 200)
        #expect(height(300, conversation: 0) == 300)
        // The input, the header and a part of the chat always fit.
        #expect(height(120, conversation: 1000, composer: 150) == 210 + header)
    }
}
