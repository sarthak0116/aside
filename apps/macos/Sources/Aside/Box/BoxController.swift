import AppKit
import AsideCore
import Combine
import SwiftUI

/// Shows, hides and sizes the box.
final class BoxController {
    let missedAnswer: MissedAnswer
    private let chat: Chat
    private let state = BoxState()
    private let typewriter = Typewriter()
    private lazy var steps = StepsController(state: state) { [weak self] in self?.show() }
    private let panel: BoxPanel
    private let announcer: Announcer
    private var heights: AnyCancellable?
    private var edits: AnyCancellable?
    private var glide = Glide()
    /// Runs only while the height glides.
    private var frames: CADisplayLink?
    /// The input when the height last changed.
    private var lastDraft = ""
    /// Gets the new width of the box and the new height of the chat when the user has resized the box.
    var onResize: (_ width: Double, _ chatHeight: Double) -> Void = { _, _ in }
    /// The size the user chose. The box is smaller on a screen that is too small for it.
    private var width = AsideCore.Settings().width
    private var chatHeight = AsideCore.Settings().chatHeight
    /// The box, the height of its chat and the most that could be, when the user started to resize it.
    private var resizeStart: (box: NSRect, conversation: CGFloat, limit: CGFloat)?
    private var edgeUpdates: AnyCancellable?

    init(chat: Chat) {
        self.chat = chat
        state.maxConversationHeight = chatHeight
        let hostingView = NSHostingView(rootView: BoxView(
            chat: chat, state: state, typewriter: typewriter, reader: state.reader,
            onNewChat: { [chat, state, typewriter] in
                chat.startNewChat(shownCount: typewriter.shownCount)
                state.openCount += 1
            },
            onStop: { [chat, typewriter] in chat.stop(shownCount: typewriter.shownCount) }
        ))
        // The panel follows the content's height, so the content must not size the panel itself.
        hostingView.sizingOptions = []
        panel = BoxPanel(content: hostingView)
        announcer = Announcer(chat: chat, window: panel)
        missedAnswer = MissedAnswer(chat: chat, window: panel)
        state.onAddFiles = { [weak self] in self?.chooseFiles() }
        panel.dropTarget.onDrop = { [weak self] in
            self?.chat.attach($0)
            self?.show()
        }
        state.tips.box = { [panel] in panel.box }
        panel.onUse = { [state] in state.tips.hide() }
        panel.onSubmit = { [chat, state] in state.submit(to: chat) }
        panel.onEdit = { [weak self] in self?.editLastQuestion() ?? false }
        panel.onEscape = { [state] in state.cancelEdit() }
        state.onEdit = { [weak self] in _ = self?.editLastQuestion() }
        edits = chat.$turns.sink { [state] in state.follow($0) }
        state.onFollow = { [weak self] in self?.follow($0) }
        // Not through the view's onChange, because SwiftUI drops changes when several come in one frame.
        heights = state.$composerHeight
            .combineLatest(
                state.$conversationHeight, state.$maxConversationHeight, chat.$turns.map(\.isEmpty)
            ) { composer, conversation, limit, isEmpty in
                composer + (isEmpty ? 0 : min(conversation, limit))
            }
            .removeDuplicates()
            // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.resize(to: $0) }
        let edges = panel.addEdges()
        for edge in edges {
            edge.onStart = { [weak self, unowned edge] in self?.startResizing(with: edge) }
            edge.onDrag = { [weak self, unowned edge] in self?.resize(with: edge, by: $0) }
            edge.onEnd = { [weak self] in self?.endResizing() }
        }
        edgeUpdates = state.$conversationHeight.map { $0 > AsideCore.Settings.chatHeights.lowerBound }
            .removeDuplicates()
            .sink { allowsHeight in edges.forEach { $0.allowsHeight = allowsHeight } }
    }

    func apply(_ settings: AsideCore.Settings) {
        typewriter.isEnabled = settings.typingAnimation
        state.textSize = settings.textSize
        state.glassTint = settings.glassTint
        (width, chatHeight) = (settings.width, settings.chatHeight)
        if let area = (panel.screen ?? NSScreen.main)?.visibleFrame { fit(in: area) }
    }

    /// Gives the box the size the user chose, or what fits on the screen. Its middle stays where it is.
    private func fit(in area: NSRect) {
        state.maxConversationHeight = min(chatHeight, area.height - 2 * Self.gap - state.composerHeight)
        let new = min(width, area.width - 2 * Self.gap)
        guard new != panel.box.width else { return }
        panel.box = panel.box.insetBy(dx: (panel.box.width - new) / 2, dy: 0)
    }

    private func startResizing(with edge: ResizeEdge) {
        resizeStart = (panel.box, state.conversationHeight, state.maxConversationHeight)
        panel.keepsTop = edge.changesHeight && edge.touches(.bottom)
    }

    private func resize(with edge: ResizeEdge, by growth: CGSize) {
        guard let start = resizeStart, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        if edge.changesWidth {
            let widths = AsideCore.Settings.widths
            width = min(max(start.box.width + growth.width, widths.lowerBound), widths.upperBound, area.width - 2 * Self.gap)
                .rounded()
            var box = panel.box
            box.origin.x = edge.touches(.left) ? start.box.maxX - width : start.box.minX
            box.size.width = width
            panel.box = box
        }
        if edge.changesHeight {
            let heights = AsideCore.Settings.chatHeights
            let dragged = Self.chatHeight(content: start.conversation, limit: start.limit, growth: growth.height)
            chatHeight = min(
                max(dragged, heights.lowerBound), heights.upperBound, area.height - 2 * Self.gap - state.composerHeight
            ).rounded()
            state.maxConversationHeight = chatHeight
        }
    }

    /// The new limit after the box was dragged. A short chat does not fill the box up to its limit, so making it
    /// wider with a corner, or trying to make it higher, must not lower the limit.
    static func chatHeight(content: CGFloat, limit: CGFloat, growth: CGFloat) -> CGFloat {
        let dragged = min(content, limit) + growth
        return dragged < content ? dragged : max(limit, dragged)
    }

    private func endResizing() {
        // The last height is set on the next turn of the main queue.
        DispatchQueue.main.async { [self] in
            resizeStart = nil
            panel.keepsTop = false
            onResize(width, chatHeight)
        }
    }

    /// Shows the box once after installing, because a menu bar icon alone is easy to miss.
    func introduce(shortcut: Shortcut) {
        state.hint = "Ask Claude… \(shortcut.title) opens this"
        show()
    }

    func stop() { chat.stop(shownCount: typewriter.shownCount) }

    func startNewChat() {
        chat.startNewChat(shownCount: typewriter.shownCount)
        show()
    }

    func bringBackLastChat() {
        chat.bringBackLastChat()
        show()
    }

    func open(_ turns: [Turn]) {
        chat.open(turns, shownCount: typewriter.shownCount)
        show()
    }

    private func editLastQuestion() -> Bool {
        guard state.startEdit(of: chat) else { return false }
        state.openCount += 1
        panel.announce("Editing your last question")
        // After SwiftUI has put the question in the input.
        DispatchQueue.main.async { [panel] in (panel.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
        return true
    }

    func copyLastAnswer() {
        let finished = chat.isAnswering ? chat.turns.dropLast() : chat.turns[...]
        guard let turn = finished.last(where: { !$0.answer.isEmpty }) else { return }
        guard let svg = AnswerBlock.onlyDrawing(in: turn.answer) else {
            state.copier.copy(answer: turn.answer, id: "\(turn.id)")
            return
        }
        Task { [copier = state.copier] in
            // The drawing's own button says "Copied". The drawing is the first block, which is number 0.
            if let picture = await RenderedDrawing.make(from: svg) {
                copier.copy(picture, id: "\(turn.id)-0")
            } else {
                copier.copy(svg, id: "\(turn.id)-0-svg")
            }
        }
    }

    private func follow(_ steps: [AnswerStep]) {
        self.steps.open(steps, at: panel.box)
        panel.orderOut(nil)
    }

    func show() {
        steps.close()
        chat.prepare()
        if !panel.isVisible { moveToActiveScreen() }
        panel.open()
        state.openCount += 1
    }

    /// Shows the box with the selected text above the input. Nothing is sent until the user asks something.
    func show(_ quote: Quote) {
        chat.quote = quote
        show()
    }

    /// Attaches the clipboard's files or image. Returns false if the clipboard should be pasted as text.
    func pasteAttachments() -> Bool {
        guard panel.isKeyWindow else { return false }
        let sources = NSPasteboard.general.attachments
        guard !sources.isEmpty else { return false }
        chat.attach(sources)
        return true
    }

    func chooseFiles() {
        // Cmd+O also works while a dialog is open.
        guard NSApp.modalWindow == nil else { return }
        let dialog = NSOpenPanel()
        dialog.allowsMultipleSelection = true
        // The box floats over normal windows, so the dialog must be higher.
        dialog.level = .modalPanel
        NSApp.activate()
        if dialog.runModal() == .OK { chat.attach(dialog.urls.map { .file($0) }) }
        show()
    }

    func hide() { panel.orderOut(nil) }

    func toggle() {
        if panel.isVisible, panel.isKeyWindow {
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    /// The space between the box and the Dock.
    private static let gap: CGFloat = 12

    private func moveToActiveScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        fit(in: area)
        panel.box.origin = NSPoint(
            x: area.midX - panel.box.width / 2,
            y: area.minY + Self.gap
        )
    }

    private func resize(to height: CGFloat) {
        let change = height - glide.target
        guard height > 0, change != 0 else { return }
        let shown = typewriter.shownCount
        let isAnswerTyped = shown > 0 && (chat.isAnswering || shown < chat.turns.last?.answer.count ?? 0)
        let isTyping = isAnswerTyped || (state.draft != lastDraft && !state.draft.isEmpty)
        lastDraft = state.draft

        let screen = panel.screen ?? NSScreen.main
        let glides = panel.isVisible && resizeStart == nil && screen != nil && !Motion.isReduced && (!isTyping || Motion.isLarge(change))
        glide.move(to: height, at: CACurrentMediaTime(), glides: glides)
        if glides, frames == nil {
            frames = screen?.displayLink(target: self, selector: #selector(showFrame))
            // Common mode keeps the box moving while the user scrolls.
            frames?.add(to: .main, forMode: .common)
        }
        if glides {
            // The frames stop when the screen sleeps or is unplugged. The box must still reach its height.
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.settle) { [weak self] in self?.showFrame() }
        }
        showFrame()
    }

    @objc private func showFrame() {
        let now = CACurrentMediaTime()
        setHeight(glide.height(at: now))
        if !glide.isMoving(at: now) {
            frames?.invalidate()
            frames = nil
        }
    }

    private func setHeight(_ height: CGFloat) {
        guard height != panel.box.height else { return }
        panel.grow(to: height)
    }
}
