import AppKit
import AsideCore
import Combine
import SwiftUI

/// Shows, moves and sizes the lens, which is three windows: the bar, the sheet with the marks, and the foot.
final class LensController {
    static let smallest = NSSize(width: 320, height: 90)
    private static let barHeight: CGFloat = 44
    private static let gap: CGFloat = 4

    let lens: LensState
    let bar: LensBarPanel
    let sheet: NSPanel
    let foot: GlassPanel
    private let tips = Tips()
    private let watch = PageWatch()
    private let handle = LensHandle()
    private let model: () -> ClaudeModel
    private let look: LensState.Look
    private var footHeight: CGFloat = 60
    private var startArea = NSRect.zero
    private var subscriptions: Set<AnyCancellable> = []
    /// The part of the screen that the lens reads.
    private(set) var area = NSRect(origin: .zero, size: NSSize(width: 520, height: 280))

    init(state: BoxState, lens: LensState = LensState(), model: @escaping () -> ClaudeModel, look: @escaping LensState.Look = LensController.look) {
        (self.lens, self.model, self.look) = (lens, model, look)
        weak var controller: LensController?
        let barView = NSHostingView(rootView: LensBar(
            lens: lens, box: state, tips: tips, onLook: { controller?.ask() }, onClose: { controller?.close() }
        ))
        let footView = ClickThroughView(rootView: LensFoot(
            lens: lens, reader: lens.reader, box: state, tips: tips,
            onSuggest: {
                lens.question = $0
                controller?.ask()
            },
            // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
            onHeightChange: { height in DispatchQueue.main.async { controller?.fitFoot(height) } }, handle: handle
        ))
        barView.sizingOptions = []
        footView.sizingOptions = []
        bar = LensBarPanel(content: barView)
        foot = GlassPanel(content: footView)
        bar.glass.cornerRadius = Self.barHeight / 2
        foot.glass.cornerRadius = 18
        bar.title = "Lens"
        foot.title = "Notes of the Lens"
        sheet = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        sheet.level = .floating
        sheet.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        sheet.isOpaque = false
        sheet.backgroundColor = .clear
        sheet.hasShadow = false
        sheet.hidesOnDeactivate = false
        sheet.isReleasedWhenClosed = false
        // Clicks and scrolling reach the page.
        sheet.ignoresMouseEvents = true
        let sheetView = NSHostingView(rootView: LensSheet(lens: lens))
        sheetView.sizingOptions = []
        sheet.contentView = sheetView
        controller = self

        bar.onClose = { [weak self] in self?.close() }
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: bar)
            .sink { [weak self] _ in self?.follow() }.store(in: &subscriptions)
        tips.box = { [bar] in bar.frame.insetBy(dx: GlassPanel.room, dy: GlassPanel.room) }
        handle.onStart = { [weak self] in self.map { $0.startArea = $0.area } }
        handle.onDrag = { [weak self] in self?.resize(by: $0) }
        watch.onChange = { [weak self] in self?.lens.pageMoved() }
        watch.isOwn = { [bar, foot] type in
            type == .keyDown ? bar.isKeyWindow : [bar, foot].contains { $0.isVisible && $0.frame.contains(NSEvent.mouseLocation) }
        }
        // VoiceOver hears how it went.
        lens.reader.$state.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self, bar.isVisible, $0 != .idle, $0 != .reading else { return }
            bar.announce(lens.status)
        }.store(in: &subscriptions)
    }

    var windows: [NSWindow] { [bar, sheet, foot, tips.panel] }
    var isOpen: Bool { bar.isVisible }

    /// Opens over the middle of the screen with the pointer, or takes the keyboard again if it is open.
    func open(question: String = "") {
        if !question.isEmpty { lens.question = question }
        if !isOpen {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let visible = screen?.visibleFrame { area.origin = NSPoint(x: visible.midX - area.width / 2, y: visible.midY - area.height / 2) }
            place()
            bar.orderFrontRegardless()
            // They follow the bar while the user drags it.
            for window in [sheet, foot] { bar.addChildWindow(window, ordered: .above) }
        }
        bar.makeKeyAndOrderFront(nil)
        lens.focusCount += 1
    }

    func close() {
        guard isOpen else { return }
        watch.stop()
        lens.clear()
        lens.question = ""
        tips.hide()
        for window in [sheet, foot] { bar.removeChildWindow(window) }
        windows.forEach { $0.orderOut(nil) }
        PreviousApp.giveBack()
    }

    func ask() {
        tips.hide()
        watch.start()
        let area = area
        lens.ask(in: area.size, model: model()) { [look] in try await look(area) }
        if lens.isLooking { bar.announce(lens.status) }
    }

    /// Reads the screen, after macOS has allowed it.
    @MainActor static func look(at area: NSRect) async throws -> ReadPicture {
        guard Screenshot.isAllowed else { throw Refusal(Screenshot.refusal) }
        let screen = NSScreen.screens.max { a, b in
            let a = a.frame.intersection(area), b = b.frame.intersection(area)
            return a.width * a.height < b.width * b.height
        }
        guard let screen else { throw CocoaError(.fileReadUnknown) }
        return try await ScreenReader.read(ScreenReader.picture(of: area, on: screen))
    }

    /// The user has dragged the bar.
    private func follow() {
        let origin = NSPoint(x: bar.frame.minX + GlassPanel.room, y: bar.frame.minY + GlassPanel.room - Self.gap - area.height)
        guard origin != area.origin else { return }
        area.origin = origin
        lens.pageMoved()
        placeRest()
    }

    private func resize(by growth: CGSize) {
        let size = NSSize(
            width: max(Self.smallest.width, startArea.width + growth.width).rounded(),
            height: max(Self.smallest.height, startArea.height + growth.height).rounded()
        )
        guard size != area.size else { return }
        // The top left stays in its place.
        area = NSRect(x: startArea.minX, y: startArea.maxY - size.height, width: size.width, height: size.height)
        lens.pageMoved()
        place()
    }

    private func fitFoot(_ height: CGFloat) {
        guard height > 0, height.rounded(.up) != footHeight else { return }
        footHeight = height.rounded(.up)
        placeRest()
    }

    private func place() {
        let frame = NSRect(x: area.minX, y: area.maxY + Self.gap, width: area.width, height: Self.barHeight)
        bar.setFrame(frame.insetBy(dx: -GlassPanel.room, dy: -GlassPanel.room), display: true)
        placeRest()
    }

    private func placeRest() {
        sheet.setFrame(area, display: true)
        let screen = NSScreen.screens.first { $0.frame.intersects(area) }?.visibleFrame
        let frame = Self.footFrame(under: area, height: footHeight, gap: Self.gap, in: screen ?? area.insetBy(dx: 0, dy: -400))
        foot.setFrame(frame.insetBy(dx: -GlassPanel.room, dy: -GlassPanel.room), display: true)
    }

    /// Under the lens. If the screen ends there, it goes up over the bottom of the page instead of off the screen.
    static func footFrame(under area: NSRect, height: CGFloat, gap: CGFloat, in screen: NSRect) -> NSRect {
        let height = min(height, screen.height / 2)
        return NSRect(x: area.minX, y: max(area.minY - gap - height, screen.minY), width: area.width, height: height)
    }
}

/// The part of the lens that takes the keyboard.
final class LensBarPanel: GlassPanel {
    var onClose: () -> Void = {}

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        let escapeKey: UInt16 = 53
        // Esc belongs to the input method while it is composing a word.
        if event.type == .keyDown, event.keyCode == escapeKey, (firstResponder as? NSTextView)?.hasMarkedText() != true { return onClose() }
        super.sendEvent(event)
    }

    /// Cmd+W. macOS refuses it for a window without a close button.
    override func performClose(_ sender: Any?) { onClose() }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateMenuItem(item)
    }
}
