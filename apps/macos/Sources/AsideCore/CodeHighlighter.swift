/// Finds the parts of code that get a colour. It reads one line at a time and remembers what is still open, so lines
/// that are finished do not have to be read again while an answer is being typed.
public struct CodeHighlighter {
    public enum Kind: Equatable { case keyword, type, string, number, comment }

    public struct Token {
        public let kind: Kind
        public let range: Range<Substring.Index>
    }

    private let language: CodeLanguage
    /// The end of a comment or string that goes on in the next line.
    private var open: (end: String, kind: Kind)?

    /// Returns nil for a language it does not know, because wrong colours are worse than none.
    public init?(language: String) {
        guard let language = CodeLanguage.named(language) else { return nil }
        self.language = language
    }

    /// The coloured parts of the next line, in order.
    public mutating func tokens(in line: Substring) -> [Token] {
        var tokens: [Token] = []
        var index = line.startIndex

        /// Colours everything up to the end mark, or the rest of the line.
        func close(_ end: String, _ kind: Kind, from start: Substring.Index, spansLines: Bool) -> (end: String, kind: Kind)? {
            while index < line.endIndex {
                if line[index...].hasPrefix(end) {
                    index = line.index(index, offsetBy: end.count)
                    tokens.append(Token(kind: kind, range: start..<index))
                    return nil
                }
                let isEscape = kind == .string && line[index] == "\\"
                index = line.index(index, offsetBy: isEscape ? 2 : 1, limitedBy: line.endIndex) ?? line.endIndex
            }
            if start < index { tokens.append(Token(kind: kind, range: start..<index)) }
            return spansLines ? (end, kind) : nil
        }

        if let open { self.open = close(open.end, open.kind, from: index, spansLines: true) }

        while index < line.endIndex {
            let start = index, character = line[index], rest = line[index...]
            let previous = index > line.startIndex ? line[line.index(before: index)] : nil

            func name(from start: Substring.Index) -> Substring { line[start...].prefix { $0.isLetter || $0.isNumber || $0 == "_" } }

            if let comment = language.blockComment, rest.hasPrefix(comment.start) {
                index = line.index(index, offsetBy: comment.start.count)
                open = close(comment.end, .comment, from: start, spansLines: true)
            } else if language.lineComments.contains(where: rest.hasPrefix),
                      // In a shell, $# and a#b are not comments.
                      character != "#" || previous?.isWhitespace != false {
                index = line.endIndex
                tokens.append(Token(kind: .comment, range: start..<index))
            } else if let quote = language.quotes.first(where: { rest.hasPrefix($0.mark) }),
                      // An apostrophe in a word, such as don't, does not start a string.
                      character != "'" || previous?.isLetter != true || language.hasQuotePrefixes {
                index = line.index(index, offsetBy: quote.mark.count)
                open = close(quote.mark, .string, from: start, spansLines: quote.spansLines)
            } else if character.isLetter || character == "_" {
                let word = name(from: index)
                index = word.endIndex
                let isTag = language.isMarkup && (previous == "<" || line[..<start].hasSuffix("</"))
                if isTag || previous != "." && language.keywords.contains(language.ignoresCase ? word.lowercased() : String(word)) {
                    tokens.append(Token(kind: .keyword, range: start..<index))
                } else if language.hasTypes, character.isUppercase, word.contains(where: \.isLowercase) {
                    tokens.append(Token(kind: .type, range: start..<index))
                }
            } else if character.isASCII, character.isNumber, !language.isMarkup {
                // A dot belongs to 1.5 but not to 1...5.
                while index < line.endIndex {
                    let next = line.index(after: index)
                    let isDecimalPoint = line[index] == "." && next < line.endIndex && line[next].isNumber
                    guard line[index].isLetter || line[index].isNumber || line[index] == "_" || isDecimalPoint else { break }
                    index = next
                }
                tokens.append(Token(kind: .number, range: start..<index))
            } else {
                index = line.index(after: index)
                let word = name(from: index)
                let isDirective = language.hasDirectives && character == "#" && line[..<start].allSatisfy(\.isWhitespace)
                let isAttribute = character == "@" && (language.hasTypes || language.isCSS) && previous?.isLetter != true
                let isColor = language.isCSS && character == "#" && [3, 4, 6, 8].contains(word.count) && word.allSatisfy(\.isHexDigit)
                if !word.isEmpty, isDirective || isAttribute || isColor {
                    index = word.endIndex
                    tokens.append(Token(kind: isColor ? .number : .keyword, range: start..<index))
                }
            }
        }
        return tokens
    }
}
