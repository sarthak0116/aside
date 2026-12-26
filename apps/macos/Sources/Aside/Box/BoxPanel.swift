import AppKit

/// A floating window that takes typing without making Aside the active app.
class BoxPanel: NSPanel {
    var onSubmit: () -> Void = {}
    private let glass = NSGlassEffectView()
    private var closedAt = 0.0

    init(content: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: BoxView.width, height: 44),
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
        // Fades the box out on closing, while typing already goes back to the app below. It does nothing on
        // opening, so `playOpening` does that part.
        animationBehavior = .utilityWindow

        glass.cornerRadius = Self.cornerRadius(forHeight: frame.height)
        glass.contentView = content
        contentView = glass
        // The opening animation needs the layer before macOS would create it.
        glass.wantsLayer = true
    }

    /// A pill when the box is one line, like Spotlight. Taller boxes have rounded corners.
    static func cornerRadius(forHeight height: CGFloat) -> CGFloat { min(height / 2, 26) }

    override func setFrame(_ frame: NSRect, display: Bool) {
        super.setFrame(frame, display: display)
        glass.cornerRadius = Self.cornerRadius(forHeight: frame.height)
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        closedAt = CACurrentMediaTime()
    }

    func open() {
        guard !isVisible else { return makeKeyAndOrderFront(nil) }
        // Without this, the whole box can flash before its animation starts.
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        playOpening()
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.openDelay) { self.alphaValue = 1 }
    }

    /// Fades the box in while it grows slightly from its top edge. Only the picture moves, so the box takes
    /// typing at once, and an interrupted animation cannot leave it hidden or out of place.
    func playOpening(reduceMotion: Bool = Motion.isReduced) {
        guard let layer = glass.layer else { return }
        let now = CACurrentMediaTime()
        // macOS cannot cancel its closing fade, so a quick reopening lets that end first.
        let delay = max(Motion.openDelay, closedAt + Motion.systemClose - now)
        let opening = CAAnimationGroup()
        opening.beginTime = layer.convertTime(now, from: nil)
        opening.duration = delay + Motion.open

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 0, 1]
        fade.keyTimes = [0, NSNumber(value: delay / opening.duration), 1]
        fade.timingFunctions = [CAMediaTimingFunction(name: .linear), Motion.layerCurve]
        opening.animations = [fade]

        if !reduceMotion {
            let top = CATransform3DMakeTranslation(layer.bounds.midX, layer.bounds.maxY, 0)
            let grow = CABasicAnimation(keyPath: "transform")
            grow.fromValue = CATransform3DConcat(
                CATransform3DInvert(top), CATransform3DConcat(CATransform3DMakeScale(0.97, 0.97, 1), top)
            )
            grow.beginTime = delay
            grow.duration = Motion.open
            grow.fillMode = .backwards
            grow.timingFunction = Motion.layerCurve
            opening.animations?.append(grow)
        }
        layer.add(opening, forKey: "opening")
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

        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53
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
        default:
            return false
        }
    }
}
