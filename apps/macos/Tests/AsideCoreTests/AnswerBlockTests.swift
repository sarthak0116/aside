import Foundation
import Testing
@testable import AsideCore

struct AnswerBlockTests {
    @Test func splitsTextAndCode() {
        #expect(AnswerBlock.parse("Try this:\n\n```swift\nlet a = 1\n\nprint(a)\n```\n\nDone.") == [
            .text("Try this:"),
            .code(language: "swift", "let a = 1\n\nprint(a)"),
            .text("Done."),
        ])
    }

    @Test func treatsAnOpenFenceAsCode() {
        #expect(AnswerBlock.parse("```\nls") == [.code(language: "", "ls")])
    }

    @Test func findsARewrite() {
        #expect(AnswerBlock.parse("Shorter:\n`````rewrite\nHi Sam\n\n- one\n`````") == [.text("Shorter:"), .rewrite("Hi Sam\n\n- one", isComplete: true)])
        #expect(AnswerBlock.parse("`````rewrite\nHi") == [.rewrite("Hi", isComplete: false)])
        #expect(AnswerBlock.rewrite(in: "`````rewrite\nHi\n`````")?.text == "Hi")
        #expect(AnswerBlock.rewrite(in: "```\nHi\n```") == nil)
        #expect(AnswerBlock.plainText("`````rewrite\nHi *Sam*\n`````") == "Hi *Sam*")
    }

    /// The selected text can have code blocks of its own.
    @Test func aRewriteKeepsTheCodeBlocksInIt() {
        let text = "Run:\n\n```sh\nls\n```\n\nDone."
        #expect(AnswerBlock.parse("`````rewrite\n\(text)\n`````") == [.rewrite(text, isComplete: true)])
    }

    /// The end of the block is not certain, and the rest of the text would be missing.
    @Test(arguments: ["```", "`````"]) func aRewriteThatMayBeCutIsNotComplete(fence: String) {
        let answer = "\(fence)rewrite\nRun:\n\(fence)sh\nls\n\(fence)\nDone.\n\(fence)"
        #expect(AnswerBlock.parse(answer).first == .rewrite("Run:\n\(fence)sh\nls", isComplete: false))
    }

    @Test func returnsNothingForEmptyText() {
        #expect(AnswerBlock.parse("").isEmpty)
    }

    @Test func formatsLines() {
        #expect(String(AnswerBlock.format("## Steps\n**one**").characters) == "Steps\none")
    }

    @Test func splitsLists() {
        #expect(AnswerBlock.parse("Steps:\n\n- **one**\n  more\n\n\t* two\n10) ten\n\nDone. - not an item") == [
            .text("Steps:"),
            .list([
                ListItem(indent: 0, marker: "•", text: "**one**\nmore"),
                ListItem(indent: 4, marker: "•", text: "two"),
            ]),
            .list([
                ListItem(indent: 0, marker: "10)", text: "ten"),
            ]),
            .text("Done. - not an item"),
        ])
        #expect(AnswerBlock.parse("**bold** text\n-5 degrees") == [.text("**bold** text\n-5 degrees")])
    }

    /// Code in a step is indented like the step, also when it is copied.
    @Test func removesTheIndentOfAStepFromItsCode() {
        #expect(AnswerBlock.parse("1. a\n   ```sh\n   ls\n     x\n   ```\n   then") == [
            .list([ListItem(indent: 0, marker: "1.", text: "a")]), .code(language: "sh", "ls\n  x"), .text("then"),
        ])
    }

    @Test func findsTables() {
        let table = AnswerBlock.table([["Name", "Size"], ["a | b", ""], ["-", "-"]])
        #expect(AnswerBlock.parse("Hi\n| Name | Size |\n|:--|--:|\n| a \\| b | |\n| - | - |\n\nBye") == [.text("Hi"), table, .text("Bye")])
        #expect(AnswerBlock.plainText("| a | **b** |\n|---|---|\n| 1 | 2 |") == "a, b\n1, 2")
        #expect(AnswerBlock.parse("|x| is never\nnegative") == [.text("|x| is never\nnegative")])
    }

    /// A table must not look like raw text while it is being written.
    @Test(arguments: ["", "\n", "\n|", "\n|-", "\n|---|--"]) func findsTheStartOfATable(rest: String) {
        #expect(AnswerBlock.parse("| Name | Size |" + rest) == [.table([["Name", "Size"]])])
    }

    @Test func findsQuotesAndRules() {
        #expect(AnswerBlock.parse("Hi\n> one\n>\n> two\n\n---\n- a\n* * *\n5 > 3") == [
            .text("Hi"), .quote("one\n\ntwo"), .rule, .list([ListItem(indent: 0, marker: "•", text: "a")]), .rule, .text("5 > 3"),
        ])
        #expect(AnswerBlock.plainText("> one\n\n---\n\ntwo") == "one\ntwo")
    }

    @Test func removesMarkdownFromPlainText() {
        #expect(AnswerBlock.plainText("**Run** [this](https://example.com):\n```sh\nls\n```") == "Run this:\nls")
        #expect(AnswerBlock.plainText("- **one**\n1. two") == "• one\n1. two")
    }

    @Test func keepsBoldAndLinks() {
        let runs = AnswerBlock.format("**bold** [site](https://example.com)").runs
        #expect(runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
        #expect(runs.contains { $0.link == URL(string: "https://example.com") })
    }

    @Test func recognisesDrawings() {
        let svg = "<svg viewBox=\"0 0 9 9\">\n<title>Fox</title></svg>"
        #expect(AnswerBlock.parse("Here:\n```svg\n\(svg)\n```") == [.text("Here:"), .drawing(svg: svg, isComplete: true)])
        #expect(AnswerBlock.parse("```svg\n\(svg)") == [.drawing(svg: svg, isComplete: false)])
        #expect(AnswerBlock.parse("```svg") == [.drawing(svg: "", isComplete: false)])
        #expect(AnswerBlock.parse("```SVG\n<?xml version=\"1.0\"?>\n```") == [.drawing(svg: "<?xml version=\"1.0\"?>", isComplete: true)])
    }

    /// Part of a drawing cannot be shown as a picture.
    @Test func keepsPartsOfDrawingsAsCode() {
        #expect(AnswerBlock.parse("```svg\n<path d=\"M0 0\"/>\n```") == [.code(language: "svg", "<path d=\"M0 0\"/>")])
        #expect(AnswerBlock.parse("```xml\n<svg/>\n```") == [.code(language: "xml", "<svg/>")])
    }

    @Test func readsTheTitleOfADrawingAloud() {
        #expect(AnswerBlock.plainText("Done:\n```svg\n<svg><title>A fox</title></svg>\n```") == "Done:\nDrawing: A fox")
        #expect(AnswerBlock.plainText("```svg\n<svg></svg>\n```") == "Drawing")
    }

    @Test func findsAnswersThatAreOnlyADrawing() {
        #expect(AnswerBlock.onlyDrawing(in: "```svg\n<svg/>\n```\n") == "<svg/>")
        #expect(AnswerBlock.onlyDrawing(in: "Hi\n```svg\n<svg/>\n```") == nil)
        #expect(AnswerBlock.onlyDrawing(in: "```svg\n<svg") == "<svg")
        #expect(AnswerBlock.onlyDrawing(in: "```sh\nls\n```") == nil)
    }
}
