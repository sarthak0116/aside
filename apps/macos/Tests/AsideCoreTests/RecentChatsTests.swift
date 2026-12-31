import Foundation
import Testing
@testable import AsideCore

/// Every test has its own temporary folder, so saved chats are never touched.
@MainActor
struct RecentChatsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/Chats")
    private let recent: RecentChats

    init() { recent = RecentChats(folder: folder, countLimit: 20) }

    private func turn(_ question: String, _ answer: String = "answer", chat: UUID, at seconds: Double = 0) -> Turn {
        Turn(question: question, answer: answer, chatID: chat, date: Date(timeIntervalSinceReferenceDate: seconds))
    }

    private func file(of id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    private func permissions(of url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }

    @Test func remembersOnlyAnsweredQuestionsThatStandAlone() async {
        var quoted = turn("explain this function", chat: UUID())
        quoted.quote = Quote("a")
        var stopped = turn("why is the sky blue", chat: UUID())
        stopped.wasStopped = true
        let good = UUID()
        for turns in [[quoted], [stopped], [turn("hello there", chat: good), turn("what is a monad", chat: good)]] { recent.save(turns) }
        func memory() async -> QuestionMemory { await withCheckedContinuation { next in recent.readQuestions { next.resume(returning: $0) } } }
        let first = await memory()
        #expect(first.match("what is a monad")?.chatID == good)
        #expect(first.match("explain this function") == nil)
        #expect(first.match("why is the sky blue") == nil)
        var deletions = 0
        recent.onDelete = { deletions += 1 }
        recent.delete(good)
        #expect(deletions == 1)
        #expect(await memory().match("what is a monad") == nil)
        recent.clear()
        #expect(deletions == 2)
    }

    @Test func bringsBackEverythingButFiles() throws {
        let id = UUID()
        let image = try Attachment(.image(AttachedImageTests.source(width: 4, height: 4)))
        let notes = try Attachment(.file(AttachmentTests.file("notes.txt", Data("secret text".utf8))))
        var first = turn("why?", "because", chat: id, at: 1)
        first.quote = Quote(String(repeating: "q", count: Quote.limit + 1))
        first.attachments = [notes, image]
        var second = turn("and?", "par", chat: id, at: 2)
        second.wasStopped = true
        recent.save([first, second])

        let turns = try #require(recent.turns(of: id))
        #expect(turns.map(\.question) == ["why?", "and?"])
        #expect(turns.map(\.answer) == ["because", "par"])
        #expect(turns.map(\.quote) == [first.quote, nil])
        #expect(turns.map(\.wasStopped) == [false, true])
        #expect(turns.map(\.date) == [first.date, second.date])
        #expect(turns.allSatisfy { $0.chatID == id && $0.problem == nil })
        #expect(turns[0].attachments.map(\.name) == ["notes.txt", nil])
        #expect(try !String(contentsOf: file(of: id), encoding: .utf8).contains("secret text"))
        #expect(Chat.reminder(of: turns).contains("no longer available: notes.txt, an image."))
        // There is nothing left to send, so asking again must not send empty files.
        #expect(ClaudeProcess.content("why?", with: turns[0].attachments) as? String == "why?")
    }

    @Test func keepsFailedQuestionsSoTheyCanBeAskedAgain() throws {
        let id = UUID()
        var broken = turn("two", "par", chat: id)
        broken.problem = .offline
        recent.save([turn("one", chat: id), broken, turn("three", "", chat: id)])
        #expect(recent.turns(of: id)?.map(\.problem) == [
            nil, .other("The answer may be incomplete."), .other("This question was not answered."),
        ])
    }

    @Test func onlyTheUserCanReadTheFiles() throws {
        let id = UUID()
        recent.save([turn("one", chat: id)])
        recent.finish()
        #expect(try permissions(of: folder) == 0o700)
        #expect(try permissions(of: file(of: id)) == 0o600)
    }

    @Test func listsTheNewestFirstWithShortTitles() {
        let (old, new) = (UUID(), UUID())
        recent.save([turn("  new\n chat " + String(repeating: "x", count: 100), chat: new, at: 2)])
        recent.save([turn("old", chat: old, at: 1)])
        #expect(recent.list().map(\.id) == [new, old])
        #expect(recent.list()[0].title == "new chat " + String(repeating: "x", count: 41) + "…")
        // Continuing the old chat moves it up and does not add a second one.
        recent.save([turn("old", chat: old, at: 1), turn("more", chat: old, at: 3)])
        #expect(recent.list().map(\.id) == [old, new])
        #expect(recent.list().map(\.date.timeIntervalSinceReferenceDate) == [3, 2])
    }

    @Test func theLastOfTwoQuickSavesWins() {
        let id = UUID()
        for count in 1...50 { recent.save((1...count).map { turn("\($0)", chat: id) }) }
        #expect(recent.turns(of: id)?.count == 50)
        #expect(recent.list().count == 1)
    }

    @Test func findsAndDeletesChats() async {
        let (tap, sky) = (UUID(), UUID())
        recent.save([turn("Email to my landlord", "The **tap** is leaking.", chat: tap, at: 1), turn("Shorter", "Fix the café tap", chat: tap, at: 2)])
        recent.save([turn("Why is the sky blue?", "Rayleigh " + String(repeating: "light ", count: 100), chat: sky, at: 3)])
        let chats = await withCheckedContinuation { done in recent.readAll { done.resume(returning: $0) } }
        #expect(chats.map(\.id) == [sky, tap])
        func found(_ search: String) -> [UUID] { chats.filter { $0.matches(search) }.map(\.id) }
        #expect(found("") == [sky, tap])
        #expect(found("CAFE landlord") == [tap])
        #expect(found("the") == [sky, tap])
        #expect(found("landlord blue").isEmpty)
        #expect(chats[1].excerpt(for: "leaking") == "…to my landlord The tap is leaking. Shorter Fix the café tap")
        #expect(chats[0].excerpt(for: "rayleigh")?.hasSuffix("…") == true)
        #expect(chats[0].excerpt(for: " ") == nil)
        let entry = RecentChats.Entry(id: UUID(), title: "", date: .now)
        #expect(RecentChats.Contents(entry: entry, text: String(repeating: "字", count: 50) + "天空").excerpt(for: "天空") == "…天空")
        recent.delete(sky)
        #expect(recent.list().map(\.id) == [tap])
    }

    @Test func keepsTwentyChats() {
        let ids = (0..<22).map { _ in UUID() }
        for (index, id) in ids.enumerated() { recent.save([turn("chat", chat: id, at: Double(index))]) }
        #expect(recent.list().map(\.id) == Array(ids.reversed().prefix(20)))
        #expect(!FileManager.default.fileExists(atPath: file(of: ids[0]).path))
    }

    @Test func damagedAndNewerFilesDoNotAffectOtherChats() throws {
        let (good, damaged, newer, cut) = (UUID(), UUID(), UUID(), UUID())
        recent.save([turn("good", chat: good)])
        recent.save([turn("cut", chat: cut)])
        recent.finish()
        try Data([0xFF, 0x00]).write(to: file(of: damaged))
        try Data("{\"version\":2,\"title\":\"new\",\"date\":1}\n[]".utf8).write(to: file(of: newer))
        try Data(Data(contentsOf: file(of: cut)).dropLast(5)).write(to: file(of: cut))
        for index in 0..<25 { recent.save([turn("chat", chat: UUID(), at: Double(index + 1))]) }
        recent.save([turn("good", chat: good, at: 100)])
        #expect(recent.list().count == 20)
        #expect(recent.list()[0].id == good)
        #expect(recent.turns(of: damaged) == nil)
        #expect(recent.turns(of: newer) == nil)
        #expect(recent.turns(of: cut) == nil)
        // A later version of Aside may still read these.
        #expect(FileManager.default.fileExists(atPath: file(of: damaged).path))
        #expect(FileManager.default.fileExists(atPath: file(of: newer).path))
        // Clearing leaves nothing behind.
        recent.clear()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(recent.list().isEmpty)
        recent.save([turn("next", chat: good)])
        #expect(recent.list().count == 1)
    }

    @Test func savesNothingWithoutAnAnswerOrWhenTurnedOff() {
        recent.save([])
        recent.save([turn("one", "", chat: UUID())])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let id = UUID()
        recent.save([turn("one", chat: id)])
        recent.isOn = false
        recent.save([turn("one", chat: id), turn("two", chat: id)])
        #expect(recent.turns(of: id)?.count == 1)
    }

    @Test func quittingRightAfterAnAnswerKeepsIt() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("hello")
        try await ChatTests().wait { !chat.isAnswering }
        chat.quit()
        recent.finish()
        #expect(RecentChats(folder: folder).list().map(\.title) == ["hello"])
    }

    @Test func quittingDoesNotBringBackAClearedChat() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("hello")
        try await ChatTests().wait { !chat.isAnswering }
        recent.clear()
        chat.quit()
        #expect(recent.list().isEmpty)
        chat.send("next")
        try await ChatTests().wait { !chat.isAnswering }
        #expect(recent.list().map(\.title) == ["hello"])
    }

    @Test func newChatKeepsAnUnfinishedAnswerAsStopped() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("hang")
        try await ChatTests().wait { chat.turns[0].answer == "partial" }
        let id = chat.turns[0].chatID
        chat.startNewChat()
        #expect(recent.turns(of: id)?.map(\.wasStopped) == [true])
    }

    @Test func savesAStoppedAnswer() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("hang")
        try await ChatTests().wait { chat.turns[0].answer == "partial" }
        #expect(recent.list().isEmpty)
        chat.stop(shownCount: 4)
        let turns = try #require(recent.turns(of: chat.turns[0].chatID))
        #expect(turns.map(\.answer) == ["part"])
        #expect(turns[0].wasStopped)
    }

    @Test func anEditedQuestionStaysInItsOwnEntry() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("helo")
        try await ChatTests().wait { !chat.isAnswering }
        let id = chat.turns[0].chatID
        chat.replaceLastQuestion(with: "hello")
        try await ChatTests().wait { !chat.isAnswering }
        #expect(recent.list().map(\.id) == [id])
        #expect(recent.list().map(\.title) == ["hello"])
        #expect(recent.turns(of: id)?.map(\.answer) == ["Canberra"])
    }

    @Test func anOpenedChatContinuesInItsOwnEntry() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        chat.send("hello")
        try await ChatTests().wait { !chat.isAnswering }
        let first = chat.turns[0].chatID
        // Opening another chat stops this answer and keeps it.
        chat.startNewChat()
        chat.send("hang")
        try await ChatTests().wait { chat.turns[0].answer == "partial" }
        chat.open(try #require(recent.turns(of: first)), shownCount: 4)
        #expect(!chat.isAnswering)
        #expect(chat.turns.map(\.answer) == ["Canberra"])
        #expect(recent.list().map(\.title) == ["hang", "hello"])

        chat.send("next")
        try await ChatTests().wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
        #expect(recent.list().map(\.title) == ["hello", "hang"])
        #expect(recent.turns(of: first)?.count == 2)
    }

    @Test func openingTheClearedChatUsesTheCopyInMemory() async throws {
        let chat = try ChatTests().makeChat()
        chat.send("hello")
        try await ChatTests().wait { !chat.isAnswering }
        let cleared = chat.turns
        chat.startNewChat()
        // The saved copy differs here, so the test can tell which one was used.
        chat.open([turn("saved", chat: cleared[0].chatID)], shownCount: 0)
        #expect(chat.turns == cleared)
        #expect(chat.lastChat.isEmpty)
    }

    @Test func bringBackUndoesOpeningAChat() async throws {
        let chat = try ChatTests().makeChat()
        chat.send("hello")
        try await ChatTests().wait { !chat.isAnswering }
        chat.open([turn("old", chat: UUID())], shownCount: .max)
        #expect(chat.turns.map(\.question) == ["old"])
        chat.bringBackLastChat()
        #expect(chat.turns.map(\.question) == ["hello"])
        chat.send("next")
        try await ChatTests().wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
    }

    @Test func askingAnOpenedQuestionAgainKeepsOneEntry() async throws {
        let chat = try ChatTests().makeChat()
        recent.follow(chat)
        let id = UUID()
        var failed = turn("hello", "Can", chat: id)
        failed.problem = .offline
        failed.attachments = [Attachment(unavailable: "notes.txt")]
        chat.open([failed], shownCount: 0)
        chat.retry()
        try await ChatTests().wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["noted"])
        #expect(recent.list().map(\.id) == [id])
    }
}
