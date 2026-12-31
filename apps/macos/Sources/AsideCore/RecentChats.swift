import Combine
import Foundation
import os

/// Keeps the last chats on this Mac, one file for each chat. Use it from the main thread.
///
/// The first line of a file has what the menu needs, so listing chats does not read their contents.
public final class RecentChats {
    public struct Entry: Equatable {
        public let id: UUID
        /// The start of the first question.
        public let title: String
        /// When the last question was asked.
        public let date: Date
    }

    /// A chat with everything in it that can be searched.
    public struct Contents: Identifiable, Equatable {
        public let entry: Entry
        public let text: String
        public var id: UUID { entry.id }

        /// True if every word is somewhere in the chat, in any order.
        public func matches(_ search: String) -> Bool {
            search.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
        }

        /// The place in the chat where the first word is, or nil without a word.
        public func excerpt(for search: String) -> String? {
            guard let word = search.split(whereSeparator: \.isWhitespace).first,
                  let match = text.localizedStandardRange(of: word) else { return nil }
            var start = text.index(match.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
            // Do not begin in the middle of a word.
            if start > text.startIndex { start = text[start..<match.lowerBound].drop { !$0.isWhitespace }.startIndex }
            let end = text.index(match.upperBound, offsetBy: 100, limitedBy: text.endIndex) ?? text.endIndex
            let line = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (start > text.startIndex ? "…" : "") + line + (end < text.endIndex ? "…" : "")
        }
    }

    private static let version = 1

    /// When false, nothing new is saved. Chats that are already saved stay.
    public var isOn = true
    /// Chats were deleted.
    public var onDelete: () -> Void = {}
    private let folder: URL
    private let countLimit: Int
    /// Runs one task at a time, so a newer save always lands last and reading sees every save before it.
    private let queue = DispatchQueue(label: "RecentChats")
    private var subscription: AnyCancellable?

    public static var defaultFolder: URL { .applicationSupportDirectory.appending(path: "Aside/Chats") }

    public init(folder: URL = defaultFolder, countLimit: Int = 200) {
        self.folder = folder
        self.countLimit = countLimit
    }

    /// Saves the chat each time it changes, but not while an answer is arriving.
    public func follow(_ chat: Chat) {
        subscription = chat.$turns.combineLatest(chat.$isAnswering).filter { !$1 }.map(\.0)
            // Quitting changes nothing, so it must not save a chat that the user just cleared.
            .removeDuplicates()
            .sink { [weak self] in self?.save($0) }
    }

    func save(_ turns: [Turn]) {
        guard isOn, let first = turns.first, let last = turns.last,
              turns.contains(where: { !$0.answer.isEmpty }) else { return }
        queue.async { [self] in
            let title = first.question.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let header = Header(
                version: Self.version, title: title.count > 50 ? title.prefix(50) + "…" : title, date: last.date
            )
            guard let start = try? JSONEncoder().encode(header),
                  let rest = try? JSONEncoder().encode(turns.map(SavedTurn.init)) else { return }
            let manager = FileManager.default
            // Only the user can open the folder, so the file is private even before its own permissions are set.
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let file = file(of: first.chatID)
            do { try (start + Data("\n".utf8) + rest).write(to: file, options: .atomic) } catch {
                Logger.aside.error("Saving a chat failed: \(error)")
            }
            try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            for old in entries().dropFirst(countLimit) { try? manager.removeItem(at: self.file(of: old.id)) }
        }
    }

    /// The saved chats, newest first.
    public func list() -> [Entry] { queue.sync { entries() } }

    /// The contents of a saved chat, or nil if its file cannot be read.
    public func turns(of id: UUID) -> [Turn]? {
        queue.sync { read(id) }
    }

    private func read(_ id: UUID) -> [Turn]? {
        guard let data = try? Data(contentsOf: file(of: id)), let end = data.firstIndex(of: UInt8(ascii: "\n")),
              header(in: data) != nil,
              let saved = try? JSONDecoder().decode([SavedTurn].self, from: data[(end + 1)...]) else { return nil }
        return saved.map { $0.turn(in: id) }
    }

    /// Reads all saved chats in the background, newest first.
    public func readAll(_ completion: @escaping ([Contents]) -> Void) {
        queue.async { [self] in
            let chats = entries().compactMap { entry in
                read(entry.id).map { turns in
                    Contents(entry: entry, text: turns.map {
                        [$0.question, AnswerBlock.plainText($0.answer)].joined(separator: "\n")
                    }.joined(separator: "\n"))
                }
            }
            DispatchQueue.main.async { completion(chats) }
        }
    }

    /// Reads the answered questions of all saved chats in the background. Not those about a file or a selection, because
    /// the same words can then mean something else.
    public func readQuestions(_ completion: @escaping (QuestionMemory) -> Void) {
        queue.async { [self] in
            var questions: [AskedQuestion] = []
            for entry in entries() {
                for turn in read(entry.id) ?? [] {
                    let isAnswered = !turn.answer.isEmpty && turn.problem == nil && !turn.wasStopped
                    guard isAnswered, turn.quote == nil, turn.attachments.isEmpty else { continue }
                    questions.append(AskedQuestion(chatID: turn.chatID, text: turn.question, date: turn.date))
                }
            }
            let memory = QuestionMemory(questions)
            DispatchQueue.main.async { completion(memory) }
        }
    }

    public func delete(_ id: UUID) {
        queue.sync { try? FileManager.default.removeItem(at: file(of: id)) }
        onDelete()
    }

    /// Deletes all saved chats, also those that cannot be read.
    public func clear() {
        queue.sync { try? FileManager.default.removeItem(at: folder) }
        onDelete()
    }

    /// Waits until everything is on the disk.
    public func finish() { queue.sync {} }

    private func file(of id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    /// Skips files that are damaged or come from a newer version of Aside. They are not deleted either.
    private func entries() -> [Entry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  let handle = try? FileHandle(forReadingFrom: file),
                  let start = try? handle.read(upToCount: 16_384), let header = header(in: start) else { return nil }
            return Entry(id: id, title: header.title, date: header.date)
        }.sorted { $0.date > $1.date }
    }

    private func header(in data: Data) -> Header? {
        guard let line = data.split(separator: UInt8(ascii: "\n"), maxSplits: 1).first,
              let header = try? JSONDecoder().decode(Header.self, from: line), header.version == Self.version else { return nil }
        return header
    }
}

private struct Header: Codable {
    let version: Int
    let title: String
    let date: Date
}

private struct SavedTurn: Codable {
    let question: String
    let quote: Quote?
    /// Only the names, because files stay in memory. Nil is a pasted image.
    let files: [String?]
    let answer: String
    let wasStopped: Bool
    let hadProblem: Bool
    let date: Date

    init(_ turn: Turn) {
        question = turn.question
        quote = turn.quote
        files = turn.attachments.map(\.name)
        answer = turn.answer
        wasStopped = turn.wasStopped
        hadProblem = turn.problem != nil || (turn.answer.isEmpty && !turn.wasStopped)
        date = turn.date
    }

    func turn(in chatID: UUID) -> Turn {
        // The old problem, such as being offline, is probably gone. What matters is that the answer is not complete.
        let problem = answer.isEmpty ? "This question was not answered." : "The answer may be incomplete."
        return Turn(
            question: question, quote: quote, attachments: files.map(Attachment.init(unavailable:)), answer: answer,
            problem: hadProblem ? .other(problem) : nil, wasStopped: wasStopped, chatID: chatID, date: date
        )
    }
}
