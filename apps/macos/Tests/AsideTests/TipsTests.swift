import AppKit
import Testing
@testable import Aside

@MainActor
struct TipsTests {
    private let box = NSRect(x: 100, y: 80, width: 520, height: 300)
    private let size = NSSize(width: 110, height: 26)

    @Test func sitsCentredAboveItsButton() {
        let button = NSRect(x: 300, y: 90, width: 24, height: 24)
        let tip = TipPanel.frame(for: size, above: button, in: box)
        #expect(tip.midX == button.midX)
        #expect(tip.minY == button.maxY + 6)
    }

    @Test func staysWithinTheSidesOfTheBox() {
        #expect(TipPanel.frame(for: size, above: NSRect(x: 590, y: 90, width: 24, height: 24), in: box).maxX == box.maxX)
        #expect(TipPanel.frame(for: size, above: NSRect(x: 106, y: 90, width: 24, height: 24), in: box).minX == box.minX)
    }

    /// Half in and half out of the box would be hard to read.
    @Test func clearsTheTopEdgeOfALowBox() {
        var low = box
        low.size.height = 44
        #expect(TipPanel.frame(for: size, above: NSRect(x: 300, y: 90, width: 24, height: 24), in: low).minY > low.maxY)
    }

    @Test func keepsTheHighlightWhileThePointerMovesOn() async throws {
        let tips = Tips(), first = CGRect(x: 0, y: 10, width: 24, height: 24), second = first.offsetBy(dx: 32, dy: 0)
        tips.enter("first", Tip(text: "First"), at: first)
        tips.leave("first")
        #expect(tips.place == first)
        tips.enter("second", Tip(text: "Second"), at: second)
        // The first button's late message must not take the light away.
        tips.leave("first")
        #expect(tips.place == second)
        tips.leave("second")
        for _ in 0..<500 where tips.place != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(tips.place == nil)
        #expect(!tips.isShown)
    }
}
