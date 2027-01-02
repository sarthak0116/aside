import AppKit
import AsideCore
import Combine
import ServiceManagement
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let store = SettingsStore()
    private let abilities = AbilityStore()
    private lazy var chat = Chat(model: store.settings.model, abilities: abilities, mac: Mac())
    private let recentChats = RecentChats()
    private lazy var box = BoxController(chat: chat)
    private lazy var globalShortcut = GlobalShortcut { [weak self] in self?.box.toggle() }
    /// The shortcut macOS accepted, which can differ from the settings.
    private var shortcut: Shortcut?
    private let settingsState = SettingsState()
    private lazy var chatsWindow = ChatsWindow(
        recentChats: recentChats, currentID: { [chat] in chat.turns.first?.chatID }, onOpen: { [weak self] in self?.openChat($0) }
    )
    private lazy var settingsWindow = SettingsWindow(store: store, state: settingsState, abilities: abilities)
    private var subscriptions: Set<AnyCancellable> = []
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        box.missedAnswer.$waiting.sink { [statusItem] in statusItem.button?.image = .statusIcon(waiting: $0) }
            .store(in: &subscriptions)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        chat.prepare()
        ScreenReader.prepare()
        recentChats.follow(chat)
        box.readQuestions = { [recentChats] in recentChats.readQuestions($0) }
        box.onOpenChat = { [weak self] in self?.openChat($0) }
        recentChats.onDelete = { [weak self] in self?.box.refreshQuestions() }
        NSApp.servicesProvider = SelectionService { [weak self] in self?.box.show($0) }

        settingsState.readStartsAtLogin = { SMAppService.mainApp.status == .enabled }
        settingsState.onToggleStartAtLogin = { [weak self] in self?.toggleStartAtLogin() }
        settingsState.onChangeShortcut = { [weak self] in self?.changeShortcut() }
        settingsState.onOpenFile = { [weak self] in self?.openSettingsFile() }

        box.onResize = { [store] width, height in
            store.update { ($0.width, $0.height) = (width, height) }
        }
        box.onMove = { [store] offset in store.update { ($0.x, $0.y) = (offset.x, offset.y) } }

        // Published values arrive before they are stored, so wait for the next turn of the main queue.
        store.$settings.receive(on: DispatchQueue.main).sink { [weak self] in self?.apply($0) }
            .store(in: &subscriptions)
        // Only when it changes. Otherwise every other setting would try a refused shortcut again and show the alert again.
        store.$settings.map(\.shortcut).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self, shortcut != $0 else { return }
            settingsState.refusedShortcut = use($0) ? nil : $0
        }.store(in: &subscriptions)
        store.$problem.compactMap { $0 }.receive(on: DispatchQueue.main).sink { [weak self] in
            // The settings window shows the problem itself.
            guard let self, !settingsWindow.occlusionState.contains(.visible) else { return }
            showAlert("There's a problem in settings.json", $0)
        }.store(in: &subscriptions)
        if store.isNew {
            DispatchQueue.main.async { [self] in box.introduce(shortcut: shortcut) }
        }
        chat.$model.dropFirst().receive(on: DispatchQueue.main).sink { [store] model in
            store.update { $0.model = model }
        }.store(in: &subscriptions)
    }

    func applicationWillTerminate(_ notification: Notification) {
        // An unfinished answer is saved as stopped.
        box.stop()
        chat.quit()
        recentChats.finish()
    }

    /// Opening the app again, for example from Finder, shows the box.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        box.show()
        return false
    }

    private func apply(_ settings: AsideCore.Settings) {
        if chat.model != settings.model { chat.model = settings.model }
        chat.instructions = settings.instructions
        recentChats.isOn = settings.saveChats
        box.apply(settings)
    }

    /// Switches to a new shortcut, or keeps the old one if macOS refuses it.
    private func use(_ new: Shortcut) -> Bool {
        if globalShortcut.register(new) {
            shortcut = new
            return true
        }
        if let shortcut { globalShortcut.register(shortcut) }
        let old = shortcut.map { " \($0.title) still works." } ?? ""
        let next = settingsWindow.isVisible ? "Press Change… to pick another." : "Choose Settings from the menu bar icon to pick another."
        showAlert("\(new.title) can't be used", "Another app may be using it.\(old) \(next)")
        return false
    }

    @objc private func openSettings() {
        // Cmd+comma also works while a dialog is open.
        guard NSApp.modalWindow == nil else { return }
        settingsWindow.open()
        // It would cover the window, and the user has moved on.
        box.tour.close()
        // The box floats over normal windows. If it does not cover this one, it stays and shows each change.
        if box.panel.box.intersects(settingsWindow.frame) { box.hide() }
    }

    private func openSettingsFile() {
        // Use the text editor, because .json files often open in a browser or Xcode.
        let editor = NSWorkspace.shared.urlForApplication(toOpen: UTType.plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([store.file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func openBox() { box.show() }

    @objc private func showTour() { box.showTour(shortcut: shortcut) }

    @objc private func startNewChat() { box.startNewChat() }
    @objc private func bringBackLastChat() { box.bringBackLastChat() }

    @objc private func openRecentChat(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { openChat(id) }
    }

    /// Without a chat in front, Cmd+F looks in all of them.
    @objc private func findInChat() { if !box.findInChat() { searchChats() } }

    @objc private func searchChats() {
        // Its keys also work while a dialog is open.
        guard NSApp.modalWindow == nil else { return }
        chatsWindow.open()
        box.tour.close()
        if box.panel.box.intersects(chatsWindow.frame) { box.hide() }
    }

    private func openChat(_ id: UUID) {
        if let turns = recentChats.turns(of: id) {
            box.open(turns)
        } else {
            showAlert("This chat can't be opened", "Its file is damaged.")
        }
    }

    @objc private func clearRecentChats() {
        let alert = NSAlert()
        alert.messageText = "Clear Recent Chats?"
        alert.informativeText = """
        This deletes all saved chats from this Mac. You can't undo this.

        A chat that is still open in the box is saved again when you continue it.
        """
        alert.addButton(withTitle: "Clear").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        PreviousApp.activateAside()
        if alert.runModal() == .alertFirstButtonReturn { recentChats.clear() }
        PreviousApp.giveBack()
    }

    private func changeShortcut() {
        // Stop listening first, or pressing the current shortcut would open the box.
        globalShortcut.unregister()
        let old = shortcut ?? store.settings.shortcut
        let new = ShortcutRecorder.run(current: old) ?? old
        if use(new) {
            settingsState.refusedShortcut = nil
            store.update { $0.shortcut = new }
        }
    }

    @objc private func stopAnswer() { box.stop() }
    @objc private func allowRequest() { box.allowRequest() }

    /// Without a question from Claude, Cmd+Return sends the text like Return.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(allowRequest) || !chat.requests.isEmpty && box.panel.isKeyWindow
    }

    @objc private func addFiles() { box.chooseFiles() }
    @objc private func takeScreenshot() { box.takeScreenshot() }
    @objc private func openLens() { box.openLens() }
    @objc private func copyLastAnswer() { box.copyLastAnswer() }

    /// Keeps the standard name, so macOS can tell that reading the clipboard is part of a paste.
    @objc private func paste(_ sender: Any?) {
        if box.pasteAttachments() { return }
        // NSApp.sendAction could come back here when no view takes the paste, and never end.
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSText.paste(_:)), with: sender)
    }

    @objc private func makeTextBigger() { setTextSize(store.settings.textSize + 1) }
    @objc private func makeTextSmaller() { setTextSize(store.settings.textSize - 1) }
    @objc private func resetTextSize() { setTextSize(AsideCore.Settings().textSize) }

    private func setTextSize(_ size: Double) {
        let sizes = AsideCore.Settings.textSizes
        store.update { $0.textSize = min(max(size, sizes.lowerBound), sizes.upperBound) }
    }

    private func toggleStartAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        PreviousApp.activateAside()
        alert.runModal()
        PreviousApp.giveBack()
    }

    /// Builds the menu each time it opens, so ticks and titles are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = menu.addItem(withTitle: "Open Aside", action: #selector(openBox), keyEquivalent: "")
        open.target = self
        open.badge = shortcut.map { NSMenuItemBadge(string: $0.title) }
        menu.addItem(withTitle: "New Chat", action: #selector(startNewChat), keyEquivalent: "").target = self
        if !chat.lastChat.isEmpty {
            menu.addItem(withTitle: "Bring Back Last Chat", action: #selector(bringBackLastChat), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "Ask About a Screenshot", action: #selector(takeScreenshot), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open a Lens", action: #selector(openLens), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Recent Chats", action: nil, keyEquivalent: "").submenu = makeRecentChatsMenu()
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show Tour", action: #selector(showTour), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Aside", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    private func makeRecentChatsMenu() -> NSMenu {
        let menu = NSMenu()
        for entry in recentChats.list().filter({ $0.id != chat.turns.first?.chatID }).prefix(20) {
            let item = menu.addItem(withTitle: entry.title, action: #selector(openRecentChat), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            let isToday = Calendar.current.isDateInToday(entry.date)
            item.badge = NSMenuItemBadge(string: entry.date.formatted(
                date: isToday ? .omitted : .abbreviated, time: isToday ? .shortened : .omitted
            ))
        }
        // The chat in the box is not listed. Without an action, the item is grey.
        if menu.numberOfItems == 0 { menu.addItem(withTitle: "No Other Chats", action: nil, keyEquivalent: "") }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Search Chats…", action: #selector(searchChats), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clear Recent Chats…", action: #selector(clearRecentChats), keyEquivalent: "").target = self
        return menu
    }

    /// Never visible, because Aside has no menu bar of its own. It makes Cmd+N, Cmd+C and similar keys work.
    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "New Chat", action: #selector(startNewChat), keyEquivalent: "n").target = self
        // The capital T means Cmd+Shift+T.
        menu.addItem(withTitle: "Bring Back Last Chat", action: #selector(bringBackLastChat), keyEquivalent: "T").target = self
        menu.addItem(withTitle: "Stop", action: #selector(stopAnswer), keyEquivalent: ".").target = self
        menu.addItem(withTitle: "Allow", action: #selector(allowRequest), keyEquivalent: "\r").target = self
        menu.addItem(withTitle: "Add Files…", action: #selector(addFiles), keyEquivalent: "o").target = self
        // The capital S means Cmd+Shift+S.
        menu.addItem(withTitle: "Take Screenshot", action: #selector(takeScreenshot), keyEquivalent: "S").target = self
        menu.addItem(withTitle: "Open a Lens", action: #selector(openLens), keyEquivalent: "l").target = self
        menu.addItem(withTitle: "Find in This Chat", action: #selector(findInChat), keyEquivalent: "f").target = self
        // The capital F means Cmd+Shift+F.
        menu.addItem(withTitle: "Search Chats…", action: #selector(searchChats), keyEquivalent: "F").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // Cmd+= is the same key as Cmd++ without Shift.
        for key in ["+", "="] {
            menu.addItem(withTitle: "Bigger Text", action: #selector(makeTextBigger), keyEquivalent: key).target = self
        }
        menu.addItem(withTitle: "Smaller Text", action: #selector(makeTextSmaller), keyEquivalent: "-").target = self
        menu.addItem(withTitle: "Default Text Size", action: #selector(resetTextSize), keyEquivalent: "0").target = self
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        // The capital C means Cmd+Shift+C.
        menu.addItem(withTitle: "Copy Last Answer", action: #selector(copyLastAnswer), keyEquivalent: "C").target = self
        menu.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "v").target = self
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = menu
        let mainMenu = NSMenu()
        mainMenu.addItem(item)
        return mainMenu
    }
}
