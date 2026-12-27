import AppKit
import Carbon.HIToolbox

/// A key with its modifiers. Settings store it as text, such as "option+shift+space".
public struct Shortcut: Equatable {
    public let keyCode: UInt32
    private let flags: NSEvent.ModifierFlags
    private let keyName: String

    public static let standard = Shortcut(text: "option+shift+space")!

    /// Returns nil for unknown keys, and without Cmd, Option or Control, because the shortcut would block normal typing.
    public init?(text: String) {
        var names = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = names.popLast() else { return nil }
        var flags: NSEvent.ModifierFlags = []
        for name in names {
            switch name {
            case "control", "ctrl": flags.insert(.control)
            case "option", "alt": flags.insert(.option)
            case "shift": flags.insert(.shift)
            case "cmd", "command": flags.insert(.command)
            default: return nil
            }
        }
        self.init(keyName: key, flags: flags)
    }

    public init?(event: NSEvent) {
        guard let key = Self.keyCodes.first(where: { $0.value == Int(event.keyCode) })?.key else { return nil }
        self.init(keyName: key, flags: event.modifierFlags.intersection([.command, .option, .control, .shift]))
    }

    private init?(keyName: String, flags: NSEvent.ModifierFlags) {
        guard let keyCode = Self.keyCodes[keyName],
              !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        self.keyCode = UInt32(keyCode)
        self.keyName = keyName
        self.flags = flags
    }

    private static let modifiers: [(flag: NSEvent.ModifierFlags, name: String, symbol: String, carbon: Int)] = [
        (.control, "control", "⌃", controlKey), (.option, "option", "⌥", optionKey),
        (.shift, "shift", "⇧", shiftKey), (.command, "cmd", "⌘", cmdKey),
    ]

    private var usedModifiers: [(flag: NSEvent.ModifierFlags, name: String, symbol: String, carbon: Int)] {
        Self.modifiers.filter { flags.contains($0.flag) }
    }

    /// The form used in the settings file.
    public var text: String { (usedModifiers.map(\.name) + [keyName]).joined(separator: "+") }

    /// The form shown to the user, such as "⌥⇧Space".
    public var title: String { usedModifiers.map(\.symbol).joined() + keyName.capitalized }

    public var carbonModifiers: UInt32 { usedModifiers.reduce(0) { $0 | UInt32($1.carbon) } }

    private static let keyCodes: [String: Int] = [
        "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab, "delete": kVK_Delete,
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
        "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
        "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]
}
