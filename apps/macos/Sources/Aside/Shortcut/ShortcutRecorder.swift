import AppKit
import AsideCore

/// Asks the user to press a new shortcut.
enum ShortcutRecorder {
    /// Returns nil if the user cancels.
    static func run(current: Shortcut) -> Shortcut? {
        let field = RecorderField(shortcut: current)
        let alert = NSAlert()
        alert.messageText = "Change Shortcut"
        alert.informativeText = "Press Cmd, Option or Control together with a letter, a number, F1 to F12, Space, Return, Tab or Delete."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? field.shortcut : nil
    }
}

private final class RecorderField: NSTextField {
    private(set) var shortcut: Shortcut

    init(shortcut: Shortcut) {
        self.shortcut = shortcut
        super.init(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        isEditable = false
        isSelectable = false
        alignment = .center
        stringValue = shortcut.title
        setAccessibilityLabel("Shortcut")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var acceptsFirstResponder: Bool { true }

    // Keys with Cmd, and some with Control, arrive here instead of in keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { record(event) }

    override func keyDown(with event: NSEvent) {
        if !record(event) { super.keyDown(with: event) }
    }

    private func record(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let new = Shortcut(event: event) else { return false }
        shortcut = new
        stringValue = new.title
        return true
    }
}
