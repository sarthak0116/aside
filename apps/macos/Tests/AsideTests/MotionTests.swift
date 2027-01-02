import AppKit
import AsideCore
import Testing
@testable import Aside

struct GlideTests {
    @Test func movesFromTheOldHeightToTheNewOne() {
        var glide = Glide()
        glide.move(to: 44, at: 0, glides: false)
        #expect(glide.height(at: 0) == 44)
        glide.move(to: 144, at: 10, glides: true)
        #expect(glide.height(at: 10) == 44)
        #expect((45..<144).contains(glide.height(at: 10.1)))
        #expect(glide.isMoving(at: 10.1))
        #expect(glide.height(at: 10 + Motion.settle) == 144)
        #expect(!glide.isMoving(at: 10 + Motion.settle))
    }

    /// A big overshoot would show as an empty strip, and a jump at the end would be visible.
    @Test func goesOnlySlightlyTooFarAndSettles() {
        var glide = Glide()
        glide.move(to: 44, at: 0, glides: false)
        glide.move(to: 364, at: 0, glides: true)
        let heights = stride(from: 0, to: Motion.settle, by: 0.01).map(glide.height)
        #expect((365...380).contains(heights.max()!))
        #expect(abs(heights.last! - 364) <= 1)
    }

    @Test func showsATypedLineAtOnceDuringAGlide() {
        var glide = Glide()
        glide.move(to: 100, at: 0, glides: true)
        let before = glide.height(at: 0.1)
        glide.move(to: 119, at: 0.1, glides: false)
        #expect(glide.height(at: 0.1) == before + 19)
        #expect(glide.height(at: Motion.settle) == 119)
    }

    @Test func turnsAroundWithoutAJump() {
        var glide = Glide()
        glide.move(to: 300, at: 0, glides: true)
        let before = glide.height(at: 0.1)
        glide.move(to: 44, at: 0.1, glides: true)
        #expect(glide.height(at: 0.1) == before)
        // It still moves up for a moment, because it keeps its speed.
        #expect(glide.height(at: 0.11) >= before)
        #expect(glide.height(at: 0.1 + Motion.settle) == 44)
    }
}

@MainActor
struct OpeningTests {
    /// Stays off screen and cannot take the user's typing.
    private final class TestPanel: BoxPanel {
        override var canBecomeKey: Bool { false }
    }

    private func makePanel() -> TestPanel {
        let panel = TestPanel(content: NSView())
        panel.setFrameTopLeftPoint(NSPoint(x: -9000, y: -9000))
        return panel
    }

    @Test func fastPressesLeaveTheBoxFullyOpenOrClosed() async throws {
        let panel = makePanel()
        for press in 1...21 {
            if panel.isVisible { panel.orderOut(nil) } else { panel.open() }
            #expect(panel.isVisible == !press.isMultiple(of: 2))
        }
        for _ in 0..<500 where panel.alphaValue < 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(panel.alphaValue == 1)
        // An animation only changes the picture for a while. These are what stays.
        let layer = try #require(panel.contentView?.subviews.first?.layer)
        #expect(layer.opacity == 1)
        #expect(CATransform3DIsIdentity(layer.transform))
        panel.orderOut(nil)
    }

    @Test func doesNotReplayWhenAlreadyOpen() throws {
        let panel = makePanel()
        panel.open()
        let layer = try #require(panel.contentView?.subviews.first?.layer)
        layer.removeAnimation(forKey: "opening")
        panel.open()
        #expect(layer.animation(forKey: "opening") == nil)
        panel.orderOut(nil)
    }

    @Test func popsAboveFullSizeWithoutBeingCutOff() throws {
        let panel = makePanel()
        panel.box.size.height = 400
        panel.playOpening(reduceMotion: false)
        let glass = try #require(panel.contentView?.subviews.first), layer = try #require(glass.layer)
        let pop = try #require(layer.animation(forKey: "opening") as? CAKeyframeAnimation)
        let scales = try #require(pop.values as? [CATransform3D]).map(\.m11)
        let largest = try #require(scales.max())
        #expect(largest > 1 && scales.last == 1)
        #expect(glass.frame.width * largest <= panel.frame.width)
        #expect(glass.frame.height * largest <= panel.frame.height)
    }

    @Test func opensAtOnceWithReduceMotion() {
        let panel = makePanel()
        panel.playOpening(reduceMotion: true)
        #expect(panel.contentView?.subviews.first?.layer?.animation(forKey: "opening") == nil)
    }
}

@MainActor
struct SendingTests {
    @Test(arguments: [false, true]) func clearsTheInputAtOnce(reduceMotion: Bool) {
        let chat = Chat(findClaude: { nil }), state = BoxState()
        state.draft = "hello"
        state.submit(to: chat, reduceMotion: reduceMotion)
        #expect(state.draft.isEmpty)
        #expect(chat.turns.map(\.question) == ["hello"])
        // At 0 the question starts at the input. At 1 it is already in the chat.
        #expect(state.flight.progress == (reduceMotion ? 1 : 0))
        state.startFlight()
        #expect(state.flight.progress == 1)
    }

    @Test func nothingFliesWithoutAQuestion() {
        let state = BoxState()
        state.draft = " "
        state.submit(to: Chat(findClaude: { nil }), reduceMotion: false)
        #expect(state.flight.progress == 1)
    }
}

@MainActor
struct SymbolTests {
    @Test func standsStillWithReduceMotion() {
        let symbol = SymbolView()
        symbol.show(.searching, size: 13)
        symbol.play(reduceMotion: false)
        #expect(symbol.layer?.animation(forKey: "loop") != nil)
        symbol.play(reduceMotion: true)
        #expect(symbol.layer?.animation(forKey: "loop") == nil)
        #expect(symbol.layer?.contents != nil)
    }

    @Test func theOrbFlowsOnlyWhileClaudeWorks() {
        let symbol = SymbolView()
        for status in [Status.thinking, .writing] {
            symbol.show(status, size: 13)
            symbol.play(reduceMotion: false)
            #expect(symbol.orb.isFlowing)
        }
        symbol.play(reduceMotion: true)
        #expect(!symbol.orb.isFlowing)
        symbol.play(reduceMotion: false)
        #expect(symbol.orb.opacity == 1)
        symbol.show(nil, size: 13)
        #expect(!symbol.orb.isFlowing)
        #expect(symbol.orb.opacity > 0 && symbol.orb.opacity < 1)
    }

    @Test func theEarthTakesThePlaceOfTheOrb() {
        let symbol = SymbolView()
        symbol.show(.searching, size: 13)
        symbol.play(reduceMotion: false)
        #expect(symbol.orb.opacity == 0)
        #expect(!symbol.orb.isFlowing)
        symbol.show(.writing, size: 13)
        #expect(symbol.orb.opacity == 1)
        #expect(symbol.layer?.contents == nil)
    }
}
