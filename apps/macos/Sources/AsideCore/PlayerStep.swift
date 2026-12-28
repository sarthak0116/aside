import Foundation

/// A number or a text in the data that a player shows.
public enum PlayerValue: Codable, Hashable {
    case number(Double)
    case text(String)

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .text("null")
        } else if let isOn = try? value.decode(Bool.self) {
            self = .text(isOn ? "true" : "false")
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else {
            self = .text(String(try value.decode(String.self).prefix(40)))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .number(let number): try value.encode(number)
        case .text(let text): try value.encode(text)
        }
    }

    public var text: String {
        switch self {
        case .number(let number): Self.format(number)
        // JSON has no infinity, which many algorithms start with.
        case .text("Infinity"): "∞"
        case .text("-Infinity"): "-∞"
        case .text(let text): text
        }
    }

    /// As in code, so 2024 has no comma and 0.001 does not become 0.
    private static func format(_ number: Double) -> String {
        let style = FloatingPointFormatStyle<Double>.number.grouping(.never)
        return switch abs(number) {
        case 1e15...: number.formatted(style.notation(.scientific).precision(.significantDigits(1...4)))
        case 1..., 0: number.formatted(style.precision(.fractionLength(0...3)))
        default: number.formatted(style.precision(.significantDigits(1...3)))
        }
    }
}

/// One moment while code runs. A script that Claude wrote makes it, so anything in it can be missing, wrong or too long.
public struct PlayerStep: Decodable, Equatable {
    public struct Variable: Decodable, Equatable {
        public let name: String
        public let value: PlayerValue
    }

    public struct Pointer: Decodable, Equatable {
        public let name: String
        public let index: Int
    }

    /// The array, with the places that are marked.
    public struct Row: Decodable, Equatable {
        public let values: [PlayerValue]
        public let compare, swap, done, dim, pivot: Set<Int>
        public let pointers: [Pointer]
        /// "boxes" if the place matters more than the value.
        public let look: String?

        private enum Key: String, CodingKey { case values, compare, swap, done, dim, pivot, pointers, look }

        public init(from decoder: Decoder) throws {
            let row = try decoder.container(keyedBy: Key.self)
            let values = Array(try row.decode([PlayerValue].self, forKey: .values).prefix(PlayerStep.longestList))
            func places(_ key: Key) -> Set<Int> {
                Set((try? row.decode([Int].self, forKey: key)) ?? []).filter(values.indices.contains)
            }
            self.values = values
            (compare, swap, done, dim, pivot) = (places(.compare), places(.swap), places(.done), places(.dim), places(.pivot))
            pointers = ((try? row.decode([Pointer].self, forKey: .pointers)) ?? []).filter { values.indices.contains($0.index) }
            look = try? row.decode(String.self, forKey: .look)
        }
    }

    public struct Grid: Decodable, Equatable {
        public let cells: [[PlayerValue]]
        /// Places as row and column.
        public let at, done: [[Int]]

        private enum Key: String, CodingKey { case cells, at, done }

        public init(from decoder: Decoder) throws {
            let grid = try decoder.container(keyedBy: Key.self)
            let cells = try grid.decode([[PlayerValue]].self, forKey: .cells).prefix(20).map { Array($0.prefix(20)) }
            func places(_ key: Key) -> [[Int]] {
                ((try? grid.decode([[Int]].self, forKey: key)) ?? []).filter {
                    $0.count == 2 && cells.indices.contains($0[0]) && cells[$0[0]].indices.contains($0[1])
                }
            }
            (self.cells, at, done) = (cells, places(.at), places(.done))
        }
    }

    public static let longestList = 60

    /// The line of the code that runs, counted from 1.
    public let line: Int?
    public let note: String
    public private(set) var vars: [Variable]
    public private(set) var array: Row?
    public private(set) var calls, stack, queue: [PlayerValue]?
    public private(set) var grid: Grid?

    private enum Key: String, CodingKey { case line, note, vars, array, calls, stack, queue, grid }

    public init(from decoder: Decoder) throws {
        let step = try decoder.container(keyedBy: Key.self)
        func list(_ key: Key) -> [PlayerValue]? { try? step.decode([PlayerValue].self, forKey: key) }
        line = try? step.decode(Int.self, forKey: .line)
        note = String(((try? step.decode(String.self, forKey: .note)) ?? "").prefix(300))
        vars = Array(((try? step.decode([Variable].self, forKey: .vars)) ?? []).prefix(12))
        array = try? step.decode(Row.self, forKey: .array)
        // The end of these is what the step is about.
        calls = list(.calls).map { Array($0.suffix(Self.longestList)) }
        stack = list(.stack).map { Array($0.suffix(Self.longestList)) }
        queue = list(.queue).map { Array($0.prefix(Self.longestList)) }
        grid = try? step.decode(Grid.self, forKey: .grid)
    }

    public static func read(_ line: Data) -> PlayerStep? { try? JSONDecoder().decode(PlayerStep.self, from: line) }

    /// A script leaves out what stays the same.
    public static func filled(_ steps: [PlayerStep]) -> [PlayerStep] {
        var last: PlayerStep?
        return steps.map { step in
            var step = step
            if let last {
                if step.vars.isEmpty { step.vars = last.vars }
                step.array = step.array ?? last.array
                step.calls = step.calls ?? last.calls
                step.stack = step.stack ?? last.stack
                step.queue = step.queue ?? last.queue
                step.grid = step.grid ?? last.grid
            }
            last = step
            return step
        }
    }

    /// For each step, which bar stands at each place, so that a swap can slide both bars.
    public static func identities(_ steps: [PlayerStep]) -> [[Int]] {
        var ids: [Int] = [], old: [PlayerValue] = []
        return steps.map { step in
            let new = step.array?.values ?? []
            ids = new.count == old.count ? move(ids, from: old, to: new) : Array(new.indices)
            old = new
            return ids
        }
    }

    private static func move(_ ids: [Int], from old: [PlayerValue], to new: [PlayerValue]) -> [Int] {
        var result = ids
        let changed = new.indices.filter { new[$0] != old[$0] }
        var free = changed
        for place in changed {
            // If the changed places hold the same values in another order, the bars moved. Otherwise values were overwritten.
            guard let from = free.first(where: { old[$0] == new[place] }) else { return ids }
            result[place] = ids[from]
            free.removeAll { $0 == from }
        }
        return result
    }
}
