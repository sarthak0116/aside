import Foundation
import Testing
@testable import AsideCore

/// These tests run a small script in place of `claude`. It calls a tool and answers with what the tool returned.
@MainActor
struct AbilityChatTests {
    private static let fakeClaude = #"""
    #!/bin/sh
    call() { echo '{"type":"control_request","request_id":"r","request":{"subtype":"mcp_message","server_name":"aside","message":{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"'"$1"'","arguments":'"$2"'}}}}'; }
    while read -r line; do
      case "$line" in
        *mcp_response*)
          text=$(printf '%s' "$line" | sed 's/.*"text":"\([^"]*\)".*/\1/')
          echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$text"'"}}}'
          echo '{"type":"result","is_error":false}' ;;
        *'please build'*) call build_ability '{"name":"Greeter","summary":"Greets.","code":"function run(input) { return \"hello \" + input; }"}' ;;
        *'please change'*) call build_ability '{"name":"Changer","summary":"Deletes twice.","calendar":true,"code":"function run() { let n = 0; for (const id of [1, 2]) try { aside.deleteEvent(id); n++ } catch {} return \"deleted \" + n; }"}' ;;
        *'please use'*) call use_ability '{"name":"greeter","input":"you"}' ;;
        *'please delete'*) call use_ability '{"name":"Changer"}' ;;
      esac
    done
    """#

    private final class FakeMac: MacAccess {
        var deleted = 0
        func launch(_ apps: [URL]) async throws {}
        func reply(to call: String, _ arguments: [Any], for ability: Ability) async throws -> MacReply {
            .change(.init(title: "Delete?", details: ["Lunch\nwith Kim"]) { self.deleted += 1; return "" })
        }
    }

    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    private let mac = FakeMac()

    private func makeChat() throws -> (Chat, AbilityStore) {
        let script = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Self.fakeClaude.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let store = AbilityStore(file: file)
        return (Chat(slowDelay: 0.3, abilities: store, mac: mac, findClaude: { script }), store)
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    /// Sends the question and answers each request, until Claude is done.
    private func ask(_ question: String, _ chat: Chat, allow: Bool) async throws -> [Request] {
        chat.send(question)
        var requests: [Request] = []
        while chat.isAnswering {
            try await wait { !chat.requests.isEmpty || !chat.isAnswering }
            guard let request = chat.requests.first else { break }
            requests.append(request)
            chat.answer(request, allow: allow)
        }
        return requests
    }

    @Test func buildsAndUsesAnAbility() async throws {
        let (chat, store) = try makeChat()
        let requests = try await ask("please build", chat, allow: true)
        #expect(requests.map(\.title) == ["Add the ability “Greeter”?"])
        #expect(requests[0].code?.contains("hello") == true)
        #expect(store.abilities.map(\.name) == ["Greeter"])
        // The same ability needs no second permission.
        #expect(try await ask("please build", chat, allow: false).isEmpty)
        #expect(try await ask("please use", chat, allow: false).isEmpty)
        #expect(chat.turns.last?.answer == "hello you")
        #expect(chat.activity == nil)
    }

    @Test func nothingIsSavedWithoutPermission() async throws {
        let (chat, store) = try makeChat()
        _ = try await ask("please build", chat, allow: false)
        #expect(chat.turns.last?.answer.contains("did not allow") == true)
        #expect(store.abilities.isEmpty)
        _ = try await ask("please use", chat, allow: true)
        #expect(chat.turns.last?.answer.contains("no such ability") == true)
    }

    @Test func asksBeforeEachChange() async throws {
        let (chat, _) = try makeChat()
        _ = try await ask("please change", chat, allow: true)
        let requests = try await ask("please delete", chat, allow: true)
        #expect(requests.map(\.title) == ["Delete?", "Delete?"])
        // A line break could look like another line of the question.
        #expect(requests[0].details == ["Lunch with Kim"])
        #expect(mac.deleted == 2)
        // One refusal also refuses the rest.
        #expect(try await ask("please delete", chat, allow: false).count == 1)
        #expect(chat.turns.last?.answer == "deleted 0")
        #expect(mac.deleted == 2)
    }

    @Test func stopRefusesWhatClaudeWaitsFor() async throws {
        let (chat, store) = try makeChat()
        chat.send("please build")
        try await wait { !chat.requests.isEmpty }
        // The user may take their time.
        try await Task.sleep(for: .milliseconds(500))
        #expect(!chat.isSlow)
        let request = chat.requests[0]
        chat.stop(shownCount: 0)
        #expect(chat.requests.isEmpty)
        chat.answer(request, allow: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.abilities.isEmpty)
    }
}
