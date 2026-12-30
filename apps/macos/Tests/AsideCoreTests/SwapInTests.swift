import Foundation
import Testing
@testable import AsideCore

/// Swap In replaces the user's own text, so it is offered only when nothing can get lost.
@MainActor
struct SwapInTests {
    /// Without `claude`, nothing is sent.
    private let chat = Chat(findClaude: { nil })
    private static let answer = "`````rewrite\nnew text\n`````"

    private func turn(_ question: String = "fix", _ quote: Quote? = nil, answer: String = answer) -> Turn {
        Turn(question: question, quote: quote, answer: answer)
    }

    @Test func putsBackTheEndsOfTheSelection() {
        chat.open([turn("fix", Quote("\n  old text \n\n"))], shownCount: 0)
        #expect(chat.canSwapIn(chat.turns[0]))
        #expect(chat.swapIn("new text", for: chat.turns[0]) == "\n  new text \n\n")
    }

    @Test func neverOffersItForAShortenedSelection() {
        chat.open([turn("fix", Quote(String(repeating: "a", count: Quote.limit + 1)))], shownCount: 0)
        #expect(!chat.canSwapIn(chat.turns[0]))
        #expect(chat.swapIn("new text", for: chat.turns[0]) == nil)
    }

    @Test func neverOffersItForAnAnswerThatIsNotWhole() {
        var stopped = turn("fix", Quote("old")), failed = stopped
        stopped.wasStopped = true
        failed.problem = .offline
        for turn in [stopped, failed, turn("fix", nil)] {
            chat.open([turn], shownCount: 0)
            #expect(!chat.canSwapIn(turn))
        }
    }

    @Test func aFollowUpUsesTheSameSelection() {
        chat.open([turn("fix", Quote("old")), turn("shorter")], shownCount: 0)
        #expect(chat.original(of: chat.turns[1])?.text == "old")
        #expect(chat.canSwapIn(chat.turns[1]))
    }

    /// After the first one, nothing is selected any more, and Cmd+V would add a second copy.
    @Test func eachSelectionIsSwappedOnce() {
        chat.open([turn("fix", Quote("old")), turn("shorter")], shownCount: 0)
        #expect(chat.swapIn("new", for: chat.turns[0]) == "new")
        #expect(!chat.canSwapIn(chat.turns[0]))
        #expect(!chat.canSwapIn(chat.turns[1]))
        // The changes can still be shown.
        #expect(chat.original(of: chat.turns[1])?.text == "old")
        // Asking again uses the same selection.
        chat.replaceLastQuestion(with: "longer")
        #expect(!chat.canSwapIn(chat.turns[1]))
    }

    /// Cmd+V would put an older text in its place.
    @Test func aNewSelectionEndsTheOldOne() throws {
        chat.open([turn("fix", Quote("old"))], shownCount: 0)
        chat.select(try #require(Quote("old")))
        #expect(!chat.canSwapIn(chat.turns[0]))
        #expect(chat.quote?.text == "old")
        let new = chat.quote
        chat.open([turn("fix", Quote("one")), turn("fix", new)], shownCount: 0)
        #expect(chat.canSwapIn(chat.turns[1]))
    }

    @Test func aNewSelectionAlsoEndsTheChatThatNewChatKeeps() throws {
        chat.open([turn("fix", Quote("old"))], shownCount: 0)
        chat.startNewChat()
        chat.select(try #require(Quote("other")))
        chat.bringBackLastChat()
        #expect(!chat.canSwapIn(chat.turns[0]))
    }

    /// The selection is long gone.
    @Test func neverOffersItForASavedChat() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recent = RecentChats(folder: folder)
        let saved = turn("fix", Quote(" old "))
        recent.save([saved])
        let turns = try #require(recent.turns(of: saved.chatID))
        #expect(turns[0].quote?.text == "old")
        chat.open(turns, shownCount: 0)
        #expect(chat.original(of: chat.turns[0])?.text == "old")
        #expect(!chat.canSwapIn(chat.turns[0]))
    }

    /// Chats that were saved before Swap In existed.
    @Test func readsOldQuotes() throws {
        let old = Data(#"{"text":"old","isShortened":false,"preview":"old"}"#.utf8)
        let quote = try JSONDecoder().decode(Quote.self, from: old)
        #expect(quote.text == "old")
        #expect(quote.ends == nil)
    }
}
