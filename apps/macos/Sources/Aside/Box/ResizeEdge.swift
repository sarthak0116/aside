import AppKit

/// An invisible strip on one side or corner of the box. Dragging it resizes the box.
final class ResizeEdge: NSView {
    typealias Position = NSCursor.FrameResizePosition

    static let positions: [Position] = [.top, .left, .bottom, .right, .topLeft, .topRight, .bottomLeft, .bottomRight]
    private static let thickness: CGFloat = 6
    /// Corners reach further in, because the glass is round there.
    private static let corner: CGFloat = 12

    let position: Position
    /// A box without a long chat is as high as its content. Only its width can change then.
    var allowsHeight = false {
        didSet { if allowsHeight != oldValue { window?.invalidateCursorRects(for: self) } }
    }
    var onStart: () -> Void = {}
    /// Gets how much bigger the box should be than at the start of the drag.
    var onDrag: (CGSize) -> Void = { _ in }
    var onEnd: () -> Void = {}
    private var start: NSPoint?

    init(_ position: Position, in box: NSRect) {
        self.position = position
        super.init(frame: .zero)
        let isCorner = (touches(.left) || touches(.right)) && (touches(.top) || touches(.bottom))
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
    var changesHeight: Bool { allowsHeight && (touches(.top) || touches(.bottom)) }

    override func hitTest(_ point: NSPoint) -> NSView? { changesWidth || changesHeight ? super.hitTest(point) : nil }

    // Dragging the background of the box moves it.
    override var mouseDownCanMoveWindow: Bool { !(changesWidth || changesHeight) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        guard changesWidth || changesHeight else { return }
        let shown = changesHeight ? position : touches(.left) ? .left : .right
        addCursorRect(bounds, cursor: .frameResize(position: shown, directions: .all))
    }

    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        onStart()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        // Measured on the screen, because the window moves under the pointer.
        let mouse = NSEvent.mouseLocation
        onDrag(growth(from: start, to: mouse))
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
