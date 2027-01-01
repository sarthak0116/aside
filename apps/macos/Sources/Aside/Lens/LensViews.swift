import AppKit
import AsideCore
import SwiftUI

/// The top of the lens: what to look for.
struct LensBar: View {
    @ObservedObject var lens: LensState
    @ObservedObject var box: BoxState
    let tips: Tips
    let onLook: () -> Void
    let onClose: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.magnifyingglass")
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .accessibilityHidden(true)
            TextField(
                "What to look for", text: $lens.question,
                prompt: Text("What should I look for?").foregroundStyle(Color(nsColor: .secondaryLabelColor))
            )
            .textFieldStyle(.plain)
            .foregroundStyle(Color(nsColor: .textColor))
            .focused($isFocused)
            .onSubmit(onLook)
            IconButton(symbol: "arrow.up", label: "Look", keys: "↩", size: box.textSize - 1, action: onLook)
            IconButton(symbol: "xmark", label: "Close the Lens", keys: "esc", size: box.textSize - 2, action: onClose)
        }
        .font(.system(size: box.textSize))
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents()
        .modifier(BoxTint(tint: box.glassTint))
        .coordinateSpace(.named(BoxView.space))
        .environment(\.tips, tips)
        .onChange(of: lens.focusCount, initial: true) { isFocused = true }
    }
}

/// Lies over the page and never gets a click.
struct LensSheet: View {
    @ObservedObject var lens: LensState

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Two lines, so it can be seen on any page.
            Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 2)
            Rectangle().strokeBorder(.white.opacity(0.8), lineWidth: 1)
            ForEach(lens.marks.sorted { $0.key < $1.key }, id: \.key) { id, frames in
                ForEach(frames.indices, id: \.self) { mark(frames[$0], isPointed: lens.pointed == id) }
                // On the top edge, because beside the mark it would cover the word before it.
                LensNumber(number: id + 1, size: 9).position(x: max(8, frames[0].minX + 3), y: max(8, frames[0].minY - 6))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.isReduced ? nil : Motion.fading, value: lens.marks)
        // The notes under the lens say the same.
        .accessibilityHidden(true)
    }

    private func mark(_ frame: CGRect, isPointed: Bool) -> some View {
        let frame = frame.insetBy(dx: -3, dy: -2)
        return RoundedRectangle(cornerRadius: 4)
            .fill(Color(nsColor: .systemYellow).opacity(isPointed ? 0.45 : 0.25))
            .strokeBorder(Color(nsColor: .systemOrange), lineWidth: isPointed ? 2.5 : 1.5)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

/// Connects a mark with its note, so nothing depends on color.
struct LensNumber: View {
    let number: Int
    let size: Double

    var body: some View {
        Text("\(number)")
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .foregroundStyle(.black)
            .padding(.horizontal, 4)
            .frame(minWidth: size + 6, minHeight: size + 6)
            .background(Color(nsColor: .systemYellow), in: .capsule)
            .overlay { Capsule().strokeBorder(.black.opacity(0.5), lineWidth: 1) }
    }
}

/// The bottom of the lens: how it goes, and a note for each mark.
struct LensFoot: View {
    @ObservedObject var lens: LensState
    @ObservedObject var reader: LensReader
    @ObservedObject var box: BoxState
    let tips: Tips
    let onSuggest: (String) -> Void
    let onHeightChange: (CGFloat) -> Void
    let handle: LensHandle

    var body: some View {
        // Only if it must, because the first click on a scroll view can do nothing in a window without keyboard focus.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) { LensHandleView(handle: handle).frame(width: 22, height: 22) }
        .modifier(BoxTint(tint: box.glassTint))
        .coordinateSpace(.named(BoxView.space))
        .environment(\.tips, tips)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(lens.status)
                    .font(.system(size: box.textSize - 2, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if reader.sent != nil {
                    IconButton(
                        symbol: lens.showsSent ? "eye.slash" : "eye", label: lens.showsSent ? "Show the Notes" : "Show What Claude Got",
                        size: box.textSize - 2
                    ) { lens.showsSent.toggle() }
                }
            }
            .frame(minHeight: 24)
            if lens.showsSent, let sent = reader.sent {
                Text(sent.lines.joined(separator: "\n"))
                    .font(.system(size: box.textSize - 2))
                    .textSelection(.enabled)
            } else if !reader.findings.isEmpty {
                ForEach(reader.findings) { row($0) }
            } else if reader.state == .idle, !lens.isLooking, lens.problem == nil, lens.question.isEmpty {
                WrappingRow(spacing: 6) {
                    ForEach(LensState.suggestions, id: \.self) { text in
                        CapsuleButton(title: text, textSize: box.textSize) { onSuggest(text) }
                    }
                }
            }
        }
        .foregroundStyle(Color(nsColor: .labelColor))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 12, trailing: 14))
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { onHeightChange($0) }
    }

    private func row(_ finding: LensReader.Finding) -> some View {
        let quote = finding.mark.quote.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            LensNumber(number: finding.id + 1, size: box.textSize - 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(finding.mark.note)
                    .font(.system(size: box.textSize))
                Text(finding.places == nil ? "Not found on the page: \(quote)" : quote)
                    .font(.system(size: box.textSize - 2))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onHover { lens.pointed = $0 ? finding.id : lens.pointed == finding.id ? nil : lens.pointed }
        .accessibilityElement(children: .combine)
    }
}

private struct LensHandleView: NSViewRepresentable {
    let handle: LensHandle

    func makeNSView(context: Context) -> LensHandle { handle }
    func updateNSView(_ view: LensHandle, context: Context) {}
}

/// The corner that resizes the lens.
final class LensHandle: NSView {
    var onStart: () -> Void = {}
    /// Gets how far the pointer has moved on the screen.
    var onDrag: (CGSize) -> Void = { _ in }
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    private var start: NSPoint?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all)) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.setStroke()
        for length in [5.0, 10] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: bounds.maxX - 7 - length, y: bounds.minY + 7))
            line.line(to: NSPoint(x: bounds.maxX - 7, y: bounds.minY + 7 + length))
            line.lineWidth = 1.5
            line.lineCapStyle = .round
            line.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = mouseLocation()
        onStart()
    }

    override func mouseDragged(with event: NSEvent) {
        // Measured on the screen, because the window moves under the pointer.
        guard let start else { return }
        onDrag(CGSize(width: mouseLocation().x - start.x, height: start.y - mouseLocation().y))
    }

    override func mouseUp(with event: NSEvent) { start = nil }
}
