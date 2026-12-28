import Testing
@testable import Aside
@testable import AsideCore

struct TypewriterTests {
    @Test func typesOneCharacterAtATimeWhenCaughtUp() {
        #expect(Typewriter.nextCount(shown: 0, of: 8) == 1)
        #expect(Typewriter.nextCount(shown: 7, of: 8) == 8)
        #expect(Typewriter.nextCount(shown: 8, of: 8) == 8)
    }

    @Test func showsABroughtBackAnswerInFull() {
        let typewriter = Typewriter()
        var turn = Turn(question: "hello")
        turn.answer = "Canberra"
        typewriter.update(with: nil)
        typewriter.update(with: turn)
        #expect(typewriter.visibleAnswer(of: turn) == "Canberra")
    }

    @Test func finishesLongAnswersWithinSixSeconds() {
        var shown = 0
        var frames = 0
        while shown < 5000 {
            shown = Typewriter.nextCount(shown: shown, of: 5000)
            frames += 1
        }
        #expect(frames < 6 * 60)
    }

    @Test func skipsDrawings() {
        let start = "Here:\n", drawing = "```svg\n<svg>\n</svg>\n```", end = "\nDone"
        let answer = start + drawing + end
        func skip(_ shown: Int, in text: String) -> Int { Typewriter.skipDrawing(in: text, shown: shown) }
        #expect(skip(3, in: answer) == 3)
        #expect(skip(start.count, in: answer) == start.count)
        for shown in start.count + 1..<start.count + drawing.count {
            #expect(skip(shown, in: answer) == start.count + drawing.count)
        }
        #expect(skip(answer.count - 1, in: answer) == answer.count - 1)
        // While it is being written, everything so far is skipped.
        for length in 7..<drawing.count { #expect(skip(1, in: String(drawing.prefix(length))) == length) }
        // Other code is typed as usual, but its fence never shows as text.
        #expect(skip(9, in: "```sh\nls -la\n```") == 9)
        #expect(skip(1, in: "```sh\nls -la\n```") == 3)
        #expect(skip(1, in: "`ls`") == 1)
    }

    @Test func showsFormulasWhole() {
        #expect([0, 2, 3, 5, 6, 7].map { Typewriter.skipFormula([2..<6], shown: $0) } == [0, 2, 6, 6, 6, 7])
    }

    @Test func waitsForTheRestOfAFormula() {
        let typewriter = Typewriter()
        typewriter.isEnabled = false
        var turn = Turn(question: "hello")
        typewriter.update(with: turn, isAnswering: true)
        func show(_ answer: String, isAnswering: Bool = true) -> String {
            turn.answer = answer
            typewriter.update(with: turn, isAnswering: isAnswering)
            return typewriter.visibleAnswer(of: turn)
        }
        #expect(show(#"So \"#) == "So ")
        #expect(show(#"So \(\frac{1}{"#) == "So ")
        #expect(show(#"So \(\frac{1}{2}\) is"#) == #"So \(\frac{1}{2}\) is"#)
        #expect(show(#"So \(\frac{1}{2}\) is \(x"#) == #"So \(\frac{1}{2}\) is "#)
        // The rest never comes, so what there is must show.
        #expect(show(#"So \(\frac{1}{2}\) is \(x"#, isAnswering: false) == #"So \(\frac{1}{2}\) is \(x"#)
    }

    /// Its JSON must never be on screen.
    @Test func showsAPanelAtOnce() {
        let answer = "Hi\n```panel\n{\"items\": []}\n```\nBye"
        #expect(Typewriter.skipDrawing(in: answer, shown: 4) == answer.count - 4)
        #expect(Typewriter.skipDrawing(in: answer, shown: 14) == answer.count - 4)
    }
}
