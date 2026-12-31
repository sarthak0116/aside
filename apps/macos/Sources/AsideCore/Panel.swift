import Foundation

/// A small interface that Claude describes for one answer. Aside draws it with its own controls, so nothing in it can load
/// anything or do something the user does not see. Only a player can run code, in a lock without files, the internet or
/// other apps.
public struct Panel: Decodable, Equatable {
    public enum Item: Equatable {
        case text(String)
        case tiles([Tile])
        case list([Row])
        case chart(Chart)
        case gauge(Gauge)
        case countdown(label: String?, until: Date)
        case input(Input)
        case result(Result)
        case buttons([Button])
        case player(Player)
    }

    public struct Tile: Decodable, Equatable {
        public let value: Words
        public let label: Words?
        public let symbol, color: String?
    }

    public struct Row: Decodable, Equatable {
        public let title: Words
        public let detail, value: Words?
        public let symbol, color: String?
        /// Shows a tick or an empty circle.
        public let done: Bool?
        /// What a click on the row asks Claude.
        public let ask: String?
    }

    public struct Chart: Decodable, Equatable {
        public struct Point: Decodable, Equatable {
            public let label: Words
            public let value: Double
        }
        public let kind, unit, color: String?
        public let label: Words?
        public let points: [Point]
    }

    public struct Gauge: Decodable, Equatable {
        public let value: Double
        public let max: Double?
        public let label, text: Words?
        public let color: String?
    }

    public struct Input: Decodable, Equatable {
        public enum Kind: String, Decodable { case slider, stepper, toggle, choice, text }
        public let id: String
        public let kind: Kind
        public let label: Words
        public let value: Words?
        public let min, max, step: Double?
        public let choices: [Words]?
        public let unit: String?

        public var range: ClosedRange<Double> {
            let low = min ?? 0
            return low...Swift.max(max ?? 100, low + 1)
        }
    }

    public struct Result: Decodable, Equatable {
        public let label: Words
        public let formula: String
        public let decimals: Int?
        public let prefix, suffix: String?
    }

    public struct Button: Decodable, Equatable {
        public let title: Words
        /// The question it sends. `{id}` stands for the value of an input.
        public let ask: String
        public let symbol: String?
    }

    /// Text that Claude may also write as a number.
    public struct Words: Decodable, Equatable, ExpressibleByStringLiteral {
        public let text: String

        public init(stringLiteral text: String) { self.text = text }

        public init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) {
                self.text = text
            } else if let isOn = try? value.decode(Bool.self) {
                text = isOn ? "true" : "false"
            } else {
                text = Panel.format(try value.decode(Double.self))
            }
        }
    }

    public let title: Words?
    public let symbol, color: String?
    public let items: [Item]

    /// Nil if there is nothing in it that Aside can show.
    public init?(json: String) {
        guard let panel = try? JSONDecoder().decode(Panel.self, from: Data(json.utf8)), !panel.items.isEmpty else { return nil }
        self = panel
    }

    private enum Key: String, CodingKey { case title, symbol, color, items }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        title = try? values.decode(Words.self, forKey: .title)
        symbol = try? values.decode(String.self, forKey: .symbol)
        color = try? values.decode(String.self, forKey: .color)
        // One wrong item must not hide the others.
        items = Array(try values.decode([AnyItem].self, forKey: .items).compactMap(\.item).prefix(30))
    }

    private struct AnyItem: Decodable {
        let item: Item?

        private enum Key: String, CodingKey { case type, text, tiles, rows, label, until, buttons }

        init(from decoder: Decoder) throws { item = try? Self.read(decoder) }

        private static func read(_ decoder: Decoder) throws -> Item? {
            let values = try decoder.container(keyedBy: Key.self)
            switch try values.decode(String.self, forKey: .type) {
            case "text": return .text(try values.decode(Words.self, forKey: .text).text)
            case "tiles": return .tiles(Array(try values.decode([Tile].self, forKey: .tiles).prefix(12)))
            case "list": return .list(Array(try values.decode([Row].self, forKey: .rows).prefix(100)))
            case "chart":
                let chart = try Chart(from: decoder)
                // Swift Charts crashes when the distance between two values is not a number any more.
                return chart.points.isEmpty || chart.points.contains { abs($0.value) > 1e300 } ? nil : .chart(chart)
            case "gauge": return .gauge(try Gauge(from: decoder))
            case "countdown":
                guard let end = try? Date(try values.decode(String.self, forKey: .until), strategy: .iso8601) else { return nil }
                return .countdown(label: try? values.decode(Words.self, forKey: .label).text, until: end)
            case "input": return .input(try Input(from: decoder))
            case "result": return .result(try Result(from: decoder))
            case "buttons": return .buttons(Array(try values.decode([Button].self, forKey: .buttons).prefix(8)))
            case "player": return .player(try Player(from: decoder))
            default: return nil
            }
        }
    }

    /// The contents as text, for copying and for reading aloud.
    public var plainText: String {
        func line(_ parts: String?...) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
        let lines = items.flatMap { item -> [String] in
            switch item {
            case .text(let text): [text]
            case .tiles(let tiles): tiles.map { [$0.label?.text, $0.value.text].compactMap { $0 }.joined(separator: ": ") }
            case .list(let rows): rows.map { line($0.title.text, $0.detail?.text, $0.value?.text, $0.done.map { $0 ? "done" : "not done" }) }
            case .chart(let chart):
                [chart.label?.text].compactMap { $0 } + chart.points.map { "\($0.label.text): \(Self.add(chart.unit, to: Self.format($0.value)))" }
            case .gauge(let gauge): [line(gauge.label?.text, gauge.text?.text ?? Self.format(gauge.value))]
            case .countdown(let label, let end): [line(label, "ends at \(end.formatted(date: .omitted, time: .standard))")]
            case .input(let input): ["\(input.label.text): \(PanelValues(self).text(of: input))"]
            case .result(let result): ["\(result.label.text): \(PanelValues(self).text(of: result))"]
            case .buttons: []
            case .player(let player): player.runs.map(\.code)
            }
        }
        return ([title?.text].compactMap { $0 } + lines).joined(separator: "\n")
    }

    /// Puts a unit where people write it: ₹5, 5%, 5 years.
    public static func add(_ unit: String?, to number: String) -> String {
        guard let unit = unit?.trimmingCharacters(in: .whitespaces), let first = unit.unicodeScalars.first else { return number }
        if unit.count == 1, first.properties.generalCategory == .currencySymbol { return unit + number }
        return number + (first.properties.isAlphabetic ? " " : "") + unit
    }

    static func format(_ number: Double, decimals: Int? = nil) -> String {
        guard number.isFinite else { return "–" }
        let digits = decimals.map { Swift.min(Swift.max($0, 0), 6) }
        return number.formatted(.number.precision(.fractionLength(digits.map { $0...$0 } ?? 0...2)))
    }
}

/// What the user has set in a panel. It starts with Claude's values.
public struct PanelValues: Equatable {
    public var numbers: [String: Double] = [:]
    public var texts: [String: String] = [:]

    public init(_ panel: Panel) {
        for case .input(let input) in panel.items {
            let text = input.value?.text ?? ""
            switch input.kind {
            case .slider, .stepper:
                let number = Double(text.replacing(",", with: "")) ?? input.range.lowerBound
                numbers[input.id] = Swift.min(Swift.max(number, input.range.lowerBound), input.range.upperBound)
            case .toggle: numbers[input.id] = text == "true" || text == "1" ? 1 : 0
            case .choice: choose(input.choices?.first { $0.text == text }?.text ?? input.choices?.first?.text ?? "", in: input)
            case .text: type(text, in: input)
            }
        }
    }

    public mutating func choose(_ choice: String, in input: Panel.Input) {
        texts[input.id] = choice
        // "20%" counts as 20 in a formula, and a word as its place in the choices.
        numbers[input.id] = Self.number(at: choice) ?? Double(input.choices?.firstIndex { $0.text == choice } ?? 0)
    }

    public mutating func type(_ text: String, in input: Panel.Input) {
        texts[input.id] = text
        numbers[input.id] = Self.number(at: text) ?? 0
    }

    private static func number(at text: String) -> Double? {
        let digits = text.replacing(",", with: "").drop { !$0.isNumber && $0 != "-" && $0 != "." }.prefix { $0.isNumber || ".-".contains($0) }
        return Double(digits)
    }

    public func text(of input: Panel.Input) -> String {
        switch input.kind {
        case .slider, .stepper: Panel.add(input.unit, to: Panel.format(numbers[input.id] ?? 0))
        case .toggle: numbers[input.id] == 1 ? "On" : "Off"
        case .choice, .text: texts[input.id] ?? ""
        }
    }

    public func text(of result: Panel.Result) -> String {
        guard let number = Calculator(result.formula, numbers).result, number.isFinite else { return "–" }
        return (result.prefix ?? "") + Panel.format(number, decimals: result.decimals) + (result.suffix ?? "")
    }

    /// The question of a button, with the values in place of their names.
    public func fill(_ ask: String, in panel: Panel) -> String {
        panel.items.reduce(ask) { ask, item in
            guard case .input(let input) = item else { return ask }
            return ask.replacing("{\(input.id)}", with: text(of: input))
        }
    }
}

/// Works out a formula such as `bill * tip / 100`, with numbers, names, + - * / ^, brackets and a few functions.
struct Calculator {
    private var rest: Substring
    private let values: [String: Double]
    private var depth = 0

    init(_ text: String, _ values: [String: Double]) {
        rest = text.filter { !$0.isWhitespace }.prefix(500)
        self.values = values
    }

    /// Nil if the text is not a formula.
    var result: Double? {
        var copy = self
        guard let result = copy.sum(), copy.rest.isEmpty else { return nil }
        return result
    }

    private mutating func take(_ characters: String) -> Character? {
        guard let first = rest.first, characters.contains(first) else { return nil }
        return rest.removeFirst()
    }

    private mutating func sum() -> Double? {
        guard var result = product() else { return nil }
        while let sign = take("+-") {
            guard let next = product() else { return nil }
            result += sign == "+" ? next : -next
        }
        return result
    }

    private mutating func product() -> Double? {
        guard var result = power() else { return nil }
        while let sign = take("*/") {
            guard let next = power() else { return nil }
            result = sign == "*" ? result * next : result / next
        }
        return result
    }

    private mutating func power() -> Double? {
        // Brackets inside brackets must not use up the stack.
        depth += 1
        defer { depth -= 1 }
        guard depth < 50 else { return nil }
        if take("-") != nil { return power().map { -$0 } }
        guard let base = value() else { return nil }
        guard take("^") != nil else { return base }
        return power().map { pow(base, $0) }
    }

    private mutating func value() -> Double? {
        if take("(") != nil {
            let result = sum()
            return take(")") == nil ? nil : result
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber || $0 == "." }
        if !digits.isEmpty {
            rest = rest.dropFirst(digits.count)
            return Double(digits)
        }
        let name = String(rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        rest = rest.dropFirst(name.count)
        guard take("(") != nil else { return name == "pi" ? .pi : values[name] }
        var inputs: [Double] = []
        repeat {
            guard let input = sum() else { return nil }
            inputs.append(input)
        } while take(",") != nil
        guard take(")") != nil else { return nil }
        switch (name, inputs.count) {
        case ("min", _): return inputs.min()
        case ("max", _): return inputs.max()
        case ("round", 1): return inputs[0].rounded()
        case ("floor", 1): return inputs[0].rounded(.down)
        case ("ceil", 1): return inputs[0].rounded(.up)
        case ("abs", 1): return abs(inputs[0])
        case ("sqrt", 1): return inputs[0].squareRoot()
        case ("log", 1): return log(inputs[0])
        case ("pow", 2): return pow(inputs[0], inputs[1])
        default: return nil
        }
    }
}

extension Panel {
    static let prompt = """
        When the answer is something to look at or use, such as events, tasks, weather, battery, a timer, numbers to compare \
        or a calculation with inputs, make a small interface for exactly this task: one ```panel code block with JSON, \
        and at most one short sentence before it that does not repeat it. Aside draws it with native glass controls. \
        Do not use it for explanations, writing, code or a single fact, except with a player. \
        The JSON is {"title", "symbol", "color", "items": […]}. Each item has a "type": \
        {"type":"tiles","tiles":[{"value","label","symbol","color"}]} for one to four key facts; \
        {"type":"list","rows":[{"title","detail","value","symbol","color","done","ask"}]}; \
        {"type":"chart","kind":"bar" or "line","label","unit","points":[{"label","value"}]}; \
        {"type":"gauge","value","max","label","text"}; {"type":"countdown","label","until"} with an ISO 8601 time with seconds \
        and time zone; {"type":"text","text"}; \
        {"type":"input","id","kind":"slider", "stepper", "toggle", "choice" or "text","label","value","min","max","step","unit","choices":[…]}; \
        {"type":"result","label","formula","decimals","prefix","suffix"}, which updates while the user changes inputs, \
        where formula uses input ids, numbers, + - * / ^ ( ) and min, max, round, floor, ceil, abs, sqrt, log, pow; \
        {"type":"buttons","buttons":[{"title","symbol","ask"}]}. "ask" is the next message the button sends for the user, \
        such as "Show tomorrow", and {id} in it becomes the value of an input. Add buttons only for likely next steps. \
        A row with "done" is a tick box that the user can tick only in this view. For a real reminder, give the row an "ask", \
        such as "Mark Buy milk as done". After you start a timer, show its countdown. \
        "symbol" is an SF Symbols name. "color" is red, orange, yellow, green, mint, teal, blue, indigo, purple, pink or gray, \
        used sparingly. Leave out fields you do not need. Keep texts short, because the box is narrow. \
        When the user asks how an algorithm, a loop, recursion or a data structure works, make a panel with a player, \
        which runs code one step at a time: \(Player.example). \
        Do not use a player for writing, fixing or reviewing code. \
        "code" is short, at most 15 lines, in the language the user uses, else Python. "script" is the same algorithm in JavaScript, \
        with the same variables and the same results, also for division. It defines run(inputs, show) and can use nothing outside it. \
        It must work for any values the user types, also for one. It calls show at each important step, 5 to 60 times. \
        "line" is the line of "code" that runs, counted from 1. "note" is one short sentence in the user's language that says what \
        happens and why. "vars" has the variables. Show the data as "array", with places in compare, swap, done, dim (not looked at) \
        and pivot, and names in pointers, such as {lo, hi}; "look":"boxes" in array when the place matters more than the size, such as \
        in a search; "calls" for recursion, such as ["f(3)","f(2)"], the newest last; "stack"; "queue"; \
        or "grid" with cells, at and done as [row, column]. Show only the parts that the algorithm has. \
        An input is a number, a text, or a list of numbers or texts. Write only one or two sentences besides the panel.
        """
}
