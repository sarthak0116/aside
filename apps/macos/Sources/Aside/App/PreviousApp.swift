import AppKit

/// Dialogs make Aside the active app. Aside has no menu bar of its own, so afterwards it would keep the keyboard with
/// nothing to type in. This gives the keyboard back to the app the user came from.
enum PreviousApp {
    private static var app: NSRunningApplication?

    /// Call it before showing a dialog.
    static func activateAside() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { app = front }
        NSApp.activate()
    }

    /// Call it when a dialog or the box has closed. It waits for the last window, which still needs the keyboard.
    static func giveBack() {
        guard !NSApp.windows.contains(where: { $0.isVisible && ($0 is BoxPanel || $0 is LensBarPanel || $0 is NormalWindow) }) else { return }
        if NSApp.isActive, let app {
            NSApp.yieldActivation(to: app)
            app.activate(from: .current)
        }
        app = nil
    }
}
