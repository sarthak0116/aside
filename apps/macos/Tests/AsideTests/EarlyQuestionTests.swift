import AppKit
import Testing
@testable import Aside
@testable import AsideCore

/// Return and Cmd+Return while Claude is still answering. Uses a small script in place of `claude`.
@MainActor
struct EarlyQuestionTests {
    private final class NoMac: MacAccess {
        func launch(_ apps: [URL]) async throws {}
        func reply(to call: String, _ arguments: [Any], for ability: Ability) async throws -> MacReply { .value("") }
    }

    private let chat: Chat
    private let state = BoxState()
    private let controller: BoxController

    init() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try #"""
        #!/bin/sh
        text() { echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"yes"}}}'; }
        while read -r line; do
          case "$line" in
            *build*) echo '{"type":"control_request","request_id":"r","request":{"subtype":"mcp_message","server_name":"aside","message":{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"build_ability","arguments":{"name":"Greeter","summary":"Greets.","code":"function run() { return 1; }"}}}}}' ;;
            *crash*) sleep 0.3; exit 1 ;;
            *interrupt*|*initialize*) ;;
            *) text; sleep 0.3; echo '{"type":"result","is_error":false,"result":""}' ;;
          esac
        done
        """#.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let abilities = AbilityStore(file: file.appendingPathExtension("json"))
        chat = Chat(abilities: abilities, mac: NoMac(), findClaude: { file })
        controller = BoxController(chat: chat, state: state)
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(isDone())
    }

    private func submit(_ question: String) {
        state.draft = question
        state.submit(to: chat, reduceMotion: true)
    }

    @Test func anEarlyQuestionIsSentAfterTheAnswer() async throws {
        defer { chat.quit() }
        submit("one")
        submit("two")
        #expect(chat.turns.map(\.question) == ["one"])
        #expect(state.waitsFor != nil)
        #expect(state.draft == "two")
        try await wait { chat.turns.count == 2 }
        #expect(chat.turns.map(\.question) == ["one", "two"])
        #expect(chat.turns[0].answer == "yes")
        #expect(state.draft.isEmpty)
        #expect(state.waitsFor == nil)
    }

    @Test(arguments: ["change", "cancel", "stop", "problem", "new chat"]) func itStaysInTheInput(after event: String) async throws {
        defer { chat.quit() }
        submit(event == "problem" ? "crash" : "one")
        submit("two")
        switch event {
        case "change": state.draft = "two, and"
        case "cancel": #expect(state.cancelWaiting())
        case "stop": controller.stop()
        case "new chat": chat.startNewChat()
        default: break
        }
        try await wait { !chat.isAnswering }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!chat.turns.map(\.question).contains { $0.hasPrefix("two") })
        #expect(state.draft.hasPrefix("two"))
        #expect(state.waitsFor == nil)
    }

    @Test func anEmptyInputDoesNotWait() {
        defer { chat.quit() }
        submit("one")
        submit(" ")
        #expect(state.waitsFor == nil)
    }

    @Test func aRequestThatJustAppearedIsNotAllowedByAccident() async throws {
        defer { chat.quit() }
        submit("build")
        try await wait { !chat.requests.isEmpty }
        #expect(controller.missedAnswer.waiting == .request)
        controller.allowRequest()
        #expect(!chat.requests.isEmpty)
        controller.allowRequest(at: CACurrentMediaTime() + 1.1)
        #expect(chat.requests.isEmpty)
    }
}
