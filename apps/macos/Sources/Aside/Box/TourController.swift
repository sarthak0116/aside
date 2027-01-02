import AppKit
import AsideCore
import SwiftUI

/// Takes the place of the box while a new user looks at what Aside can do.
final class TourController {
    private static let width: CGFloat = 520
    let tour = TourState()
    let panel: TourPanel

    init(state: BoxState, onFinish: @escaping () -> Void) {
        let view = NSHostingView(rootView: TourView(tour: tour, box: state))
        // The panel follows the content's height, like the box.
        view.sizingOptions = []
        panel = TourPanel(content: view)
        // There is no input here.
        panel.dropTarget.unregisterDraggedTypes()
        panel.onFinish = onFinish
        panel.onNext = { [tour] in tour.next() }
        panel.onMove = { [tour] in tour.move(by: $0) }
        tour.onFinish = onFinish
        tour.onPage = { [panel] in panel.announce($0) }
        // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
        tour.onHeightChange = { [panel] height in
            DispatchQueue.main.async { if height > 0, height != panel.box.height { panel.grow(to: height) } }
        }
    }

    /// Opens where the box is, so the box seems to grow.
    func open(at box: NSRect, shortcut: Shortcut?) {
        panel.box = NSRect(x: (box.midX - Self.width / 2).rounded(), y: box.minY, width: Self.width, height: panel.box.height)
        panel.open()
        tour.start(shortcut: shortcut, hasClaude: ClaudeLocator.find() != nil)
    }

    func close() { if panel.isVisible { panel.orderOut(nil) } }
}

final class TourPanel: BoxPanel {
    var onFinish: () -> Void = {}
    var onNext: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }

    override func sendEvent(_ event: NSEvent) {
        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53, leftArrow: UInt16 = 123, rightArrow: UInt16 = 124
        guard event.type == .keyDown else { return super.sendEvent(event) }
        switch event.keyCode {
        case escapeKey: onFinish()
        // A key that is held down must not rush through the pages.
        case returnKey, enterKey: if !event.isARepeat { onNext() }
        case leftArrow: onMove(-1)
        case rightArrow: onMove(1)
        default: super.sendEvent(event)
        }
    }

    /// On to the box, like Esc.
    override func performClose(_ sender: Any?) { onFinish() }
}
