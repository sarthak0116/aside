import Foundation

/// Code that Aside plays one step at a time. The user reads `code`. The script is a copy of it that records the steps.
public struct Player: Decodable, Equatable {
    public struct Input: Decodable, Equatable {
        public let name: String
        public let label: Panel.Words
        public let value: PlayerInput
    }

    public struct Run: Decodable, Equatable {
        public let title: Panel.Words?
        public let code, script: String
    }

    private static let longestCode = 20_000

    /// For the prompt.
    static let example = #"""
        {"type":"player","language":"python","inputs":[{"name":"a","label":"Numbers","value":[5,2,4,1]}],\#
        "code":"def bubble_sort(a):\n  for i in range(len(a) - 1):\n    for j in range(len(a) - 1 - i):\n      if a[j] > a[j + 1]:\n        a[j], a[j + 1] = a[j + 1], a[j]\n  return a",\#
        "script":"function run({a}, show) {\n  const done = [];\n  for (let i = 0; i < a.length - 1; i++) {\n    for (let j = 0; j < a.length - 1 - i; j++) {\n      show({line: 4, note: `Is ${a[j]} bigger than ${a[j + 1]}?`, vars: {i, j}, array: {values: a, compare: [j, j + 1], done}});\n      if (a[j] > a[j + 1]) {\n        [a[j], a[j + 1]] = [a[j + 1], a[j]];\n        show({line: 5, note: 'Yes, so swap them.', vars: {i, j}, array: {values: a, swap: [j, j + 1], done}});\n      }\n    }\n    done.push(a.length - 1 - i);\n  }\n  show({line: 6, note: 'Everything is in order.', array: {values: a, done: a.keys()}});\n}"}
        """#

    public let language: String
    public let inputs: [Input]
    public let runs: [Run]

    private enum Key: String, CodingKey { case language, inputs }

    public init(from decoder: Decoder) throws {
        let player = try decoder.container(keyedBy: Key.self)
        language = (try? player.decode(String.self, forKey: .language)) ?? ""
        inputs = Array(((try? player.decode([Input].self, forKey: .inputs)) ?? []).prefix(3))
        runs = [try Run(from: decoder)]
        guard runs.allSatisfy({ max($0.code.count, $0.script.count) <= Self.longestCode }) else { throw Refusal("The code is too long.") }
    }

    /// The input that Shuffle changes. Not a list that is in order, because a search may need that.
    public var shuffled: Input? {
        inputs.first {
            guard case .list(let values) = $0.value else { return false }
            let numbers = values.compactMap { if case .number(let number) = $0 { number } else { nil } }
            return numbers.count == values.count && numbers != numbers.sorted()
        }
    }

    public var canShuffle: Bool { shuffled != nil }
}

extension PlayerValue {
    public var isNumber: Bool { if case .number = self { true } else { false } }

    /// For a text field, so without the commas of 1,000, which separate values there.
    fileprivate var typed: String {
        switch self {
        case .number(let number):
            number.formatted(.number.grouping(.never).precision(.fractionLength(0...6)).locale(Locale(identifier: "en_US_POSIX")))
        case .text(let text): text
        }
    }
}

extension PlayerInput {
    public var text: String {
        switch self {
        case .one(let value): value.typed
        case .list(let values): values.map(\.typed).joined(separator: ", ")
        }
    }
}

extension Player.Input {
    public var text: String { value.text }

    /// What the user typed, as the same kind of value that Claude gave. Throws a `Refusal` that says what to change.
    public func read(_ text: String) throws -> PlayerInput {
        func value(_ text: String, likeNumber: Bool) throws -> PlayerValue {
            guard likeNumber else { return .text(text) }
            guard let number = Double(text), number.isFinite else { throw Refusal("Use numbers only.") }
            return .number(number)
        }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self.value {
        case .one(let old):
            guard !text.isEmpty else { throw Refusal("Type at least one value.") }
            return .one(try value(text, likeNumber: old.isNumber))
        case .list(let old):
            let areNumbers = old.allSatisfy(\.isNumber)
            // A text can have spaces in it.
            let parts = text.split { $0 == "," || areNumbers && $0.isWhitespace }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { throw Refusal("Type at least one value.") }
            guard parts.count <= PlayerStep.longestList else { throw Refusal("Use up to \(PlayerStep.longestList) values.") }
            return .list(try parts.map { try value($0, likeNumber: areNumbers) })
        }
    }
}
