import AppKit
import SwiftUI

/// What a button does. Shown above it while the pointer is over it, because an icon alone can be unclear.
struct Tip: Equatable {
    let text: String
    var keys = ""
}

/// Knows which button the pointer is over, and shows its tip.
final class Tips: ObservableObject {
    /// The button's place, measured from the bottom left of the box, which does not move.
    @Published private(set) var place: CGRect?
    /// The part of the screen that the box takes.
    var box: () -> NSRect = { .zero }
    private var id: AnyHashable?
    private var tip = Tip(text: "")
    private(set) lazy var panel = TipPanel()
    private var next: DispatchWorkItem?
    private(set) var isShown = false
    /// While a menu is open, which would lie under the tip.
    var isMuted = false

    func enter(_ id: AnyHashable, _ tip: Tip, at place: CGRect) {
        (self.id, self.tip, self.place) = (id, tip, place)
        // The first tip waits, so that it does not get in the way. The others follow the pointer.
        after(isShown ? 0 : 0.35) { $0.show() }
    }

    func update(_ id: AnyHashable, _ tip: Tip, at place: CGRect) {
        guard id == self.id, tip != self.tip || place != self.place else { return }
        (self.tip, self.place) = (tip, place)
        if isShown { show() }
    }

    /// Waits a moment, so that everything glides on if the pointer moves to the next button.
    func leave(_ id: AnyHashable) {
        guard id == self.id else { return }
        after(0.1) { tips in
            tips.id = nil
            tips.place = nil
            tips.hide()
        }
    }

    /// For clicks and typing. The next tip appears when the pointer reaches another button.
    func hide() {
        next?.cancel()
        isShown = false
        panel.orderOut(nil)
    }

    private func after(_ delay: Double, _ action: @escaping (Tips) -> Void) {
        next?.cancel()
        let work = DispatchWorkItem { [weak self] in self.map(action) }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func show() {
        guard let place, !isMuted else { return }
        panel.show(tip, above: place.offsetBy(dx: box().minX, dy: box().minY), in: box(), glides: isShown)
        isShown = true
    }
}

/// Says what the button under it does. It never takes clicks.
final class TipPanel: GlassPanel {
    private let label = NSHostingView(rootView: TipLabel(tip: Tip(text: "")))

    init() {
        label.sizingOptions = .intrinsicContentSize
        super.init(content: label)
        ignoresMouseEvents = true
        // VoiceOver reads the button itself.
        setAccessibilityElement(false)
    }

    func show(_ tip: Tip, above button: NSRect, in box: NSRect, glides: Bool) {
        label.rootView = TipLabel(tip: tip)
        let size = label.intrinsicContentSize
        glass.cornerRadius = size.height / 2
        let frame = Self.frame(for: size, above: button, in: box).insetBy(dx: -Self.room, dy: -Self.room)
        if glides, !Motion.isReduced {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.open
                context.timingFunction = Motion.overshooting
                animator().setFrame(frame, display: true)
            }
        } else {
            setFrame(frame, display: true)
        }
        guard !glides else { return }
        popUp()
    }

    /// Centred above the button, but not past the sides of the box, and never across its top edge.
    static func frame(for size: NSSize, above button: NSRect, in box: NSRect) -> NSRect {
        let x = min(max(button.midX - size.width / 2, box.minX), box.maxX - size.width)
        var y = button.maxY + 6
        if y + size.height > box.maxY - 4 { y = box.maxY + 6 }
        return NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

private struct TipLabel: View {
    let tip: Tip

    var body: some View {
        HStack(spacing: 7) {
            Text(tip.text)
            if !tip.keys.isEmpty { Text(tip.keys).foregroundStyle(Color(nsColor: .secondaryLabelColor)) }
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 11)
        .frame(height: 26)
        // The tip can lie over text, which clear glass alone would not hide well enough.
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.7), in: .capsule)
    }
}

private struct TipsKey: EnvironmentKey {
    static let defaultValue: Tips? = nil
}

extension EnvironmentValues {
    var tips: Tips? {
        get { self[TipsKey.self] }
        set { self[TipsKey.self] = newValue }
    }
}

extension View {
    func tip(_ text: String, keys: String = "") -> some View { modifier(TipModifier(tip: Tip(text: text, keys: keys))) }
}

extension GeometryProxy {
    /// Measured from the bottom left of the box, which does not move.
    var placeInBox: CGRect {
        let frame = frame(in: .named(BoxView.space))
        let height = bounds(of: .named(BoxView.space))?.height ?? 0
        return CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
    }
}

private struct TipModifier: ViewModifier {
    private final class Target: ObservableObject {
        var place = CGRect.zero
    }

    let tip: Tip
    @Environment(\.tips) private var tips
    @StateObject private var target = Target()

    func body(content: Content) -> some View {
        let id = AnyHashable(ObjectIdentifier(target))
        content
            .onGeometryChange(for: CGRect.self, of: { $0.placeInBox }) {
                target.place = $0
                tips?.update(id, tip, at: $0)
            }
            .onHover { if $0 { tips?.enter(id, tip, at: target.place) } else { tips?.leave(id) } }
            .onChange(of: tip) { tips?.update(id, $1, at: target.place) }
            .onDisappear { tips?.leave(id) }
    }
}

/// A piece of glass that glides to the button under the pointer.
struct GlassHighlight: View {
    @ObservedObject var tips: Tips

    var body: some View {
        GeometryReader { row in
            // Buttons above the input have their own light.
            if let place = tips.place, place.maxY <= row.size.height {
                Color.clear
                    .glassEffect(.regular, in: .capsule)
                    .frame(width: place.width + 4, height: place.height + 4)
                    .position(x: place.midX, y: row.size.height - place.midY)
                    .transition(.appearing)
            }
        }
        .animation(Motion.isReduced ? nil : Motion.moving, value: tips.place)
        .accessibilityHidden(true)
    }
}
