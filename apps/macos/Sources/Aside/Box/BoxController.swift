import AppKit
import AsideCore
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

    init(chat: Chat) {
        self.chat = chat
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
        panel.onSubmit = { [chat, state] in state.submit(to: chat) }
        panel.lastQuestion = { [chat] in chat.turns.last?.question }
        state.onHeightChange = { [weak self] height in
            // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
            DispatchQueue.main.async { self?.resize(to: height) }
        }
        state.onFollow = { [weak self] in self?.follow($0) }
    }

    func apply(_ settings: AsideCore.Settings) {
        typewriter.isEnabled = settings.typingAnimation
        state.textSize = settings.textSize
        state.glassTint = settings.glassTint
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
        self.steps.open(steps, at: panel.frame)
        panel.orderOut(nil)
    }

    func show() {
        steps.close()
        chat.prepare()
        if !panel.isVisible { moveToActiveScreen() }
        panel.makeKeyAndOrderFront(nil)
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

    func toggle() {
        if panel.isVisible, panel.isKeyWindow {
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    private func moveToActiveScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(
            x: area.midX - panel.frame.width / 2,
            y: area.maxY - area.height * 0.2
        ))
    }

    /// Keeps the top edge still, so the box grows downwards, unless that would run off the screen.
    private func resize(to height: CGFloat) {
        var frame = panel.frame
        guard height > 0, height != frame.height else { return }
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        if let area = panel.screen?.visibleFrame, frame.minY < area.minY, height <= area.height {
            frame.origin.y = area.minY
        }
        panel.setFrame(frame, display: true)
    }
}
