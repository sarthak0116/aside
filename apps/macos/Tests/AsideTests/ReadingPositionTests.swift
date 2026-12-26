import Testing
@testable import Aside

struct ReadingPositionTests {
    private func target(turnTop: Double, contentHeight: Double) -> Double {
        ReadingPosition.target(turnTop: turnTop, contentHeight: contentHeight, visibleHeight: 320)
    }

    @Test func staysAtTheTopWhenEverythingFits() {
        #expect(target(turnTop: 100, contentHeight: 200) == 0)
    }

    @Test func showsTheEndWhileTheQuestionIsVisible() {
        #expect(target(turnTop: 300, contentHeight: 500) == 180)
    }

    @Test func stopsWhenTheQuestionReachesTheTop() {
        #expect(target(turnTop: 300, contentHeight: 700) == 287)
        #expect(target(turnTop: 300, contentHeight: 2000) == 287)
    }
}
