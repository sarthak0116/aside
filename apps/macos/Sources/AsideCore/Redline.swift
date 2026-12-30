import Foundation

/// What is different between two versions of a text. The user can take back each change.
public struct Redline: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case same(String)
        /// One of the two texts can be empty.
        case change(id: Int, old: String, new: String)
    }

    public private(set) var parts: [Part] = []
    public private(set) var changeCount = 0
    /// True if the texts have so little in common that marks would only be in the way, for example in a translation.
    public let isTooDifferent: Bool

    /// Takes up to a second for long texts that have little in common.
    public init(from old: String, to new: String) {
        // Claude writes ordinary line breaks.
        let new = old.contains("\r\n") && !new.contains("\r\n") ? new.replacing("\n", with: "\r\n") : new
        let (oldWords, newWords) = (Self.words(of: old), Self.words(of: new))
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in newWords.difference(from: oldWords) {
            switch change {
            case .remove(let index, _, _): removed.insert(index)
            case .insert(let index, _, _): inserted.insert(index)
            }
        }

        var pieces: [Piece] = []
        var (from, to) = (0, 0)
        while from < oldWords.count || to < newWords.count {
            var piece = Piece()
            while removed.contains(from) { piece.old += oldWords[from]; from += 1 }
            while inserted.contains(to) { piece.new += newWords[to]; to += 1 }
            while from < oldWords.count, !removed.contains(from), !inserted.contains(to) {
                piece.after += oldWords[from]
                from += 1
                to += 1
            }
            // Many small marks next to each other cannot be read, so changes with little between them become one.
            // Each line keeps its own.
            if let last = pieces.last, last.size > 0, last.after.count <= min(last.size, piece.size), !last.after.contains(where: \.isNewline) {
                pieces[pieces.count - 1] = Piece(old: last.old + last.after + piece.old, new: last.new + last.after + piece.new, after: piece.after)
            } else {
                pieces.append(piece)
            }
        }
        isTooDifferent = pieces.contains { $0.size > 0 } && pieces.reduce(0) { $0 + $1.after.count } * 4 < max(old.count, new.count)
        // A space that both begin with has not changed.
        for index in pieces.indices.dropFirst() {
            let space = pieces[index].old.commonPrefix(with: pieces[index].new, options: .literal).prefix { $0 == " " }
            pieces[index - 1].after += space
            pieces[index].old.removeFirst(space.count)
            pieces[index].new.removeFirst(space.count)
        }
        for piece in pieces {
            if piece.size > 0 {
                parts.append(.change(id: changeCount, old: piece.old, new: piece.new))
                changeCount += 1
            }
            if !piece.after.isEmpty { parts.append(.same(piece.after)) }
        }
    }

    /// The new text, with the old one in the places of these changes.
    public func text(without takenBack: Set<Int>) -> String {
        parts.map {
            switch $0 {
            case .same(let text): text
            case .change(let id, let old, let new): takenBack.contains(id) ? old : new
            }
        }.joined()
    }

    /// A change and the text up to the next one.
    private struct Piece {
        var old = "", new = "", after = ""
        var size: Int { max(old.count, new.count) }
    }

    /// Words as macOS finds them, because not every language has spaces. Everything between them is split into characters.
    private static func words(of text: String) -> [String] {
        var words: [String] = []
        var end = text.startIndex
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            words += text[end..<range.lowerBound].map { String($0) }
            words.append(String(text[range]))
            end = range.upperBound
        }
        return words + text[end...].map { String($0) }
    }
}
