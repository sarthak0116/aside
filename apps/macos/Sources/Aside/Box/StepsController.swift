import AppKit
import AsideCore
import SwiftUI

/// Takes the place of the box while the user follows the steps of an answer in another app.
final class StepsController {
    private let steps = StepsState()
    let panel: StepsPanel

    init(state: BoxState, onClose: @escaping () -> Void) {
        let view = ClickThroughView(rootView: StepsView(steps: steps, box: state, copier: state.copier, onClose: onClose))
        // The panel follows the content's height, like the box.
        view.sizingOptions = []
        panel = StepsPanel(content: view)
        // Files belong to a question, and there is no input here.
        panel.dropTarget.unregisterDraggedTypes()
        panel.onClose = onClose
        panel.onMove = { [steps] in steps.move(by: $0) }
        steps.onStep = { [panel] in panel.announce($0) }
        // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
        steps.onHeightChange = { [panel] height in
            DispatchQueue.main.async { if height > 0, height != panel.box.height { panel.grow(to: height) } }
        }
    }

    /// Opens where the box is, so the box seems to shrink.
    func open(_ steps: [AnswerStep], at box: NSRect) {
        panel.open(at: box)
        self.steps.start(steps)
    }

    func close() { panel.orderOut(nil) }

    /// Where the steps are on the screen. The user may have moved them.
    var place: NSRect? { panel.isVisible ? panel.box : nil }
}

/// Floats like the box, but a click on it leaves the keyboard with the app the user works in.
final class StepsPanel: BoxPanel {
    var onClose: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }
    private var isOpening = false

    /// Only opening takes the keyboard, as the box had it already. This lets Esc work until the user clicks an app.
    override var canBecomeKey: Bool { isOpening }

    func open(at place: NSRect) {
        box = NSRect(x: place.minX, y: place.minY, width: place.width, height: box.height)
        isOpening = true
        makeKeyAndOrderFront(nil)
        isOpening = false
    }

    override func sendEvent(_ event: NSEvent) {
        let escapeKey: UInt16 = 53, leftArrow: UInt16 = 123, rightArrow: UInt16 = 124
        guard event.type == .keyDown else { return super.sendEvent(event) }
        switch event.keyCode {
        case escapeKey: onClose()
        case leftArrow: onMove(-1)
        case rightArrow: onMove(1)
        default: super.sendEvent(event)
        }
    }

    /// Back to the chat, like Esc.
    override func performClose(_ sender: Any?) { onClose() }
}

/// Without this, the first click on a window that has no keyboard focus does nothing.
final class ClickThroughView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A text field inside still asks for the keyboard itself.
    override var needsPanelToBecomeKey: Bool { false }
}
