import AppKit
import AsideCore
import Combine

/// Remembers that an answer, a problem or a question from Claude arrived while the box was hidden, until the box opens.
final class MissedAnswer: ObservableObject {
    enum Kind {
        /// An answer or a problem.
        case answer
        /// Claude cannot go on before the user allows something.
        case request
    }

    @Published private(set) var waiting: Kind?
    private var subscriptions: Set<AnyCancellable> = []

    init(chat: Chat, window: NSWindow) {
        // Published values arrive before they are stored, so wait for the next turn of the main queue.
        chat.$isAnswering.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self, weak chat, weak window] _ in
            guard let chat, !chat.isAnswering, let turn = chat.turns.last, !turn.wasStopped,
                  window?.isVisible == false else { return }
            self?.waiting = .answer
        }.store(in: &subscriptions)
        chat.$requests.map(\.isEmpty).removeDuplicates().sink { [weak self, weak window] in
            if !$0, window?.isVisible == false { self?.waiting = .request }
        }.store(in: &subscriptions)
        // New Chat opens the box too, so this covers both.
        window.publisher(for: \.isVisible).filter { $0 }.sink { [weak self] _ in self?.waiting = nil }
            .store(in: &subscriptions)
    }
}

extension NSImage {
    /// The menu bar icon. It is a template image, so macOS picks a colour that suits the menu bar.
    static func statusIcon(waiting: MissedAnswer.Kind?) -> NSImage {
        let (symbol, name) = switch waiting {
        case nil: ("text.bubble", "Aside")
        case .answer: ("text.bubble", "Aside, new answer")
        case .request: ("questionmark.bubble.fill", "Aside, Claude needs your permission")
        }
        guard let bubble = NSImage(systemSymbolName: symbol, accessibilityDescription: name) else { return NSImage() }
        guard waiting != nil else { return bubble }

        let icon = NSImage(size: bubble.size, flipped: false) { frame in
            bubble.draw(in: frame)
            let dot = NSRect(x: frame.maxX - 6, y: frame.maxY - 6, width: 6, height: 6)
            // A template has only one colour, so a gap separates the dot from the bubble.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        icon.isTemplate = true
        icon.alignmentRect = bubble.alignmentRect
        icon.accessibilityDescription = name
        return icon
    }
}
