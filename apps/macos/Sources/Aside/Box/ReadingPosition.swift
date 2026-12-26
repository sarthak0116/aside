import SwiftUI

/// Decides where the chat is scrolled to. It follows a new answer until its question reaches the top,
/// then stays still, so the text does not move away from the reader.
final class ReadingPosition: ObservableObject {
    @Published var position = ScrollPosition()
    @Published private(set) var hasMoreBelow = false

    var contentHeight: CGFloat = 0 { didSet { follow() } }
    /// Where the newest question starts.
    var turnTop: CGFloat = 0 { didSet { follow() } }
    var visible = CGRect.zero {
        didSet {
            if visible.height != oldValue.height { follow() }
            updateMore()
        }
    }
    private var isFollowing = true
    private var isScrollPending = false

    func startTurn() { isFollowing = true }

    /// Scrolling by hand hands control to the reader until the next question.
    func userScrolled() { isFollowing = false }

    func showMore() {
        isFollowing = false
        // Keep the last line in view, so the reader does not lose their place.
        let next = min(visible.minY + visible.height - 32, contentHeight - visible.height)
        withAnimation(Motion.isReduced ? nil : Motion.moving) { position.scrollTo(y: next) }
    }

    private func follow() {
        guard !isScrollPending else { return }
        isScrollPending = true
        // Several sizes change in one layout pass. Scrolling more than once during it can hang SwiftUI,
        // so scroll once after it.
        DispatchQueue.main.async { [weak self] in
            self?.isScrollPending = false
            self?.scrollToTarget()
            self?.updateMore()
        }
    }

    private func scrollToTarget() {
        guard isFollowing, visible.height > 0 else { return }
        let change = target - visible.minY
        guard abs(change) > 0.5 else { return }
        withAnimation(Motion.isReduced || !Motion.isLarge(change) ? nil : Motion.moving) { position.scrollTo(y: target) }
    }

    private var target: CGFloat {
        Self.target(turnTop: turnTop, contentHeight: contentHeight, visibleHeight: visible.height)
    }

    private func updateMore() {
        // During a layout pass the sizes do not match each other yet, which would show the button for a moment.
        guard !isScrollPending else { return }
        // While the chat scrolls to a new question, what counts is where it will stop.
        let bottom = isFollowing ? max(visible.maxY, target + visible.height) : visible.maxY
        let hasMore = contentHeight - bottom > 8 && visible.height > 0
        if hasMore != hasMoreBelow { hasMoreBelow = hasMore }
    }

    /// The end of the chat, or the newest question if the answer is too tall to show both.
    static func target(turnTop: CGFloat, contentHeight: CGFloat, visibleHeight: CGFloat) -> CGFloat {
        let margin: CGFloat = 13
        return max(0, min(contentHeight - visibleHeight, turnTop - margin))
    }
}
