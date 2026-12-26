import Foundation

/// Everything the user can change. See docs/settings.md.
public struct Settings: Equatable {
    public var model = ClaudeModel.sonnet
    public var shortcut = Shortcut.standard
    public var typingAnimation = true

    public init() {}

    var json: [String: Any] {
        ["model": model.rawValue, "shortcut": shortcut.text, "typingAnimation": typingAnimation]
    }

    /// Reads the settings file. A missing setting gets its default. A wrong value keeps `current`'s value
    /// and is described in `problems`.
    static func read(_ data: Data, current: Settings) -> (settings: Settings, problems: [String]) {
        guard let json = parse(data) else {
            return (current, ["It is not valid JSON. Check for a missing comma or quote."])
        }
        var settings = Settings()
        var problems: [String] = []

        func read<Value>(
            _ key: String, into path: WritableKeyPath<Settings, Value>, expected: String, convert: (Any) -> Value?
        ) {
            guard let raw = json[key] else { return }
            if let value = convert(raw) {
                settings[keyPath: path] = value
            } else {
                settings[keyPath: path] = current[keyPath: path]
                problems.append("\"\(key)\" must be \(expected).")
            }
        }

        read("model", into: \.model, expected: ClaudeModel.allCases.map(\.rawValue).formatted(.list(type: .or))) {
            ($0 as? String).flatMap { ClaudeModel(rawValue: $0.lowercased()) }
        }
        read("shortcut", into: \.shortcut, expected: "a key with cmd, option or control, such as option+shift+space") {
            ($0 as? String).flatMap(Shortcut.init(text:))
        }
        read("typingAnimation", into: \.typingAnimation, expected: "true or false", convert: bool)
        return (settings, problems)
    }

    static func parse(_ data: Data) -> [String: Any]? {
        // Some editors turn straight quotes into curly ones.
        let text = String(decoding: data, as: UTF8.self)
            .replacing("\u{201C}", with: "\"").replacing("\u{201D}", with: "\"")
        return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    /// JSON numbers also convert to Bool, so check that the value really is true or false.
    private static func bool(_ value: Any) -> Bool? {
        CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() ? value as? Bool : nil
    }
}
