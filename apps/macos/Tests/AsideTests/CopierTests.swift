import AppKit
import Testing
@testable import Aside

@MainActor
struct CopierTests {
    /// Never the real clipboard, because the user may be using it.
    private let pasteboard = NSPasteboard.withUniqueName()

    private func richText() throws -> NSAttributedString {
        let data = try #require(pasteboard.data(forType: .rtf))
        return try #require(NSAttributedString(rtf: data, documentAttributes: nil))
    }

    private func attributes(of text: String, in richText: NSAttributedString) -> [NSAttributedString.Key: Any] {
        richText.attributes(at: (richText.string as NSString).range(of: text).location, effectiveRange: nil)
    }

    @Test func copiesAnswersWithoutMarkdownSymbols() {
        Copier(pasteboard: pasteboard).copy(answer: """
        # Steps

        1. **Open** the [site](https://example.com/a) or https://example.com
        - Run `ls`
          - deeper

        ```sh
        ls  # list
        ```
        Done
        """, id: "a")
        #expect(pasteboard.string(forType: .string) == """
        Steps

        1. Open the site (https://example.com/a) or https://example.com

        • Run ls
          • deeper

        ls  # list

        Done
        """)
    }

    @Test func copiesTablesForSpreadsheets() throws {
        Copier(pasteboard: pasteboard).copy(answer: "> Hi\n\n---\n\n| **a** | b |\n|---|---|\n| 1 | 2 |", id: "a")
        #expect(pasteboard.string(forType: .string) == "Hi\n\na\tb\n1\t2")
        #expect(try richText().string == "Hi\n\na\tb\n1\t2")
    }

    @Test func copiesFormulasAsLaTeX() throws {
        Copier(pasteboard: pasteboard).copy(answer: "**So** \\(x_1*y_1\\):\n\\[\nx \\\\\ny\n\\]\n- $a$ for $5", id: "a")
        let text = "So \\(x_1*y_1\\):\n\n$$x \\\\\ny$$\n\n• $a$ for $5"
        #expect(pasteboard.string(forType: .string) == text)
        #expect(try richText().string == text)
    }

    @Test func keepsFormattingInRichText() throws {
        Copier(pasteboard: pasteboard).copy(
            answer: "# Title\n**bold** *slanted* ~~gone~~ `inline` [my site](https://example.com) plain\n```\nblock\n```", id: "a"
        )
        let text = try richText()
        #expect(text.string == "Title\nbold slanted gone inline my site plain\n\nblock")
        func font(_ part: String) -> NSFont? { attributes(of: part, in: text)[.font] as? NSFont }
        #expect(font("Title")?.fontName == "Helvetica-Bold")
        #expect(font("bold")?.fontName == "Helvetica-Bold")
        #expect(font("slanted")?.fontName == "Helvetica-Oblique")
        #expect(font("plain")?.fontName == "Helvetica")
        #expect(font("inline")?.fontName == "Menlo-Regular")
        #expect(font("block")?.fontName == "Menlo-Regular")
        #expect(attributes(of: "gone", in: text)[.strikethroughStyle] as? Int == 1)
        #expect(attributes(of: "site", in: text)[.link] as? URL == URL(string: "https://example.com"))
    }

    /// A fixed colour would be unreadable in either dark or light apps.
    @Test func leavesTheTextColourToTheOtherApp() throws {
        Copier(pasteboard: pasteboard).copy(answer: "a [link](https://example.com) and `code`", id: "a")
        let text = try richText()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            #expect(attributes[.foregroundColor] == nil)
            #expect(attributes[.backgroundColor] == nil)
        }
    }

    @Test func copiesCodeExactlyAndAsPlainTextOnly() {
        let copier = Copier(pasteboard: pasteboard)
        copier.copy(answer: "earlier", id: "a")
        copier.copy("# a\n\t**b** \n", id: "b")
        #expect(pasteboard.string(forType: .string) == "# a\n\t**b** \n")
        #expect(pasteboard.data(forType: .rtf) == nil)
        #expect(copier.copiedID == "b")
    }

    @Test func copiesTheTitleOfADrawingInsideAnAnswer() throws {
        Copier(pasteboard: pasteboard).copy(answer: "Here:\n```svg\n<svg><title>A fox</title></svg>\n```", id: "a")
        #expect(pasteboard.string(forType: .string) == "Here:\n\nDrawing: A fox")
        #expect(try richText().string == "Here:\n\nDrawing: A fox")
    }
}
