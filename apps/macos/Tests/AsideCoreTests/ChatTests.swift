import Foundation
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
        *'our chat so far'*'our chat so far'*|*noisy*noisy*) text repeated; result false completed repeated ;;
        *hang*) text partial ;;
        *logout*) echo '{"type":"assistant","error":"authentication_failed"}'; result true api_error "Not logged in" ;;
        *offline*) echo '{"type":"system","subtype":"api_retry","attempt":3,"error_status":null}' ;;
        *'our chat so far'*Canberra*) text reminded; result false completed reminded ;;
        *crash*) exit 1 ;;
        *outdated*) exec >&-; sleep 0.1; printf "warning\nerror: unknown option '--tools'\n\n" >&2; exit 1 ;;
        *noisy*) yes noise | head -n 50000 >&2; text partial; echo 'the reason' >&2; exit 1 ;;
        *helper*) sleep 8 >/dev/null & echo 'the reason' >&2; exit 1 ;;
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
            // The reason arrives after the normal output has ended.
            ("outdated", .other("Claude stopped unexpectedly.\nerror: unknown option '--tools'")),
            // More than a pipe can hold, so `claude` would wait forever if nobody read it.
            ("noisy", .other("Claude stopped unexpectedly.\nthe reason")),
            // A helper keeps the error output open after `claude` has quit.
            ("helper", .other("Claude stopped unexpectedly.\nthe reason")),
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

    @Test func retryAfterACrashRemindsClaudeOnce() async throws {
        let chat = try makeChat()
        for question in ["hello", "noisy"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns[1].answer == "partial")
        chat.retry()
        try await wait { !chat.isAnswering }
        chat.send("hello again")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["hello", "noisy", "hello again"])
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded", "Canberra"])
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
