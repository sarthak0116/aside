import AppKit
import AsideCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let chat = Chat()
    private lazy var box = BoxController(chat: chat)
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Aside")
        statusItem.menu = makeStatusMenu()
        chat.prepare()
    }

    func applicationWillTerminate(_ notification: Notification) {
        chat.quit()
    }

    /// Opening the app again, for example from Finder, shows the box.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        box.show()
        return false
    }

    @objc private func openBox() { box.show() }

    @objc private func startNewChat() {
        chat.startNewChat()
        box.show()
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Aside", action: #selector(openBox), keyEquivalent: "").target = self
        menu.addItem(withTitle: "New Chat", action: #selector(startNewChat), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Aside", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }

    /// Never visible, because Aside has no menu bar of its own. It makes Cmd+N, Cmd+C and similar keys work.
    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "New Chat", action: #selector(startNewChat), keyEquivalent: "n").target = self
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = menu
        let mainMenu = NSMenu()
        mainMenu.addItem(item)
        return mainMenu
    }
}
