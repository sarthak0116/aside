import AppKit
import AsideCore
import SwiftUI

/// What the user does to take a panel out of the chat or put it back.
enum Peel {
    /// The title row on the screen when the drag began, where the pointer was then, and where it is now.
    case drag(row: NSRect, start: NSPoint, pointer: NSPoint)
    case drop(pointer: NSPoint)
    /// Without a drag, for a click and for VoiceOver.
    case takeOut
    case putBack
}

/// Holds the panels that the user has taken out of the chat.
final class PeelController {
    private static let width: CGFloat = AsideCore.Settings.widths.lowerBound
    private static let gap: CGFloat = 12
    private let state: BoxState
    private let chat: Chat
    private let onAsk: (String) -> Void
    private(set) var panels: [PeeledPanel] = []
    /// For panels that are taken out later.
    var hidesInScreenshots = false

    init(state: BoxState, chat: Chat, onAsk: @escaping (String) -> Void) {
        (self.state, self.chat, self.onAsk) = (state, chat, onAsk)
    }

    var windows: [NSWindow] { panels.flatMap { [$0, $0.tips.panel] } }

    func handle(_ peel: Peel, of panel: PanelState) {
        switch peel {
        case .drag(let row, let start, let pointer):
            let peeled = window(of: panel)
            panel.place = .moving
            // The peeled panel can be narrower. The pointer stays on its title.
            let share = (start.x - row.minX) / row.width
            peeled.topLeft = NSPoint(
                x: pointer.x - PeeledView.margin - share * (Self.width - 2 * PeeledView.margin),
                y: pointer.y + row.maxY - start.y + PeeledView.margin
            )
        case .drop(let pointer):
            // Not taken out of the box after all.
            if state.tips.box().contains(pointer) { window(of: panel).performClose(nil) } else { panel.place = .desktop }
        case .takeOut:
            guard let area = NSScreen.main?.visibleFrame else { return }
            let peeled = window(of: panel)
            panel.place = .desktop
            // In the corner where macOS puts what is new. Each one leaves the title of the last one free.
            let offset = Self.gap + CGFloat(panels.count - 1) * 36
            peeled.topLeft = NSPoint(x: area.maxX - offset - Self.width, y: area.maxY - offset)
        case .putBack:
            panels.first { $0.state === panel }?.performClose(nil)
        }
    }

    private func window(of panel: PanelState) -> PeeledPanel {
        if let peeled = panels.first(where: { $0.state === panel }) { return peeled }
        let tips = Tips()
        weak var shown: PeeledPanel?
        let view = ClickThroughView(rootView: PeeledView(
            state: panel, box: state, chat: chat, tips: tips, onAsk: onAsk,
            onClose: { [weak self] in self?.handle(.putBack, of: panel) },
            // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
            onHeightChange: { height in DispatchQueue.main.async { shown?.fit(height) } }
        ))
        // The panel follows the content's height, like the box.
        view.sizingOptions = []
        let peeled = PeeledPanel(content: view, state: panel, tips: tips, width: Self.width)
        shown = peeled
        tips.box = { [weak peeled] in peeled?.box ?? .zero }
        peeled.onClose = { [weak self] in self?.panels.removeAll { $0.state === panel } }
        if hidesInScreenshots { [peeled, tips.panel].forEach { $0.sharingType = .none } }
        panels.append(peeled)
        // Hidden until its height is known.
        peeled.alphaValue = 0
        peeled.orderFrontRegardless()
        return peeled
    }
}

/// A panel of an answer on its own piece of glass. It stays when the box closes or the chat ends.
final class PeeledPanel: GlassPanel {
    let state: PanelState
    let tips: Tips
    var onClose: () -> Void = {}

    init(content: NSView, state: PanelState, tips: Tips, width: CGFloat) {
        (self.state, self.tips) = (state, tips)
        super.init(content: content)
        setContentSize(NSSize(width: width + 2 * Self.room, height: frame.height))
        // Not visible. VoiceOver says it.
        title = state.panel.title?.text ?? "Aside"
        becomesKeyOnlyIfNeeded = true
    }

    /// The part of the window that can be seen.
    var box: NSRect { frame.insetBy(dx: Self.room, dy: Self.room) }

    var topLeft: NSPoint {
        get { NSPoint(x: box.minX, y: box.maxY) }
        set { setFrameTopLeftPoint(NSPoint(x: newValue.x - Self.room, y: newValue.y + Self.room)) }
    }

    /// Keeps the title in its place if the bottom stays on the screen. What does not fit on the screen scrolls.
    func fit(_ height: CGFloat) {
        guard height > 0 else { return }
        guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let height = min(height.rounded(.up), area.height - 24)
        glass.cornerRadius = BoxPanel.cornerRadius(forHeight: height)
        var new = NSRect(x: box.minX, y: box.maxY - height, width: box.width, height: height)
        if screen != nil { new.origin.y = max(new.minY, area.minY) }
        setFrame(new.insetBy(dx: -Self.room, dy: -Self.room), display: true)
        if alphaValue == 0 {
            alphaValue = 1
            popUp()
        }
    }

    /// Only for a text field, because of `becomesKeyOnlyIfNeeded`.
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if [.keyDown, .leftMouseDown].contains(event.type) { tips.hide() }
        super.sendEvent(event)
    }

    /// The close button, and Cmd+W, which macOS refuses for a window without a close button.
    override func performClose(_ sender: Any?) {
        tips.hide()
        orderOut(nil)
        state.place = .chat
        onClose()
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateMenuItem(item)
    }
}

private struct PeeledView: View {
    static let margin: CGFloat = 12

    let state: PanelState
    @ObservedObject var box: BoxState
    @ObservedObject var chat: Chat
    let tips: Tips
    let onAsk: (String) -> Void
    let onClose: () -> Void
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        // Only if it must, because the first click on a scroll view can do nothing in a window without keyboard focus.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        // Not `isMovableByWindowBackground`, which knows nothing of the sliders.
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents()
        .modifier(BoxTint(tint: box.glassTint))
        .coordinateSpace(.named(BoxView.space))
        .environment(\.tips, tips)
        .environment(\.openURL, BoxView.openWebPage)
    }

    private var content: some View {
        PanelContent(
            state: state, panel: state.panel, textSize: box.textSize, onAsk: chat.isAnswering ? nil : onAsk, onPeel: nil, onClose: onClose
        )
        .padding(Self.margin)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { onHeightChange($0) }
    }
}

/// Lies over the title of a panel in the chat. Dragging it takes the panel out.
final class PeelHandle: NSView {
    var onPeel: (Peel) -> Void = { _ in }
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    private var start: (row: NSRect, pointer: NSPoint)?
    private var isDragging = false

    // Dragging the background of the box moves it.
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (window.convertToScreen(convert(bounds, to: nil)), mouseLocation())
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let pointer = mouseLocation()
        // A hand is never quite still during a click.
        guard isDragging || hypot(pointer.x - start.pointer.x, pointer.y - start.pointer.y) > 4 else { return }
        isDragging = true
        onPeel(.drag(row: start.row, start: start.pointer, pointer: pointer))
    }

    override func mouseUp(with event: NSEvent) {
        guard let start else { return }
        self.start = nil
        if isDragging {
            onPeel(.drop(pointer: mouseLocation()))
        } else if start.pointer.x > start.row.maxX - PeelRow.buttonWidth {
            onPeel(.takeOut)
        }
    }
}

/// Makes the title row of a panel in the chat its handle, with a button at the end.
struct PeelRow: ViewModifier {
    static let buttonWidth: CGFloat = 24
    let onPeel: (Peel) -> Void

    func body(content: Content) -> some View {
        HStack(spacing: 6) {
            content
            Spacer(minLength: 0)
            Image(systemName: "pip.enter")
                .fontWeight(.medium)
                .frame(width: Self.buttonWidth, height: Self.buttonWidth)
                .accessibilityElement()
                .accessibilityLabel("Keep on Your Desktop")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onPeel(.takeOut) }
        }
        .overlay { Handle(onPeel: onPeel).accessibilityHidden(true) }
        .tip("Drag Out to Keep on Your Desktop")
    }

    private struct Handle: NSViewRepresentable {
        let onPeel: (Peel) -> Void

        func makeNSView(context: Context) -> PeelHandle { PeelHandle() }
        func updateNSView(_ view: PeelHandle, context: Context) { view.onPeel = onPeel }
    }
}

/// Clear glass over a busy screen makes text hard to read.
struct BoxTint: ViewModifier {
    let tint: Double
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { box in
                Color(nsColor: .windowBackgroundColor)
                    .opacity(contrast == .increased || reduceTransparency ? max(tint, 0.85) : tint)
                    .clipShape(.rect(cornerRadius: BoxPanel.cornerRadius(forHeight: box.size.height)))
            }
        }
    }
}
