import AppKit

/// A floating window that takes typing without making Aside the active app.
class BoxPanel: NSPanel {
    var onSubmit: () -> Void = {}
    var lastQuestion: () -> String? = { nil }
    let dropTarget = DropTarget()
    private let glass = NSGlassEffectView()
    /// Invisible space on each side, so the edges are not cut off while the box is slightly too big.
    private static let room: CGFloat = 14

    /// The part of the window that can be seen.
    var box: NSRect {
        get { frame.insetBy(dx: Self.room, dy: Self.room) }
        set { setFrame(newValue.insetBy(dx: -Self.room, dy: -Self.room), display: true) }
    }

    init(content: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: BoxView.width, height: 44).insetBy(dx: -Self.room, dy: -Self.room),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        // The window shadow outlines the square frame, which shows as a black line around the curved glass.
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        // macOS would fade the box out. `playOpening` does the opening.
        animationBehavior = .none

        glass.cornerRadius = Self.cornerRadius(forHeight: box.height)
        glass.contentView = content
        dropTarget.layer?.cornerRadius = glass.cornerRadius
        let layers = NSView(frame: NSRect(origin: .zero, size: frame.size))
        for view in [glass, dropTarget] {
            view.frame = layers.bounds.insetBy(dx: Self.room, dy: Self.room)
            view.autoresizingMask = [.width, .height]
            layers.addSubview(view)
        }
        contentView = layers
        // The opening animation needs the layer before macOS would create it.
        glass.wantsLayer = true
    }

    /// A pill when the box is one line, like Spotlight. Taller boxes have rounded corners.
    static func cornerRadius(forHeight height: CGFloat) -> CGFloat { min(height / 2, 26) }

    override func setFrame(_ frame: NSRect, display: Bool) {
        super.setFrame(frame, display: display)
        glass.cornerRadius = Self.cornerRadius(forHeight: box.height)
        dropTarget.layer?.cornerRadius = glass.cornerRadius
    }

    func open() {
        guard !isVisible else { return makeKeyAndOrderFront(nil) }
        // Without this, the whole box can flash before its animation starts.
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        playOpening()
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.openDelay) { self.alphaValue = 1 }
    }

    /// Pops up from the Dock and goes slightly too far, like a macOS alert but faster. Only the picture moves,
    /// so the box takes typing at once, and an interrupted animation cannot leave it at the wrong size.
    func playOpening(reduceMotion: Bool = Motion.isReduced) {
        guard !reduceMotion, let layer = glass.layer else { return }
        let bottom = CATransform3DMakeTranslation(layer.bounds.midX, 0, 0)
        // A tall box has less room to be too big in.
        let largest = min(1.04, 1 + Self.room / layer.bounds.height)
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [0.3, largest, 1].map { (scale: CGFloat) in
            CATransform3DConcat(CATransform3DInvert(bottom), CATransform3DConcat(CATransform3DMakeScale(scale, scale, 1), bottom))
        }
        pop.keyTimes = [0, 0.6, 1]
        pop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        pop.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + Motion.openDelay
        pop.duration = Motion.open
        pop.fillMode = .backwards
        layer.add(pop, forKey: "opening")
    }

    /// Keeps the bottom edge still, so the input does not move, unless the top would leave the screen.
    func grow(to height: CGFloat) {
        var new = box
        new.size.height = height
        if let area = screen?.visibleFrame, new.maxY > area.maxY { new.origin.y = max(area.minY, area.maxY - height) }
        box = new
    }

    // Borderless windows refuse typing unless they say otherwise.
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handle(event) { return }
        super.sendEvent(event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        let editor = firstResponder as? NSTextView
        // Esc and Return belong to the input method while it is composing a word.
        if editor?.hasMarkedText() == true { return false }

        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53, upArrow: UInt16 = 126
        switch event.keyCode {
        case escapeKey:
            orderOut(nil)
            return true
        case returnKey, enterKey:
            guard let editor, editor.isEditable else { return false }
            if event.modifierFlags.contains(.shift) {
                editor.insertNewlineIgnoringFieldEditor(nil)
            } else {
                // Let SwiftUI see the last typed character before the input is cleared.
                DispatchQueue.main.async { self.onSubmit() }
            }
            return true
        case upArrow:
            guard let editor else { return false }
            return Self.bringBack(lastQuestion(), in: editor, modifiers: event.modifierFlags)
        default:
            return false
        }
    }

    /// Fills an empty input with the last question, so it can be corrected without typing it again.
    static func bringBack(_ question: String?, in editor: NSTextView, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let question, editor.isEditable, editor.string.isEmpty,
              modifiers.isDisjoint(with: [.command, .option, .control, .shift]) else { return false }
        // Inserting it like typed text updates the draft and leaves the cursor at the end.
        editor.insertText(question, replacementRange: editor.selectedRange())
        return true
    }
}
