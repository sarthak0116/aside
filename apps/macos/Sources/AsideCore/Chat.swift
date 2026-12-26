import Combine
import Foundation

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
    public internal(set) var answer = ""
    public internal(set) var problem: Problem?
}

/// The chat shown in the box. Use it from the main thread.
public final class Chat: ObservableObject {
    @Published public private(set) var turns: [Turn] = []
    @Published public private(set) var isAnswering = false
    @Published public private(set) var isSearching = false
    @Published public var model: ClaudeModel {
        didSet {
            defaults.set(model.rawValue, forKey: "model")
            process?.setModel(model)
        }
    }

    private let defaults: UserDefaults
    private let findClaude: () -> URL?
    private var process: ClaudeProcess?
    private var startedAt = Date.now
    /// Questions `claude` has not finished yet. A stopped question counts until `claude` confirms it.
    private var unfinished = 0

    public init(defaults: UserDefaults = .standard, findClaude: @escaping () -> URL? = { ClaudeLocator.find() }) {
        self.defaults = defaults
        self.findClaude = findClaude
        model = defaults.string(forKey: "model").flatMap(ClaudeModel.init) ?? .sonnet
    }

    /// Starts `claude` early so the first answer comes quickly.
    public func prepare() {
        // The process is told the date when it starts, so replace one left over from another day.
        if process != nil, turns.isEmpty, !Calendar.current.isDateInToday(startedAt) {
            quit()
        }
        if process == nil { start() }
    }

    public func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }

        // A process started while logged out does not notice a later login.
        if turns.last?.problem == .loggedOut { quit() }
        if process == nil { start() }

        turns.append(Turn(question: question))
        guard let process else {
            turns[turns.count - 1].problem = .notInstalled
            return
        }
        isAnswering = true
        unfinished += 1
        process.ask(question)
    }

    /// Asks the last question again after a problem.
    public func retry() {
        guard !isAnswering, let last = turns.last, last.problem != nil else { return }
        let needsRestart = last.problem == .loggedOut
        turns.removeLast()
        if needsRestart { quit() }
        send(last.question)
    }

    public func stop() {
        guard isAnswering else { return }
        process?.interrupt()
        isAnswering = false
        isSearching = false
    }

    public func startNewChat() {
        quit()
        turns = []
        start()
    }

    public func quit() {
        process?.quit()
        process = nil
        unfinished = 0
        isAnswering = false
        isSearching = false
    }

    private func start() {
        guard let executable = findClaude() else { return }
        startedAt = .now
        process = try? ClaudeProcess(
            executable: executable,
            model: model,
            onEvent: { [weak self] in self?.handle($1, from: $0) },
            onExit: { [weak self] in self?.handleExit(of: $0) }
        )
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
            turns[index].problem = .other("Claude stopped unexpectedly.")
        }
        quit()
    }
}
