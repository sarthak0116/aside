import SwiftUI

/// Decides where the chat is scrolled to. It follows a new answer until its question reaches the top,
/// then stays still, so the text does not move away from the reader.
final class ReadingPosition: ObservableObject {
    @Published var position = ScrollPosition()
    @Published private(set) var hasMoreBelow = false

    var contentHeight: CGFloat = 0 { didSet { follow() } }
    /// How high the chat can get before it scrolls.
    var maxHeight = BoxView.maxConversationHeight { didSet { if maxHeight != oldValue { follow() } } }
    /// Where the newest question starts.
    var turnTop: CGFloat = 0 { didSet { follow() } }
    var visible = CGRect.zero {
        didSet {
            if visible.height != oldValue.height { follow() }
            updateMore()
        }
    }
    /// Not `visible.height`, because SwiftUI can drop the last change when several come in one frame.
    private var visibleHeight: CGFloat { min(contentHeight, maxHeight) }
    private var isFollowing = true
    private var isScrollPending = false
    private var isGliding = false

    func startTurn() { isFollowing = true }

    /// Scrolling by hand hands control to the reader until the next question.
    func userScrolled() { isFollowing = false }

    func showMore() { page(by: 1) }

    /// Keeps one line in view, so the reader does not lose their place.
    func page(by pages: CGFloat) { scroll(to: visible.minY + pages * (visibleHeight - 32)) }

    /// Puts a place in the chat in the middle.
    func show(_ y: CGFloat) { scroll(to: y - visibleHeight / 2) }

    private func scroll(to y: CGFloat) {
        isFollowing = false
        let next = max(0, min(y, contentHeight - visibleHeight))
        withAnimation(Motion.isReduced ? nil : Motion.scrolling) { position.scrollTo(y: next) }
    }

    private func follow() {
        guard !isScrollPending else { return }
        isScrollPending = true
        // Several sizes change in one layout pass. Scrolling more than once during it can hang SwiftUI,
        // so scroll once after it.
        DispatchQueue.main.async { [weak self] in
            self?.isScrollPending = false
            // First, because SwiftUI does not draw a change that comes right after the start of an animated scroll.
            self?.updateMore()
            self?.scrollToTarget()
        }
    }

    private func scrollToTarget() {
        guard isFollowing, !isGliding, contentHeight > 0 else { return }
        let change = target - visible.minY
        guard abs(change) > 0.5 else { return }
        guard Motion.isLarge(change), !Motion.isReduced else { return position.scrollTo(y: target) }
        isGliding = true
        withAnimation(Motion.scrolling) { position.scrollTo(y: target) }
        // SwiftUI drops a second scroll during an animated one, so follow again a few frames after it. Its own
        // completion does not help, because that comes at once.
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.scroll + 0.05) { [weak self] in
            self?.isGliding = false
            self?.follow()
        }
    }

    private var target: CGFloat {
        Self.target(turnTop: turnTop, contentHeight: contentHeight, visibleHeight: visibleHeight)
    }

    private func updateMore() {
        // During a layout pass the sizes do not match each other yet, which would show the button for a moment.
        guard !isScrollPending else { return }
        // While the chat scrolls to a new question, what counts is where it will stop.
        let top = isFollowing ? max(visible.minY, target) : visible.minY
        let hasMore = contentHeight - top - visibleHeight > 8
        if hasMore != hasMoreBelow { hasMoreBelow = hasMore }
    }

    /// The end of the chat, or the newest question if the answer is too tall to show both.
    static func target(turnTop: CGFloat, contentHeight: CGFloat, visibleHeight: CGFloat) -> CGFloat {
        let margin: CGFloat = 13
        return max(0, min(contentHeight - visibleHeight, turnTop - margin))
    }
}
