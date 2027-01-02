import AppKit
import AsideCore
import SwiftUI

/// Finds words in the chat that is open. Search Chats is for the others.
final class Find: ObservableObject {
    /// Where a match is: a question or a block of an answer, and how far down in it, from 0 to 1.
    struct Match: Equatable {
        let place: String
        let depth: Double
    }

    @Published var text = "" { didSet { if text != oldValue { search(from: 0) } } }
    @Published private(set) var isOpen = false
    @Published private(set) var matches: [Match] = []
    @Published private(set) var index = 0
    /// Goes up each time the field should get the keyboard.
    @Published private(set) var focusCount = 0
    var isFocused = false
    /// Where each question and block is in the chat.
    var frames: [String: CGRect] = [:]
    /// Gets the height in the chat that should be seen.
    var onShow: (CGFloat) -> Void = { _ in }
    /// The input should get the keyboard back.
    var onClose: () -> Void = {}
    /// Gets what VoiceOver should say.
    var onMove: (String) -> Void = { _ in }
    private var turns: [Turn] = []

    var status: String { matches.isEmpty ? "None" : "\(index + 1) of \(matches.count)" }

    func open() {
        isOpen = true
        focusCount += 1
        search(from: index)
    }

    /// Returns false if it was not open.
    @discardableResult
    func close() -> Bool {
        guard isOpen else { return false }
        (isOpen, isFocused) = (false, false)
        text = ""
        onClose()
        return true
    }

    func follow(_ turns: [Turn]) {
        self.turns = turns
        guard isOpen else { return }
        if turns.isEmpty { close() } else { matches = Self.matches(of: text, in: turns) }
        index = min(index, max(0, matches.count - 1))
    }

    func move(by step: Int) {
        guard !matches.isEmpty else { return }
        index = (index + step + matches.count) % matches.count
        show()
        onMove(status)
    }

    private func search(from start: Int) {
        matches = Self.matches(of: text, in: turns)
        index = min(start, max(0, matches.count - 1))
        show()
    }

    private func show() {
        guard matches.indices.contains(index), let frame = frames[matches[index].place] else { return }
        onShow(frame.minY + frame.height * matches[index].depth)
    }

    /// Gets every key in the box first. Returns true if the box must not get it too.
    func handle(_ event: NSEvent) -> Bool {
        guard isOpen, isFocused, event.type == .keyDown, !event.modifierFlags.contains(.command),
              (event.window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53, downArrow: UInt16 = 125, upArrow: UInt16 = 126
        switch event.keyCode {
        case returnKey, enterKey: move(by: event.modifierFlags.contains(.shift) ? -1 : 1)
        case downArrow: move(by: 1)
        case upArrow: move(by: -1)
        case escapeKey: close()
        default: return false
        }
        return true
    }

    static func place(of turn: Turn, block: Int? = nil) -> String { "\(turn.id)-\(block.map(String.init) ?? "question")" }

    static func matches(of word: String, in turns: [Turn]) -> [Match] {
        guard !word.isEmpty else { return [] }
        return turns.flatMap { turn in
            matches(of: word, in: turn.question, at: place(of: turn))
                + AnswerBlock.parse(turn.answer).enumerated().flatMap { matches(of: word, in: text(of: $1), at: place(of: turn, block: $0)) }
        }
    }

    /// shortcut: the depth is a guess from the number of characters, upgrade if a match in a very long block is not in view.
    private static func matches(of word: String, in text: String, at place: String) -> [Match] {
        ranges(of: word, in: AttributedString(text)).map {
            let before = text.isEmpty ? 0 : AttributedString(text).characters[..<$0.lowerBound].count
            return Match(place: place, depth: Double(before) / Double(max(1, text.count)))
        }
    }

    /// Only what is shown as text that can be marked.
    private static func text(of block: AnswerBlock) -> String {
        func plain(_ text: String) -> String { String(AnswerBlock.format(text).characters) }
        return switch block {
        case .text(let text), .quote(let text): plain(text)
        case .list(let items): items.map { plain($0.text) }.joined(separator: "\n")
        case .table(let rows): rows.map { $0.map(plain).joined(separator: "\n") }.joined(separator: "\n")
        case .code(_, let code): code
        default: ""
        }
    }

    private static func ranges(of word: String, in text: AttributedString) -> [Range<AttributedString.Index>] {
        var ranges: [Range<AttributedString.Index>] = [], start = text.startIndex
        while start < text.endIndex, let range = text[start...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
            ranges.append(range)
            start = range.upperBound
        }
        return ranges
    }

    static func mark(_ word: String, in text: AttributedString) -> AttributedString {
        guard !word.isEmpty else { return text }
        var result = text
        for range in ranges(of: word, in: text) { result[range].backgroundColor = Color(nsColor: .systemYellow).opacity(0.45) }
        return result
    }
}

private struct FindKey: EnvironmentKey {
    static let defaultValue: Find? = nil
}

private struct FindTextKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    var find: Find? {
        get { self[FindKey.self] }
        set { self[FindKey.self] = newValue }
    }

    /// The words to mark.
    var findText: String {
        get { self[FindTextKey.self] }
        set { self[FindTextKey.self] = newValue }
    }
}

/// Text with the found words marked. A view of its own, because SwiftUI draws a view that reads the environment again
/// each time its parent changes, and formatting a finished answer again is slow.
struct Marked<Content: View>: View {
    let text: AttributedString
    @ViewBuilder let content: (AttributedString) -> Content
    @Environment(\.findText) private var findText

    var body: some View { content(Find.mark(findText, in: text)) }
}

/// Remembers where this part of the chat is.
struct FindPlace: ViewModifier {
    let id: String
    @Environment(\.find) private var find

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(BoxView.conversationSpace)) }) { find?.frames[id] = $0 }
    }
}

/// Takes the free part of the row above the chat.
struct FindBar: View {
    @ObservedObject var find: Find
    let textSize: Double
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: textSize - 2))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .padding(.trailing, 4)
                .accessibilityHidden(true)
            TextField("Find in This Chat", text: $find.text, prompt: Text("Find in this chat").foregroundStyle(Color(nsColor: .secondaryLabelColor)))
                .textFieldStyle(.plain)
                .font(.system(size: textSize))
                .foregroundStyle(Color(nsColor: .textColor))
                .focused($isFocused)
            if !find.text.isEmpty {
                Text(find.status)
                    .font(.system(size: textSize - 2, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize()
            }
            IconButton(symbol: "chevron.up", label: "Previous", keys: "⇧↩", size: 10) { find.move(by: -1) }
            IconButton(symbol: "chevron.down", label: "Next", keys: "↩", size: 10) { find.move(by: 1) }
            RemoveButton(label: "Close", keys: "esc") { find.close() }
        }
        .onChange(of: find.focusCount, initial: true) { isFocused = true }
        .onChange(of: isFocused) { find.isFocused = $1 }
    }
}
