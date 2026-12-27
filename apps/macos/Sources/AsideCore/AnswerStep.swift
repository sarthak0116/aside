import Foundation

/// One step of a numbered list in an answer.
public struct AnswerStep: Equatable {
    /// Everything in the step, including sub-points and code.
    public let markdown: String
    /// The first paragraph, in Markdown.
    public let text: String
    /// All code in the step.
    public let code: String?

    init(markdown: String) {
        self.markdown = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        var texts: [String] = [], codes: [String] = []
        for block in AnswerBlock.parse(self.markdown) {
            switch block {
            case .text(let text): texts.append(text)
            case .list(let items): texts += items.map(\.text)
            case .quote(let text): texts.append(text)
            case .code(_, let code): codes.append(code)
            // These stay in the chat.
            case .drawing, .math, .table, .rule: break
            }
        }
        code = codes.isEmpty ? nil : codes.joined(separator: "\n")
        let lines = (texts.first ?? "").split(separator: "\n", omittingEmptySubsequences: false)
        let otherLines = lines.dropFirst().prefix { $0.contains(#/\S/#) && !$0.contains(#/^ *([-*+]|\d+[.)]|\#{1,6}) /#) }
        let paragraph = (lines.prefix(1) + otherLines).map { $0.trimmingCharacters(in: .whitespaces) }
        text = texts.isEmpty ? code ?? "" : paragraph.joined(separator: " ")
    }

    /// The longest numbered list in the answer, or nothing if no list has two steps.
    public static func parse(_ answer: String) -> [AnswerStep] {
        var longest: [String] = [], steps: [String] = []
        /// Text after a step that is not indented. It belongs to the step only if the numbers go on after it.
        var textAfter = ""
        var isInterrupted = false
        var isParagraph = false
        var number = 0, listIndent = 0, textIndent = 0
        var fenceIndent: Int?

        for line in answer.split(separator: "\n", omittingEmptySubsequences: false) {
            var indent = line.prefix { $0 == " " }.count
            var content = line.dropFirst(indent)
            var startsStep = false
            // A number that is indented further belongs to a list inside the step.
            if fenceIndent == nil, steps.isEmpty || indent < listIndent + 2,
               let marker = content.prefixMatch(of: #/(\d{1,3})[.)] +/#), let next = Int(marker.1) {
                startsStep = true
                let goesOn = next == number + 1 || !isInterrupted && !(next == 1 && number > 1)
                if !goesOn || indent + 2 <= listIndent {
                    if steps.count > longest.count { longest = steps }
                    steps = []
                } else if !steps.isEmpty {
                    steps[steps.count - 1] += textAfter
                }
                (number, listIndent, textAfter, isInterrupted) = (next, indent, "", false)
                indent += marker.0.count
                textIndent = indent
                content = content[marker.range.upperBound...]
            }

            let isFence = content.hasPrefix("```")
            let isBlank = content.allSatisfy(\.isWhitespace)
            if startsStep || !steps.isEmpty {
                // Markdown also counts the next line of a paragraph as part of the step without an indent.
                if fenceIndent == nil, !startsStep, !isFence, !isBlank, indent < listIndent + 2,
                   !isParagraph || content.hasPrefix("#") { isInterrupted = true }
                let spaces = max(0, indent - (fenceIndent ?? (isFence ? indent : textIndent)))
                let text = String(repeating: " ", count: spaces) + content
                if startsStep {
                    steps.append(text)
                } else if isInterrupted {
                    textAfter += "\n" + text
                } else {
                    steps[steps.count - 1] += "\n" + text
                }
            }
            isParagraph = fenceIndent == nil && !isFence && !isBlank
            if isFence { fenceIndent = fenceIndent == nil ? indent : nil }
        }
        if steps.count > longest.count { longest = steps }
        return longest.count > 1 ? longest.map(AnswerStep.init) : []
    }
}
