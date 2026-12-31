import Foundation
import Testing
@testable import AsideCore

struct FormulaTests {
    private func inline(_ text: String) -> [String] { Formula.find(in: text[...]).matches.map(\.latex) }

    @Test func findsFormulasInASentence() {
        #expect(inline(#"The area is \(\pi r^2\), or $\tau r^2/2$."#) == [#"\pi r^2"#, #"\tau r^2/2"#])
        #expect(inline("$E = mc^2$ and $PV = nRT$, $x$-axis, ($4ac$)") == ["E = mc^2", "PV = nRT", "x", "4ac"])
        #expect(inline(#"so $$a$$ and \[b\] hold"#) == ["a", "b"])
        #expect(inline(#"\(a \\ b\)"#) == [#"a \\ b"#])
    }

    @Test(arguments: [
        "It costs $5 and $10.", "$5-$10", "$5/$6 or US$7", "between $5 and 10$ a month", "US$5 or CA$", "$5, $6, $7",
        "a $ b $ c", "$ 5 $", "$$", "$", #"\$5 and 6\$"#, "`$x$` and ``\\(y\\)``", "$HOME is set and $PATH too", "2$ and 3$",
        "from $1.50 to $2.50", "$1M–$2M", "($5) and ($6)", "**$5** or **$6**", #"\(x"#, #"x\)"#,
    ])
    func leavesPricesAndCodeAlone(text: String) {
        #expect(inline(text) == [])
    }

    @Test func findsFormulasOnTheirOwnLines() {
        #expect(AnswerBlock.parse("So:\n\n$$\nx = 1\n$$\n\nDone.") == [.text("So:"), .math("x = 1"), .text("Done.")])
        #expect(AnswerBlock.parse(#"\[x = 1\]"#) == [.math("x = 1")])
        #expect(AnswerBlock.parse("We get \\[\n- a \\\\\n- b\n\\] here.") == [.text("We get "), .math("- a \\\\\n- b"), .text(" here.")])
        #expect(AnswerBlock.parse("For $a$: $$\nx\n$$.") == [.text("For $a$: "), .math("x\n.")])
        #expect(AnswerBlock.parse("$$x$$ is small") == [.text("$$x$$ is small")])
        #expect(AnswerBlock.parse("```tex\n$$x$$\n```") == [.code(language: "tex", "$$x$$")])
    }

    @Test func keepsFormulasInTheirListItem() {
        #expect(AnswerBlock.parse("1. Solve:\n   $$\n   x\n   $$\n   Then stop.\n2. Rest") == [.list([
            ListItem(indent: 0, marker: "1.", text: "Solve:\n$$x$$\nThen stop."), ListItem(indent: 0, marker: "2.", text: "Rest"),
        ])])
        #expect(AnswerBlock.parse("- a\n\n$$x$$") == [.list([ListItem(indent: 0, marker: "•", text: "a")]), .math("x")])
    }

    /// A blank line ends every formula, so the rest of the answer stays readable.
    @Test func showsUnfinishedFormulasAsText() {
        #expect(AnswerBlock.parse("$$\nx\n\n**Rest**") == [.text("$$\nx\n\n**Rest**")])
        #expect(AnswerBlock.parse(#"\[x"#) == [.text(#"\[x"#)])
    }

    @Test func marksFormulasInFormattedText() {
        let text = AnswerBlock.format(#"**Let** \(a_1\)\(a_1\) and *b* $c*d*e$ \$5"#)
        #expect(String(text.characters) == #"Let \(a_1\)\(a_1\) and b $c*d*e$ $5"#)
        #expect(text.runs.compactMap { $0[FormulaAttribute.self]?.latex } == ["a_1", "a_1", "c*d*e"])
        let bold = AnswerBlock.format(#"**so \(x\) holds**"#)
        #expect(bold.runs.allSatisfy { $0.inlinePresentationIntent == .stronglyEmphasized })
        #expect(AnswerBlock.plainText("**A**\n$$x^2$$") == "A\nx^2")
    }

    @Test func tellsTheTypewriterWhereFormulasAre() {
        func ranges(_ text: String) -> [String] {
            Formula.ranges(in: text).formulas.map { String(Array(text)[$0]) }
        }
        #expect(ranges("é \\(a\\) `$b$`\n$$\nc\n$$\nand $d$") == ["\\(a\\)", "$$\nc\n$$", "$d$"])
        #expect(ranges("For $a$: \\[\nb\n\\] x") == ["$a$", "\\[\nb\n\\]"])
        #expect(ranges("```\n$a$\n```\nCosts $5 and $6") == [])
    }

    @Test(arguments: [
        ("a \\(x + ", 2), ("a \\", 2), ("a $", 2), ("a $x", 2), ("a\n$$\nx = ", 2), ("a\n\\[\nx\n", 2), ("\\(a\\) \\(b", 6),
    ])
    func findsWhereAnUnfinishedFormulaStarts(text: String, start: Int) {
        #expect(Formula.ranges(in: text).openStart == start)
    }

    @Test(arguments: ["a $5", "a $5 and", "$HOME is set", "a \\(x\n", "$$x\n\nmore", "```\n$$x", "a \\(x\\)"])
    func doesNotWaitForOtherText(text: String) {
        #expect(Formula.ranges(in: text).openStart == nil)
    }

    /// With an accent or a joiner after it, a backtick is another character.
    @Test(.timeLimit(.minutes(1)), arguments: ["The accent `\u{301}` is $x$", "A joiner: `\u{200D}`", "`\u{301}", "```\u{FE0F}"])
    func survivesBackticksThatAreNoCharacter(text: String) {
        #expect(Formula.find(in: text[...]).matches.count == (text.contains("$") ? 1 : 0))
        #expect(!AnswerBlock.plainText(text).isEmpty)
    }

    @Test func survivesHostileText() {
        for piece in ["$", "\\(", "\\[", "$$\n", "`", "$a ", "\\", "\\(\n", "$1$"] {
            let text = String(repeating: piece, count: 20_000)
            _ = Formula.ranges(in: text)
            _ = AnswerBlock.parse(text)
        }
    }
}
