import AppKit

/// A small piece of glass that floats with the box. It never takes the keyboard from it.
class GlassPanel: NSPanel {
    /// Invisible space on each side, so the edges are not cut off while the glass is slightly too big.
    static let room: CGFloat = 6
    let glass = NSGlassEffectView()

    init(content: NSView) {
        // Any size but zero, which would break the resizing of the glass.
        let size = NSRect(x: 0, y: 0, width: 100, height: 40)
        super.init(contentRect: size, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        glass.contentView = content
        glass.autoresizingMask = [.width, .height]
        let layers = NSView(frame: size)
        glass.frame = layers.bounds.insetBy(dx: Self.room, dy: Self.room)
        layers.addSubview(glass)
        contentView = layers
        glass.wantsLayer = true
    }

    override var canBecomeKey: Bool { false }

    func popUp() {
        orderFrontRegardless()
        if !Motion.isReduced, let layer = glass.layer { Motion.pop(layer, room: Self.room) }
    }
}
