import AppKit
import AsideCore

/// A floating window that takes typing without making Aside the active app.
class BoxPanel: NSPanel {
    var onSubmit: () -> Void = {}
    /// Typing, a click, or closing. The tip has done its job then.
    var onUse: () -> Void = {}
    /// Edits the last question. Returns false if there is none to edit.
    var onEdit: () -> Bool = { false }
    /// Down Arrow at the end of the input. Returns false if there is no whisper to accept.
    var onWhisper: () -> Bool = { false }
    /// Cmd+Return without text in the input. Returns false if there is nothing to swap in.
    var onSwapIn: () -> Bool = { false }
    /// Returns true if Esc ended something in the box, so the box stays open.
    var onEscape: () -> Bool = { false }
    /// Gets keys and clicks first. Returns true if nothing else should get them.
    var onEvent: (NSEvent) -> Bool = { _ in false }
    /// True while the user types in the field that finds words in the chat.
    var isFinding: () -> Bool = { false }
    /// Puts the cursor in the input.
    var onFocus: () -> Void = {}
    /// Scrolls the chat by this many pages.
    var onPage: (CGFloat) -> Void = { _ in }
    /// The space bar has been held down, and then released.
    var onHold: () -> Void = {}
    var onRelease: () -> Void = {}
    static let spaceBar: UInt16 = 49
    static let holdTime = 0.35
    private var hold: DispatchWorkItem?
    private var isHolding = false
    /// The box closed, or the user went on in another window.
    var onLeave: () -> Void = {}
    let dropTarget = DropTarget()
    /// While the user changes the height: the box before that, and how much of the change happens at its bottom edge,
    /// from 0 to 1.
    var stretch: (start: NSRect, bottomShare: CGFloat)?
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
            contentRect: NSRect(x: 0, y: 0, width: Settings().width, height: 44).insetBy(dx: -Self.room, dy: -Self.room),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Not visible. VoiceOver says it when the box opens.
        title = "Aside"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        // The window shadow outlines the square frame, which shows as a black line around the curved glass.
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        // Aside is never the active app, so its tooltips would stay hidden.
        allowsToolTipsWhenApplicationIsInactive = true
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

    /// Pops up from the Dock. The box takes typing at once.
    func playOpening(reduceMotion: Bool = Motion.isReduced) {
        guard !reduceMotion, let layer = glass.layer else { return }
        Motion.pop(layer, room: Self.room, delay: Motion.openDelay)
    }

    /// Puts the edges above the glass and below the drop target, which lets clicks through.
    func addEdges() -> [ResizeEdge] {
        ResizeEdge.positions.map { position in
            let edge = ResizeEdge(position, in: glass.frame)
            contentView?.addSubview(edge, positioned: .below, relativeTo: dropTarget)
            return edge
        }
    }

    /// Keeps the bottom edge still, so the input does not move, unless the top would leave the screen.
    func grow(to height: CGFloat) {
        var new = box
        if let stretch { new.origin.y = stretch.start.minY - (height - stretch.start.height) * stretch.bottomShare }
        new.size.height = height
        if let area = screen?.visibleFrame, new.maxY > area.maxY { new.origin.y = max(area.minY, area.maxY - height) }
        box = new
    }

    // Borderless windows refuse typing unless they say otherwise.
    override var canBecomeKey: Bool { true }

    override func orderOut(_ sender: Any?) {
        onUse()
        onLeave()
        super.orderOut(sender)
        PreviousApp.giveBack()
    }

    /// Cmd+W. macOS refuses it for a window without a close button.
    override func performClose(_ sender: Any?) { orderOut(nil) }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateMenuItem(item)
    }

    override func resignKey() {
        super.resignKey()
        // The box does not hear about the release of the key any more.
        endHold()
        onLeave()
    }

    override func sendEvent(_ event: NSEvent) {
        if [.keyDown, .leftMouseDown].contains(event.type) {
            onUse()
            if onEvent(event) { return }
        }
        if event.type == .keyDown, event.keyCode != Self.spaceBar { hold?.cancel() }
        if event.type == .keyUp, event.keyCode == Self.spaceBar { endHold() }
        if event.type == .keyDown, !isFinding(), handle(event) { return }
        super.sendEvent(event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        let editor = firstResponder as? NSTextView
        // Esc and Return belong to the input method while it is composing a word.
        if editor?.hasMarkedText() == true { return false }
        // The space bar presses a button that has the focus. The window itself is the responder if nothing has it, which
        // can also happen just after a click, when SwiftUI takes the focus away once more.
        if event.modifierFlags.isDisjoint(with: [.command, .control, .function]),
           event.characters?.contains(where: {
               $0.isLetter || $0.isNumber || $0.isPunctuation || $0.isSymbol || $0 == " " && firstResponder === self
           }) == true {
            focusInput()
        }
        if event.keyCode == Self.spaceBar {
            if event.isARepeat { return isHolding || hold?.isCancelled == false }
            waitForHold(event)
        }

        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53, upArrow: UInt16 = 126, downArrow: UInt16 = 125
        let pageUp: UInt16 = 116, pageDown: UInt16 = 121
        switch event.keyCode {
        case escapeKey:
            if !onEscape() { orderOut(nil) }
            return true
        case returnKey, enterKey:
            if event.modifierFlags.contains(.command), editor?.isEditable != true || editor?.string.isEmpty == true, onSwapIn() { return true }
            guard let editor, editor.isEditable else { return false }
            if event.modifierFlags.contains(.shift) {
                editor.insertNewlineIgnoringFieldEditor(nil)
            } else {
                // Let SwiftUI see the last typed character before the input is cleared.
                DispatchQueue.main.async { self.onSubmit() }
            }
            return true
        case upArrow:
            guard let editor, Self.startsEdit(in: editor, modifiers: event.modifierFlags) else { return false }
            return onEdit()
        case downArrow:
            guard let editor, Self.isAtEnd(of: editor, modifiers: event.modifierFlags) else { return false }
            return onWhisper()
        case pageUp, pageDown:
            onPage(event.keyCode == pageUp ? -1 : 1)
            return true
        default:
            return false
        }
    }

    /// The space is typed at once, so that typing never waits. If the key stays down, the space is taken back.
    private func waitForHold(_ event: NSEvent) {
        hold?.cancel()
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let editor = firstResponder as? NSTextView, editor.isEditable else { return }
        let text = editor.string, selection = editor.selectedRange()
        let work = DispatchWorkItem { [weak self] in
            guard let self, firstResponder === editor else { return }
            // All of the text, because macOS can also turn two spaces into a period.
            editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
            editor.setSelectedRange(selection)
            isHolding = true
            onHold()
        }
        hold = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTime, execute: work)
    }

    private func endHold() {
        hold?.cancel()
        if isHolding {
            isHolding = false
            onRelease()
        }
    }

    /// Types the words at the cursor.
    func insert(_ words: String) {
        focusInput()
        guard let editor = firstResponder as? NSTextView, editor.isEditable else { return }
        let before = (editor.string as NSString).substring(to: editor.selectedRange().location)
        let needsSpace = before.last.map { !$0.isWhitespace } ?? false
        editor.insertText((needsSpace ? " " : "") + words, replacementRange: editor.selectedRange())
    }

    /// A click on an answer takes the keyboard from the input. Typing and pasting give it back.
    func focusInput() {
        guard (firstResponder as? NSTextView)?.isEditable != true else { return }
        onFocus()
        contentView?.layoutSubtreeIfNeeded()
        // SwiftUI selects the whole draft, which the next key would replace.
        (firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
    }

    /// Anywhere else in the text, the key moves the cursor.
    static func isAtEnd(of editor: NSTextView, modifiers: NSEvent.ModifierFlags) -> Bool {
        editor.isEditable && editor.selectedRange() == NSRange(location: editor.string.utf16.count, length: 0)
            && modifiers.isDisjoint(with: [.command, .option, .control, .shift])
    }

    /// Only in an empty input, because in text the key moves the cursor.
    static func startsEdit(in editor: NSTextView, modifiers: NSEvent.ModifierFlags) -> Bool {
        editor.isEditable && editor.string.isEmpty && modifiers.isDisjoint(with: [.command, .option, .control, .shift])
    }
}
