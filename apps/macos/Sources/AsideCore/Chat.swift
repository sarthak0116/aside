import Combine
import Foundation
import os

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
    public internal(set) var attachments: [Attachment] = []
    public internal(set) var answer = ""
    public internal(set) var problem: Problem?
    public internal(set) var wasStopped = false
    /// The same for all turns of a chat. It survives New Chat and restarts, so a chat is saved only once.
    public internal(set) var chatID = UUID()
    var date = Date.now
}

/// What Claude is doing instead of writing.
public enum Activity: Equatable {
    case searching, reading, building
    /// The name of an ability.
    case using(String)
}

/// The chat shown in the box. Use it from the main thread.
public final class Chat: ObservableObject {
    @Published public private(set) var turns: [Turn] = [] {
        didSet { if let first = turns.first { chatID = first.chatID } }
    }
    @Published public private(set) var isAnswering = false {
        didSet { restartWait() }
    }
    /// True when `claude` has been silent for a while, so it may be stuck.
    @Published public private(set) var isSlow = false
    @Published public private(set) var activity: Activity?
    /// Claude waits for the user to answer these, one after the other.
    @Published public private(set) var requests: [Request] = [] {
        didSet { restartWait() }
    }
    /// The links the user wrote or selected since Aside started.
    private var userLinks: Set<String> = []
    private var decisions: [UUID: (Bool) -> Void] = [:]
    /// The tools Claude is using now.
    private var toolCalls: [UUID: Task<Void, Never>] = [:]
    /// The chat that New Chat cleared. Kept only in memory, and only until the next question.
    @Published public private(set) var lastChat: [Turn] = []
    @Published public var model: ClaudeModel {
        didSet { process?.setModel(model) }
    }
    /// What the user wants Claude to know in every chat. It counts from the next chat on.
    public var instructions = "" {
        didSet {
            // The next question starts a new process. Starting it here would do so for every typed letter.
            if instructions != oldValue, turns.isEmpty { quit() }
        }
    }
    /// Empty until `claude` has started for the first time.
    @Published private var modelNames: [ClaudeModel: String] = [:]
    /// Goes with the next question. It is never sent on its own.
    @Published public var quote: Quote?
    /// Go with the next question, like the quote.
    @Published public private(set) var attachments: [Attachment] = []
    /// Why something could not be attached, until the user tries again.
    @Published public private(set) var refusal: String?
    /// Set while files are being read. Its value is true if all of them were attached.
    @Published public private(set) var loading: Task<Bool, Never>?
    private var unread: [Attachment.Source] = []

    /// Follows the turns, and stays the same while `retry` replaces the only one.
    private var chatID = UUID()
    private let slowDelay: TimeInterval
    private let findClaude: () -> URL?
    /// Without these, Claude gets no abilities.
    private let abilities: AbilityStore?
    private let mac: MacAccess?
    private var process: ClaudeProcess?
    /// Not private, so a test can move it to another day.
    var startedAt = Date.now
    /// True when `claude` was restarted during a chat, so it does not know the earlier turns.
    private var needsReminder = false
    /// The turn that `retry` asked again. Its answer comes back if the new attempt fails.
    private(set) var replaced: Turn?
    /// The answer before the last Try Again or edit, until the next question.
    @Published public private(set) var older: Turn?
    /// Questions `claude` has not finished yet. A stopped question counts until `claude` confirms it.
    private var unfinished = 0
    private var wait: DispatchWorkItem?

    public init(
        model: ClaudeModel = .sonnet,
        slowDelay: TimeInterval = 20,
        abilities: AbilityStore? = nil,
        mac: MacAccess? = nil,
        findClaude: @escaping () -> URL? = { ClaudeLocator.find() }
    ) {
        self.model = model
        self.slowDelay = slowDelay
        self.abilities = abilities
        self.mac = mac
        self.findClaude = findClaude
    }

    /// With the version, as soon as `claude` has told it.
    public func name(of model: ClaudeModel) -> String { modelNames[model] ?? model.name }

    /// Starts `claude` early so the first answer comes quickly.
    public func prepare() {
        // The process is told the date when it starts, so replace one left over from another day.
        if process != nil, turns.isEmpty, !Calendar.current.isDateInToday(startedAt) {
            quit()
        }
        if process == nil { start() }
    }

    /// Takes a new selection for the next question. The one before it is gone, so nothing can take its place any more.
    public func select(_ quote: Quote) {
        for index in turns.indices { turns[index].quote?.ends = nil }
        for index in lastChat.indices { lastChat[index].quote?.ends = nil }
        replaced?.quote?.ends = nil
        older?.quote?.ends = nil
        self.quote = quote
    }

    /// The selected text that a turn is about, which can come from an earlier question.
    public func original(of turn: Turn) -> Quote? { indexOfOriginal(of: turn).flatMap { turns[$0].quote } }

    private func indexOfOriginal(of turn: Turn) -> Int? {
        guard let index = turns.firstIndex(where: { $0.id == turn.id }) else { return nil }
        return turns[...index].lastIndex { $0.quote != nil }
    }

    /// True if a rewrite in this answer can take the place of the selection without losing any text.
    public func canSwapIn(_ turn: Turn) -> Bool {
        !turn.wasStopped && turn.problem == nil && !(isAnswering && turn.id == turns.last?.id) && original(of: turn)?.ends != nil
    }

    /// What to paste over the selection, or nil if that is not safe. It works once, because afterwards nothing is selected.
    public func swapIn(_ text: String, for turn: Turn) -> String? {
        guard canSwapIn(turn), !text.isEmpty, let index = indexOfOriginal(of: turn), let ends = turns[index].quote?.ends else { return nil }
        turns[index].quote?.ends = nil
        older?.quote?.ends = nil
        return ends.before + text + ends.after
    }

    /// Reads files and images one by one in the background, then attaches them to the next question.
    public func attach(_ sources: [Attachment.Source]) {
        unread += sources
        guard loading == nil else { return }
        refusal = nil
        loading = Task { @MainActor [weak self] in
            var refusals: [String] = []
            while let source = self?.unread.first {
                if self?.attachments.count == Attachment.countLimit {
                    refusals.append("Only \(Attachment.countLimit) files fit in one question.")
                    self?.unread = []
                    break
                }
                let result = await Task.detached { Result { try Attachment(source) } }.value
                guard let self, !Task.isCancelled else { return false }
                unread.removeFirst()
                do { try add(result.get()) } catch { refusals.append(error.localizedDescription) }
            }
            guard let self, !Task.isCancelled else { return false }
            loading = nil
            refusal = refusals.first
            if refusals.count > 1 { refusal? += " \(refusals.count - 1) more could not be added." }
            return refusals.isEmpty
        }
    }

    private func add(_ attachment: Attachment) throws {
        let all = attachments + [attachment]
        guard all.reduce(0, { $0 + $1.characterCount }) <= Attachment.characterLimit else {
            throw Refusal("\(attachment.shortName) doesn't fit. All files together can have up to \(Attachment.characterLimit.formatted()) characters.")
        }
        guard all.reduce(0, { $0 + $1.pageCount }) <= Attachment.pageLimit else {
            throw Refusal("\(attachment.shortName) doesn't fit. All files together can have up to \(Attachment.pageLimit) pages.")
        }
        attachments = all
    }

    public func remove(_ attachment: Attachment) {
        attachments.removeAll { $0 == attachment }
        refusal = nil
    }

    public func refuse(_ reason: String) { refusal = reason }
    public func dismissRefusal() { refusal = nil }

    /// Claude wrote the question of a button, so a link in it is not from the user.
    public func send(_ text: String, isFromButton: Bool = false) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        if !isFromButton { rememberLinks(in: question) }
        let (quote, attachments) = (quote, attachments)
        self.quote = nil
        self.attachments = []
        refusal = nil
        replaced = nil
        older = nil
        ask(question, about: quote, attachments)
    }

    private func ask(_ question: String, about quote: Quote?, _ attachments: [Attachment]) {
        rememberLinks(in: quote?.text ?? "")
        // A process started while logged out does not notice a later login.
        if turns.last?.problem == .loggedOut { quit() }
        if process == nil { start() }
        lastChat = []

        let reminder = needsReminder ? Self.reminder(of: turns) : ""
        let turn = Turn(question: question, quote: quote, attachments: attachments, chatID: chatID)
        turns.append(turn)
        guard let process else {
            turns[turns.count - 1].problem = .notInstalled
            return
        }
        isAnswering = true
        unfinished += 1
        let missing = attachments.filter { !$0.isAvailable }
        process.ask(Self.clock() + reminder + Turn.note(about: missing) + turn.prompt, with: attachments)
        needsReminder = false
    }

    /// Asks the last question again, also when `claude` is slow. The new answer replaces the old one.
    public func retry() {
        if let last = turns.last { askAgain(last.question, about: last.quote, last.attachments) }
    }

    /// Asks a corrected question in place of the last one. Its quote and files go with it again, and so does what the
    /// user has added since.
    public func replaceLastQuestion(with text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering, let last = turns.last else { return }
        rememberLinks(in: question)
        let added = attachments.prefix(max(0, Attachment.countLimit - last.attachments.count))
        attachments.removeFirst(added.count)
        let newQuote = quote ?? last.quote
        quote = nil
        refusal = nil
        askAgain(question, about: newQuote, last.attachments + added)
    }

    private func askAgain(_ question: String, about quote: Quote?, _ attachments: [Attachment]) {
        guard let last = turns.last, isSlow || !isAnswering else { return }
        // A silent attempt is not worth keeping, but the answer it was to replace is.
        if !isSlow { replaced = last }
        turns.removeLast()
        // A new process does not know the old answer, so it cannot repeat it or refer to it.
        quit()
        ask(question, about: quote, attachments)
        bringBackReplaced()
    }

    /// Puts the answer before the last Try Again or edit in place of the new one. Doing it again brings back the new one.
    public func bringBackOlder() {
        guard !isAnswering, let old = older, let new = turns.last else { return }
        older = new
        turns[turns.count - 1] = old
        // This process knows only the new answer. The next one gets the old one in the reminder.
        quit()
    }

    /// Shows the old answer again if the new attempt ended with a problem, or was stopped before it had any text.
    private func bringBackReplaced() {
        guard !isAnswering, var old = replaced else { return }
        // Forget it now, or it could come back in another chat.
        replaced = nil
        guard !old.answer.isEmpty, let last = turns.last else { return }
        guard last.problem != nil || last.wasStopped && last.answer.isEmpty else { return older = old }
        old.problem = last.problem
        // What the user added for the new attempt goes back above the input.
        attachments = last.attachments.filter { !old.attachments.contains($0) } + attachments
        if last.quote != old.quote { quote = quote ?? last.quote }
        turns[turns.count - 1] = old
        // This process does not know the old answer. The next one gets it in the reminder.
        quit()
    }

    /// Stops the answer and keeps only its first `shownCount` characters, which are the ones on screen.
    public func stop(shownCount: Int) {
        guard isAnswering, let index = turns.indices.last else { return }
        turns[index].answer = String(turns[index].answer.prefix(shownCount))
        turns[index].wasStopped = true
        stop()
        bringBackReplaced()
    }

    private func stop() {
        guard isAnswering else { return }
        process?.interrupt()
        isAnswering = false
        endTools()
    }

    /// Clears the chat, but keeps it for `bringBackLastChat`. An unfinished answer is stopped first.
    public func startNewChat(shownCount: Int = .max) {
        stop(shownCount: shownCount)
        if !turns.isEmpty { lastChat = turns }
        quit()
        turns = []
        older = nil
        chatID = UUID()
        quote = nil
        loading?.cancel()
        loading = nil
        unread = []
        attachments = []
        refusal = nil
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

    /// Shows an older chat. `claude` hears about it with the next question.
    public func open(_ turns: [Turn], shownCount: Int) {
        // The chat that New Chat cleared still has its files.
        if let last = lastChat.first, last.chatID == turns.first?.chatID { return bringBackLastChat() }
        startNewChat(shownCount: shownCount)
        self.turns = turns
        needsReminder = true
    }

    public func quit() {
        process?.quit()
        process = nil
        unfinished = 0
        isAnswering = false
        endTools()
    }

    /// Any output shows that `claude` still works, so the wait starts again from there.
    private func restartWait() {
        wait?.cancel()
        if isSlow { isSlow = false }
        // The user may take their time to answer Claude.
        guard isAnswering, requests.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in self?.isSlow = true }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + slowDelay, execute: work)
    }

    private func start() {
        guard let executable = findClaude() else { return }
        needsReminder = !turns.isEmpty
        startedAt = .now
        do {
            process = try ClaudeProcess(
                executable: executable,
                arguments: ClaudeProcess.arguments(model: model, hasAbilities: abilities != nil, instructions: instructions),
                hasAbilities: abilities != nil,
                onOutput: { [weak self] in
                    guard let self, $0 === process else { return }
                    restartWait()
                },
                onEvent: { [weak self] in self?.handle($1, from: $0) },
                onExit: { [weak self] in self?.handleExit(of: $0) }
            )
        } catch {
            Logger.aside.error("Starting claude failed: \(error)")
        }
    }

    /// Goes with each question, because `claude` starts long before it and has no clock.
    static func clock(at date: Date = .now, in zone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .complete, time: .shortened)
        style.timeZone = zone
        return "(Sent by Aside: it is \(date.formatted(style)), time zone \(zone.identifier).)\n\n"
    }

    /// The answered turns as text, newest kept first if the chat is too long to send again.
    static func reminder(of turns: [Turn], limit: Int = 100_000) -> String {
        var parts: [String] = []
        var count = 0
        for turn in turns.reversed() where !turn.answer.isEmpty {
            // The text of a long file must not push out the chat itself.
            guard let part = [turn.recap(withText: true), turn.recap(withText: false)]
                .first(where: { count + $0.count <= limit }) else { break }
            count += part.count
            parts.insert(part, at: 0)
        }
        guard !parts.isEmpty else { return "" }
        return "This is our chat so far:\n\n<chat>\n\(parts.joined(separator: "\n\n"))\n</chat>\n\nMy next message:\n\n"
    }

    private func handle(_ event: ClaudeEvent, from sender: ClaudeProcess) {
        guard sender === process else { return }
        if case .modelNames(let names) = event {
            modelNames = names
            return
        }
        if case .server(let message) = event { return serve(message, for: sender) }
        if case .permission(let question) = event {
            let isAllowed = question.tool == "WebFetch" && isFromUser(question.input["url"] as? String ?? "")
            return sender.reply(to: question, refusal: isAllowed ? nil : """
                Aside opens only pages whose exact link the user wrote or selected. Use a web search, or ask the user to paste the link.
                """)
        }
        if case .finished = event { unfinished -= 1 }
        // While an earlier, stopped question is still finishing, its events are not for the current turn.
        let isForCurrentTurn = if case .finished = event { unfinished == 0 } else { unfinished == 1 }
        guard isAnswering, isForCurrentTurn, let index = turns.indices.last else { return }

        switch event {
        case .modelNames, .server, .permission:
            break
        case .textStarted:
            if !turns[index].answer.isEmpty { turns[index].answer += "\n\n" }
        case .text(let text):
            turns[index].answer += text
            // Not at textStarted, because there is nothing to read until the first words arrive.
            activity = nil
        case .searching:
            activity = .searching
        case .reading:
            activity = .reading
        case .building:
            activity = .building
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
            endTools()
        }
        bringBackReplaced()
    }

    /// True if the user wrote or selected this link. A page could otherwise make Claude open another one and put what it
    /// knows about the user into the address.
    func isFromUser(_ link: String) -> Bool { userLinks.contains(Self.key(of: link)) }

    private func rememberLinks(in text: String) {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let url = match.url, ["http", "https"].contains(url.scheme) { userLinks.insert(Self.key(of: url.absoluteString)) }
        }
    }

    /// People leave these parts out, and Claude adds them.
    private static func key(of link: String) -> String {
        link.replacing(#/^https?://(www\.)?/#.ignoresCase(), with: "").replacing(#//$/#, with: "")
    }

    // MARK: Abilities

    private func serve(_ message: ServerMessage, for sender: ClaudeProcess) {
        switch message.method {
        case "initialize":
            sender.reply(to: message, [
                "protocolVersion": message.protocolVersion, "capabilities": ["tools": [:]],
                "serverInfo": ["name": AbilityTools.server, "version": "1"],
            ])
        case "tools/list":
            sender.reply(to: message, ["tools": AbilityTools.list(abilities?.abilities ?? [])])
        case "tools/call":
            let id = UUID()
            toolCalls[id] = Task { @MainActor [weak self, weak sender] in
                var text: String, failed = false
                do {
                    guard let self, isAnswering else { throw Refusal("The user has stopped the answer.") }
                    text = try await call(message.tool, message.arguments)
                } catch {
                    (text, failed) = (error.localizedDescription, true)
                }
                sender?.reply(to: message, ["content": [["type": "text", "text": text]], "isError": failed])
                self?.toolCalls[id] = nil
            }
        default:
            sender.reply(to: message, [:])
        }
    }

    @MainActor private func call(_ tool: String, _ arguments: [String: Any]) async throws -> String {
        guard let abilities, let mac else { throw Refusal("There are no abilities.") }
        if tool == AbilityTools.build {
            let new = try Ability(arguments)
            let old = abilities.ability(named: new.name)
            if new != old {
                let request = Request(
                    title: old == nil ? "Add the ability “\(new.name)”?" : "Change the ability “\(new.name)”?",
                    summary: new.summary, details: new.limits, code: new.code
                )
                guard await isAllowed(request) else {
                    throw Refusal("The user did not allow this ability. Do not build another one for this, unless they ask.")
                }
                try abilities.add(new)
            }
            return "The user allowed it and it is saved. Now use it with \(AbilityTools.use)."
        }
        guard tool == AbilityTools.use, let ability = abilities.ability(named: arguments["name"] as? String ?? "") else {
            throw Refusal("There is no such ability. Build it with \(AbilityTools.build).")
        }
        let input = arguments["input"] as? String ?? ""
        guard input.count <= 2000 else { throw Refusal("input can have up to 2000 characters.") }
        try ability.check()
        if ability.asksEachTime {
            let request = Request(
                title: "Use “\(ability.name)” now?", summary: ability.summary,
                details: (input.isEmpty ? [] : ["With: \(input)"]) + ability.limits.dropLast(), code: ability.code
            )
            guard await isAllowed(request) else { throw Refusal("The user did not allow this.") }
            try await mac.launch(ability.apps.map(Ability.app))
        }
        activity = .using(ability.name)
        var isRefused = false
        return try await AbilityRun.run(ability, input: input) { @MainActor [weak self] call, arguments in
            switch try await mac.reply(to: call, arguments, for: ability) {
            case .value(let value): return value
            case .change(let change):
                // One refusal is enough. The code must not ask again and again.
                guard !isRefused, let self,
                      await isAllowed(Request(title: change.title, details: change.details)) else {
                    isRefused = true
                    throw Refusal("The user did not allow this change.")
                }
                return try await change.apply()
            }
        }
    }

    /// Shows the request in the box and waits for the user. An answer that ends refuses it.
    @MainActor private func isAllowed(_ request: Request) async -> Bool {
        guard isAnswering, !Task.isCancelled else { return false }
        return await withCheckedContinuation { next in
            decisions[request.id] = { next.resume(returning: $0) }
            requests.append(request)
        }
    }

    public func answer(_ request: Request, allow: Bool) {
        requests.removeAll { $0 == request }
        decisions.removeValue(forKey: request.id)?(allow)
    }

    private func endTools() {
        activity = nil
        toolCalls.values.forEach { $0.cancel() }
        toolCalls = [:]
        requests.forEach { answer($0, allow: false) }
    }

    private func handleExit(of sender: ClaudeProcess) {
        guard sender === process else { return }
        if isAnswering, let index = turns.indices.last, turns[index].problem == nil {
            let message = ["Claude stopped unexpectedly.", sender.lastError].compactMap { $0 }
            turns[index].problem = .other(message.joined(separator: "\n"))
        }
        quit()
        bringBackReplaced()
    }
}
