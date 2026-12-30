import AppKit
import SwiftUI
import Testing
@testable import Aside
@testable import AsideCore

@MainActor
struct RedlineViewTests {
    /// Never the real clipboard, because the user may be using it.
    private let pasteboard = NSPasteboard.withUniqueName()
    private let chat = Chat(findClaude: { nil })
    private let state: BoxState
    private let controller: BoxController
    private static let answer = "`````rewrite\nThe build is fixed.\n`````"

    init() {
        pasteboard.setString("before", forType: .string)
        state = BoxState(copier: Copier(pasteboard: pasteboard))
        controller = BoxController(chat: chat, state: state)
        for window in controller.windows { window.alphaValue = 0 }
        controller.panel.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        controller.panel.orderFrontRegardless()
        chat.open([Turn(question: "fix", quote: Quote("The build is broken.\n"), answer: Self.answer)], shownCount: 0)
    }

    private func close() { controller.windows.forEach { $0.orderOut(nil) } }

    private var copied: String? { pasteboard.string(forType: .string) }

    private func pressCommandReturn() throws {
        controller.panel.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: controller.panel.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        )))
    }

    @Test func commandReturnSwapsInAndHidesTheBox() throws {
        defer { close() }
        try pressCommandReturn()
        #expect(copied == "The build is fixed.\n")
        // Plain, so that it takes the look of the text around it.
        #expect(pasteboard.data(forType: .rtf) == nil)
        #expect(!controller.panel.isVisible)
        #expect(controller.note.isVisible)
        // The box covers what the note is about.
        controller.show()
        #expect(!controller.note.isVisible)
    }

    @Test func leavesOutTheChangesThatWereTakenBack() async throws {
        defer { close() }
        let id = Rewrites.id(of: chat.turns[0], at: 0)
        await state.rewrites.compare("The build is broken.", with: "The build is fixed.", id: id)
        state.rewrites.toggle(0, in: id)
        #expect(state.rewrites.result(of: id, for: "The build is fixed.") == "The build is broken.")
        state.rewrites.toggle(0, in: id)
        #expect(state.rewrites.result(of: id, for: "The build is fixed.") == "The build is fixed.")
        state.rewrites.toggle(0, in: id)
        controller.copyLastAnswer()
        #expect(copied == "The build is broken.")
        try pressCommandReturn()
        #expect(copied == "The build is broken.\n")
    }

    @Test func commandReturnWithADraftDoesNotSwapIn() throws {
        defer { close() }
        state.draft = "and shorter"
        try pressCommandReturn()
        #expect(copied == "before")
        #expect(controller.panel.isVisible)
    }

    /// The last question decides, because Cmd+Return can also mean Allow.
    @Test func commandReturnIsOnlyForTheLastAnswer() throws {
        defer { close() }
        chat.open(chat.turns + [Turn(question: "thanks", answer: "You're welcome.")], shownCount: 0)
        try pressCommandReturn()
        #expect(copied == "before")
        #expect(controller.panel.isVisible)
        #expect(chat.canSwapIn(chat.turns[0]))
    }

    @Test func neverSwapsInAnUnfinishedRewrite() throws {
        defer { close() }
        chat.open([Turn(question: "fix", quote: Quote("old"), answer: "`````rewrite\nThe build")], shownCount: 0)
        try pressCommandReturn()
        #expect(copied == "before")
        #expect(controller.panel.isVisible)
    }

    // MARK: Marks

    private struct Mark: Equatable {
        let text: String
        var isStruck = false, isUnderlined = false
        var link: String?
    }

    private func marks(_ old: String, _ new: String, without takenBack: Set<Int> = []) -> [Mark] {
        let text = RedlineView.format(Redline(from: old, to: new), without: takenBack)
        return text.runs.map {
            Mark(
                text: String(text[$0.range].characters), isStruck: $0.strikethroughStyle != nil, isUnderlined: $0.underlineStyle != nil,
                link: $0.link?.absoluteString
            )
        }
    }

    /// What is struck is not in the text, and what is underlined is. That also holds for a change that was taken back.
    @Test func marksDoNotDependOnColor() {
        let link = "aside-change:0"
        #expect(marks("It is broken.", "It is fixed.") == [
            Mark(text: "It is "), Mark(text: "broken", isStruck: true, link: link), Mark(text: "fixed", isUnderlined: true, link: link), Mark(text: "."),
        ])
        #expect(marks("It is broken.", "It is fixed.", without: [0]) == [
            Mark(text: "It is "), Mark(text: "broken", isUnderlined: true, link: link), Mark(text: "fixed", isStruck: true, link: link), Mark(text: "."),
        ])
    }

    /// Otherwise nothing could be seen or clicked.
    @Test func showsLineBreaksThatChanged() {
        #expect(marks("one two three\n\nfour five six", "one two three\nfour five six").map(\.text) == ["one two three\n", "↵", "four five six"])
        #expect(marks("one two three\nfour five six", "one two three\n\nfour five six").map(\.text) == ["one two three\n", "↵\n", "four five six"])
    }

    @Test func onlyItsOwnLinksTakeBackChanges() throws {
        #expect(RedlineView.change(in: try #require(URL(string: "aside-change:12"))) == 12)
        #expect(RedlineView.change(in: try #require(URL(string: "https://example.com/12"))) == nil)
    }

    @Test func saysHowManyChangesAreKept() {
        #expect(RedlineView.summary(changeCount: 0, takenBack: 0) == "Nothing changed")
        #expect(RedlineView.summary(changeCount: 1, takenBack: 0) == "1 change. Click it to take it back.")
        #expect(RedlineView.summary(changeCount: 3, takenBack: 0) == "3 changes. Click one to take it back.")
        #expect(RedlineView.summary(changeCount: 3, takenBack: 1) == "2 of 3 changes kept")
    }
}
