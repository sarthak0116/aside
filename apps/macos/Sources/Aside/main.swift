import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let menu = NSMenu()
menu.addItem(withTitle: "Quit Aside", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Aside")
statusItem.menu = menu

app.run()
