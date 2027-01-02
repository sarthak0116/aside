import AsideCore
import SwiftUI

/// Ordinary text or a list item in an answer. It is one `Text`, so all of it can be selected together.
struct AnswerText: View {
    let text: String
    let textSize: Double
    /// The most room a formula in a sentence can take.
    let formulaWidth: Double
    @StateObject var formatter = AnswerFormatter()

    var body: some View {
        Marked(text: formatter.format(text, textSize: textSize)) {
            Text($0, textSize: textSize, maximumWidth: formulaWidth)
                .font(.system(size: textSize))
                .lineSpacing(3)
        }
    }
}

/// Formats text while it is being typed. Formatting is slow and only the last line still changes,
/// so the lines before it are formatted once and kept for as long as the text is on screen.
final class AnswerFormatter: ObservableObject {
    private let formatLines: (String, Double) -> AttributedString
    private var textSize = 0.0
    private var finishedLines = ""
    private var formattedLines = AttributedString()

    init(formatLines: @escaping (String, Double) -> AttributedString = AnswerFormatter.formatLines) {
        self.formatLines = formatLines
    }

    func format(_ text: String, textSize: Double) -> AttributedString {
        // The text can also be replaced or cut, for example by Stop.
        if textSize != self.textSize || !text.utf8.starts(with: finishedLines.utf8) {
            self.textSize = textSize
            finishedLines = ""
            formattedLines = AttributedString()
        }
        var rest = text[text.utf8.index(text.startIndex, offsetBy: finishedLines.utf8.count)...]
        if let lineEnd = rest.lastIndex(of: "\n") {
            formattedLines += formatLines(String(rest[...lineEnd]), textSize)
            finishedLines = String(text[...lineEnd])
            rest = rest[lineEnd...].dropFirst()
        }
        return formattedLines + formatLines(String(rest), textSize)
    }

    /// Links are underlined in the text colour, because blue is hard to read on glass.
    static func formatLines(_ text: String, textSize: Double) -> AttributedString {
        // The empty line between paragraphs is only a gap, so it is less tall than a line of text.
        var gap = AttributedString("\n")
        gap.font = .system(size: textSize * 0.4)
        var result = AttributedString()
        var previous: Substring?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if let previous { result += previous.isEmpty ? gap : AttributedString("\n") }
            var formatted = AnswerBlock.format(String(line))
            if let level = line.prefixMatch(of: #/(\#{1,6}) +/#)?.1.count {
                formatted.font = .system(size: textSize + max(1, 6 - 2 * Double(level)), weight: .semibold)
            }
            result += formatted
            previous = line
        }
        // The same tint as code blocks. In a heading, code keeps the size of the heading.
        for run in result.runs where run.font == nil && run.inlinePresentationIntent?.contains(.code) == true {
            let isBold = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
            result[run.range].font = .system(size: textSize - 1, weight: isBold ? .bold : .regular, design: .monospaced)
            result[run.range].backgroundColor = Color(nsColor: .labelColor).opacity(0.08)
        }
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = Color(nsColor: .textColor)
            result[run.range].underlineStyle = .single
        }
        return result
    }
}
