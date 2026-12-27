import AsideCore
import Testing
@testable import Aside

struct AnnouncerTests {
    @Test func saysNothingWithoutAChat() {
        #expect(Announcer.announcement(for: nil, isAnswering: false) == nil)
    }

    @Test @MainActor func announcesWaitingAndProblems() throws {
        let chat = Chat(findClaude: { nil })
        chat.send("hello")
        let turn = try #require(chat.turns.last)
        #expect(Announcer.announcement(for: turn, isAnswering: true) == "Thinking")
        #expect(Announcer.announcement(for: turn, isAnswering: true, isSlow: true) == "Taking longer than usual. You can wait or try again.")
        #expect(Announcer.announcement(for: turn, isAnswering: false)
            == "Can't find Claude Code. Install it and log in, then try again.")
    }
}
