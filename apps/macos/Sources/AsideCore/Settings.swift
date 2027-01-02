import Foundation

/// Everything the user can change. See docs/settings.md.
public struct Settings: Equatable {
    /// How solid the glass is, from 0 (clear) to 1 (solid).
    public var glassTint = 0.5
    public static let heights = 120.0...2000.0
    /// The height of the box in points, or 0 to fit the chat.
    public var height = 0.0
    /// Leaves the box out of screenshots, recordings and shared screens.
    public var hideInScreenshots = false
    /// What Claude should know in every chat, such as the user's city.
    public var instructions = ""
    public static let instructionsLimit = 2000
    public var model = ClaudeModel.sonnet
    /// Keeps the last chats on this Mac.
    public var saveChats = true
    public var shortcut = Shortcut.standard
    public static let textSizes = 11.0...20.0
    /// The size of answers in points. Other text scales with it.
    public var textSize = 13.0
    public var typingAnimation = true
    public static let widths = 360.0...2000.0
    /// The width of the box in points.
    public var width = 520.0
    public static let offsets = -10_000.0...10_000.0
    /// How far the box is to the right of its usual place, in points.
    public var x = 0.0
    /// How far the box is above its usual place, in points.
    public var y = 0.0

    public init() {}

    var json: [String: Any] {
        // A plain Double such as 0.55 is written as 0.55000000000000004.
        func decimal(_ number: Double) -> NSDecimalNumber { NSDecimalNumber(string: "\(number)") }
        return [
            "glassTint": decimal(glassTint), "height": decimal(height), "hideInScreenshots": hideInScreenshots,
            "instructions": instructions, "model": model.rawValue, "saveChats": saveChats, "shortcut": shortcut.text,
            "textSize": decimal(textSize), "typingAnimation": typingAnimation, "width": decimal(width),
            "x": decimal(x), "y": decimal(y),
        ]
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

        read("glassTint", into: \.glassTint, expected: "a number from 0 to 1") { number($0, in: 0...1) }
        read("height", into: \.height, expected: "0 or a number from 120 to 2000") {
            number($0, in: 0...0) ?? number($0, in: heights)
        }
        read("hideInScreenshots", into: \.hideInScreenshots, expected: "true or false", convert: bool)
        read("instructions", into: \.instructions, expected: "text with up to \(instructionsLimit) characters") {
            ($0 as? String).flatMap { $0.count <= instructionsLimit ? $0 : nil }
        }
        read("model", into: \.model, expected: ClaudeModel.allCases.map(\.rawValue).formatted(.list(type: .or))) {
            ($0 as? String).flatMap { ClaudeModel(rawValue: $0.lowercased()) }
        }
        read("saveChats", into: \.saveChats, expected: "true or false", convert: bool)
        read("shortcut", into: \.shortcut, expected: "a key with cmd, option or control, such as option+shift+space") {
            ($0 as? String).flatMap(Shortcut.init(text:))
        }
        read("textSize", into: \.textSize, expected: "a number from 11 to 20") { number($0, in: textSizes) }
        read("typingAnimation", into: \.typingAnimation, expected: "true or false", convert: bool)
        read("width", into: \.width, expected: "a number from 360 to 2000") { number($0, in: widths) }
        read("x", into: \.x, expected: "a number from -10000 to 10000") { number($0, in: offsets) }
        read("y", into: \.y, expected: "a number from -10000 to 10000") { number($0, in: offsets) }
        return (settings, problems)
    }

    static func parse(_ data: Data) -> [String: Any]? {
        // Some editors turn straight quotes into curly ones.
        let text = String(decoding: data, as: UTF8.self)
            .replacing("\u{201C}", with: "\"").replacing("\u{201D}", with: "\"")
        return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    private static func number(_ value: Any, in range: ClosedRange<Double>) -> Double? {
        guard bool(value) == nil, let number = value as? Double, range.contains(number) else { return nil }
        return number
    }

    /// JSON numbers also convert to Bool, so check that the value really is true or false.
    private static func bool(_ value: Any) -> Bool? {
        CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() ? value as? Bool : nil
    }
}
