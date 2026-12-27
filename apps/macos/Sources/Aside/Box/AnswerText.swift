import AsideCore
import SwiftUI

/// Ordinary text in an answer. It is one `Text`, so all of it can be selected together.
struct AnswerText: View {
    let text: String
    let textSize: Double
    @StateObject var formatter = AnswerFormatter()

    var body: some View {
        Text(formatter.format(text)).font(.system(size: textSize)).lineSpacing(3)
    }
}

/// Formats text while it is being typed. Formatting is slow and only the last line still changes,
/// so the lines before it are formatted once and kept for as long as the text is on screen.
final class AnswerFormatter: ObservableObject {
    private let formatLines: (String) -> AttributedString
    private var finishedLines = ""
    private var formattedLines = AttributedString()

    init(formatLines: @escaping (String) -> AttributedString = AnswerFormatter.formatLines) {
        self.formatLines = formatLines
    }

    func format(_ text: String) -> AttributedString {
        // The text can also be replaced or cut, for example by Stop.
        if !text.utf8.starts(with: finishedLines.utf8) {
            finishedLines = ""
            formattedLines = AttributedString()
        }
        var rest = text[text.utf8.index(text.startIndex, offsetBy: finishedLines.utf8.count)...]
        if let lineEnd = rest.lastIndex(of: "\n") {
            formattedLines += formatLines(String(rest[...lineEnd]))
            finishedLines = String(text[...lineEnd])
            rest = rest[lineEnd...].dropFirst()
        }
        return formattedLines + formatLines(String(rest))
    }

    /// Links are underlined in the text colour, because blue is hard to read on glass.
    static func formatLines(_ text: String) -> AttributedString {
        var result = AnswerBlock.format(text)
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = Color(nsColor: .labelColor)
            result[run.range].underlineStyle = .single
        }
        return result
    }
}
