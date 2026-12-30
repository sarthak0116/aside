import Foundation

/// A LaTeX formula in an answer. `format` marks the characters of its source with this,
/// so copying and VoiceOver use the source and only the box draws it.
public struct Formula: Hashable, Sendable {
    public let latex: String
    /// Written as $$…$$ or \[…\], which makes sums and fractions larger.
    public let isDisplay: Bool
    /// Tells two equal formulas next to each other apart.
    let number: Int

    public init(latex: String, isDisplay: Bool, number: Int = 0) {
        self.latex = latex
        self.isDisplay = isDisplay
        self.number = number
    }
}

public enum FormulaAttribute: AttributedStringKey {
    public typealias Value = Formula
    public static let name = "aside.formula"
}

extension Formula {
    struct Match {
        let range: Range<String.Index>
        let latex: String
        let isDisplay: Bool
    }

    /// The formulas inside one line, and where one starts that is not finished yet.
    static func find(in line: Substring) -> (matches: [Match], openStart: String.Index?) {
        let bytes = line.utf8
        let dollar = UInt8(ascii: "$"), backslash = UInt8(ascii: "\\"), backtick = UInt8(ascii: "`")
        guard bytes.contains(where: { $0 == dollar || $0 == backslash }) else { return ([], nil) }
        var matches: [Match] = []
        var openStart: String.Index?
        /// Delimiters that do not occur again, so that a line full of them is not searched each time.
        var missing: Set<String> = []
        var index = bytes.startIndex

        func matchEnd(_ delimiter: String, from start: String.Index) -> String.Index? {
            if missing.contains(delimiter) { return nil }
            let end = closing(delimiter, in: line, from: start)
            if end == nil { missing.insert(delimiter) }
            return end
        }

        while index < bytes.endIndex {
            let next = bytes.index(after: index)
            let following = next < bytes.endIndex ? bytes[next] : nil
            switch bytes[index] {
            case backtick:
                // Code can contain dollar signs and backslashes.
                // Counted in bytes, because with an accent after it, a backtick is another character.
                let ticks = line[index..<(bytes[index...].firstIndex { $0 != backtick } ?? bytes.endIndex)]
                index = ticks.endIndex
                if !missing.contains(String(ticks)) {
                    if let end = line[index...].firstRange(of: ticks) {
                        index = end.upperBound
                    } else {
                        missing.insert(String(ticks))
                    }
                }
                continue
            case backslash where following == UInt8(ascii: "(") || following == UInt8(ascii: "["):
                let start = bytes.index(after: next), isDisplay = following == UInt8(ascii: "[")
                if let end = matchEnd(isDisplay ? "\\]" : "\\)", from: start) {
                    let range = index..<bytes.index(end, offsetBy: 2)
                    matches.append(Match(range: range, latex: String(line[start..<end]), isDisplay: isDisplay))
                    index = range.upperBound
                    continue
                }
                openStart = openStart ?? index
            case backslash:
                // Skips the next character, because \$ is a dollar sign. It may still arrive.
                if following == nil { openStart = openStart ?? index } else { index = next }
            case dollar where following == dollar:
                let start = bytes.index(after: next)
                if let end = matchEnd("$$", from: start) {
                    let range = index..<bytes.index(end, offsetBy: 2)
                    matches.append(Match(range: range, latex: String(line[start..<end]), isDisplay: true))
                    index = range.upperBound
                    continue
                }
                openStart = openStart ?? index
                index = next
            case dollar:
                let isAfterWord = index > bytes.startIndex && line[..<index].last.map { $0.isLetter || $0.isNumber } == true
                if following == nil, !isAfterWord { openStart = openStart ?? index }
                guard let following, following != UInt8(ascii: " "), !isAfterWord else { break }
                if let end = dollarEnd(in: line, from: next) {
                    matches.append(Match(range: index..<bytes.index(after: end), latex: String(line[next..<end]), isDisplay: false))
                    index = bytes.index(after: end)
                    continue
                }
                // A price must not wait for the rest of the line.
                if openStart == nil, !readsLikePrice(line[next...]), !readsLikeWords(line[next...]) { openStart = openStart ?? index }
            default: break
            }
            index = bytes.index(after: index)
        }
        if let start = openStart, let last = matches.last, last.range.upperBound > start { openStart = nil }
        return (matches, openStart)
    }

    /// The end of a formula that starts and ends with one dollar sign. Prices such as "$5 and $10" are not formulas.
    private static func dollarEnd(in line: Substring, from start: String.Index) -> String.Index? {
        guard let end = closing("$", in: line, from: start, limit: 500), end > start else { return nil }
        let after = line.utf8.index(after: end)
        if line[..<end].last?.isWhitespace == true || after < line.endIndex && line[after].isNumber { return nil }
        return readsLikeWords(line[start..<end]) ? nil : end
    }

    /// A number, unless something follows that only a formula has, as in "5x" or "2^n".
    private static func readsLikePrice(_ text: Substring) -> Bool {
        text.first?.isNumber == true && text.prefixMatch(of: #/[0-9.,]+( ?[\\^_=+*]|[ac-jln-z]([^a-z]|$))/#) == nil
    }

    private static func readsLikeWords(_ text: Substring) -> Bool {
        if text.utf8.contains(UInt8(ascii: "\\")) { return false }
        // The first part is the end of a word or a variable.
        let words: [Substring.UTF8View] = text.prefix(500).utf8.split { " ,.".utf8.contains($0) }
        return words.dropFirst().dropLast()
            .contains { $0.count > 1 && $0.allSatisfy { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) } }
    }

    private static func closing(_ delimiter: String, in text: Substring, from start: String.Index, limit: Int = .max) -> String.Index? {
        let bytes = text.utf8, wanted = Array(delimiter.utf8), backslash = UInt8(ascii: "\\")
        var index = start, count = 0
        while index < bytes.endIndex, count < limit {
            let next = bytes.index(after: index)
            let isMatch = bytes[index] == wanted[0] && (wanted.count == 1 || next < bytes.endIndex && bytes[next] == wanted[1])
            if isMatch { return index }
            index = next
            if bytes[bytes.index(before: next)] == backslash, next < bytes.endIndex { index = bytes.index(after: next) }
            count += 1
        }
        return nil
    }

    /// A formula that has one or more lines to itself.
    struct Block {
        /// Text on the first line, before the formula.
        let before: Substring
        let latex: String
        let lastLine: Int
        /// Text on the last line, after the formula.
        let after: Substring
    }

    /// The formula that starts in this line, or nil. A blank line ends every formula, so a lost delimiter
    /// does not swallow the rest of the answer.
    static func block(in lines: [Substring], at first: Int) -> Block? {
        let line = lines[first]
        guard line.utf8.contains(where: { $0 == UInt8(ascii: "$") || $0 == UInt8(ascii: "\\") }) else { return nil }
        let found = find(in: line)
        guard let start = found.openStart, let delimiter = displayDelimiter(at: start, in: line) else {
            guard found.matches.count == 1, let match = found.matches.first, match.isDisplay,
                  line[..<match.range.lowerBound].allSatisfy(\.isWhitespace),
                  let end = punctuation(line[match.range.upperBound...]) else { return nil }
            return Block(before: "", latex: match.latex + end, lastLine: first, after: "")
        }
        var latex = [line[line.utf8.index(start, offsetBy: 2)...]]
        for index in lines.indices.dropFirst(first + 1) {
            let next = lines[index]
            if next.allSatisfy(\.isWhitespace) { return nil }
            if let end = closing(delimiter, in: next, from: next.startIndex) {
                latex.append(next[..<end])
                let after = next[next.utf8.index(end, offsetBy: 2)...], mark = punctuation(after)
                return Block(
                    before: line[..<start], latex: latex.joined(separator: "\n") + (mark ?? ""),
                    lastLine: index, after: mark == nil ? after : after[after.endIndex...]
                )
            }
            latex.append(next)
        }
        return nil
    }

    /// Stands for the line breaks in a formula while it is on a single line.
    static let lineSeparator = "\u{2028}"

    /// Puts every formula that has its own lines on a single line, and the text around it on others.
    static func joinLines(_ lines: [Substring]) -> [Substring] {
        var joined: [Substring] = [], index = 0
        while index < lines.count {
            if let block = block(in: lines, at: index), block.lastLine > index {
                let indent = lines[index].prefix(while: \.isWhitespace)
                let hasText = !block.before.allSatisfy(\.isWhitespace)
                if hasText { joined.append(block.before) }
                // Two more spaces keep it in the list item that the text before it may be.
                let latex = block.latex.trimmingCharacters(in: .whitespacesAndNewlines).replacing("\n", with: lineSeparator)
                joined.append(indent + (hasText ? "  " : "") + "$$" + latex + "$$")
                if !block.after.isEmpty { joined.append(block.after) }
                index = block.lastLine
            } else {
                joined.append(lines[index])
            }
            index += 1
        }
        return joined
    }

    /// The rest of a line, if it is at most a full stop or comma. That belongs to the formula.
    private static func punctuation(_ rest: Substring) -> String? {
        let mark = rest.filter { !$0.isWhitespace }
        return ["", ".", ","].contains(mark) ? mark : nil
    }

    private static func displayDelimiter(at start: String.Index, in line: Substring) -> String? {
        line[start...].hasPrefix("$$") ? "$$" : line[start...].hasPrefix("\\[") ? "\\]" : nil
    }

    /// Where the formulas are, counted in characters, so that the typewriter shows each one whole.
    /// While the answer is being written, `openStart` is where a formula starts that has not arrived completely.
    public static func ranges(in markdown: String) -> (formulas: [Range<Int>], openStart: Int?) {
        guard markdown.utf8.contains(where: { $0 == UInt8(ascii: "$") || $0 == UInt8(ascii: "\\") }) else { return ([], nil) }
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
        var starts = [0]
        for line in lines { starts.append(starts.last! + line.count + 1) }
        /// Counts on from the last position, because a line can have many formulas.
        var counted = (line: 0, index: markdown.startIndex, count: 0)
        func offset(_ index: String.Index, in line: Int) -> Int {
            if line != counted.line || index < counted.index { counted = (line, lines[line].startIndex, starts[line]) }
            counted = (line, index, counted.count + markdown.distance(from: counted.index, to: index))
            return counted.count
        }

        var formulas: [Range<Int>] = []
        var openStart: Int?
        var isCode = false
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.drop(while: \.isWhitespace).hasPrefix("```") {
                isCode.toggle()
            } else if !isCode {
                let found = find(in: line)
                formulas += found.matches.map { offset($0.range.lowerBound, in: index)..<offset($0.range.upperBound, in: index) }
                if let block = block(in: lines, at: index), block.lastLine > index, let start = found.openStart {
                    formulas.append(offset(start, in: index)..<offset(block.after.startIndex, in: block.lastLine))
                    // The rest of the last line can hold another formula, but that is too rare to look for.
                    index = block.lastLine
                } else if let start = found.openStart {
                    let isLastLine = index == lines.count - 1
                    let isOpenBlock = displayDelimiter(at: start, in: line) != nil
                        && !lines[(index + 1)...].dropLast().contains { $0.allSatisfy(\.isWhitespace) }
                    if isLastLine || isOpenBlock {
                        openStart = offset(start, in: index)
                        break
                    }
                }
            }
            index += 1
        }
        return (formulas, openStart)
    }
}
