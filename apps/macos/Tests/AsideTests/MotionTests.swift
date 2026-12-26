import AppKit
import Testing
@testable import Aside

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
        let layer = try #require(panel.contentView?.layer)
        #expect(layer.opacity == 1)
        #expect(CATransform3DIsIdentity(layer.transform))
        panel.orderOut(nil)
    }

    @Test func doesNotReplayWhenAlreadyOpen() throws {
        let panel = makePanel()
        panel.open()
        let layer = try #require(panel.contentView?.layer)
        layer.removeAnimation(forKey: "opening")
        panel.open()
        #expect(layer.animation(forKey: "opening") == nil)
        panel.orderOut(nil)
    }

    @Test(arguments: [false, true]) func onlyFadesWithReduceMotion(reduceMotion: Bool) throws {
        let panel = makePanel()
        panel.playOpening(reduceMotion: reduceMotion)
        let opening = try #require(panel.contentView?.layer?.animation(forKey: "opening") as? CAAnimationGroup)
        let keyPaths = opening.animations?.compactMap { ($0 as? CAPropertyAnimation)?.keyPath }
        #expect(keyPaths == (reduceMotion ? ["opacity"] : ["opacity", "transform"]))
    }
}
