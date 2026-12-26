import Testing
@testable import Aside

struct TypewriterTests {
    @Test func typesOneCharacterAtATimeWhenCaughtUp() {
        #expect(Typewriter.nextCount(shown: 0, of: 8) == 1)
        #expect(Typewriter.nextCount(shown: 7, of: 8) == 8)
        #expect(Typewriter.nextCount(shown: 8, of: 8) == 8)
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
