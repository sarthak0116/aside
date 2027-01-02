import AppKit
import AsideCore
import SwiftUI

/// The code in a code block, in colour if its language is known. A view of its own, so SwiftUI does not draw finished
/// code again while the rest of the answer is typed.
struct CodeText: View {
    let language: String
    let code: String
    let textSize: Double
    @StateObject private var formatter = CodeFormatter()

    var body: some View {
        Marked(text: formatter.format(code, language: language)) {
            Text($0)
                .font(.system(size: textSize - 1, design: .monospaced))
                .lineSpacing(3)
        }
    }
}

/// Colours code while it is being typed. Finished lines are coloured once, like in `AnswerFormatter`.
final class CodeFormatter: ObservableObject {
    private var language: String?
    private var highlighter: CodeHighlighter?
    private var finishedLines = ""
    private var formattedLines = AttributedString()

    func format(_ code: String, language: String) -> AttributedString {
        // The code can also be replaced or cut, for example by Stop.
        if language != self.language || !code.utf8.starts(with: finishedLines.utf8) {
            self.language = language
            highlighter = CodeHighlighter(language: language)
            finishedLines = ""
            formattedLines = AttributedString()
        }
        guard highlighter != nil else { return AttributedString(code) }
        var rest = code[code.utf8.index(code.startIndex, offsetBy: finishedLines.utf8.count)...]
        while let lineEnd = rest.firstIndex(where: \.isNewline) {
            formattedLines += Self.format(rest[..<lineEnd], with: &highlighter) + AttributedString("\n")
            rest = rest[lineEnd...].dropFirst()
        }
        finishedLines = String(code[..<rest.startIndex])
        // The last line can still change, so what it leaves open is not kept.
        var copy = highlighter
        return formattedLines + Self.format(rest, with: &copy)
    }

    private static func format(_ line: Substring, with highlighter: inout CodeHighlighter?) -> AttributedString {
        var result = AttributedString()
        var end = line.startIndex
        for token in highlighter?.tokens(in: line) ?? [] {
            result += AttributedString(line[end..<token.range.lowerBound])
            var part = AttributedString(line[token.range])
            part.foregroundColor = Color(nsColor: color(of: token.kind))
            result += part
            end = token.range.upperBound
        }
        return result + AttributedString(line[end...])
    }

    /// Close to the colours in Xcode, but with more contrast, because the glass is never fully white or black.
    static func color(of kind: CodeHighlighter.Kind) -> NSColor {
        switch kind {
        case .keyword: keyword
        case .type: type
        case .string: string
        case .number: number
        case .comment: comment
        }
    }

    private static let keyword = dynamic(light: 0x8A1A80, dark: 0xFF85B8)
    private static let type = dynamic(light: 0x0A4870, dark: 0x78DCF5)
    private static let string = dynamic(light: 0xA81410, dark: 0xFF9486)
    private static let number = dynamic(light: 0x1C00B8, dark: 0xDCCB80)
    private static let comment = dynamic(light: 0x46525D, dark: 0xAAB6C2)

    private static func dynamic(light: Int, dark: Int) -> NSColor {
        func color(_ hex: Int) -> NSColor {
            func part(_ shift: Int) -> CGFloat { CGFloat(hex >> shift & 0xFF) / 255 }
            return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
        }
        let (light, dark) = (color(light), color(dark))
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}
