import AppKit
import AsideCore

/// An answer for other apps, without Markdown symbols.
struct CopiedAnswer {
    /// Links are followed by their address, which plain text would lose.
    let plain: String
    /// Has no text colour, so it is readable in both dark and light apps.
    let rtf: Data?

    init(_ markdown: String) {
        var plainBlocks: [String] = []
        let rich = NSMutableAttributedString()
        func add(_ formatted: AttributedString) {
            plainBlocks.append(Self.plain(formatted))
            for run in formatted.runs {
                rich.append(NSAttributedString(
                    string: String(formatted[run.range].characters),
                    attributes: Self.attributes(intent: run.inlinePresentationIntent ?? [], link: run.link)
                ))
            }
        }
        for block in AnswerBlock.parse(markdown) {
            if block == .rule { continue }
            if rich.length > 0 { rich.append(NSAttributedString(string: "\n\n", attributes: [.font: Self.font()])) }
            switch block {
            case .text(let text): add(AnswerBlock.format(text))
            case .list(let items):
                var lines = AttributedString()
                for (index, item) in items.enumerated() {
                    lines += AttributedString((index > 0 ? "\n" : "") + String(repeating: " ", count: item.indent) + item.marker + " ")
                    lines += AnswerBlock.format(item.text)
                }
                add(lines)
            case .table(let rows):
                var lines = AttributedString()
                for (index, row) in rows.enumerated() {
                    if index > 0 { lines += AttributedString("\n") }
                    for (column, cell) in row.enumerated() {
                        // Spreadsheets put each part between tabs in its own cell.
                        if column > 0 { lines += AttributedString("\t") }
                        lines += AnswerBlock.format(cell)
                    }
                }
                add(lines)
            case .quote(let text): add(AnswerBlock.format(text))
            case .rule: break
            case .code(_, let code):
                plainBlocks.append(code)
                rich.append(NSAttributedString(string: code, attributes: Self.attributes(intent: .code, link: nil)))
            case .math(let latex): add(AttributedString("$$\(latex)$$"))
            case .panel(let json, _): add(AttributedString(Panel(json: json)?.plainText ?? ""))
            case .rewrite(let text, _): add(AttributedString(text))
            case .drawing(let svg, _):
                plainBlocks.append(Drawing.label(of: svg))
                rich.append(NSAttributedString(string: Drawing.label(of: svg), attributes: [.font: Self.font()]))
            }
        }
        plain = plainBlocks.joined(separator: "\n\n")
        rtf = rich.rtf(from: NSRange(location: 0, length: rich.length))
    }

    private static func plain(_ text: AttributedString) -> String {
        text.runs[\.link].map { link, range in
            let part = String(text[range].characters)
            guard let address = link?.absoluteString, address != part else { return part }
            return "\(part) (\(address))"
        }.joined()
    }

    private static func attributes(intent: InlinePresentationIntent, link: URL?) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.font: font(intent)]
        if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        attributes[.link] = link
        return attributes
    }

    /// Fonts every Mac has. The system font has no usable name in other apps.
    private static func font(_ intent: InlinePresentationIntent = []) -> NSFont {
        var traits: NSFontDescriptor.SymbolicTraits = []
        if intent.contains(.stronglyEmphasized) { traits.insert(.bold) }
        if intent.contains(.emphasized) { traits.insert(.italic) }
        let name = intent.contains(.code) ? "Menlo" : "Helvetica"
        let descriptor = NSFontDescriptor(name: name, size: 12).withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: 12) ?? .systemFont(ofSize: 12)
    }
}
