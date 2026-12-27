import AppKit
import AsideCore
import SwiftUI

/// Takes the place of the box while the user follows the steps of an answer in another app.
final class StepsController {
    private let steps = StepsState()
    private let panel: StepsPanel

    init(state: BoxState, onClose: @escaping () -> Void) {
        let view = ClickThroughView(rootView: StepsView(steps: steps, box: state, copier: state.copier, onClose: onClose))
        // The panel follows the content's height, like the box.
        view.sizingOptions = []
        panel = StepsPanel(content: view)
        // Files belong to a question, and there is no input here.
        panel.dropTarget.unregisterDraggedTypes()
        panel.onClose = onClose
        steps.onStep = { [panel] in panel.announce($0) }
        // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
        steps.onHeightChange = { [panel] height in DispatchQueue.main.async { panel.resize(to: height) } }
    }

    /// Opens where the box is, so the box seems to shrink.
    func open(_ steps: [AnswerStep], at box: NSRect) {
        panel.open(at: NSPoint(x: box.minX, y: box.maxY))
        self.steps.start(steps)
    }

    func close() { panel.orderOut(nil) }
}

/// Floats like the box, but a click on it leaves the keyboard with the app the user works in.
final class StepsPanel: BoxPanel {
    var onClose: () -> Void = {}
    private var isOpening = false

    /// Only opening takes the keyboard, as the box had it already. This lets Esc work until the user clicks an app.
    override var canBecomeKey: Bool { isOpening }

    func open(at topLeft: NSPoint) {
        // Aside is never the active app, so its tooltips would stay hidden.
        allowsToolTipsWhenApplicationIsInactive = true
        box.origin = NSPoint(x: topLeft.x, y: topLeft.y - box.height)
        isOpening = true
        makeKeyAndOrderFront(nil)
        isOpening = false
    }

    override func sendEvent(_ event: NSEvent) {
        let escapeKey: UInt16 = 53
        if event.type == .keyDown, event.keyCode == escapeKey { return onClose() }
        super.sendEvent(event)
    }

    /// Keeps the top edge still, unless the panel would run off the bottom of the screen.
    func resize(to height: CGFloat) {
        guard height > 0, height != box.height else { return }
        let lowest = screen?.visibleFrame.minY ?? -.infinity
        box = NSRect(x: box.minX, y: max(box.maxY - height, lowest), width: box.width, height: height)
    }
}

/// Without this, the first click on a window that has no keyboard focus does nothing.
final class ClickThroughView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
