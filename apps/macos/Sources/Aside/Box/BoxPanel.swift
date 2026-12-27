import AppKit

/// A floating window that takes typing without making Aside the active app.
final class BoxPanel: NSPanel {
    var onSubmit: () -> Void = {}
    var lastQuestion: () -> String? = { nil }
    let dropTarget = DropTarget()
    private let glass = NSGlassEffectView()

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
        animationBehavior = .utilityWindow

        glass.cornerRadius = Self.cornerRadius(forHeight: frame.height)
        glass.contentView = content
        dropTarget.layer?.cornerRadius = glass.cornerRadius
        let layers = NSView(frame: frame)
        for view in [glass, dropTarget] {
            view.frame = layers.bounds
            view.autoresizingMask = [.width, .height]
            layers.addSubview(view)
        }
        contentView = layers
    }

    /// A pill when the box is one line, like Spotlight. Taller boxes have rounded corners.
    static func cornerRadius(forHeight height: CGFloat) -> CGFloat { min(height / 2, 26) }

    override func setFrame(_ frame: NSRect, display: Bool) {
        super.setFrame(frame, display: display)
        glass.cornerRadius = Self.cornerRadius(forHeight: frame.height)
        dropTarget.layer?.cornerRadius = glass.cornerRadius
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
