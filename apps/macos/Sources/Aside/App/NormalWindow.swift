import AppKit
import Combine
import SwiftUI

/// A window that is not part of the box. While it is open, Aside is the active app.
class NormalWindow: NSWindow {
    /// The app to go back to when the window closes.
    private var previousApp: NSRunningApplication?
    private var appChanges: AnyCancellable?

    init(title: String, content: some View) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        contentViewController = NSHostingController(rootView: content)
        self.title = title
        isReleasedWhenClosed = false
        collectionBehavior = .moveToActiveSpace
    }

    func open() {
        if !isVisible {
            layoutIfNeeded()
            center()
            // The user can visit other apps while the window is open, for example to edit the file.
            appChanges = NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.didActivateApplicationNotification)
                .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
                .prepend([NSWorkspace.shared.frontmostApplication].compactMap { $0 })
                .filter { $0 != .current }
                .sink { [weak self] in self?.previousApp = $0 }
        }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        super.close()
        appChanges = nil
        // Without a menu bar of its own, Aside would stay active with nothing to type in.
        if NSApp.isActive, let previousApp {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        }
        previousApp = nil
    }
}
