import Foundation
import Testing
@testable import AsideCore

struct WhisperTests {
    private func number(_ draft: String, decimal: String = ".") -> String? { Whisper.sum(draft, decimalSeparator: decimal) }

    @Test(arguments: [
        ("18% of 4200", "756"), ("12.5 % of 80", "10"), ("3*4", "12"), ("3 + 4 =", "7"), ("12 / 4", "3"), ("10 - 12.5", "-2.5"),
        ("(12-5)*3", "21"), ("0.1+0.2", "0.3"), ("1,200 * 3", "3600"), ("7 × 8", "56"), ("9 ÷ 2?", "4.5"), ("2^10", "1024"), ("1 / 3", "0.3333333333"),
    ]) func answersSums(draft: String, result: String) { #expect(number(draft) == result) }

    /// A wrong whisper is worse than none.
    @Test(arguments: [
        "24/7", "2026-12-30", "30/12/2026", "555-0100", "+49 30 1234567", "1-800-555-0199", "42", "-5", "(5)", "3.5.1", "1,2 + 3", "12 34 + 1",
        "5 / 0", "18%", "18% of", "50% + 3", "what is 3 + 4 apples", "a + b", "pi * 2", "", " ", "3 +", "9^999", "192.168.0.1", "1 + 2\n3",
    ]) func leavesOtherTextAlone(draft: String) { #expect(number(draft) == nil) }

    @Test func readsNumbersTheWayTheUserWritesThem() {
        #expect(number("1,5 * 2", decimal: ",") == "3")
        #expect(number("1.200 + 1", decimal: ",") == "1201")
        #expect(number("1.5 * 2", decimal: ",") == nil)
    }

    private static let chats = [
        "How do I rebase my branch onto main?", "what is a monad", "Convert 5 miles to km", "how do i bake a cake",
        "sort a python list by two keys", "Explain Tailscale", "what's the weather in Delhi", "write a letter to my landlord about the heating",
        "is it safe to delete node_modules",
    ]
    private let memory = QuestionMemory(chats.map { AskedQuestion(chatID: UUID(), text: $0, date: .now) })

    @Test(arguments: [
        ("rebase onto main", 0), ("how can I rebase a branch on main", 0), ("rebasing my branch onto main", 0), ("what are monads?", 1),
        ("convert 5 miles to km", 2), ("sorting a list by two keys in python", 4), ("what is tailscale", 5), ("can i safely delete node_modules", 8),
    ]) func remembersTheSameQuestion(draft: String, place: Int) {
        #expect(memory.match(draft)?.text == Self.chats[place])
    }

    @Test(arguments: [
        "how do i", "how do i bake bread", "convert 8 miles to km", "reverse a python list", "main", "what's the weather in Delhi", "explain", "",
        "write a letter to my bank", "rebase", "delete my account", "what is a", "how do I merge my branch into main",
    ]) func staysSilentForAnotherQuestion(draft: String) { #expect(memory.match(draft) == nil) }

    @Test func prefersTheNewestOfTheSame() {
        let old = AskedQuestion(chatID: UUID(), text: "what is a monad", date: .distantPast)
        let new = AskedQuestion(chatID: UUID(), text: "What is a monad?", date: .now)
        #expect(QuestionMemory([old, new]).match("what is a monad") == new)
        #expect(QuestionMemory([new, old]).match("what is a monad") == new)
    }

    @Test func isFastEnoughForEachKey() {
        let many = QuestionMemory((0..<2000).map { AskedQuestion(chatID: UUID(), text: "how do i install package \($0) with tool \($0 % 7) on linux", date: .now) })
        let start = Date.now
        for _ in 0..<20 { _ = many.match("how do i install something with a tool on linux") }
        #expect(Date.now.timeIntervalSince(start) / 20 < 0.05)
    }
}
