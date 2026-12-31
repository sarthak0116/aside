import AppKit
@testable import AsideCore
import Testing
@testable import Aside

@MainActor
struct WhisperViewTests {
    private func box() -> (BoxController, BoxState, Chat, NSPasteboard) {
        let chat = Chat(findClaude: { nil }), pasteboard = NSPasteboard.withUniqueName()
        let state = BoxState(copier: Copier(pasteboard: pasteboard))
        return (BoxController(chat: chat, state: state), state, chat, pasteboard)
    }

    @Test func copiesTheResult() throws {
        let (box, state, _, pasteboard) = box()
        #expect(!box.panel.onWhisper())
        state.draft = "18% of 4200"
        #expect(state.whispers.whisper == .number("756"))
        #expect(box.panel.onWhisper())
        #expect(pasteboard.string(forType: .string) == "756")
        #expect(state.draft == "18% of 4200")
        state.draft = ""
        #expect(state.whispers.whisper == nil)
    }

    @Test func opensTheOldChatOnlyAtTheStartOfAChat() {
        let (box, state, chat, _) = box()
        let asked = AskedQuestion(chatID: UUID(), text: "What is a monad?", date: .now)
        box.readQuestions = { $0(QuestionMemory([asked])) }
        var opened: UUID?
        box.onOpenChat = { opened = $0 }
        state.draft = "what is a monad"
        #expect(state.whispers.whisper == nil)
        box.refreshQuestions()
        #expect(state.whispers.whisper == .asked(asked))
        chat.quote = Quote("a selection")
        #expect(state.whispers.whisper == nil)
        chat.quote = nil
        #expect(box.panel.onWhisper())
        #expect(opened == asked.chatID)
        #expect(state.draft.isEmpty)
        chat.open([Turn(question: "a", answer: "b")], shownCount: 0)
        state.draft = "what is a monad"
        #expect(state.whispers.whisper == nil)
        // Deleted chats must not come back.
        chat.startNewChat(shownCount: 0)
        #expect(state.whispers.whisper == .asked(asked))
        box.readQuestions = { $0(QuestionMemory([])) }
        box.refreshQuestions()
        #expect(state.whispers.whisper == nil)
    }

    @Test func saysWhenItWasAsked() throws {
        let calendar = Calendar(identifier: .gregorian), locale = Locale(identifier: "en_GB")
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30)))
        func text(_ year: Int, _ month: Int, _ day: Int) -> String {
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
            return WhisperView.text(of: .asked(AskedQuestion(chatID: UUID(), text: "a\n b", date: date)), in: locale, calendar: calendar, now: now)
        }
        #expect(text(2026, 12, 30) == "You asked this today: “a b”")
        #expect(text(2026, 12, 9) == "You asked this on 9 Dec: “a b”")
        #expect(text(2025, 12, 9) == "You asked this on 9 Dec 2025: “a b”")
        #expect(WhisperView.text(of: .number("4.5"), in: Locale(identifier: "de_DE")) == "= 4,5")
    }

    @Test func downArrowMovesTheCursorInsideTheText() {
        let editor = NSTextView()
        editor.string = "3 + 4"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        #expect(BoxPanel.isAtEnd(of: editor, modifiers: [.numericPad, .function]))
        #expect(!BoxPanel.isAtEnd(of: editor, modifiers: .shift))
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(!BoxPanel.isAtEnd(of: editor, modifiers: []))
        editor.setSelectedRange(NSRange(location: 2, length: 3))
        #expect(!BoxPanel.isAtEnd(of: editor, modifiers: []))
    }
}
