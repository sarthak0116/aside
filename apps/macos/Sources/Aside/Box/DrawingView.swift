import AppKit
import AsideCore
import SwiftUI

/// A drawing in an answer. Its source is never shown.
struct DrawingView: View {
    /// Small enough to be seen whole, together with the question and a sentence above it.
    private static let maxHeight: CGFloat = 196

    /// Nil until the whole drawing has arrived.
    let svg: String?
    let isFinished: Bool
    let textSize: Double
    let id: String
    let copier: Copier
    @StateObject private var loader = DrawingLoader()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let picture = loader.picture {
                Image(nsImage: picture.image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: Self.maxHeight * picture.image.size.width / picture.image.size.height)
                    .clipShape(.rect(cornerRadius: 10))
                    .accessibilityLabel(Drawing.label(of: picture.svg))
                    .overlay { DragArea(picture: picture).accessibilityHidden(true) }
            } else if isDrawing {
                StatusView(status: .drawing, textSize: textSize)
            } else {
                Text(message).font(.system(size: textSize)).foregroundStyle(Color(nsColor: .labelColor))
            }
            if let svg, loader.isDone {
                HStack(spacing: 14) {
                    if let picture = loader.picture {
                        CopyButton(id: id, textSize: textSize, copier: copier) { copier.copy(picture, id: id) }
                        Button(action: picture.save) {
                            Text("Save…")
                                .font(.system(size: textSize - 2, weight: .medium))
                                .foregroundStyle(Color(nsColor: .labelColor))
                                .frame(minHeight: 24)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    CopyButton(title: "Copy SVG", id: "\(id)-svg", textSize: textSize, copier: copier) {
                        copier.copy(svg, id: "\(id)-svg")
                    }
                }
            }
        }
        .task(id: svg) { await loader.load(svg) }
    }

    private var isDrawing: Bool { !loader.isDone && (svg != nil || !isFinished) }

    private var message: String {
        loader.isDone ? "This drawing can't be shown." : "This drawing was not finished."
    }
}

/// Keeps the picture, so it is rendered once and not each time the chat changes.
@MainActor
private final class DrawingLoader: ObservableObject {
    @Published private(set) var picture: RenderedDrawing?
    @Published private(set) var isDone = false

    func load(_ svg: String?) async {
        guard let svg else { return }
        picture = await RenderedDrawing.make(from: svg)
        isDone = true
    }
}

/// Lets the picture be dragged to other apps as a PNG file.
private struct DragArea: NSViewRepresentable {
    let picture: RenderedDrawing

    func makeNSView(context: Context) -> DragSourceView { DragSourceView(picture: picture) }
    func updateNSView(_ view: DragSourceView, context: Context) { view.picture = picture }
}

final class DragSourceView: NSView, NSDraggingSource {
    var picture: RenderedDrawing

    init(picture: RenderedDrawing) {
        self.picture = picture
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    // Dragging the background of the box moves it, so without this the box could move instead of the picture.
    override var mouseDownCanMoveWindow: Bool { false }

    // Handled here, so the drag that follows also arrives here.
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let file = try? picture.makeFile() else { return }
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds, contents: picture.image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
