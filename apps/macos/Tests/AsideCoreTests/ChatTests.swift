import Foundation
import ImageIO
import Testing
@testable import AsideCore

/// These tests run a small script in place of `claude`, so they need no login or network.
@MainActor
struct ChatTests {
    private static let fakeClaude = #"""
    #!/bin/sh
    text() { echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$1"'"}}}'; }
    result() { echo '{"type":"result","is_error":'"$1"',"terminal_reason":"'"$2"'","result":"'"$3"'"}'; }
    while read -r line; do
      case "$line" in
        *interrupt*) text late; result true aborted_streaming "" ;;
        *set_model*) ;;
        *hang*) text partial ;;
        *logout*) echo '{"type":"assistant","error":"authentication_failed"}'; result true api_error "Not logged in" ;;
        *offline*) echo '{"type":"system","subtype":"api_retry","attempt":3,"error_status":null}' ;;
        *'"image"'*'<selection-'*) text both; result false completed both ;;
        *'"image"'*) text seen; result false completed seen ;;
        *'our chat so far'*'image that is no longer available'*) text noted; result false completed noted ;;
        *'<selection-'*'error 42'*'why?'*) text explained; result false completed explained ;;
        *'our chat so far'*Canberra*) text reminded; result false completed reminded ;;
        *crash*) exit 1 ;;
        *) text Can; text berra; result false completed Canberra ;;
      esac
    done
    """#

    private func makeChat() throws -> Chat {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Self.fakeClaude.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return Chat(findClaude: { file })
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test func answersAndTakesFollowUps() async throws {
        let chat = try makeChat()
        chat.send("  capital of australia? ")
        #expect(chat.isAnswering)
        try await wait { !chat.isAnswering }
        chat.send("again")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["capital of australia?", "again"])
        #expect(chat.turns.map(\.answer) == ["Canberra", "Canberra"])
    }

    @Test func ignoresEmptyQuestions() throws {
        let chat = try makeChat()
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
    }

    @Test func stopKeepsPartialAnswerAndDropsLateText() async throws {
        let chat = try makeChat()
        chat.send("hang")
        try await wait { chat.turns[0].answer == "partial" }
        chat.stop(shownCount: 4)
        #expect(!chat.isAnswering)
        #expect(chat.turns[0].wasStopped)
        chat.send("next")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["part", "Canberra"])
        #expect(chat.turns.allSatisfy { $0.problem == nil })
    }

    @Test func reportsProblems() async throws {
        for (question, problem) in [
            ("logout", Problem.loggedOut),
            ("offline", .offline),
            ("crash", .other("Claude stopped unexpectedly.")),
        ] {
            let chat = try makeChat()
            chat.send(question)
            try await wait { !chat.isAnswering }
            #expect(chat.turns[0].problem == problem)
        }
    }

    @Test func worksAgainAfterCrash() async throws {
        let chat = try makeChat()
        chat.send("crash")
        try await wait { !chat.isAnswering }
        chat.send("hello")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[1].answer == "Canberra")
    }

    @Test func remindsClaudeOfTheChatAfterARestart() async throws {
        let chat = try makeChat()
        for question in ["hello", "crash", "after the restart", "hello again"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.answer) == ["Canberra", "", "reminded", "Canberra"])
    }

    @Test func reminderKeepsTheNewestTurns() {
        var turns = ["first", "second", "third"].map { Turn(question: $0) }
        for index in turns.indices { turns[index].answer = "answer" }
        let reminder = Chat.reminder(of: turns, limit: 60)
        #expect(!reminder.contains("first"))
        #expect(reminder.contains("User: second\n\nYou: answer\n\nUser: third"))
        #expect(Chat.reminder(of: [Turn(question: "unanswered")]).isEmpty)
    }

    @Test func retryReplacesTheFailedTurn() async throws {
        let chat = try makeChat()
        chat.send("offline")
        try await wait { !chat.isAnswering }
        chat.retry()
        #expect(chat.turns.count == 1)
        #expect(chat.turns[0].problem == nil)
    }

    @Test func reportsMissingClaude() throws {
        let chat = Chat(findClaude: { nil })
        chat.send("hello")
        #expect(chat.turns[0].problem == .notInstalled)
        #expect(!chat.isAnswering)
    }

    @Test func newChatClearsTurns() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.startNewChat()
        #expect(chat.turns.isEmpty)
    }

    @Test func sendsTheQuoteWithOneQuestionOnly() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        #expect(chat.turns.isEmpty)
        chat.send("why?")
        #expect(chat.quote == nil)
        try await wait { !chat.isAnswering }
        chat.send("why?")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.quote) == [Quote("error 42"), nil])
        #expect(chat.turns.map(\.answer) == ["explained", "Canberra"])
    }

    @Test func keepsTheQuoteUntilThereIsAQuestion() throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
        #expect(chat.quote == Quote("error 42"))
    }

    @Test func retrySendsTheSameQuoteAndKeepsANewerOne() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.send("offline")
        try await wait { !chat.isAnswering }
        chat.quote = Quote("newer")
        chat.retry()
        #expect(chat.turns.map(\.quote) == [Quote("error 42")])
        #expect(chat.quote == Quote("newer"))
    }

    @Test func remindsClaudeOfTheQuoteAfterARestart() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        for question in ["why?", "crash", "after the restart"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.answer) == ["explained", "", "explained"])
    }

    @Test func newChatClearsTheQuote() throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.startNewChat()
        #expect(chat.quote == nil)
    }

    /// Pastes a generated image and waits until it is above the input.
    private func attachImage(to chat: Chat) async throws -> PastedImage {
        chat.attach(try PastedImageTests.source(width: 40, height: 20))
        #expect(await chat.loadingImage?.value == true)
        return try #require(chat.image)
    }

    @Test func sendsTheImageWithOneQuestionOnly() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
        #expect(chat.image == image)
        chat.send("what is this?")
        #expect(chat.image == nil)
        try await wait { !chat.isAnswering }
        chat.send("again")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.image) == [image, nil])
        #expect(chat.turns.map(\.answer) == ["seen", "Canberra"])
    }

    @Test func sendsAnImageAndAQuoteTogether() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        chat.quote = Quote("error 42")
        chat.send("why?")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["both"])
    }

    @Test func retrySendsTheSameImageAndKeepsANewerOne() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.send("offline")
        try await wait { !chat.isAnswering }
        let newer = try await attachImage(to: chat)
        chat.retry()
        #expect(chat.turns.map(\.image) == [image])
        #expect(chat.image == newer)
    }

    @Test func remindsClaudeThatAnImageIsGoneAfterARestart() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        for question in ["what is this?", "crash", "after the restart"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.answer) == ["seen", "", "noted"])
    }

    @Test func newChatClearsTheImage() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        chat.startNewChat()
        #expect(chat.image == nil)

        chat.attach(try PastedImageTests.source(width: 40, height: 20))
        let loading = chat.loadingImage
        chat.startNewChat()
        #expect(await loading?.value == false)
        #expect(chat.image == nil)
    }

    @Test func theLastPastedImageWins() async throws {
        let chat = try makeChat()
        chat.attach(try PastedImageTests.source(width: 3000, height: 3000, isNoise: true))
        let first = chat.loadingImage
        chat.attach(try PastedImageTests.source(width: 40, height: 20))
        #expect(await chat.loadingImage?.value == true)
        #expect(await first?.value == false)
        #expect(chat.image?.thumbnail.width == 40)
    }

    @Test func sendingALargeImageDoesNotFreezeTheBox() async throws {
        // This `claude` is still starting, so it reads nothing.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "#!/bin/sh\nexec sleep 5".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let chat = Chat(findClaude: { file })
        chat.attach(try PastedImageTests.source(width: 1000, height: 1000, isNoise: true))
        #expect(await chat.loadingImage?.value == true)
        let start = ContinuousClock.now
        chat.send("what is this?")
        #expect(ContinuousClock.now - start < .seconds(2))
        chat.quit()
    }

    @Test func anUnreadableImageChangesNothing() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.attach(try #require(CGImageSourceCreateWithData(Data(repeating: 0, count: 100) as CFData, nil)))
        #expect(await chat.loadingImage?.value == false)
        #expect(chat.image == image)
    }

    /// Uses the real `claude` and your plan. Run with `ASIDE_LIVE=1 swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASIDE_LIVE"] == "1"))
    func realClaudeSeesTheImage() async throws {
        let chat = Chat()
        _ = try await attachImage(to: chat)
        chat.send("Which colour fills this image? One word.")
        while chat.isAnswering { try await Task.sleep(for: .milliseconds(50)) }
        #expect(chat.turns[0].answer.lowercased().contains("red"))
        chat.quit()
    }

    /// Uses the real `claude` and your plan. Run with `ASIDE_LIVE=1 swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASIDE_LIVE"] == "1"))
    func realClaudeRemembersTheChat() async throws {
        let chat = Chat()
        chat.send("What is the capital of Australia? One word.")
        while chat.isAnswering { try await Task.sleep(for: .milliseconds(50)) }
        chat.send("Which country did I ask about? One word.")
        while chat.isAnswering { try await Task.sleep(for: .milliseconds(50)) }
        #expect(chat.turns[0].answer.contains("Canberra"))
        #expect(chat.turns[1].answer.contains("Australia"))
        chat.quit()
        chat.send("Which city did you tell me? One word.")
        while chat.isAnswering { try await Task.sleep(for: .milliseconds(50)) }
        #expect(chat.turns[2].answer.contains("Canberra"))
    }
}
