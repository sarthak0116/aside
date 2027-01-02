import AppKit
import SwiftUI

/// What Claude is doing.
enum Status: Equatable {
    case thinking, searching, reading, building, drawing, arranging, writing, slow, stopped
    /// The name of an ability.
    case using(String)

    var title: String {
        switch self {
        case .thinking: "Thinking…"
        case .searching: "Searching the web…"
        case .reading: "Reading the page…"
        case .building: "Building an ability…"
        case .using(let name): "Using \(name)…"
        case .drawing: "Drawing…"
        case .arranging: "Making a view for this…"
        // The answer itself shows it.
        case .writing: ""
        case .slow: "Taking longer than usual. You can wait or try again."
        case .stopped: "Stopped"
        }
    }

    /// The Earth turning, while Claude is on the web. Otherwise the orb shows.
    fileprivate var symbols: [NSImage?] {
        switch self {
        case .searching, .reading:
            ["americas", "asia.australia", "central.south.asia", "europe.africa"].map {
                NSImage(systemSymbolName: "globe.\($0).fill", accessibilityDescription: nil)
            }
        default: []
        }
    }
}

struct StatusView: View {
    let status: Status
    let textSize: Double

    var body: some View {
        HStack(spacing: 6) {
            if status == .stopped {
                // With the medium text, this sets the note apart from the answer above it.
                Image(systemName: "stop.circle").accessibilityHidden(true)
            } else {
                StatusSymbol(status: status, size: textSize)
                    .frame(width: textSize + 3, height: textSize + 3)
                    .transition(.appearing)
            }
            Text(status.title)
                .contentTransition(.opacity)
                .animation(Motion.fading, value: status)
        }
        .font(.system(size: textSize, weight: status == .stopped ? .medium : .regular))
    }
}

/// Core Animation plays the loop outside the app. SwiftUI's symbol effects take about 7% of a processor core,
/// also while the box is hidden.
struct StatusSymbol: NSViewRepresentable {
    /// Nil when Claude is done, and the orb keeps still.
    let status: Status?
    let size: Double

    func makeNSView(context: Context) -> SymbolView { SymbolView() }

    func updateNSView(_ view: SymbolView, context: Context) { view.show(status, size: size) }
}

final class SymbolView: NSView {
    private var status: Status?
    private var size = 0.0
    let orb = OrbLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .center
        layer?.addSublayer(orb)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        orb.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        CATransaction.commit()
    }

    func show(_ status: Status?, size: Double) {
        guard status != self.status || size != self.size else { return }
        // Only the Earth has pictures that change.
        if layer?.contents != nil {
            let change = CATransition()
            change.duration = Motion.fade
            layer?.add(change, forKey: "change")
        }
        self.status = status
        self.size = size
        play()
    }

    // The pictures are drawn in the text colour, which differs between light and dark.
    override func viewDidChangeEffectiveAppearance() { play() }
    override func viewDidChangeBackingProperties() { play() }

    func play(reduceMotion: Bool = Motion.isReduced) {
        guard let layer else { return }
        let scale = window?.backingScaleFactor ?? 2
        var pictures: [Any] = []
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // The pictures are drawn later, when the current appearance can be another one.
            let color = NSColor(cgColor: NSColor.textColor.cgColor) ?? .textColor
            let look = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
                .applying(.init(paletteColors: [color]))
            pictures = (status?.symbols ?? []).compactMap {
                $0?.withSymbolConfiguration(look)?.layerContents(forContentsScale: scale)
            }
        }
        layer.contentsScale = scale
        layer.contents = pictures.last
        layer.removeAnimation(forKey: "loop")
        // Paler when Claude is done, so it does not look like one of the buttons beside it.
        orb.opacity = !pictures.isEmpty ? 0 : status == nil ? 0.4 : 1
        if pictures.isEmpty, status != nil, !reduceMotion { orb.flow() } else { orb.rest() }
        guard !reduceMotion, !pictures.isEmpty else { return }

        // Each picture stays for a moment and then fades into the next one.
        let loop = CAKeyframeAnimation(keyPath: "contents")
        loop.values = pictures.flatMap { [$0, $0] } + pictures.prefix(1)
        loop.keyTimes = (0...pictures.count * 2).map { NSNumber(value: Double($0) / Double(pictures.count * 2)) }
        loop.duration = Motion.statusStep * Double(pictures.count)
        loop.repeatCount = .infinity
        layer.add(loop, forKey: "loop")
    }
}
