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

    @Test func returnsNothingForEmptyText() {
        #expect(AnswerBlock.parse("").isEmpty)
    }

    @Test func formatsLines() {
        #expect(String(AnswerBlock.format("## Steps\n- **one**\n  * two\n3. three").characters)
            == "Steps\n•  one\n  •  two\n3. three")
    }

    @Test func removesMarkdownFromPlainText() {
        #expect(AnswerBlock.plainText("**Run** [this](https://example.com):\n```sh\nls\n```") == "Run this:\nls")
    }

    @Test func keepsBoldAndLinks() {
        let runs = AnswerBlock.format("**bold** [site](https://example.com)").runs
        #expect(runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
        #expect(runs.contains { $0.link == URL(string: "https://example.com") })
    }
}
