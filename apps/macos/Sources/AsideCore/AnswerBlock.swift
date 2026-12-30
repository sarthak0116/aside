import Foundation

public struct ListItem: Equatable {
    /// How many spaces the item is indented by.
    public let indent: Int
    /// A bullet or a number such as "1."
    public let marker: String
    public fileprivate(set) var text: String
}

/// A piece of an answer, such as ordinary text, a list or a code block.
public enum AnswerBlock: Equatable {
    case text(String)
    case list([ListItem])
    /// The first row is the header.
    case table([[String]])
    case quote(String)
    /// A line between two parts of an answer.
    case rule
    case code(language: String, String)
    /// A LaTeX formula on its own lines.
    case math(String)
    /// A whole SVG. It is not complete while it is being written, or if it was cut off.
    case drawing(svg: String, isComplete: Bool)
    /// The JSON of a `Panel`.
    case panel(json: String, isComplete: Bool)
    /// A new version of the text the user selected. It is plain text, not Markdown.
    case rewrite(String, isComplete: Bool)

    /// Splits Markdown on ``` fences. A fence that is still open counts as code,
    /// so code looks right while the answer is being written.
    public static func parse(_ markdown: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var lines: [Substring] = []
        var language: String?
        /// Code inside a list item is indented like the item, and so is the text after it. That is not part of them.
        var fenceIndent = 0
        /// How many backticks end a rewrite, which can have code blocks of its own.
        var rewriteFence: Int?

        func finishBlock(isClosed: Bool = false) {
            let content = lines.joined(separator: "\n")
            lines = []
            if let language, isDrawing(content, language: language) {
                blocks.append(.drawing(svg: content, isComplete: isClosed))
            } else if language?.lowercased() == "panel" {
                blocks.append(.panel(json: content, isComplete: isClosed))
            } else if language?.lowercased() == "rewrite" {
                blocks.append(.rewrite(content.trimmingCharacters(in: .whitespacesAndNewlines), isComplete: isClosed))
            } else if let language {
                blocks.append(.code(language: language, content))
            } else {
                blocks += splitLists(content)
            }
        }

        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let fence = trimmed.prefix { $0 == "`" }.count
            if fence >= 3, rewriteFence.map({ fence >= $0 && fence == trimmed.count }) ?? true {
                finishBlock(isClosed: true)
                // With one more fence, it is not certain that the rewrite before it ended where it should.
                blocks = blocks.map { if case .rewrite(let text, _) = $0, rewriteFence == nil { .rewrite(text, isComplete: false) } else { $0 } }
                language = language == nil ? String(trimmed.dropFirst(fence)) : nil
                rewriteFence = language?.lowercased() == "rewrite" ? fence : nil
                fenceIndent = line.prefix { $0 == " " }.count
            } else {
                let indent = line.prefix { $0 == " " }.count
                // The list item has ended.
                if language == nil, indent < fenceIndent, !trimmed.isEmpty { fenceIndent = 0 }
                lines.append(line.dropFirst(min(fenceIndent, indent)))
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

    /// The last rewrite in an answer, and which block it is.
    public static func rewrite(in markdown: String) -> (index: Int, text: String, isComplete: Bool)? {
        for case (let index, .rewrite(let text, let isComplete)) in parse(markdown).enumerated().reversed() {
            return (index, text, isComplete)
        }
        return nil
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

        let allLines = Formula.joinLines(content.split(separator: "\n", omittingEmptySubsequences: false))
        var isInTable = false
        for (index, line) in allLines.enumerated() {
            // Only for speed, because this runs for every line of the answer in every frame.
            let first = line.utf8.first { $0 != 32 && $0 != 9 }.map { Character(UnicodeScalar($0)) }
            if first == "|", isInTable || startsTable(allLines[index...]) {
                if isInTable, case .table(let rows) = blocks.last {
                    if rows.count > 1 || !isTableDivider(line) { blocks[blocks.count - 1] = .table(rows + [cells(of: line)]) }
                } else {
                    finishText()
                    finishList()
                    blocks.append(.table([cells(of: line)]))
                    isInTable = true
                }
                continue
            }
            isInTable = false
            if first == "-" || first == "*" || first == "_", line.wholeMatch(of: #/ {0,3}([-*_])( *\1){2,} */#) != nil {
                finishText()
                finishList()
                blocks.append(.rule)
                continue
            }
            if first == ">", let quote = line.wholeMatch(of: #/ {0,3}> ?(.*)/#) {
                // Still the same quote if nothing came after it.
                if lines.isEmpty, items.isEmpty, case .quote(let text) = blocks.last {
                    blocks[blocks.count - 1] = .quote(text + "\n" + quote.1)
                } else {
                    finishText()
                    finishList()
                    blocks.append(.quote(String(quote.1)))
                }
                continue
            }
            // An indented formula is part of the list item above it.
            if items.isEmpty || line.first?.isWhitespace != true, let formula = Formula.block(in: [line], at: 0) {
                finishText()
                finishList()
                let latex = formula.latex.trimmingCharacters(in: .whitespaces)
                blocks.append(.math(latex.replacing(Formula.lineSeparator, with: "\n")))
            } else if let first, "-*+0123456789".contains(first),
                      let item = line.replacing("\t", with: "    ").wholeMatch(of: #/( *)([-*+]|\d{1,3}[.)]) +(.*)/#) {
                finishText()
                let marker = item.2.first!.isNumber ? String(item.2) : "•"
                // Numbers right after bullets are another list.
                if let first = items.first, first.indent == item.1.count, (first.marker == "•") != (marker == "•") { finishList() }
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

    /// A divider follows the first row. Until that has arrived, a row at the end of the answer counts too,
    /// so a table does not start as raw text.
    private static func startsTable(_ lines: ArraySlice<Substring>) -> Bool {
        guard let first = lines.first, let next = lines.dropFirst().first else { return lines.first?.hasPrefix("| ") == true }
        return next.isEmpty ? lines.count == 2 && first.hasPrefix("| ") : isTableDivider(next)
    }

    private static func isTableDivider(_ line: Substring) -> Bool {
        line.contains("|") && line.allSatisfy { "|-: ".contains($0) }
    }

    private static func cells(of row: Substring) -> [String] {
        // \| is a normal character in a cell.
        let bar: Character = "\u{E001}"
        var row = row.trimmingCharacters(in: .whitespaces).replacing("\\|", with: String(bar)).dropFirst()
        if row.last == "|" { row.removeLast() }
        return row.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).replacing(String(bar), with: "|")
        }
    }

    /// The answer without Markdown symbols, for reading aloud.
    public static func plainText(_ markdown: String) -> String {
        parse(markdown).compactMap {
            switch $0 {
            case .text(let text): String(format(text).characters)
            case .list(let items): items.map { "\($0.marker) \(String(format($0.text).characters))" }.joined(separator: "\n")
            case .table(let rows): rows.map { $0.map { String(format($0).characters) }.joined(separator: ", ") }.joined(separator: "\n")
            case .quote(let text): String(format(text).characters)
            case .rule: nil
            case .code(_, let code): code
            case .math(let latex): latex
            case .drawing(let svg, _): Drawing.label(of: svg)
            case .panel(let json, _): Panel(json: json)?.plainText
            case .rewrite(let text, _): text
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
