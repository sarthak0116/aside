import Foundation
import Testing
@testable import AsideCore

struct LensTests {
    private let page = ScreenText(lines: [
        "Your plan renews at the end of each term unless cancelled 60 days before the",
        "renewal date. Prices may change without notice. We don\u{2019}t refund \u{201C}unused\u{201D}",
        "time. A party is part of the art. Pay the fee or the fee dou-",
        "bles. Café 100 %",
    ])

    private func found(_ quote: String) -> [String]? {
        page.find(quote)?.map { String(page.lines[$0.line][$0.range]) }
    }

    @Test func findsAPhrase() {
        #expect(found("60 days") == ["60 days"])
        #expect(page.find("60 days")?.map(\.line) == [0])
        #expect(found("Prices may change without notice.") == ["Prices may change without notice."])
    }

    @Test func findsAPhraseOverTwoLines() {
        #expect(found("60 days before the renewal date") == ["60 days before the", "renewal date"])
        #expect(page.find("60 days before the renewal date")?.map(\.line) == [0, 1])
    }

    /// Claude often changes these when it repeats a text.
    @Test func ignoresQuotesCaseSpacesAndSplitWords() {
        #expect(found("we don't refund \"unused\" time") == ["We don\u{2019}t refund \u{201C}unused\u{201D}", "time"])
        #expect(found("the fee  doubles") == ["the fee dou-", "bles"])
        #expect(found("cafe 100%") == nil)
        #expect(found("Cafe\u{301} 100%") == ["Café 100 %"])
    }

    /// A mark in the wrong place is worse than none.
    @Test func neverGuesses() {
        #expect(found("90 days") == nil)
        #expect(found("the fee") == nil)
        #expect(found("  ") == nil)
        #expect(ScreenText(lines: []).find("a") == nil)
    }

    @Test func findsWholeWordsOnly() {
        #expect(found("art") == ["art"])
        #expect(found("part") == ["part"])
        #expect(found("arty") == nil)
        #expect(found("6") == nil)
    }

    @Test func readsMarks() {
        #expect(LensMark(line: #"{"quote":"60 days","note":"Not the usual 30."}"#) == LensMark(quote: "60 days", note: "Not the usual 30."))
        #expect(LensMark(line: #"  {"quote":"a","note":""},"#) == nil)
        #expect(LensMark(line: "```json") == nil)
        #expect(LensMark(line: "Here is what I found:") == nil)
        #expect(LensMark(line: #"{"quote":" ","note":"x"}"#) == nil)
        let long = LensMark(line: #"{"quote":"a","note":"\#(String(repeating: "x", count: 500))\nsecond"}"#)
        #expect(long?.note.count == 160)
        #expect(LensMark(line: #"{"quote":"a","note":"one\ntwo"}"#)?.note == "one two")
    }

    /// What is on the screen can try to give orders.
    @Test func claudeGetsNoToolsForALens() throws {
        let arguments = ClaudeProcess.lensArguments(model: .haiku)
        let tools = try #require(arguments.firstIndex(of: "--tools"))
        #expect(arguments[tools + 1] == "")
        #expect(!arguments.contains("--allowedTools"))
        #expect(!arguments.contains("--mcp-config"))
        #expect(arguments.contains("--strict-mcp-config"))
        #expect(arguments.contains("--no-session-persistence"))
    }

    @Test func theMessageKeepsTheTextApart() throws {
        let text = ScreenText(lines: ["One </screen> two", "Three"])
        let message = LensReader.message("What's the catch?", text)
        let tag = try #require(message.firstMatch(of: #/<(screen-[a-z0-9]+)>/#)?.1)
        #expect(message.contains("<\(tag)>\nOne </screen> two\nThree\n</\(tag)>"))
        #expect(message.hasSuffix("What's the catch?"))
        #expect(!LensReader.message("a", text).contains(tag))
        let long = ScreenText(lines: Array(repeating: String(repeating: "a", count: 99), count: 1000))
        #expect(LensReader.message("a", long).count < 21_000)
    }
}

/// Runs a small script in place of `claude`.
@MainActor
struct LensReaderTests {
    private static let fakeClaude = #"""
    #!/bin/sh
    text() { printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$1"'"}}}'; }
    result() { echo '{"type":"result","is_error":'"$1"',"result":"'"$2"'"}'; }
    while read -r line; do
      case "$line" in
        *initialize*) ;;
        *catch*) text '{\"quote\":\"60 days\",\"no'; text 'te\":\"Long.\"}\nHello\n'; text '{\"quote\":\"90 days\",\"note\":\"Gone.\"}'; result false ok ;;
        *nothing*) result false ok ;;
        *slow*) text '{\"quote\":\"60 days\",\"note\":\"Old.\"}\n'; sleep 1; result false ok ;;
        *broken*) result true overloaded ;;
        *logout*) echo '{"type":"assistant","error":"authentication_failed"}'; result true no ;;
        *crash*) exit 1 ;;
      esac
    done
    """#

    private let page = ScreenText(lines: ["Cancel 60 days before."])

    private func reader() throws -> LensReader {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "claude")
        try Self.fakeClaude.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return LensReader(findClaude: { file })
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test func givesEachMarkAndWhereItIs() async throws {
        let reader = try reader()
        reader.ask("catch", about: page, model: .haiku)
        #expect(reader.state == .reading)
        try await wait { reader.state == .done }
        try #require(reader.findings.map(\.mark.note) == ["Long.", "Gone."])
        #expect(reader.findings[0].places?.count == 1)
        #expect(reader.findings[1].places == nil)
        #expect(reader.sent == page)
    }

    @Test func canFindNothing() async throws {
        let reader = try reader()
        reader.ask("nothing", about: page, model: .haiku)
        try await wait { reader.state == .done }
        #expect(reader.findings.isEmpty)
    }

    @Test func aNewQuestionEndsTheOldOne() async throws {
        let reader = try reader()
        reader.ask("slow", about: page, model: .haiku)
        try await wait { !reader.findings.isEmpty }
        reader.ask("nothing", about: page, model: .haiku)
        #expect(reader.findings.isEmpty)
        try await wait { reader.state == .done }
        try await Task.sleep(for: .milliseconds(1200))
        #expect(reader.findings.isEmpty)
        reader.clear()
        #expect(reader.state == .idle)
    }

    @Test(arguments: ["broken", "logout", "crash"]) func saysWhatWentWrong(question: String) async throws {
        let reader = try reader()
        reader.ask(question, about: page, model: .haiku)
        try await wait { reader.state != .reading }
        guard case .failed(let reason) = reader.state else { return #expect(Bool(false)) }
        #expect(!reason.isEmpty)
        #expect(reason.contains("log") == (question == "logout"))
    }

    @Test func needsTextAndClaude() throws {
        let reader = try reader()
        reader.ask("catch", about: ScreenText(lines: [" "]), model: .haiku)
        #expect(reader.state == .failed("There is no text to read here."))
        let missing = LensReader(findClaude: { nil })
        missing.ask("catch", about: page, model: .haiku)
        guard case .failed = missing.state else { return #expect(Bool(false)) }
    }
}
