import Foundation

/// A piece of an answer: ordinary text or a code block.
public enum AnswerBlock: Equatable {
    case text(String)
    case code(language: String, String)

    /// Splits Markdown on ``` fences. A fence that is still open counts as code,
    /// so code looks right while the answer is being written.
    public static func parse(_ markdown: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var lines: [Substring] = []
        var language: String?

        func finishBlock() {
            let content = lines.joined(separator: "\n")
            lines = []
            if let language {
                blocks.append(.code(language: language, content))
            } else if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.text(content.trimmingCharacters(in: .newlines)))
            }
        }

        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                finishBlock()
                language = language == nil ? String(trimmed.dropFirst(3)) : nil
            } else {
                lines.append(line)
            }
        }
        finishBlock()
        return blocks
    }

    /// The answer without Markdown symbols, for reading aloud.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).map {
            switch $0 {
            case .text(let text): String(format(text).characters)
            case .code(_, let code): code
            }
        }.joined(separator: "\n")
    }

    /// Formats headings, list bullets and inline Markdown such as bold, code and links.
    public static func format(_ text: String) -> AttributedString {
        var result = AttributedString()
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { result += AttributedString("\n") }
            result += format(line: String(line))
        }
        return result
    }

    private static func format(line: String) -> AttributedString {
        var line = line
        var isHeading = false
        if let heading = line.prefixMatch(of: #/\#{1,6} +/#) {
            line.removeSubrange(heading.range)
            isHeading = true
        } else if let bullet = line.prefixMatch(of: #/( *)[-*+] +/#) {
            line.replaceSubrange(bullet.range, with: "\(bullet.1)•  ")
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var formatted = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
        if isHeading { formatted.inlinePresentationIntent = .stronglyEmphasized }
        return formatted
    }
}
