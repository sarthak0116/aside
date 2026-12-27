import Foundation

public struct ListItem: Equatable {
    /// How many spaces the item is indented by.
    public let indent: Int
    /// A bullet or a number such as "1."
    public let marker: String
    public fileprivate(set) var text: String
}

/// A piece of an answer: ordinary text, a list, a code block, a formula or a drawing.
public enum AnswerBlock: Equatable {
    case text(String)
    case list([ListItem])
    case code(language: String, String)
    /// A LaTeX formula on its own lines.
    case math(String)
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
            } else {
                blocks += splitLists(content)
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

    private static func splitLists(_ content: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var lines: [Substring] = []
        var items: [ListItem] = []

        func finishText() {
            let text = lines.joined(separator: "\n")
            lines = []
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.text(text.trimmingCharacters(in: .newlines)))
            }
        }
        func finishList() {
            if !items.isEmpty { blocks.append(.list(items)) }
            items = []
        }

        for line in Formula.joinLines(content.split(separator: "\n", omittingEmptySubsequences: false)) {
            // An indented formula is part of the list item above it.
            if items.isEmpty || line.first?.isWhitespace != true, let formula = Formula.block(in: [line], at: 0) {
                finishText()
                finishList()
                let latex = formula.latex.trimmingCharacters(in: .whitespaces)
                blocks.append(.math(latex.replacing(Formula.lineSeparator, with: "\n")))
            // The first check is only for speed, because this runs for every line of the answer in every frame.
            } else if line.utf8.first(where: { $0 != 32 && $0 != 9 }).map({ "-*+0123456789".utf8.contains($0) }) == true,
                      let item = line.replacing("\t", with: "    ").wholeMatch(of: #/( *)([-*+]|\d{1,3}[.)]) +(.*)/#) {
                finishText()
                let marker = item.2.first!.isNumber ? String(item.2) : "•"
                items.append(ListItem(indent: item.1.count, marker: marker, text: String(item.3)))
            } else if items.isEmpty {
                lines.append(line)
            } else if line.first?.isWhitespace == true, line.contains(where: { !$0.isWhitespace }) {
                // An indented line still belongs to the item above it.
                items[items.count - 1].text += "\n" + line.trimmingCharacters(in: .whitespaces).replacing(Formula.lineSeparator, with: " ")
            } else if !line.isEmpty {
                finishList()
                lines.append(line)
            }
        }
        finishText()
        finishList()
        return blocks
    }

    /// The answer without Markdown symbols, for reading aloud.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).map {
            switch $0 {
            case .text(let text): String(format(text).characters)
            case .list(let items): items.map { "\($0.marker) \(String(format($0.text).characters))" }.joined(separator: "\n")
            case .code(_, let code): code
            case .math(let latex): latex
            case .drawing(let svg, _): Drawing.label(of: svg)
            }
        }.joined(separator: "\n")
    }

    /// Formats headings and inline Markdown such as bold, code and links.
    public static func format(_ text: String) -> AttributedString {
        var result = AttributedString()
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { result += AttributedString("\n") }
            result += format(line: String(line))
        }
        return result
    }

    private static func format(line: String) -> AttributedString {
        let formulas = Formula.find(in: line[...]).matches
        guard !formulas.isEmpty else { return formatMarkdown(line) }
        // Markdown would read the _ and * in a formula as its own, so a rare character takes its place.
        let placeholder: Character = "\u{E000}"
        var text = "", end = line.startIndex
        for formula in formulas {
            text += line[end..<formula.range.lowerBound].filter { $0 != placeholder } + String(placeholder)
            end = formula.range.upperBound
        }
        text += line[end...].filter { $0 != placeholder }

        let formatted = formatMarkdown(text)
        var result = AttributedString(), position = formatted.startIndex
        for (number, formula) in formulas.enumerated() {
            guard let index = formatted[position...].characters.firstIndex(of: placeholder) else { break }
            result += formatted[position..<index]
            position = formatted.index(afterCharacter: index)
            var source = AttributedString(line[formula.range])
            // Keeps a formula in a heading or bold text part of it.
            source.setAttributes(formatted[index..<position].runs.first?.attributes ?? AttributeContainer())
            source[FormulaAttribute.self] = Formula(latex: formula.latex, isDisplay: formula.isDisplay, number: number)
            result += source
        }
        return result + formatted[position...]
    }

    private static func formatMarkdown(_ line: String) -> AttributedString {
        var line = line
        var isHeading = false
        if let heading = line.prefixMatch(of: #/\#{1,6} +/#) {
            line.removeSubrange(heading.range)
            isHeading = true
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var formatted = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
        if isHeading { formatted.inlinePresentationIntent = .stronglyEmphasized }
        return formatted
    }
}
