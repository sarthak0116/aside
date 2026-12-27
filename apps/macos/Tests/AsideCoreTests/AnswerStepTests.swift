import Testing
@testable import AsideCore

struct AnswerStepTests {
    private func texts(_ answer: String) -> [String] { AnswerStep.parse(answer).map(\.text) }

    @Test func findsStepsBetweenOtherText() {
        #expect(texts("To do it:\n\n1. Open **Settings**.\n2. Click Wi-Fi.\n\nThat's it.") == ["Open **Settings**.", "Click Wi-Fi."])
        #expect(texts("1) One\n\n2) Two") == ["One", "Two"])
    }

    @Test func needsTwoSteps() {
        #expect(texts("1. Only one").isEmpty)
        #expect(texts("- a\n- b\n\nIn 2024. Version 3.5 is out.").isEmpty)
        #expect(texts("").isEmpty)
    }

    @Test func showsTheFirstParagraphOnly() {
        let steps = AnswerStep.parse("""
        1. Open the
           menu.
           - File
           - Edit

           More about it.
        2. Then:
           1. nested one
           2. nested two
           3. nested three
        - loose point
        3. Last
        """)
        #expect(steps.map(\.text) == ["Open the menu.", "Then:", "Last"])
        #expect(steps.map(\.fullText) == [
            "Open the menu.\n• File\n• Edit\nMore about it.", "Then:\n1. nested one\n2. nested two\n3. nested three\n• loose point", "Last",
        ])
        #expect(steps[0].markdown == "Open the\nmenu.\n- File\n- Edit\n\nMore about it.")
        #expect(steps[1].markdown.hasSuffix("3. nested three\n- loose point"))
        #expect(steps.allSatisfy { $0.code == nil })
    }

    @Test func keepsCodeInItsStep() {
        let steps = AnswerStep.parse("""
        1. Write this:

           ```yaml
           1. not a step
             indented: true
           ```
        2. Run it:
        ```sh
        ls
        ```

        ```sh
        pwd
        ```
        3. ```sh
           make
           ```
        """)
        #expect(steps.map(\.text) == ["Write this:", "Run it:", "make"])
        #expect(steps.map(\.code) == ["1. not a step\n  indented: true", "ls\npwd", "make"])
    }

    @Test func showsTheFirstPointOfAStepWithoutText() {
        #expect(texts("1. - a\n   - b\n2. c") == ["a", "c"])
        #expect(AnswerStep.parse("1. - a\n   - b\n2. c").map(\.fullText) == ["• a\n• b", "c"])
    }

    @Test func ignoresNumbersInCodeOutsideAList() {
        #expect(texts("```\n1. a\n2. b\n```").isEmpty)
    }

    @Test func continuesAfterTextWhenTheNumbersGoOn() {
        let steps = AnswerStep.parse("1. One\n\nWhy this helps.\n\n2. Two\n\nThe end.")
        #expect(steps.map(\.text) == ["One", "Two"])
        #expect(steps.map(\.markdown) == ["One\n\nWhy this helps.", "Two"])
    }

    @Test func usesTheLongerOfTwoLists() {
        #expect(texts("1. a\n2. b\n\nOr:\n\n1. c\n2. d\n3. e") == ["c", "d", "e"])
        #expect(texts("1. a\n2. b\n3. c\n## Or\n1. d\n2. e") == ["a", "b", "c"])
        #expect(texts("1. a\n2. b\n\n1. c\n2. d\n3. e") == ["c", "d", "e"])
        #expect(texts("1. a\n2. b\n\nOr:\n\n1. c\n2. d") == ["a", "b"])
    }

    /// Markdown counts for itself, so every step may say 1. Numbers that line up on the right are also fine.
    @Test func acceptsOtherNumbering() {
        #expect(texts("1. a\n1. b\n1. c") == ["a", "b", "c"])
        #expect(texts(" 9. a\n10. b") == ["a", "b"])
    }
}
