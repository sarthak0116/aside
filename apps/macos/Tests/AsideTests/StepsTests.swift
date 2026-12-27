import AppKit
import AsideCore
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct StepsTests {
    private let answer = AnswerStep.parse("1. Open **Settings**.\n2. Run:\n   ```sh\n   ls\n   ```\n3. Restart.")

    @Test func movesBetweenStepsAndSaysEach() {
        let steps = StepsState()
        var said: [String] = []
        steps.onStep = { said.append($0) }
        steps.start(answer)
        steps.move(by: -1)
        steps.move(by: 1)
        #expect(!steps.isLast)
        steps.move(by: 1)
        #expect(steps.isLast)
        steps.move(by: 1)
        #expect(steps.index == 2)
        #expect(said == ["Step 1 of 3. Open Settings.", "Step 2 of 3. Run:", "Step 3 of 3. Restart."])
        steps.start(answer)
        #expect(steps.index == 0)
    }

    @Test func followsTheKeyboard() throws {
        let panel = StepsPanel(content: NSView())
        var closeCount = 0, moves: [Int] = []
        panel.onClose = { closeCount += 1 }
        panel.onMove = { moves.append($0) }
        let escape: UInt16 = 53, leftArrow: UInt16 = 123, rightArrow: UInt16 = 124
        for key in [rightArrow, leftArrow, escape] {
            panel.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key
            )))
        }
        #expect(moves == [1, -1])
        #expect(closeCount == 1)
        // Cmd+W
        panel.performClose(nil)
        #expect(closeCount == 2)
    }

    @Test func growsUpwards() {
        let panel = StepsPanel(content: NSView())
        panel.box.origin = NSPoint(x: -10_000, y: 500)
        panel.grow(to: 70)
        #expect(panel.box.height == 70)
        #expect(panel.box.minY == 500)
    }

    /// The panel is off screen here, and it refuses the keyboard, so this does not disturb the user.
    @Test func buttonsWorkWithoutTakingTheKeyboard() async throws {
        let steps = StepsState(), box = BoxState()
        steps.start(answer)
        let view = ClickThroughView(rootView: StepsView(steps: steps, box: box, copier: box.copier, onClose: {}))
        view.sizingOptions = []
        let panel = StepsPanel(content: view)
        panel.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(50))
        // The next button is left of the close button at the right end.
        let room = panel.box.minX - panel.frame.minX
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: room + panel.box.width - 51, y: room + 22), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(steps.index == 1)
        #expect(!panel.canBecomeKey)
        #expect(!panel.isKeyWindow)
        #expect(view.acceptsFirstMouse(for: nil))
    }
}
