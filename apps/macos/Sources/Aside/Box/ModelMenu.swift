import AppKit
import AsideCore
import SwiftUI

/// The list of models that opens from the model button. The box keeps the keyboard and sends the keys here.
final class ModelMenu: ObservableObject {
    @Published private(set) var isOpen = false
    @Published var highlighted: ClaudeModel?
    /// The model button's place, measured from the bottom left of the box, which does not move.
    var button = CGRect.zero
    /// The part of the screen that the box takes.
    var box: () -> NSRect = { .zero }
    /// Gets true when the list opens and false when it closes.
    var onToggle: (Bool) -> Void = { _ in }
    private let chat: Chat
    private(set) lazy var panel = ModelMenuPanel(content: ModelMenuView(chat: chat, menu: self))

    init(chat: Chat) { self.chat = chat }

    private var place: NSRect { button.offsetBy(dx: box().minX, dy: box().minY) }

    func toggle() { if isOpen { close() } else { open() } }

    private func open() {
        // The glass starts on the chosen model. It does not glide there from where it was last time.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { highlighted = chat.model }
        isOpen = true
        onToggle(true)
        panel.open(from: place, in: box())
        panel.announce(description(of: chat.model))
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        onToggle(false)
        panel.fadeOut()
    }

    func choose(_ model: ClaudeModel) {
        if model != chat.model { chat.model = model }
        close()
    }

    /// Gets every key and click in the box first. Returns true if the box must not get it too.
    func handle(_ event: NSEvent) -> Bool {
        guard isOpen else { return false }
        if event.type == .leftMouseDown {
            // A click on the button itself closes the list when the mouse goes up.
            let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
            if !place.contains(point) { close() }
            return false
        }
        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53, downArrow: UInt16 = 125, upArrow: UInt16 = 126
        switch event.keyCode {
        case upArrow: move(by: -1)
        case downArrow: move(by: 1)
        case returnKey, enterKey: choose(highlighted ?? chat.model)
        case escapeKey: close()
        default:
            close()
            return false
        }
        return true
    }

    private func move(by step: Int) {
        let models = ClaudeModel.allCases
        let index = models.firstIndex(of: highlighted ?? chat.model) ?? 0
        let model = models[min(max(index + step, 0), models.count - 1)]
        highlighted = model
        panel.announce(description(of: model))
    }

    private func description(of model: ClaudeModel) -> String {
        "\(chat.name(of: model)), \(model.purpose)\(model == chat.model ? ", selected" : "")"
    }
}

final class ModelMenuPanel: GlassPanel {
    private let list: NSView

    init(content: ModelMenuView) {
        let list = ClickThroughView(rootView: content)
        list.sizingOptions = .intrinsicContentSize
        self.list = list
        super.init(content: list)
        glass.cornerRadius = ModelMenuView.cornerRadius
    }

    func open(from button: NSRect, in box: NSRect) {
        let screen = NSScreen.screens.first { $0.frame.intersects(box) } ?? NSScreen.main
        let frame = Self.frame(for: list.intrinsicContentSize, at: button, in: box, screen: screen?.visibleFrame ?? .infinite)
        setFrame(frame.insetBy(dx: -Self.room, dy: -Self.room), display: true)
        fade(to: 1, duration: 0)
        popUp()
    }

    func fadeOut() {
        guard !Motion.isReduced else { return orderOut(nil) }
        fade(to: 0, duration: Motion.fade) { [weak self] in
            // It may have opened again in the meantime.
            if self?.alphaValue == 0 { self?.orderOut(nil) }
        }
    }

    private func fade(to alpha: CGFloat, duration: Double, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            animator().alphaValue = alpha
        }, completionHandler: completion)
    }

    /// Just above the row of the button, but not past the sides of the box. Below it if the screen ends above.
    static func frame(for size: NSSize, at button: NSRect, in box: NSRect, screen: NSRect) -> NSRect {
        // Clears the top edge of a box that is one line high.
        let gap: CGFloat = 14
        let x = min(max(button.midX - size.width / 2, box.minX), box.maxX - size.width)
        var y = button.maxY + gap
        if y + size.height > screen.maxY { y = button.minY - gap - size.height }
        return NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

struct ModelMenuView: View {
    static let cornerRadius: CGFloat = 16
    private static let rowHeight: CGFloat = 32, margin: CGFloat = 5

    @ObservedObject var chat: Chat
    @ObservedObject var menu: ModelMenu

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ClaudeModel.allCases) { model in
                Button { menu.choose(model) } label: { row(for: model) }
                    .buttonStyle(.plain)
                    .onHover { if $0 { menu.highlighted = model } }
                    .accessibilityAddTraits(model == chat.model ? .isSelected : [])
            }
        }
        .background(alignment: .top) { highlight }
        .padding(Self.margin)
        .fixedSize()
        // The list can lie over text, which clear glass alone would not hide well enough.
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.7), in: .rect(cornerRadius: Self.cornerRadius))
    }

    private func row(for model: ClaudeModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: model.symbol)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(chat.name(of: model))
            Text(model.purpose).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            Spacer(minLength: 12)
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .semibold))
                .opacity(model == chat.model ? 1 : 0)
                .accessibilityHidden(true)
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 9)
        .frame(height: Self.rowHeight)
        .contentShape(.rect)
    }

    /// A piece of glass that glides to the row under the pointer, like the one behind the buttons of the box.
    private var highlight: some View {
        let index = ClaudeModel.allCases.firstIndex { $0 == menu.highlighted } ?? 0
        return Color.clear
            .glassEffect(.regular, in: .rect(cornerRadius: Self.cornerRadius - Self.margin))
            .frame(height: Self.rowHeight)
            .offset(y: CGFloat(index) * Self.rowHeight)
            .animation(Motion.isReduced ? nil : Motion.moving, value: index)
            .accessibilityHidden(true)
    }
}
