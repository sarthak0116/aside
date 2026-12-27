import Combine
import Foundation
import ImageIO

public enum ClaudeModel: String, CaseIterable, Identifiable {
    case sonnet, opus, haiku

    public var id: String { rawValue }
    public var name: String { rawValue.capitalized }
}

public enum Problem: Equatable {
    case notInstalled
    case loggedOut
    case offline
    case limitReached(resetsAt: Date?)
    case other(String)
}

public struct Turn: Identifiable, Equatable {
    public let id = UUID()
    public let question: String
    public internal(set) var quote: Quote?
    public internal(set) var image: PastedImage?
    public internal(set) var answer = ""
    public internal(set) var problem: Problem?
    public internal(set) var wasStopped = false
}

/// The chat shown in the box. Use it from the main thread.
public final class Chat: ObservableObject {
    @Published public private(set) var turns: [Turn] = []
    @Published public private(set) var isAnswering = false {
        didSet { restartWait() }
    }
    /// True when `claude` has been silent for a while, so it may be stuck.
    @Published public private(set) var isSlow = false
    @Published public private(set) var isSearching = false
    /// The chat that New Chat cleared. Kept only in memory, and only until the next question.
    @Published public private(set) var lastChat: [Turn] = []
    @Published public var model: ClaudeModel {
        didSet { process?.setModel(model) }
    }
    /// Goes with the next question. It is never sent on its own.
    @Published public var quote: Quote?
    /// Goes with the next question, like the quote.
    @Published public var image: PastedImage?
    /// Set while a pasted image is being scaled down. Its value is true if the image was attached.
    public private(set) var loadingImage: Task<Bool, Never>?

    private let slowDelay: TimeInterval
    private let findClaude: () -> URL?
    private var process: ClaudeProcess?
    /// Not private, so a test can move it to another day.
    var startedAt = Date.now
    /// True when `claude` was restarted during a chat, so it does not know the earlier turns.
    private var needsReminder = false
    /// Questions `claude` has not finished yet. A stopped question counts until `claude` confirms it.
    private var unfinished = 0
    private var wait: DispatchWorkItem?

    public init(
        model: ClaudeModel = .sonnet,
        slowDelay: TimeInterval = 20,
        findClaude: @escaping () -> URL? = { ClaudeLocator.find() }
    ) {
        self.model = model
        self.slowDelay = slowDelay
        self.findClaude = findClaude
    }

    /// Starts `claude` early so the first answer comes quickly.
    public func prepare() {
        // The process is told the date when it starts, so replace one left over from another day.
        if process != nil, turns.isEmpty, !Calendar.current.isDateInToday(startedAt) {
            quit()
        }
        if process == nil { start() }
    }

    /// Scales the image down in the background, then attaches it to the next question.
    public func attach(_ source: CGImageSource) {
        loadingImage?.cancel()
        loadingImage = Task { @MainActor [weak self] in
            let image = await Task.detached { PastedImage(source) }.value
            guard let self, !Task.isCancelled else { return false }
            loadingImage = nil
            if let image { self.image = image }
            return image != nil
        }
    }

    public func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        let (quote, image) = (quote, image)
        self.quote = nil
        self.image = nil
        ask(question, about: quote, image)
    }

    private func ask(_ question: String, about quote: Quote?, _ image: PastedImage?) {
        // A process started while logged out does not notice a later login.
        if turns.last?.problem == .loggedOut { quit() }
        if process == nil { start() }
        lastChat = []

        let reminder = needsReminder ? Self.reminder(of: turns) : ""
        let turn = Turn(question: question, quote: quote, image: image)
        turns.append(turn)
        guard let process else {
            turns[turns.count - 1].problem = .notInstalled
            return
        }
        isAnswering = true
        unfinished += 1
        process.ask(reminder + turn.prompt, image: image)
        needsReminder = false
    }

    /// Asks the last question again after a problem, or when `claude` is slow.
    public func retry() {
        guard let last = turns.last, isSlow || (!isAnswering && last.problem != nil) else { return }
        // A silent process may be stuck, so it would not answer the second time either.
        let needsRestart = isSlow || last.problem == .loggedOut
        turns.removeLast()
        if needsRestart { quit() }
        ask(last.question, about: last.quote, last.image)
    }

    /// Stops the answer and keeps only its first `shownCount` characters, which are the ones on screen.
    public func stop(shownCount: Int) {
        guard isAnswering, let index = turns.indices.last else { return }
        turns[index].answer = String(turns[index].answer.prefix(shownCount))
        turns[index].wasStopped = true
        stop()
    }

    private func stop() {
        guard isAnswering else { return }
        process?.interrupt()
        isAnswering = false
        isSearching = false
    }

    /// Clears the chat, but keeps it for `bringBackLastChat`. An unfinished answer is stopped first.
    public func startNewChat(shownCount: Int = .max) {
        stop(shownCount: shownCount)
        if !turns.isEmpty { lastChat = turns }
        quit()
        turns = []
        quote = nil
        loadingImage?.cancel()
        loadingImage = nil
        image = nil
        start()
    }

    /// Undoes New Chat.
    public func bringBackLastChat() {
        guard !lastChat.isEmpty else { return }
        // The box may have stayed open since yesterday.
        prepare()
        turns = lastChat
        lastChat = []
        needsReminder = true
    }

    public func quit() {
        process?.quit()
        process = nil
        unfinished = 0
        isAnswering = false
        isSearching = false
    }

    /// Any output shows that `claude` still works, so the wait starts again from there.
    private func restartWait() {
        wait?.cancel()
        if isSlow { isSlow = false }
        guard isAnswering else { return }
        let work = DispatchWorkItem { [weak self] in self?.isSlow = true }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + slowDelay, execute: work)
    }

    private func start() {
        guard let executable = findClaude() else { return }
        needsReminder = !turns.isEmpty
        startedAt = .now
        process = try? ClaudeProcess(
            executable: executable,
            model: model,
            onOutput: { [weak self] in
                guard let self, $0 === process else { return }
                restartWait()
            },
            onEvent: { [weak self] in self?.handle($1, from: $0) },
            onExit: { [weak self] in self?.handleExit(of: $0) }
        )
    }

    /// The answered turns as text, newest kept first if the chat is too long to send again.
    static func reminder(of turns: [Turn], limit: Int = 100_000) -> String {
        var parts: [String] = []
        var count = 0
        for turn in turns.reversed() where !turn.answer.isEmpty {
            // Sending old images again would be slow, but without a note `claude` would guess what they showed.
            let note = turn.image == nil ? "" : "(I sent this with an image that is no longer available.) "
            let part = "User: \(note)\(turn.prompt)\n\nYou: \(turn.answer)"
            count += part.count
            if count > limit { break }
            parts.insert(part, at: 0)
        }
        guard !parts.isEmpty else { return "" }
        return "This is our chat so far:\n\n<chat>\n\(parts.joined(separator: "\n\n"))\n</chat>\n\nMy next message:\n\n"
    }

    private func handle(_ event: ClaudeEvent, from sender: ClaudeProcess) {
        guard sender === process else { return }
        if case .finished = event { unfinished -= 1 }
        // While an earlier, stopped question is still finishing, its events are not for the current turn.
        let isForCurrentTurn = if case .finished = event { unfinished == 0 } else { unfinished == 1 }
        guard isAnswering, isForCurrentTurn, let index = turns.indices.last else { return }

        switch event {
        case .textStarted:
            isSearching = false
            if !turns[index].answer.isEmpty { turns[index].answer += "\n\n" }
        case .text(let text):
            turns[index].answer += text
        case .searching:
            isSearching = true
        case .loggedOut:
            turns[index].problem = .loggedOut
        case .limitReached(let resetsAt):
            if case .limitReached(.some) = turns[index].problem { break }
            turns[index].problem = .limitReached(resetsAt: resetsAt)
        case .offline:
            turns[index].problem = .offline
            stop()
        case .finished(let error):
            if let error, turns[index].problem == nil { turns[index].problem = .other(error) }
            isAnswering = false
            isSearching = false
        }
    }

    private func handleExit(of sender: ClaudeProcess) {
        guard sender === process else { return }
        if isAnswering, let index = turns.indices.last, turns[index].problem == nil {
            let message = ["Claude stopped unexpectedly.", sender.lastError].compactMap { $0 }
            turns[index].problem = .other(message.joined(separator: "\n"))
        }
        quit()
    }
}
