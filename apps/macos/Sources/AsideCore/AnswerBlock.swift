import Foundation

/// A piece of an answer: ordinary text, a code block or a drawing.
public enum AnswerBlock: Equatable {
    case text(String)
    case code(language: String, String)
    /// A whole SVG. It is not complete while it is being written, or if it was cut off.
    case drawing(svg: String, isComplete: Bool)

    /// Splits Markdown on ``` fences. A fence that is still open counts as code,
    /// so code looks right while the answer is being written.
    public static func parse(_ markdown: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var lines: [Substring] = []
        var language: String?

        func finishBlock(isClosed: Bool = false) {
            let content = lines.joined(separator: "\n")
            lines = []
            if let language, isDrawing(content, language: language) {
                blocks.append(.drawing(svg: content, isComplete: isClosed))
            } else if let language {
                blocks.append(.code(language: language, content))
            } else if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.text(content.trimmingCharacters(in: .newlines)))
            }
        }

        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                finishBlock(isClosed: true)
                language = language == nil ? String(trimmed.dropFirst(3)) : nil
            } else {
                lines.append(line)
            }
        }
        finishBlock()
        return blocks
    }

    /// Only a whole SVG can be shown as a picture. A part of one, such as a single path, stays code.
    private static func isDrawing(_ code: String, language: String) -> Bool {
        guard language.lowercased() == "svg" else { return false }
        let start = code.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4)
        return "<svg".hasPrefix(start) || "<?xml".hasPrefix(start)
    }

    /// The SVG, finished or not, if the answer is one drawing and nothing else.
    public static func onlyDrawing(in markdown: String) -> String? {
        let blocks = parse(markdown)
        guard blocks.count == 1, case .drawing(let svg, _) = blocks[0] else { return nil }
        return svg
    }

    /// The answer without Markdown symbols, for reading aloud.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).map {
            switch $0 {
            case .text(let text): String(format(text).characters)
            case .code(_, let code): code
            case .drawing(let svg, _): Drawing.label(of: svg)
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
