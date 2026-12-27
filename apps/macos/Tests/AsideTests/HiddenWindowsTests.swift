import AppKit
import AsideCore
import Testing
@testable import Aside

@MainActor
struct HiddenWindowsTests {
    /// What the window server says, because it decides what a screenshot contains. After `.none`, the window's own
    /// `sharingType` stays the same on macOS 27, even when the window can be seen again.
    private func isHidden(_ window: NSWindow) throws -> Bool {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]]
        return try #require(list?.first?[kCGWindowSharingState as String] as? Int) == 0
    }

    @Test func hidesTheBoxItsStepsAndItsTipsOnlyIfAsked() async throws {
        let controller = BoxController(chat: Chat(findClaude: { nil }))
        #expect(controller.windows.count == 3)
        defer { controller.windows.forEach { $0.orderOut(nil) } }
        var settings = AsideCore.Settings()
        for isOn in [true, false, true] {
            settings.hideInScreenshots = isOn
            controller.apply(settings)
            for window in controller.windows {
                window.alphaValue = 0
                window.orderFrontRegardless()
            }
            try await Task.sleep(for: .milliseconds(100))
            for window in controller.windows { #expect(try isHidden(window) == isOn) }
        }
    }
}
