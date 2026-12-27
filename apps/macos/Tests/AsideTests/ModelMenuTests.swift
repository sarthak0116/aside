import AppKit
import AsideCore
import Testing
@testable import Aside

@MainActor
struct ModelMenuTests {
    private let chat = Chat(findClaude: { nil })
    private let menu: ModelMenu
    private let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 500, height: 44), styleMask: .borderless, backing: .buffered, defer: false)

    init() {
        window.isReleasedWhenClosed = false
        menu = ModelMenu(chat: chat)
        menu.box = { [window] in window.frame }
        menu.button = CGRect(x: 380, y: 10, width: 80, height: 24)
    }

    private func press(_ key: UInt16) throws -> Bool {
        menu.handle(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key
        )))
    }

    private func click(at point: NSPoint) throws -> Bool {
        menu.handle(try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )))
    }

    @Test func choosesWithTheKeyboard() throws {
        let up: UInt16 = 126, down: UInt16 = 125, returnKey: UInt16 = 36
        menu.toggle()
        #expect(menu.highlighted == .sonnet)
        for key in [up, down, down, down, up] { #expect(try press(key)) }
        #expect(menu.highlighted == .opus)
        #expect(chat.model == .sonnet)
        #expect(try press(returnKey))
        #expect(chat.model == .opus)
        #expect(!menu.isOpen)
        // Return sends the question again.
        #expect(try !press(returnKey))
    }

    @Test func escapeClosesOnlyTheList() throws {
        let escape: UInt16 = 53
        menu.toggle()
        #expect(try press(escape))
        #expect(!menu.isOpen)
        #expect(try !press(escape))
    }

    @Test func typingClosesTheListAndReachesTheInput() throws {
        menu.toggle()
        #expect(try !press(0))
        #expect(!menu.isOpen)
    }

    /// If the click closed the list at once, the button would open it again.
    @Test func leavesAClickOnTheButtonToTheButton() throws {
        menu.toggle()
        #expect(try !click(at: NSPoint(x: 400, y: 20)))
        #expect(menu.isOpen)
        #expect(try !click(at: NSPoint(x: 100, y: 20)))
        #expect(!menu.isOpen)
    }

    @Test func opensAboveTheButtonUnlessTheScreenEndsThere() {
        let size = NSSize(width: 240, height: 106), screen = NSRect(x: 0, y: 0, width: 1400, height: 900)
        var box = NSRect(x: 400, y: 80, width: 520, height: 44)
        func frame() -> NSRect {
            ModelMenuPanel.frame(for: size, at: NSRect(x: box.maxX - 130, y: box.minY + 10, width: 80, height: 24), in: box, screen: screen)
        }
        #expect(frame().minY > box.maxY)
        #expect(frame().maxX == box.maxX)
        box.origin.y = 840
        #expect(frame().maxY < box.minY)
    }
}
