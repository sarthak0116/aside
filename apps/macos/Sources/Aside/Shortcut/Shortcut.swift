import AppKit
import Carbon.HIToolbox

/// A key with its modifiers, such as Option+Shift+Space.
struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifierFlags: UInt
    let keyName: String

    static let standard = Shortcut(
        keyCode: UInt32(kVK_Space),
        modifierFlags: NSEvent.ModifierFlags([.option, .shift]).rawValue,
        keyName: "Space"
    )

    /// Returns nil without Cmd, Option or Control, because the shortcut would block normal typing.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        let names = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete"]
        keyCode = UInt32(event.keyCode)
        modifierFlags = flags.rawValue
        keyName = names[Int(event.keyCode)]
            ?? event.characters(byApplyingModifiers: [])?.uppercased()
            ?? "Key \(event.keyCode)"
    }

    private init(keyCode: UInt32, modifierFlags: UInt, keyName: String) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
        self.keyName = keyName
    }

    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifierFlags) }

    var title: String {
        let names: [(NSEvent.ModifierFlags, String)] = [
            (.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Cmd"),
        ]
        return (names.filter { flags.contains($0.0) }.map(\.1) + [keyName]).joined(separator: "+")
    }

    var carbonModifiers: UInt32 {
        let values: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return values.filter { flags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) }
    }

    static func load(from defaults: UserDefaults = .standard) -> Shortcut {
        defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "shortcut")
    }
}
