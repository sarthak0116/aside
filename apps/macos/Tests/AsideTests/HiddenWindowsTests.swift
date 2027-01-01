import AppKit
import AsideCore
import Testing
@testable import Aside

@MainActor
struct HiddenWindowsTests {
    /// What the window server says, because it decides what a screenshot contains. On macOS 27, `sharingType` can say
    /// that a window is hidden when it is not. Nil until the window server knows the window.
    private func isHidden(_ window: NSWindow) -> Bool? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]]
        return (list?.first?[kCGWindowSharingState as String] as? Int).map { $0 == 0 }
    }

    /// Turning it off and on again must not show the box while the setting is on.
    @Test(arguments: [([false], false), ([true], true), ([false, true, false, true], true)])
    func hidesTheBoxItsStepsItsTipsAndItsModels(changes: [Bool], isHiddenAtTheEnd: Bool) async throws {
        let controller = BoxController(chat: Chat(findClaude: { nil }))
        #expect(controller.windows.count == 10)
        for window in controller.windows {
            window.alphaValue = 0
            window.orderFrontRegardless()
        }
        defer { controller.windows.forEach { $0.orderOut(nil) } }
        var settings = AsideCore.Settings()
        for isOn in changes {
            settings.hideInScreenshots = isOn
            controller.apply(settings)
            // Long enough for the window server to follow, also while other tests open windows.
            for _ in 0..<300 where controller.windows.contains(where: { isHidden($0) == nil }) {
                try await Task.sleep(for: .milliseconds(10))
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        for window in controller.windows { #expect(isHidden(window) == isHiddenAtTheEnd) }
    }
}
