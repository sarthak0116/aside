import AppKit
import AsideCore
import Combine
import SwiftUI

/// Shows, hides and sizes the box.
final class BoxController {
    let missedAnswer: MissedAnswer
    let menu: ModelMenu
    private let voice: Voice
    private let find = Find()
    private let chat: Chat
    private let state: BoxState
    private let typewriter = Typewriter()
    private lazy var steps = StepsController(state: state) { [weak self] in self?.show() }
    private(set) lazy var tour = TourController(state: state) { [weak self] in self?.show() }
    private(set) lazy var peel = PeelController(state: state, chat: chat) { [weak self] in
        self?.chat.send($0, isFromButton: true)
        self?.show()
    }
    private(set) lazy var lens = LensController(state: state) { [chat] in chat.model }
    let panel: BoxPanel
    /// Says what to do after Copy to Replace, when the box is gone.
    let note = TipPanel()
    private let announcer: Announcer
    private var heights: AnyCancellable?
    private var edits: AnyCancellable?
    private var drafts: AnyCancellable?
    private var subscriptions: Set<AnyCancellable> = []
    /// Since when the user can see what Claude asks for.
    private var requestShownAt = -Double.infinity
    /// Reads the questions of the saved chats in the background.
    var readQuestions: (@escaping (QuestionMemory) -> Void) -> Void = { _ in }
    var onOpenChat: (UUID) -> Void = { _ in }
    private var glide = Glide()
    /// Runs only while the height glides.
    private var frames: CADisplayLink?
    /// The input when the height last changed.
    private var lastDraft = ""
    /// Gets the new width of the box and the new height when the user has resized the box.
    var onResize: (_ width: Double, _ height: Double) -> Void = { _, _ in }
    /// The size the user chose. The box is smaller on a screen that is too small for it.
    private var width = AsideCore.Settings().width
    private var height = AsideCore.Settings().height
    /// How far the user has moved the box from its usual place, above the middle of the Dock.
    private var offset = CGPoint.zero
    /// The offset when the settings last changed.
    private var savedOffset = CGPoint.zero
    /// Gets the new offset when the user has moved the box.
    var onMove: (CGPoint) -> Void = { _ in }
    /// Tells a move by the user from one by Aside.
    var isMousePressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
    private var pendingMove: DispatchWorkItem?
    private var isTakingScreenshot = false
    /// The box when the user started to resize it.
    private var resizeStart: NSRect?

    init(chat: Chat, voice: Voice = Voice(), state: BoxState = BoxState()) {
        self.chat = chat
        self.state = state
        self.voice = voice
        menu = ModelMenu(chat: chat)
        let hostingView = NSHostingView(rootView: BoxView(
            chat: chat, state: state, typewriter: typewriter, reader: state.reader, menu: menu, voice: voice, find: find,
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
        state.onAdd = { [weak self] in self?.openAddMenu() }
        panel.onHold = { [voice] in voice.start() }
        panel.onRelease = { [voice] in voice.finish() }
        voice.onText = { [panel] in
            panel.insert($0)
            panel.announce($0)
        }
        voice.onRefuse = { [chat] in chat.refuse($0) }
        panel.dropTarget.onDrop = { [weak self] in
            self?.chat.attach($0)
            self?.show()
        }
        state.tips.box = { [panel] in panel.box }
        menu.box = { [panel] in panel.box }
        menu.onToggle = { [state] in state.tips.isMuted = $0 }
        panel.onEvent = { [menu, voice, find] in voice.handle($0) || menu.handle($0) || find.handle($0) }
        panel.isFinding = { [find] in find.isFocused }
        find.onShow = { [state] in state.reader.show($0) }
        find.onClose = { [state] in state.openCount += 1 }
        find.onMove = { [panel] in panel.announce($0) }
        chat.$turns.sink { [find] in find.follow($0) }.store(in: &subscriptions)
        panel.onLeave = { [menu, voice] in
            menu.close()
            // The microphone must not stay on without the box.
            voice.finish()
        }
        panel.onUse = { [state] in state.tips.hide() }
        panel.onFocus = { [state] in state.openCount += 1 }
        panel.onPage = { [state] in state.reader.page(by: $0) }
        panel.onSubmit = { [chat, state] in state.submit(to: chat) }
        panel.onEdit = { [weak self] in self?.editLastQuestion() ?? false }
        panel.onSwapIn = { [weak self] in self?.swapInLastRewrite() ?? false }
        state.onSwapIn = { [weak self] in _ = self?.swapIn($0, at: $1, $2) }
        panel.onEscape = { [state, find] in find.close() || state.cancelWaiting() || state.cancelEdit() }
        // Published values arrive before they are stored, so wait for the next turn of the main queue.
        chat.$isAnswering.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [chat, state] _ in state.sendWaiting(to: chat) }.store(in: &subscriptions)
        state.$waitsFor.map { $0 != nil }.removeDuplicates().filter { $0 }
            .sink { [panel] _ in panel.announce(WaitingView.title) }.store(in: &subscriptions)
        chat.$requests.map(\.first?.id).removeDuplicates()
            .sink { [weak self] _ in self?.requestShownAt = CACurrentMediaTime() }.store(in: &subscriptions)
        state.onEdit = { [weak self] in _ = self?.editLastQuestion() }
        edits = chat.$turns.sink { [state] in state.follow($0) }
        drafts = state.$draft.combineLatest(state.$edit, chat.$turns.map(\.isEmpty), chat.$quote.combineLatest(chat.$attachments))
            .sink { [state] draft, edit, isEmpty, context in
                state.whispers.update(draft: draft, remembers: edit == nil && isEmpty && context.0 == nil && context.1.isEmpty)
            }
        panel.onWhisper = { [weak self] in self?.acceptWhisper() ?? false }
        state.onWhisper = { [weak self] in _ = self?.acceptWhisper() }
        state.onFollow = { [weak self] in self?.follow($0) }
        state.onPeel = { [weak self] in self?.peel.handle($0, of: $1) }
        // Not through the view's onChange, because SwiftUI drops changes when several come in one frame.
        heights = state.$composerHeight
            .combineLatest(
                state.$conversationHeight, state.$height, chat.$turns.map(\.isEmpty)
            ) { composer, conversation, height, isEmpty in
                Self.boxHeight(chosen: height, composer: composer, conversation: isEmpty ? 0 : conversation)
            }
            .removeDuplicates()
            // Resizing during SwiftUI's layout pass can leave the panel at an outdated height.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.resize(to: $0) }
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel).sink { [weak self] _ in
            guard let self, panel.isVisible, resizeStart == nil, isMousePressed() else { return }
            rememberPlaceSoon()
        }.store(in: &subscriptions)
        for edge in panel.addEdges() {
            edge.onStart = { [weak self] in self?.resizeStart = self?.panel.box }
            edge.onDrag = { [weak self, unowned edge] in self?.resize(with: edge, by: $0, movesBoth: $1) }
            edge.onEnd = { [weak self] in self?.endResizing() }
        }
    }

    /// Every window that can show a part of the chat, or that the box is open.
    var windows: [NSWindow] { [panel, steps.panel, tour.panel, state.tips.panel, menu.panel, note] + lens.windows + peel.windows }

    func apply(_ settings: AsideCore.Settings) {
        typewriter.isEnabled = settings.typingAnimation
        state.textSize = settings.textSize
        state.glassTint = settings.glassTint
        // Never set back, because macOS 27 then ignores the next `.none`, and the box would be in screenshots although the
        // setting is on. Turning it off works from the next launch.
        peel.hidesInScreenshots = settings.hideInScreenshots
        if settings.hideInScreenshots { windows.forEach { $0.sharingType = .none } }
        (width, height) = (settings.width, settings.height)
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        fit(in: area)
        let new = CGPoint(x: settings.x, y: settings.y)
        // Not `offset`, which is newer than the settings just after the user resized the box.
        guard new != savedOffset else { return }
        (savedOffset, offset) = (new, new)
        panel.box.origin = Self.origin(of: panel.box.size, movedBy: offset, in: area)
    }

    /// Waits until the user lets go of the box.
    private func rememberPlaceSoon() {
        pendingMove?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if isMousePressed() { rememberPlaceSoon() } else { rememberPlace() }
        }
        pendingMove = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func rememberPlace() {
        let box = panel.box
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        offset = CGPoint(x: (box.midX - area.midX).rounded(), y: (box.minY - area.minY - Self.gap).rounded())
        onMove(offset)
    }

    /// Where the box opens: above the middle of the Dock, or as far from there as the user moved it. Always on the screen.
    static func origin(of size: NSSize, movedBy offset: CGPoint, in area: NSRect) -> NSPoint {
        NSPoint(
            x: max(area.minX, min(area.midX - size.width / 2 + offset.x, area.maxX - size.width)),
            y: max(area.minY, min(area.minY + gap + offset.y, area.maxY - size.height))
        )
    }

    /// Gives the box the size the user chose, or what fits on the screen. Its middle stays where it is.
    private func fit(in area: NSRect) {
        state.height = min(height, area.height - 2 * Self.gap)
        let new = min(width, area.width - 2 * Self.gap)
        state.width = new
        guard new != panel.box.width else { return }
        panel.box = panel.box.insetBy(dx: (panel.box.width - new) / 2, dy: 0)
    }

    private func resize(with edge: ResizeEdge, by growth: CGSize, movesBoth: Bool) {
        guard let start = resizeStart, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        if edge.changesWidth {
            let widths = AsideCore.Settings.widths
            let (new, leftShare) = Self.stretch(
                (start.minX, start.maxX), by: growth.width, movesLower: edge.touches(.left), movesBoth: movesBoth,
                screen: (area.minX, area.maxX), limits: (widths.lowerBound, min(widths.upperBound, area.width - 2 * Self.gap))
            )
            width = new
            state.width = new
            var box = panel.box
            box.origin.x = start.minX - (width - start.width) * leftShare
            box.size.width = width
            panel.box = box
        }
        if edge.changesHeight {
            let heights = AsideCore.Settings.heights
            // An empty box can go down to its one line.
            let lowest = chat.turns.isEmpty ? state.composerHeight : heights.lowerBound
            let (new, bottomShare) = Self.stretch(
                (start.minY, start.maxY), by: growth.height, movesLower: edge.touches(.bottom), movesBoth: movesBoth,
                screen: (area.minY, area.maxY), limits: (lowest, min(heights.upperBound, area.height - 2 * Self.gap))
            )
            height = new
            panel.stretch = (start, bottomShare)
            state.height = height
        }
    }

    /// The new length of one side of the box, and how much of the change happens at its lower end, from 0 to 1.
    /// The dragged end follows the mouse. The other end stays still or moves as far, but not off the screen.
    static func stretch(
        _ side: (lower: CGFloat, upper: CGFloat), by growth: CGFloat, movesLower: Bool, movesBoth: Bool,
        screen: (lower: CGFloat, upper: CGFloat), limits: (lower: CGFloat, upper: CGFloat)
    ) -> (length: CGFloat, lowerShare: CGFloat) {
        let growth = growth.rounded()
        let room = max(0, movesLower ? screen.upper - side.upper : side.lower - screen.lower)
        let other = movesBoth ? min(growth, room) : 0
        let length = min(max(side.upper - side.lower + growth + other, limits.lower), limits.upper).rounded()
        guard growth + other != 0 else { return (length, 0) }
        return (length, (movesLower ? growth : other) / (growth + other))
    }

    /// The box has the height the user chose, or fits its chat. It never cuts off the input or the header.
    static func boxHeight(chosen: CGFloat, composer: CGFloat, conversation: CGFloat) -> CGFloat {
        let input = composer + (conversation > 0 ? BoxView.headerHeight : 0)
        guard chosen > 0 else { return input + min(conversation, BoxView.maxConversationHeight) }
        return max(chosen, input + min(conversation, BoxView.minConversationHeight))
    }

    private func endResizing() {
        // The last height is set on the next turn of the main queue.
        DispatchQueue.main.async { [self] in
            resizeStart = nil
            panel.stretch = nil
            // An empty box that was dragged down to about one line fits its chat again.
            if height < AsideCore.Settings.heights.lowerBound { height = 0 }
            state.height = height
            onResize(width, height)
            // One edge stayed still, so the middle of the box has moved.
            rememberPlace()
        }
    }

    /// Shows the tour once after installing, because a menu bar icon alone is easy to miss. The box comes after it.
    /// The shortcut is nil if macOS refused it.
    func introduce(shortcut: Shortcut?) {
        state.hint = shortcut.map { "Ask Claude… \($0.title) opens and hides Aside" }
        showTour(shortcut: shortcut)
    }

    func showTour(shortcut: Shortcut?) {
        if !panel.isVisible { moveToActiveScreen() }
        tour.open(at: panel.box, shortcut: shortcut)
        panel.orderOut(nil)
    }

    /// For Cmd+Return, which also sends. A request that has just appeared must not be allowed by accident.
    func allowRequest(at now: Double = CACurrentMediaTime()) {
        guard let request = chat.requests.first, now - requestShownAt > 1 else { return }
        chat.answer(request, allow: true)
    }

    /// Returns false if there is no chat to look in.
    func findInChat() -> Bool {
        guard panel.isKeyWindow, !chat.turns.isEmpty else { return false }
        find.open()
        return true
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
        if let rewrite = AnswerBlock.rewrite(in: turn.answer) {
            let id = Rewrites.id(of: turn, at: rewrite.index)
            state.copier.copy(state.rewrites.result(of: id, for: rewrite.text), id: id)
            return
        }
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

    /// For Cmd+Return, which also allows what Claude asks for and sends a draft. Both come first.
    private func swapInLastRewrite() -> Bool {
        guard !chat.isAnswering, state.draft.isEmpty, state.edit == nil, let turn = chat.turns.last,
              let rewrite = AnswerBlock.rewrite(in: turn.answer), rewrite.isComplete else { return false }
        return swapIn(turn, at: rewrite.index, rewrite.text)
    }

    /// Copies the new text and gives the keyboard back to the app with the selection. Pasting there takes no permission.
    private func swapIn(_ turn: Turn, at index: Int, _ text: String) -> Bool {
        let id = Rewrites.id(of: turn, at: index)
        guard let whole = chat.swapIn(state.rewrites.result(of: id, for: text), for: turn) else { return false }
        state.copier.copy(whole, id: id)
        panel.announce("Copied. Press Command V while your text is still selected.")
        let box = panel.box
        hide()
        note.show(Tip(text: "Copied. Press ⌘V while your text is still selected"), above: NSRect(x: box.midX, y: box.minY, width: 0, height: 0), in: box, glides: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [note] in note.orderOut(nil) }
        return true
    }

    private func acceptWhisper() -> Bool {
        switch state.whispers.whisper {
        case .number(let number):
            state.copier.copy(number.replacing(".", with: Locale.current.decimalSeparator ?? "."), id: WhisperView.copyID)
        case .asked(let asked):
            state.draft = ""
            onOpenChat(asked.chatID)
        case nil: return false
        }
        return true
    }

    /// Also after chats were deleted, so that nothing of them appears again.
    func refreshQuestions() { readQuestions { [state] in state.whispers.use($0) } }

    private func follow(_ steps: [AnswerStep]) {
        self.steps.open(steps, at: panel.box)
        panel.orderOut(nil)
    }

    func show() {
        note.orderOut(nil)
        chat.prepare()
        refreshQuestions()
        if let place = steps.place {
            panel.box.origin = place.origin
            // Keeps a high box on the screen.
            panel.grow(to: panel.box.height)
        } else if !panel.isVisible {
            moveToActiveScreen()
        }
        if !panel.isVisible { requestShownAt = CACurrentMediaTime() }
        // Opening the box clears this.
        let missedAnswer = missedAnswer.waiting != nil
        panel.open()
        steps.close()
        tour.close()
        state.openCount += 1
        if missedAnswer, let text = Announcer.announcement(for: chat.turns.last, isAnswering: chat.isAnswering) {
            panel.announce(text)
        }
    }

    /// Shows the box with the selected text above the input. Nothing is sent until the user asks something.
    func show(_ quote: Quote) {
        chat.select(quote)
        show()
    }

    /// Attaches the clipboard's files or image. Returns false if the clipboard should be pasted as text.
    func pasteAttachments() -> Bool {
        guard panel.isKeyWindow else { return false }
        let sources = NSPasteboard.general.attachments
        guard !sources.isEmpty else {
            panel.focusInput()
            return false
        }
        chat.attach(sources)
        return true
    }

    private func openAddMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Add Files…", action: #selector(chooseFiles), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Take Screenshot", action: #selector(takeScreenshot), keyEquivalent: "S").target = self
        menu.addItem(withTitle: "Open a Lens", action: #selector(openLens), keyEquivalent: "l").target = self
        // Above the button, so the input stays visible. macOS moves it if the screen ends there.
        menu.popUp(positioning: nil, at: NSPoint(x: panel.box.minX + 10, y: panel.box.minY + 44 + menu.size.height), in: nil)
    }

    @objc func takeScreenshot() {
        guard NSApp.modalWindow == nil, !isTakingScreenshot else { return }
        guard Screenshot.isAllowed else {
            chat.refuse(Screenshot.refusal)
            return show()
        }
        isTakingScreenshot = true
        // The box must not cover what the user wants to show.
        hide()
        Screenshot.take { [weak self] in
            guard let self else { return }
            isTakingScreenshot = false
            if let image = $0 { chat.attach([image]) }
            show()
        }
    }

    /// What the user has typed moves into the lens. The box would cover the page.
    @objc func openLens() {
        guard NSApp.modalWindow == nil else { return }
        let question = panel.isVisible && state.edit == nil ? state.draft : ""
        if !question.isEmpty { state.draft = "" }
        lens.open(question: question)
        hide()
    }

    @objc func chooseFiles() {
        // Cmd+O also works while a dialog is open.
        guard NSApp.modalWindow == nil else { return }
        let dialog = NSOpenPanel()
        dialog.allowsMultipleSelection = true
        // The box floats over normal windows, so the dialog must be higher.
        dialog.level = .modalPanel
        PreviousApp.activateAside()
        if dialog.runModal() == .OK { chat.attach(dialog.urls.map { .file($0) }) }
        show()
    }

    func hide() {
        panel.orderOut(nil)
        tour.close()
    }

    func toggle() {
        if panel.isVisible, panel.isKeyWindow {
            panel.orderOut(nil)
        } else {
            // The box may still be open on another screen.
            if let screen = panel.screen, !screen.frame.contains(NSEvent.mouseLocation) { moveToActiveScreen() }
            show()
        }
    }

    /// The space between the box and the Dock.
    private static let gap: CGFloat = 12

    private func moveToActiveScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        fit(in: area)
        panel.box.origin = Self.origin(of: panel.box.size, movedBy: offset, in: area)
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
