import AppKit
import Carbon.HIToolbox
import Testing
@testable import Aside

struct ShortcutTests {
    private func press(_ keyCode: Int, _ flags: NSEvent.ModifierFlags) throws -> Shortcut? {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(keyCode)
        ))
        return Shortcut(event: event)
    }

    @Test func standardShortcut() {
        #expect(Shortcut.standard.title == "Option+Shift+Space")
        #expect(Shortcut.standard.carbonModifiers == UInt32(optionKey | shiftKey))
    }

    @Test func recordsKeyWithModifiers() throws {
        let shortcut = try #require(try press(kVK_Space, [.command, .control]))
        #expect(shortcut.title == "Control+Cmd+Space")
        #expect(shortcut.carbonModifiers == UInt32(cmdKey | controlKey))
    }

    @Test func refusesKeysUsedForTyping() throws {
        #expect(try press(kVK_ANSI_K, []) == nil)
        #expect(try press(kVK_ANSI_K, [.shift]) == nil)
    }

    @Test func savesAndLoads() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        #expect(Shortcut.load(from: defaults) == .standard)
        let shortcut = try #require(try press(kVK_Space, .control))
        shortcut.save(to: defaults)
        #expect(Shortcut.load(from: defaults) == shortcut)
    }
}
