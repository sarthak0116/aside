import AppKit
import AsideCore
import Testing
@testable import Aside

/// Uses a small script in place of `claude`, and a window that stays off screen and cannot take typing.
@MainActor
struct MissedAnswerTests {
    private final class HiddenWindow: NSWindow {
        override var canBecomeKey: Bool { false }
    }

    private let window = HiddenWindow(
        contentRect: NSRect(x: -10_000, y: -10_000, width: 10, height: 10),
        styleMask: .borderless, backing: .buffered, defer: false
    )
    private let chat: Chat
    private let missed: MissedAnswer

    init() throws {
        window.isReleasedWhenClosed = false
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try #"""
        #!/bin/sh
        while read -r line; do
          case "$line" in
            *crash*) exit 1 ;;
            *hang*|*interrupt*|*initialize*) ;;
            *) echo '{"type":"result","is_error":false,"result":""}' ;;
          esac
        done
        """#.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        chat = Chat(findClaude: { file })
        missed = MissedAnswer(chat: chat, window: window)
    }

    private func ask(_ question: String) async throws {
        chat.send(question)
        for _ in 0..<500 where chat.isAnswering { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!chat.isAnswering)
        // The dot changes on the next turn of the main queue.
        try await Task.sleep(for: .milliseconds(20))
    }

    @Test(arguments: ["hello", "crash"]) func waitsUntilTheBoxOpens(question: String) async throws {
        #expect(missed.waiting == nil)
        try await ask(question)
        #expect(missed.waiting == .answer)
        window.orderFrontRegardless()
        #expect(missed.waiting == nil)
        window.orderOut(nil)
        #expect(missed.waiting == nil)
    }

    @Test func ignoresAnAnswerTheUserSaw() async throws {
        window.orderFrontRegardless()
        try await ask("hello")
        window.orderOut(nil)
        // An idle `claude` that quits is not a new answer.
        chat.quit()
        try await Task.sleep(for: .milliseconds(20))
        #expect(missed.waiting == nil)
    }

    @Test func ignoresAnAnswerTheUserEnded() async throws {
        chat.send("hang")
        chat.stop(shownCount: 0)
        try await Task.sleep(for: .milliseconds(20))
        #expect(missed.waiting == nil)
        chat.send("hang")
        chat.startNewChat()
        try await Task.sleep(for: .milliseconds(20))
        #expect(missed.waiting == nil)
    }

    @Test func iconKeepsItsSizeAndSuitsEveryMenuBar() {
        let plain = NSImage.statusIcon(waiting: nil), dotted = NSImage.statusIcon(waiting: .answer), asking = NSImage.statusIcon(waiting: .request)
        #expect(plain.isTemplate && dotted.isTemplate && asking.isTemplate)
        #expect(plain.size == dotted.size && plain.size == asking.size)
        #expect(plain.accessibilityDescription == "Aside")
        #expect(dotted.accessibilityDescription == "Aside, new answer")
        #expect(asking.accessibilityDescription == "Aside, Claude needs your permission")
    }
}
