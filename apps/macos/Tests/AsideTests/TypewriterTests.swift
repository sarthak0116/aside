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
}
