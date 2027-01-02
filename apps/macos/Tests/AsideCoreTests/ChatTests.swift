import Combine
import Foundation
import ImageIO
import Testing
@testable import AsideCore

/// These tests run a small script in place of `claude`, so they need no login or network.
@MainActor
struct ChatTests {
    private static let fakeClaude = #"""
    #!/bin/sh
    text() { echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$1"'"}}}'; }
    block() { echo '{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"'"$1"'"}}}'; }
    result() { echo '{"type":"result","is_error":'"$1"',"terminal_reason":"'"$2"'","result":"'"$3"'"}'; }
    while read -r line; do
      case "$line" in
        *interrupt*) [ "$silent" ] || { text late; result true aborted_streaming ""; } ;;
        *'"initialize"'*) echo '{"type":"control_response","response":{"response":{"models":[{"value":"opus","displayName":"Opus 5.6"}]}}}' ;;
        *set_model*) echo '{"type":"control_response"}' ;;
        *'our chat so far'*'our chat so far'*|*hang*hang*|*noisy*noisy*) text repeated; result false completed repeated ;;
        *'our chat so far'*Canberra*) text reminded; result false completed reminded ;;
        *silent*) silent=1 ;;
        *'only sonnet'*)
          case "$*" in
            *'--model sonnet'*) text good; result false completed good ;;
            *'--model haiku'*) exit 1 ;;
          esac ;;
        *hang*) text partial ;;
        *'open page'*) echo '{"type":"control_request","request_id":"r","request":{"subtype":"can_use_tool","tool_name":"WebFetch","input":{"url":"https://example.com/a"}}}' ;;
        *behavior*) case "$line" in *allow*) text opened ;; *) text refused ;; esac; result false completed done ;;
        *'about me'*) case "$*" in *'lives in Delhi'*) text knows ;; *) text unknown ;; esac; result false completed done ;;
        *logout*) echo '{"type":"assistant","error":"authentication_failed"}'; result true api_error "Not logged in" ;;
        *search*) block server_tool_use; block text; text found; result false completed found ;;
        *offline*) echo '{"type":"system","subtype":"api_retry","attempt":3,"error_status":null}' ;;
        *'"image"'*'<selection-'*) text both; result false completed both ;;
        *'"image"'*) text seen; result false completed seen ;;
        *'You: sonnet'*) text reminded; result false completed reminded ;;
        *'which model'*)
          case "$*$line" in
            *'--model haiku'*exit*) text partial; exit 1 ;;
            *'--model haiku'*) text partial; result true api_error overloaded ;;
            *'--model opus'*) text opus; result false completed opus ;;
            *) text sonnet; result false completed sonnet ;;
          esac ;;
        *'"document"'*'why?'*) text read; result false completed read ;;
        *'no longer available: notes.txt.'*) text noted; result false completed noted ;;
        *'our chat so far'*'no longer available: an image.'*) text noted; result false completed noted ;;
        *'<selection-'*'error 42'*'why?'*) text explained; result false completed explained ;;
        *crash*) exit 1 ;;
        *outdated*) exec >&-; sleep 0.1; printf "warning\nerror: unknown option '--tools'\n\n" >&2; exit 1 ;;
        *noisy*) yes noise | head -n 50000 >&2; text partial; echo 'the reason' >&2; exit 1 ;;
        *helper*) sleep 8 >/dev/null & echo 'the reason' >&2; exit 1 ;;
        *) text Can; text berra; result false completed Canberra ;;
      esac
    done
    """#

    func makeChat(slowDelay: TimeInterval = 20) throws -> Chat {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Self.fakeClaude.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return Chat(slowDelay: slowDelay, findClaude: { file })
    }

    func wait(for condition: () -> Bool) async throws {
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

    @Test func learnsTheVersionsOfTheModels() async throws {
        let chat = try makeChat()
        #expect(chat.name(of: .opus) == "Opus")
        chat.prepare()
        try await wait { chat.name(of: .opus) == "Opus 5.6" }
        #expect(chat.name(of: .sonnet) == "Sonnet")
    }

    @Test func tellsTheTimeWithEachQuestion() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let note = Chat.clock(at: Date(timeIntervalSince1970: 1_798_310_460), in: zone)
        // The rest depends on the region of the Mac.
        #expect(note.contains("2026"))
        #expect(note.contains(":41"))
        #expect(note.contains("America/New_York"))
    }

    @Test func opensOnlyLinksFromTheUser() async throws {
        let chat = try makeChat()
        chat.send("open page")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[0].answer == "refused")
        chat.send("open page https://example.com/a", isFromButton: true)
        try await wait { !chat.isAnswering }
        #expect(chat.turns[1].answer == "refused")
        chat.send("open page example.com/a, please")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[2].answer == "opened")
        #expect(chat.isFromUser("https://www.example.com/a/"))
        for link in ["https://example.com/a?name=Kim", "https://example.com", "https://evil.com/example.com/a", "file:///etc/hosts", ""] {
            #expect(!chat.isFromUser(link))
        }
    }

    @Test func instructionsCountFromTheNextChat() async throws {
        let chat = try makeChat()
        chat.prepare()
        chat.instructions = "The user lives in Delhi."
        chat.send("about me")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[0].answer == "knows")
        chat.instructions = ""
        chat.send("about me")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[1].answer == "knows")
        chat.startNewChat()
        chat.send("about me")
        try await wait { !chat.isAnswering }
        #expect(chat.turns[0].answer == "unknown")
    }

    @Test func searchesUntilTheFirstWordsArrive() async throws {
        let chat = try makeChat()
        var answers: [String] = []
        let subscription = chat.$activity.removeDuplicates().dropFirst().sink { _ in
            answers.append(chat.turns[0].answer)
        }
        defer { subscription.cancel() }
        chat.send("search")
        try await wait { !chat.isAnswering }
        #expect(answers == ["", "found"])
    }

    @Test func ignoresEmptyQuestions() throws {
        let chat = try makeChat()
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
    }

    @Test func bringsBackTheLastChatAndRemindsClaudeOnce() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.startNewChat()
        #expect(chat.turns.isEmpty)
        // Starting a process changes this, so it shows whether New Chat's process is used again.
        let startedAt = chat.startedAt
        chat.bringBackLastChat()
        #expect(chat.lastChat.isEmpty)
        for question in ["next", "again"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.question) == ["hello", "next", "again"])
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded", "Canberra"])
        #expect(chat.startedAt == startedAt)
    }

    @Test func newChatStopsTheAnswerItKeeps() async throws {
        let chat = try makeChat()
        chat.send("hang")
        try await wait { chat.turns[0].answer == "partial" }
        chat.startNewChat(shownCount: 4)
        chat.bringBackLastChat()
        #expect(!chat.isAnswering)
        #expect(chat.turns[0].wasStopped)
        #expect(chat.turns[0].answer == "part")
    }

    @Test func keepsTheLastChatUntilTheNextQuestion() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.startNewChat()
        // An empty chat must not replace it, and neither must an empty question.
        chat.startNewChat()
        chat.send(" ")
        #expect(chat.lastChat.map(\.question) == ["hello"])
        chat.send("next")
        #expect(chat.lastChat.isEmpty)
        chat.bringBackLastChat()
        #expect(chat.turns.map(\.question) == ["next"])
        try await wait { !chat.isAnswering }
        #expect(chat.turns[0].answer == "Canberra")
    }

    @Test func bringsBackTheLastChatOnANewDay() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.startNewChat()
        chat.startedAt = .distantPast
        chat.bringBackLastChat()
        #expect(Calendar.current.isDateInToday(chat.startedAt))
        chat.send("next")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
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

    @Test func saysWhenClaudeIsSilentUntilItsNextOutput() async throws {
        let chat = try makeChat(slowDelay: 0.1)
        var changes: [Bool] = []
        let subscription = chat.$isSlow.sink { changes.append($0) }
        defer { subscription.cancel() }
        chat.send("silent")
        try await wait { chat.isSlow }
        // Makes the fake print a line that Aside does not need.
        chat.model = .opus
        try await wait { changes == [false, true, false, true] }
        #expect(chat.isAnswering)
    }

    @Test func isNeverSlowAfterTheAnswerEnds() async throws {
        var chats: [Chat] = []
        for question in ["hello", "crash", "offline"] {
            let chat = try makeChat(slowDelay: 0.1)
            chat.send(question)
            try await wait { !chat.isAnswering }
            chats.append(chat)
        }
        for end in [{ $0.stop(shownCount: 0) }, { $0.startNewChat() }] as [(Chat) -> Void] {
            for waitsForNotice in [false, true] {
                let chat = try makeChat(slowDelay: 0.1)
                chat.send("silent")
                if waitsForNotice { try await wait { chat.isSlow } }
                end(chat)
                chats.append(chat)
            }
        }
        #expect(chats.allSatisfy { !$0.isSlow })
        try await Task.sleep(for: .milliseconds(300))
        #expect(chats.allSatisfy { !$0.isSlow })
    }

    @Test func retryWhenSlowAsksANewProcess() async throws {
        let chat = try makeChat(slowDelay: 0.1)
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.send("hang")
        try await wait { chat.isSlow && chat.turns[1].answer == "partial" }
        chat.retry()
        #expect(!chat.isSlow)
        try await wait { !chat.isAnswering }
        chat.send("hello again")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["hello", "hang", "hello again"])
        // The new process hears the earlier turns once, without the unfinished answer.
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded", "Canberra"])
    }

    @Test func retryWorksWhenAStoppedQuestionNeverEnds() async throws {
        let chat = try makeChat(slowDelay: 0.1)
        chat.send("silent")
        chat.stop(shownCount: 0)
        chat.send("hello")
        try await wait { chat.isSlow }
        chat.retry()
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["", "Canberra"])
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

    @Test func sendsTheQuoteWithOneQuestionOnly() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        #expect(chat.turns.isEmpty)
        chat.send("why?")
        #expect(chat.quote == nil)
        try await wait { !chat.isAnswering }
        chat.send("why?")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.quote) == [Quote("error 42"), nil])
        #expect(chat.turns.map(\.answer) == ["explained", "Canberra"])
    }

    @Test func keepsTheQuoteUntilThereIsAQuestion() throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
        #expect(chat.quote == Quote("error 42"))
    }

    @Test func retrySendsTheSameQuoteAndKeepsANewerOne() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.send("offline")
        try await wait { !chat.isAnswering }
        chat.quote = Quote("newer")
        chat.retry()
        #expect(chat.turns.map(\.quote) == [Quote("error 42")])
        #expect(chat.quote == Quote("newer"))
    }

    @Test func remindsClaudeOfTheQuoteAfterARestart() async throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        for question in ["why?", "crash", "after the restart"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.answer) == ["explained", "", "explained"])
    }

    @Test func retryReplacesAGoodAnswer() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.retry()
        #expect(chat.turns.map(\.answer) == [""])
        try await wait { !chat.isAnswering }
        // "reminded" would mean that claude was told its old answer.
        #expect(chat.turns.map(\.answer) == ["Canberra"])
        chat.send("next")
        try await wait { !chat.isAnswering }
        chat.retry()
        try await wait { !chat.isAnswering }
        // Only a new process needs to hear about the earlier turn.
        #expect(chat.turns.map(\.question) == ["hello", "next"])
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
    }

    @Test func retryReplacesAStoppedAnswer() async throws {
        let chat = try makeChat()
        chat.send("hang")
        try await wait { chat.turns[0].answer == "partial" }
        chat.stop(shownCount: 4)
        chat.retry()
        try await wait { chat.turns[0].answer == "partial" }
        #expect(!chat.turns[0].wasStopped)
        #expect(chat.isAnswering)
    }

    @Test func retrySendsTheQuoteAndAttachmentsOfAGoodAnswer() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.quote = Quote("error 42")
        chat.send("why?")
        try await wait { !chat.isAnswering }
        let newer = try await attachImage(to: chat)
        chat.quote = Quote("newer")
        chat.retry()
        #expect(chat.isAnswering)
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["both"])
        #expect(chat.turns[0].quote == Quote("error 42"))
        #expect(chat.turns[0].attachments == [image])
        #expect(chat.quote == Quote("newer"))
        #expect(chat.attachments == [newer])
    }

    @Test func failedRetryBringsBackTheOldAnswer() async throws {
        for (question, problem) in [
            ("which model", Problem.other("overloaded")),
            ("which model, then exit", .other("Claude stopped unexpectedly.")),
        ] {
            let chat = try makeChat()
            chat.send(question)
            try await wait { !chat.isAnswering }
            chat.model = .haiku
            chat.retry()
            try await wait { !chat.isAnswering }
            #expect(chat.turns.map(\.answer) == ["sonnet"])
            #expect(chat.turns[0].problem == problem)
            // The next process has to hear the answer it did not give itself.
            chat.send("next")
            try await wait { !chat.isAnswering }
            #expect(chat.turns.map(\.answer) == ["sonnet", "reminded"])
        }
    }

    @Test func retryAsksTheNewModelAndForgetsTheOldAnswer() async throws {
        let chat = try makeChat()
        chat.send("which model")
        try await wait { !chat.isAnswering }
        chat.model = .opus
        chat.retry()
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["opus"])
        // A later problem must not bring back an answer to another question.
        chat.send("crash")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["which model", "crash"])
        #expect(chat.turns.map(\.answer) == ["opus", ""])
    }

    @Test func stoppingARetryBeforeItsTextBringsBackTheOldAnswer() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        chat.retry()
        chat.stop(shownCount: 0)
        #expect(!chat.isAnswering)
        #expect(chat.turns.map(\.answer) == ["Canberra"])
        #expect(!chat.turns[0].wasStopped)
        chat.send("next")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
    }

    @Test func aSuccessfulRetryForgetsTheOldAnswer() async throws {
        let chat = try makeChat()
        chat.send("which model")
        try await wait { !chat.isAnswering }
        #expect(chat.replaced == nil)
        chat.model = .opus
        chat.retry()
        #expect(chat.replaced != nil)
        try await wait { !chat.isAnswering }
        #expect(chat.replaced == nil)
    }

    @Test func theAnswerBeforeARetryComesBack() async throws {
        let chat = try makeChat()
        chat.send("which model")
        try await wait { !chat.isAnswering }
        #expect(chat.older == nil)
        chat.model = .opus
        chat.retry()
        // Not while the new answer arrives.
        chat.bringBackOlder()
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["opus"])
        chat.bringBackOlder()
        #expect(chat.turns.map(\.answer) == ["sonnet"])
        chat.bringBackOlder()
        #expect(chat.turns.map(\.answer) == ["opus"])
        chat.bringBackOlder()
        // The next process has to hear the answer that it did not give itself.
        chat.send("next")
        #expect(chat.older == nil)
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["sonnet", "reminded"])
    }

    @Test func aFailedRetryKeepsTheAnswerBeforeThat() async throws {
        let chat = try makeChat()
        chat.send("which model")
        try await wait { !chat.isAnswering }
        chat.model = .opus
        chat.retry()
        try await wait { !chat.isAnswering }
        chat.model = .haiku
        chat.retry()
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["opus"])
        #expect(chat.older?.answer == "sonnet")
        chat.startNewChat()
        #expect(chat.older == nil)
    }

    @Test func aSilentRetryKeepsTheOldAnswerForTheNextOne() async throws {
        let chat = try makeChat(slowDelay: 0.2)
        chat.send("only sonnet")
        try await wait { !chat.isAnswering }
        chat.model = .opus
        chat.retry()
        try await wait { chat.isSlow }
        chat.model = .haiku
        chat.retry()
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["good"])
        #expect(chat.turns[0].problem == .other("Claude stopped unexpectedly."))
    }

    @Test func anEditedQuestionTakesThePlaceOfTheLastOne() async throws {
        let chat = try makeChat()
        chat.send("hello")
        try await wait { !chat.isAnswering }
        let image = try await attachImage(to: chat)
        chat.quote = Quote("error 42")
        chat.send("wyh?")
        try await wait { !chat.isAnswering }
        let chatID = chat.turns[1].chatID
        chat.quote = Quote("newer")
        chat.replaceLastQuestion(with: " \n ")
        #expect(chat.turns.map(\.question) == ["hello", "wyh?"])
        chat.replaceLastQuestion(with: " why? ")
        // Only one question can be asked at a time.
        chat.replaceLastQuestion(with: "too early")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["hello", "why?"])
        #expect(chat.turns.map(\.answer) == ["Canberra", "reminded"])
        // What was added during the edit goes with it.
        #expect(chat.turns[1].quote == Quote("newer"))
        #expect(chat.turns[1].attachments == [image])
        #expect(chat.turns[1].chatID == chatID)
        #expect(chat.quote == nil)
    }

    /// They must not get lost with the attempt, and must not stay with the old question.
    @Test func aFailedEditGivesBackWhatWasAdded() async throws {
        let chat = try makeChat()
        let old = try await attachImage(to: chat)
        chat.send("only sonnet")
        try await wait { !chat.isAnswering }
        let new = try await attachImage(to: chat)
        chat.quote = Quote("newer")
        chat.model = .haiku
        chat.replaceLastQuestion(with: "only sonnet exactly")
        #expect(chat.turns[0].attachments == [old, new])
        #expect(chat.attachments.isEmpty)
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.question) == ["only sonnet"])
        #expect(chat.turns[0].attachments == [old])
        #expect(chat.attachments == [new])
        #expect(chat.quote == Quote("newer"))
    }

    @Test func aFailedEditBringsBackTheOldQuestion() async throws {
        for (question, problem) in [
            ("which model exactly", Problem?.some(.other("overloaded"))),
            // Stopped before it had any text.
            ("silent", nil),
        ] {
            let chat = try makeChat()
            chat.send("which model")
            try await wait { !chat.isAnswering }
            let old = chat.turns[0]
            chat.model = .haiku
            chat.replaceLastQuestion(with: question)
            #expect(chat.turns.map(\.question) == [question])
            if problem == nil { chat.stop(shownCount: 0) }
            try await wait { !chat.isAnswering }
            #expect(chat.turns.map(\.question) == ["which model"])
            #expect(chat.turns.map(\.answer) == ["sonnet"])
            #expect(chat.turns[0].id == old.id)
            #expect(chat.turns[0].problem == problem)
        }
    }

    @Test func retryWithoutClaudeKeepsTheOldAnswer() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Self.fakeClaude.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        var isInstalled = true
        let chat = Chat(findClaude: { isInstalled ? file : nil })
        chat.send("hello")
        try await wait { !chat.isAnswering }
        isInstalled = false
        chat.retry()
        #expect(chat.turns.map(\.answer) == ["Canberra"])
        #expect(chat.turns[0].problem == .notInstalled)
    }

    @Test func newChatClearsTheQuote() throws {
        let chat = try makeChat()
        chat.quote = Quote("error 42")
        chat.startNewChat()
        #expect(chat.quote == nil)
    }

    /// Pastes a generated image and waits until it is above the input.
    private func attachImage(to chat: Chat) async throws -> Attachment {
        chat.attach([.image(try AttachedImageTests.source(width: 40, height: 20))])
        #expect(await chat.loading?.value == true)
        return try #require(chat.attachments.last)
    }

    private func attachFile(_ name: String, _ contents: Data, to chat: Chat) async throws -> Bool? {
        chat.attach([.file(try AttachmentTests.file(name, contents))])
        return await chat.loading?.value
    }

    @Test func sendsAttachmentsWithOneQuestionOnly() async throws {
        let chat = try makeChat()
        let images = [try await attachImage(to: chat), try await attachImage(to: chat)]
        chat.send(" \n ")
        #expect(chat.turns.isEmpty)
        #expect(chat.attachments == images)
        chat.send("what is this?")
        #expect(chat.attachments.isEmpty)
        try await wait { !chat.isAnswering }
        chat.send("again")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.attachments) == [images, []])
        #expect(chat.turns.map(\.answer) == ["seen", "Canberra"])
    }

    @Test func sendsTheTextOfAFile() async throws {
        let chat = try makeChat()
        #expect(try await attachFile("notes.txt", Data("error 42".utf8), to: chat) == true)
        chat.send("why?")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["read"])
    }

    @Test func sendsAnImageAndAQuoteTogether() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        chat.quote = Quote("error 42")
        chat.send("why?")
        try await wait { !chat.isAnswering }
        #expect(chat.turns.map(\.answer) == ["both"])
    }

    @Test func retrySendsTheSameAttachmentsAndKeepsNewerOnes() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.send("offline")
        try await wait { !chat.isAnswering }
        let newer = try await attachImage(to: chat)
        chat.retry()
        #expect(chat.turns.map(\.attachments) == [[image]])
        #expect(chat.attachments == [newer])
    }

    @Test func remindsClaudeThatAnImageIsGoneAfterARestart() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        for question in ["what is this?", "crash", "after the restart"] {
            chat.send(question)
            try await wait { !chat.isAnswering }
        }
        #expect(chat.turns.map(\.answer) == ["seen", "", "noted"])
    }

    @Test func reminderHasTheTextOfFilesThatFit() throws {
        let text = String(repeating: "a", count: 1000)
        let files = try [("notes.txt", Data(text.utf8)), ("report.pdf", AttachmentTests.pdf(pages: 1))]
            .map { try Attachment(.file(AttachmentTests.file($0, $1))) }
        var turn = Turn(question: "why?", attachments: files)
        turn.answer = "because"
        let full = Chat.reminder(of: [turn])
        #expect(full.contains("<file-\(turn.id)>\n\(text)\n</file-\(turn.id)>"))
        #expect(full.contains("no longer available: report.pdf."))
        // A file that does not fit must not push out the chat itself.
        let short = Chat.reminder(of: [turn], limit: 500)
        #expect(!short.contains(text))
        #expect(short.contains("no longer available: notes.txt, report.pdf."))
        #expect(short.contains("why?\n\nYou: because"))
    }

    @Test func newChatClearsAttachments() async throws {
        let chat = try makeChat()
        _ = try await attachImage(to: chat)
        #expect(try await attachFile("empty.txt", Data(), to: chat) == false)
        chat.startNewChat()
        #expect(chat.attachments.isEmpty)
        #expect(chat.refusal == nil)

        chat.attach([.image(try AttachedImageTests.source(width: 40, height: 20))])
        let loading = chat.loading
        chat.startNewChat()
        #expect(await loading?.value == false)
        #expect(chat.attachments.isEmpty)
        _ = try await attachImage(to: chat)
        #expect(chat.attachments.count == 1)
    }

    @Test func attachmentsKeepTheirOrder() async throws {
        let chat = try makeChat()
        chat.attach([.image(try AttachedImageTests.source(width: 3000, height: 3000, isNoise: true))])
        chat.attach([.file(try AttachmentTests.file("notes.txt", Data("text".utf8)))])
        #expect(await chat.loading?.value == true)
        #expect(chat.attachments.map(\.name) == [nil, "notes.txt"])
    }

    @Test func refusesMoreThanFiveFiles() async throws {
        let chat = try makeChat()
        let file = try AttachmentTests.file("notes.txt", Data("text".utf8))
        chat.attach(Array(repeating: .file(file), count: 7))
        #expect(await chat.loading?.value == false)
        #expect(chat.attachments.count == 5)
        #expect(chat.refusal == "Only 5 files fit in one question.")
        chat.remove(chat.attachments[0])
        #expect(chat.attachments.count == 4)
        #expect(chat.refusal == nil)
    }

    @Test func limitsTextAndPagesForTheWholeQuestion() async throws {
        let chat = try makeChat()
        #expect(try await attachFile("a.txt", Data(repeating: 97, count: 60_000), to: chat) == true)
        #expect(try await attachFile("b.txt", Data(repeating: 97, count: 40_001), to: chat) == false)
        #expect(chat.refusal == "b.txt doesn't fit. All files together can have up to \(100_000.formatted()) characters.")
        #expect(try await attachFile("c.txt", Data(repeating: 97, count: 40_000), to: chat) == true)
        #expect(chat.refusal == nil)
        #expect(try await attachFile("a.pdf", AttachmentTests.pdf(pages: 60), to: chat) == true)
        #expect(try await attachFile("b.pdf", AttachmentTests.pdf(pages: 41), to: chat) == false)
        #expect(chat.refusal == "b.pdf doesn't fit. All files together can have up to 100 pages.")
        chat.dismissRefusal()
        #expect(chat.refusal == nil)
        #expect(chat.attachments.map(\.name) == ["a.txt", "c.txt", "a.pdf"])
    }

    @Test func countsSeveralRefusals() async throws {
        let chat = try makeChat()
        chat.attach(try ["a.txt", "b.txt", "c.txt"].map { .file(try AttachmentTests.file($0, Data())) })
        #expect(await chat.loading?.value == false)
        #expect(chat.refusal == "a.txt is empty. 2 more could not be added.")
        chat.send("hello")
        #expect(chat.refusal == nil)
    }

    @Test func sendingALargeImageDoesNotFreezeTheBox() async throws {
        // This `claude` is still starting, so it reads nothing.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "#!/bin/sh\nexec sleep 5".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let chat = Chat(findClaude: { file })
        chat.attach([.image(try AttachedImageTests.source(width: 1000, height: 1000, isNoise: true))])
        #expect(await chat.loading?.value == true)
        let start = ContinuousClock.now
        chat.send("what is this?")
        #expect(ContinuousClock.now - start < .seconds(2))
        chat.quit()
    }

    @Test func refusesAnUnreadableImage() async throws {
        let chat = try makeChat()
        let image = try await attachImage(to: chat)
        chat.attach([.image(try #require(CGImageSourceCreateWithData(Data(repeating: 0, count: 100) as CFData, nil)))])
        #expect(await chat.loading?.value == false)
        #expect(chat.attachments == [image])
        #expect(chat.refusal == "The image can't be read.")
    }

    /// Uses the real `claude` and your plan. Run with `ASIDE_LIVE=1 swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ASIDE_LIVE"] == "1"))
    func realClaudeReadsAttachments() async throws {
        let chat = Chat()
        _ = try await attachImage(to: chat)
        #expect(try await attachFile("notes.txt", Data("The code word is walrus.".utf8), to: chat) == true)
        #expect(try await attachFile("report.pdf", AttachmentTests.pdf(pages: 3), to: chat) == true)
        chat.send("Which colour fills the image, what is the code word, and how many pages has the PDF? Three words.")
        while chat.isAnswering { try await Task.sleep(for: .milliseconds(50)) }
        let answer = chat.turns[0].answer.lowercased()
        #expect(answer.contains("red") && answer.contains("walrus") && (answer.contains("3") || answer.contains("three")))
        chat.quit()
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
