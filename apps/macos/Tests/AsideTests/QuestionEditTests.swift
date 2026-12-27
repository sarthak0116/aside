import AppKit
import Combine
import SwiftUI
import Testing
@testable import Aside
@testable import AsideCore

@MainActor
struct QuestionEditTests {
    /// Without `claude`, each question fails at once.
    private let chat = Chat(findClaude: { nil })
    private let state = BoxState()
    private let subscription: AnyCancellable

    init() {
        subscription = chat.$turns.sink { [state] in state.follow($0) }
        chat.open([turn("first"), turn("secnd")], shownCount: 0)
    }

    private func turn(_ question: String) -> Turn { Turn(question: question, answer: "answer to \(question)") }

    private func submit() { state.submit(to: chat, reduceMotion: true) }

    @Test func startsWithTheOldText() {
        #expect(state.startEdit(of: chat))
        #expect(state.edit != nil)
        #expect(state.draft == "secnd")
        // Pressing it again must not throw away what was typed since.
        state.draft = "second"
        #expect(!state.startEdit(of: chat))
        #expect(state.draft == "second")
    }

    @Test func isNotOfferedInAnEmptyChat() {
        chat.startNewChat()
        #expect(!state.startEdit(of: chat))
        #expect(state.edit == nil)
    }

    @Test func isNotOfferedWhileAnAnswerArrives() throws {
        let chat = Chat(findClaude: { URL(filePath: "/bin/cat") })
        defer { chat.quit() }
        chat.send("hello")
        try #require(chat.isAnswering)
        #expect(!state.startEdit(of: chat))
        #expect(state.edit == nil)
    }

    @Test func cancellingBringsBackTheDraft() {
        #expect(!state.cancelEdit())
        state.draft = "follow-up"
        state.startEdit(of: chat)
        state.draft = "second"
        #expect(state.cancelEdit())
        #expect(state.edit == nil)
        #expect(state.draft == "follow-up")
        #expect(chat.turns.map(\.question) == ["first", "secnd"])
        // The changed text is not lost. It waits for the next edit of the same question.
        state.draft = ""
        state.startEdit(of: chat)
        #expect(state.draft == "second")
    }

    /// The old question comes back, because there is no `claude`. The new text must not disappear with the attempt.
    @Test func aFailedAttemptOpensTheEditAgain() {
        state.startEdit(of: chat)
        state.draft = "second"
        submit()
        #expect(chat.turns.map(\.question) == ["first", "secnd"])
        #expect(chat.turns[1].problem == .notInstalled)
        #expect(state.edit != nil)
        #expect(state.draft == "second")
    }

    @Test func aFailedAttemptLeavesADraftAlone() {
        state.draft = "follow-up"
        state.startEdit(of: chat)
        state.draft = "second"
        submit()
        #expect(state.edit == nil)
        #expect(state.draft == "follow-up")
        // It must not open by itself later either.
        state.draft = ""
        chat.startNewChat()
        chat.bringBackLastChat()
        #expect(state.edit == nil)
        state.startEdit(of: chat)
        #expect(state.draft == "second")
    }

    @Test func unchangedTextWorksLikeTryAgain() {
        state.startEdit(of: chat)
        submit()
        #expect(chat.turns[1].problem == .notInstalled)
        #expect(state.edit == nil)
        #expect(state.draft.isEmpty)
    }

    @Test func anAttemptReplacesAFailedQuestion() {
        chat.startNewChat()
        chat.send("helo")
        state.startEdit(of: chat)
        state.draft = "hello"
        submit()
        #expect(chat.turns.map(\.question) == ["hello"])
        #expect(state.edit == nil)
        #expect(state.draft.isEmpty)
    }

    @Test func emptyTextIsNotSent() {
        state.startEdit(of: chat)
        state.draft = " "
        submit()
        #expect(state.edit != nil)
        #expect(chat.turns.map(\.question) == ["first", "secnd"])
    }

    @Test(arguments: 0..<4) func anotherChatEndsTheEdit(route: Int) {
        let cleared = Chat(findClaude: { nil })
        let subscription = cleared.$turns.sink { [state] in state.follow($0) }
        defer { subscription.cancel() }
        cleared.open([turn("old")], shownCount: 0)
        cleared.open([turn("secnd")], shownCount: 0)
        state.startEdit(of: cleared)
        state.draft = "second"
        switch route {
        case 0: cleared.startNewChat()
        case 1: cleared.open([turn("other")], shownCount: 0)
        case 2: cleared.bringBackLastChat()
        default: cleared.retry()
        }
        #expect(state.edit == nil)
        // Now it is an ordinary draft, so the text is still there.
        #expect(state.draft == "second")
        let count = cleared.turns.count
        state.submit(to: cleared, reduceMotion: true)
        #expect(cleared.turns.count == count + 1)
    }

    @Test func anotherChatKeepsTheDraftAndTheChangedText() {
        state.draft = "follow-up"
        state.startEdit(of: chat)
        chat.startNewChat()
        #expect(state.draft == "follow-up")
        chat.bringBackLastChat()
        state.startEdit(of: chat)
        state.draft = "second"
        chat.startNewChat()
        #expect(state.draft == "follow-up\n\nsecond")
    }
}
