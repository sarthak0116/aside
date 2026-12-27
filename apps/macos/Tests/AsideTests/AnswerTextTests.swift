import AppKit
import AsideCore
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct AnswerTextTests {
    private static let answer = """
    # Steps

    - **one** and `code` with a [link](https://example.com)
      * two\r
    3. **bold that
    goes on** é 👩‍👩‍👧 ~~gone~~

    ```swift
    let a = 1

    ```

    \u{20}
    Last [site](https://example.com/a) line
    """

    @Test func looksTheSameAtEveryLength() {
        var formatters: [Int: AnswerFormatter] = [:]
        for length in 0...Self.answer.count {
            for (index, block) in AnswerBlock.parse(String(Self.answer.prefix(length))).enumerated() {
                let text: String
                switch block {
                case .text(let content): text = content
                case .list(let items): text = items.last!.text
                default: continue
                }
                let formatter = formatters[index] ?? AnswerFormatter()
                formatters[index] = formatter
                #expect(formatter.format(text, textSize: 13) == AnswerFormatter.formatLines(text, textSize: 13))
            }
        }
    }

    @Test func followsTextThatIsCutOrReplaced() {
        let formatter = AnswerFormatter()
        for text in ["one\n**two**\nthree", "one\n**tw", "one", "", "**new**\ntext", "**old**\ntext"] {
            #expect(formatter.format(text, textSize: 13) == AnswerFormatter.formatLines(text, textSize: 13))
        }
    }

    @Test func followsTheTextSizeAndNarrowsOnlyGaps() {
        let formatter = AnswerFormatter(), text = "one\n\ntwo\nthree"
        for size in [13.0, 18] {
            let formatted = formatter.format(text, textSize: size)
            #expect(formatted == AnswerFormatter.formatLines(text, textSize: size))
            let gaps = formatted.runs.filter { $0.font != nil }.map { String(formatted[$0.range].characters) }
            #expect(gaps == ["\n"])
        }
    }

    @Test func formatsFinishedLinesOnce() {
        var formatted: [String] = []
        let formatter = AnswerFormatter {
            formatted.append($0)
            return AnswerFormatter.formatLines($0, textSize: $1)
        }
        for text in ["one", "one\ntw", "one\ntwo", "one\ntwo\nthree"] { _ = formatter.format(text, textSize: 13) }
        #expect(formatted == ["one", "one\n", "tw", "two", "two\n", "three"])
    }

    @Test func doesNotFormatFinishedAnswersAgain() {
        let ticker = Ticker()
        let view = NSHostingView(rootView: Conversation(ticker: ticker))
        view.layoutSubtreeIfNeeded()
        #expect(Conversation.formatted.contains("finished"))
        Conversation.formatted = []
        for count in 1...3 {
            ticker.count = count
            view.layoutSubtreeIfNeeded()
        }
        #expect(Conversation.formatted.contains("typed 3"))
        #expect(!Conversation.formatted.contains("finished"))
    }
}

private final class Ticker: ObservableObject {
    @Published var count = 0
}

private struct Conversation: View {
    /// Static, because SwiftUI updates a view again when its closure captures something.
    static var formatted: [String] = []
    @ObservedObject var ticker: Ticker

    var body: some View {
        AnswerText(text: "finished", textSize: 13, formulaWidth: 400, formatter: Self.makeFormatter())
        AnswerText(text: "typed \(ticker.count)", textSize: 13, formulaWidth: 400, formatter: Self.makeFormatter())
    }

    private static func makeFormatter() -> AnswerFormatter {
        AnswerFormatter { text, _ in
            formatted.append(text)
            return AttributedString(text)
        }
    }
}
