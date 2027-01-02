import AppKit
import SwiftUI
import Testing
@testable import Aside
@testable import AsideCore

/// What changes in place must not move what is beside it.
@MainActor
struct SteadyTextTests {
    private let state = BoxState(copier: Copier(pasteboard: .withUniqueName()))

    private func show(_ view: some View, width: CGFloat, height: CGFloat) async throws -> NSWindow {
        let host = NSHostingView(rootView: view.frame(width: width, height: height, alignment: .top))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        try await settle()
        return window
    }

    /// Longer than the animations.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(600)) }

    /// The pixels between two places, from left to right.
    private func picture(of window: NSWindow, from left: CGFloat, to right: CGFloat) throws -> Data {
        let view = try #require(window.contentView)
        let part = NSRect(x: left, y: 0, width: right - left, height: view.bounds.height)
        let picture = try #require(view.bitmapImageRepForCachingDisplay(in: part))
        view.cacheDisplay(in: part, to: picture)
        return try #require(picture.tiffRepresentation)
    }

    @Test(arguments: [13.0, 20.0]) func modelButtonKeepsItsPlace(textSize: Double) async throws {
        let chat = Chat(findClaude: { nil }), menu = ModelMenu(chat: chat)
        state.textSize = textSize
        let view = BoxView(chat: chat, state: state, typewriter: Typewriter(), reader: state.reader, menu: menu, voice: Voice(), find: Find(), onNewChat: {}, onStop: {})
        let window = try await show(view, width: 420, height: 60)
        defer { window.orderOut(nil) }
        let first = menu.button
        #expect(first.width > 0)
        for model in ClaudeModel.allCases {
            chat.model = model
            try await settle()
            #expect(menu.button == first, "\(model)")
        }
    }

    @Test(arguments: [13.0, 20.0]) func answerKeepsItsHeightWhenItIsDone(textSize: Double) {
        func height(_ status: Status?, answer: String = "Hello.") -> CGFloat {
            NSHostingView(rootView: turnView(status, answer: answer, textSize: textSize).frame(width: 400)).fittingSize.height
        }
        #expect(height(.writing) == height(nil))
        #expect(height(.writing) == height(.searching))
    }

    private func turnView(_ status: Status?, answer: String, textSize: Double) -> TurnView {
        var turn = Turn(question: "Hi")
        turn.answer = answer
        return TurnView(
            turn: turn, onFollow: { _ in }, onEdit: {}, answer: answer, status: status, request: nil, shownCode: ShownCode(),
            onAnswer: { _, _ in }, onAsk: nil, onPeel: { _, _ in }, original: nil, rewrites: Rewrites(), onSwapIn: nil, isSlow: false,
            textSize: textSize, formulaWidth: 300, isFinished: status == nil, isLast: true, flight: Flight(), copier: state.copier, onRetry: {}, onBringBack: nil
        )
    }

    @Test func playerSliderKeepsItsWidth() async throws {
        let player = PlayerState(try JSONDecoder().decode(Player.self, from: Data(#"""
            {"code":"a","script":"function run(x, show) { for (let i = 0; i < 24; i++) show({line: 1, note: 'Note', array: [1]}); }"}
            """#.utf8)))
        await player.start()
        #expect(player.steps?.steps.count == 24)
        let window = try await show(PlayerView(state: player, textSize: 13), width: 400, height: 300)
        defer { window.orderOut(nil) }
        // The right end of the slider, where its knob does not get here.
        func end() throws -> Data { try picture(of: window, from: 230, to: 299) }
        player.move(to: 1)
        try await settle()
        let first = try end()
        player.move(to: 10)
        try await settle()
        #expect(try end() == first)
        for speed in PlayerState.speeds {
            player.speed = speed
            try await settle()
            #expect(try end() == first, "\(speed)")
        }
    }

    private func steps() async throws -> (NSWindow, StepsState) {
        let steps = StepsState()
        // Short words, so that a little less room already wraps them in another way.
        let text = Array(repeating: "go", count: 60).joined(separator: " ")
        steps.start(AnswerStep.parse((1...12).map { "\($0). \(text)\n   ```sh\n   ls\n   ```" }.joined(separator: "\n")))
        #expect(steps.steps.count == 12)
        state.width = 700
        let window = try await show(StepsView(steps: steps, box: state, copier: state.copier, onClose: {}), width: 700, height: 200)
        steps.move(by: 1)
        try await settle()
        return (window, steps)
    }

    @Test func stepKeepsItsPlaceWhenTheNumberGetsLonger() async throws {
        let (window, steps) = try await steps()
        defer { window.orderOut(nil) }
        let second = try picture(of: window, from: 65, to: 700), left = try picture(of: window, from: 65, to: 630)
        steps.move(by: 1)
        try await settle()
        #expect(try picture(of: window, from: 65, to: 700) == second)
        steps.move(by: 7)
        try await settle()
        #expect(try picture(of: window, from: 65, to: 700) == second)
        // Done takes the place of the arrow to the next step.
        steps.move(by: 2)
        #expect(steps.isLast)
        try await settle()
        #expect(try picture(of: window, from: 65, to: 630) == left)
    }

    @Test func stepKeepsItsPlaceWhenItsCodeIsCopied() async throws {
        let (window, _) = try await steps()
        defer { window.orderOut(nil) }
        let before = try picture(of: window, from: 0, to: 500), button = try picture(of: window, from: 500, to: 700)
        state.copier.copy("ls", id: "step-1")
        try await settle()
        #expect(try picture(of: window, from: 500, to: 700) != button)
        #expect(try picture(of: window, from: 0, to: 500) == before)
    }

    /// The first summary is the longest, and wraps in a narrow box.
    @Test(arguments: [13.0, 16, 20]) func rewriteKeepsItsHeightWhenAChangeIsTakenBack(textSize: Double) async throws {
        let (old, new) = ("The red fox saw the lazy dog", "The brown fox saw the happy dog")
        await state.rewrites.compare(old, with: new, id: "1")
        func height() -> CGFloat {
            NSHostingView(rootView: RedlineView(
                text: new, original: Quote(old), isComplete: true, isFinished: true, isLast: true, textSize: textSize, id: "1",
                rewrites: state.rewrites, copier: state.copier, onSwapIn: {}
            ).frame(width: 328)).fittingSize.height
        }
        let before = height()
        state.rewrites.toggle(0, in: "1")
        #expect(height() == before)
    }
}
