import AppKit
import AsideCore

/// Lies over the whole box and takes files dropped on it. The text field below would insert their paths instead.
final class DropTarget: NSView {
    var onDrop: ([Attachment.Source]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // Clicks belong to the box below. Dragging does not use this method.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Other files can be dropped too, and the box then says why they do not fit.
        highlight(sender.draggingPasteboard.fileURLs.contains(where: Attachment.canAdd))
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { highlight(false) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { highlight(false) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = sender.draggingPasteboard.fileURLs
        onDrop(files.map { .file($0) })
        return !files.isEmpty
    }

    private func highlight(_ isOn: Bool) {
        layer?.borderWidth = isOn ? 2 : 0
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.backgroundColor = isOn ? NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor : nil
    }
}
