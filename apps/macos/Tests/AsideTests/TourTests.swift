import AppKit
import AsideCore
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct TourTests {
    private func press(_ key: UInt16, in panel: NSWindow, isRepeat: Bool = false) throws {
        panel.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeat, keyCode: key
        )))
    }

    @Test func followsTheKeyboardToTheEnd() throws {
        var finishes = 0
        let controller = TourController(state: BoxState()) { finishes += 1 }
        let tour = controller.tour, panel = controller.panel
        tour.start(shortcut: .standard)
        let returnKey: UInt16 = 36, escape: UInt16 = 53, left: UInt16 = 123, right: UInt16 = 124
        try press(left, in: panel)
        #expect(tour.index == 0)
        try press(returnKey, in: panel, isRepeat: true)
        #expect(tour.index == 0)
        try press(returnKey, in: panel)
        #expect(tour.index == 1)
        try press(left, in: panel)
        #expect(tour.index == 0)
        while !tour.isLast { try press(right, in: panel) }
        // Only Return and the button finish the tour, so an arrow too many does not close it.
        try press(right, in: panel)
        #expect(finishes == 0)
        try press(returnKey, in: panel)
        #expect(finishes == 1)
        try press(escape, in: panel)
        panel.performClose(nil)
        #expect(finishes == 3)
        tour.start(shortcut: nil)
        #expect(tour.index == 0)
    }

    @Test func showsTheKeysOfTheShortcut() throws {
        #expect(TourView.keys(of: .standard) == ["⌥", "⇧", "Space"])
        #expect(TourView.keys(of: try #require(Shortcut(text: "cmd+k"))) == ["⌘", "K"])
    }

    @Test func saysFirstThatClaudeCodeIsMissing() {
        #expect(!TourPage.all(shortcut: .standard).flatMap(\.items).contains { $0.hasDownload })
        #expect(TourPage.all(shortcut: .standard, hasClaude: false)[0].items.contains { $0.hasDownload })
    }

    @Test func everySymbolExists() {
        for item in [true, false].flatMap({ TourPage.all(shortcut: .standard, hasClaude: $0) }).flatMap(\.items) {
            #expect(NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) != nil, "\(item.symbol)")
        }
    }

    /// In a real window, off the screen. The height is that of the highest page, so it never changes.
    @Test func keepsItsHeightOnEveryPage() async throws {
        let controller = TourController(state: BoxState()) {}
        let panel = controller.panel
        panel.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        controller.tour.start(shortcut: .standard)
        try await Task.sleep(for: .milliseconds(300))
        let height = panel.box.height
        #expect(height > 300)
        while !controller.tour.isLast {
            controller.tour.move(by: 1)
            try await Task.sleep(for: .milliseconds(50))
            #expect(panel.box.height == height)
        }
    }

    @Test func givesItsPlaceToTheBox() {
        let controller = BoxController(chat: Chat(findClaude: { nil }))
        defer { controller.hide() }
        controller.introduce(shortcut: .standard)
        #expect(controller.tour.panel.isVisible)
        #expect(!controller.panel.isVisible)
        controller.tour.tour.onFinish()
        #expect(!controller.tour.panel.isVisible)
        #expect(controller.panel.isVisible)
    }
}
