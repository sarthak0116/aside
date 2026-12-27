import AppKit

/// An invisible strip on one side or corner of the box. Dragging it resizes the box.
final class ResizeEdge: NSView {
    typealias Position = NSCursor.FrameResizePosition

    static let positions: [Position] = [.top, .left, .bottom, .right, .topLeft, .topRight, .bottomLeft, .bottomRight]
    private static let thickness: CGFloat = 6
    /// The sides of the square that holds a corner. Only a band along the round edge of the glass can be dragged.
    private static let corner: CGFloat = 18
    /// As thick as it can be without covering a part of the send button.
    private static let cornerThickness: CGFloat = 8

    let position: Position
    var onStart: () -> Void = {}
    /// Gets how far the edge was dragged outwards, and if the opposite edge should move too.
    var onDrag: (_ growth: CGSize, _ movesBoth: Bool) -> Void = { _, _ in }
    var onEnd: () -> Void = {}
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    private var start: NSPoint?

    init(_ position: Position, in box: NSRect) {
        self.position = position
        super.init(frame: .zero)
        let size = isCorner ? Self.corner : Self.thickness
        (frame.origin.x, frame.size.width) = touches(.left) ? (box.minX, size)
            : touches(.right) ? (box.maxX - size, size) : (box.minX + Self.corner, box.width - 2 * Self.corner)
        (frame.origin.y, frame.size.height) = touches(.bottom) ? (box.minY, size)
            : touches(.top) ? (box.maxY - size, size) : (box.minY + Self.corner, box.height - 2 * Self.corner)
        autoresizingMask = [
            touches(.left) ? .maxXMargin : touches(.right) ? .minXMargin : .width,
            touches(.bottom) ? .maxYMargin : touches(.top) ? .minYMargin : .height,
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func touches(_ side: Position) -> Bool { position.rawValue & side.rawValue != 0 }

    var changesWidth: Bool { touches(.left) || touches(.right) }
    var changesHeight: Bool { touches(.top) || touches(.bottom) }

    private var isCorner: Bool { changesWidth && changesHeight }

    /// How far the band of a corner reaches up or down, at a distance from the left or right side of the box.
    static func cornerReach(at distance: CGFloat, radius: CGFloat) -> CGFloat {
        let inner = radius - cornerThickness, across = radius - distance
        guard across < inner else { return corner }
        return min(corner, radius - (inner * inner - across * across).squareRoot())
    }

    private var radius: CGFloat { BoxPanel.cornerRadius(forHeight: (window as? BoxPanel)?.box.height ?? 0) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isCorner, let superview, super.hitTest(point) != nil else { return super.hitTest(point) }
        let place = convert(point, from: superview)
        let x = touches(.left) ? place.x : bounds.maxX - place.x, y = touches(.bottom) ? place.y : bounds.maxY - place.y
        return y <= Self.cornerReach(at: x, radius: radius) ? self : nil
    }

    // Dragging the background of the box moves it.
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        let cursor = NSCursor.frameResize(position: position, directions: .all)
        guard isCorner else { return addCursorRect(bounds, cursor: cursor) }
        // Narrow columns follow the round edge.
        let width: CGFloat = 2
        for x in stride(from: 0, to: bounds.width, by: width) {
            let height = Self.cornerReach(at: x + width / 2, radius: radius)
            let column = NSRect(
                x: touches(.left) ? x : bounds.maxX - x - width, y: touches(.bottom) ? 0 : bounds.maxY - height,
                width: width, height: height
            )
            addCursorRect(column, cursor: cursor)
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = mouseLocation()
        onStart()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        // Measured on the screen, because the window moves under the pointer.
        // macOS does this with Option for its own windows, but not for a window without a frame.
        onDrag(growth(from: start, to: mouseLocation()), event.modifierFlags.contains(.option))
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        onEnd()
    }

    func growth(from start: NSPoint, to end: NSPoint) -> CGSize {
        CGSize(
            width: touches(.left) ? start.x - end.x : touches(.right) ? end.x - start.x : 0,
            height: touches(.bottom) ? start.y - end.y : touches(.top) ? end.y - start.y : 0
        )
    }
}
